using HospitalitySaaS.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record ApplySupplierAdvanceRequest(
    Guid IdempotencyKey,
    Guid AdvanceId,
    Guid InvoiceId,
    decimal Amount,
    DateOnly ApplicationDate,
    Guid AppliedByUserId);

public sealed partial class FinanceService
{
    public async Task<FinanceOperationResult> PostSupplierAdvanceAsync(
        Guid paymentRunItemId,
        Guid idempotencyKey,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (paymentRunItemId == Guid.Empty || idempotencyKey == Guid.Empty)
            return Failure("A payment-run item and idempotency key are required.");

        var existing = await _db.SupplierAdvances.AsNoTracking()
            .FirstOrDefaultAsync(item => item.PaymentRunItemId == paymentRunItemId, ct);
        if (existing is not null)
            return Success(existing.Id, alreadyApplied: true);

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var item = await _db.SupplierPaymentRunItems
            .FromSqlInterpolated($"SELECT * FROM supplier_payment_run_items WHERE id = {paymentRunItemId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (item is null || !item.IsAdvance || item.InvoiceId is not null)
            return Failure("Supplier advance payment item not found.", notFound: true);

        var run = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == item.PaymentRunId, ct);
        if (run is null || run.Status is not ("Released" or "Partial" or "Completed"))
            return Failure("Supplier advance payment run has not been released.");

        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (financeSettings is null || run.CurrencyCode != financeSettings.BaseCurrencyCode ||
            item.CurrencyCode != financeSettings.BaseCurrencyCode)
            return Failure("Supplier advances must use the tenant base currency until foreign-currency advance accounting is configured.");

        var mapping = await _db.ProcurementAccountMappings.AsNoTracking()
            .Where(value => value.VenueId == run.VenueId || value.VenueId == null)
            .OrderByDescending(value => value.VenueId == run.VenueId && run.VenueId != null)
            .FirstOrDefaultAsync(ct);
        if (mapping?.SupplierAdvanceAccountId is not Guid advanceAccountId ||
            !await AccountMatchesAsync(advanceAccountId, "Asset", "Debit", run.VenueId, ct))
            return Failure("Configure an active supplier-advance asset account for this venue.");

        var bankAccount = await _db.BankAccounts.AsNoTracking()
            .FirstOrDefaultAsync(account => account.Id == run.BankAccountId, ct);
        if (bankAccount?.GlAccountId is not Guid bankGlAccountId ||
            bankAccount.CurrencyCode != financeSettings.BaseCurrencyCode ||
            !await AccountMatchesAsync(bankGlAccountId, "Asset", "Debit", run.VenueId, ct))
            return Failure("Supplier advance requires an active base-currency bank account mapped to an asset account.");

        var amount = item.NetAmount;
        if (amount <= 0 || !HasScale(amount, await GetCurrencyScaleAsync(item.CurrencyCode, ct) ?? 0))
            return Failure("Supplier advance amount is invalid for its currency.");
        if (await LockOpenPeriodAsync(run.PaymentDate, ct) is null)
            return Failure("No open accounting period covers this supplier advance date.");

        var journalResult = await CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                idempotencyKey,
                run.PaymentDate,
                run.VenueId,
                $"Supplier advance {item.Id:N}",
                [
                    new JournalLineRequest(advanceAccountId, amount, 0, "Supplier advance", item.CurrencyCode, amount),
                    new JournalLineRequest(bankGlAccountId, 0, amount, "Supplier payout", item.CurrencyCode, -amount)
                ],
                item.Id,
                "ap_advance"),
            "ap_advance",
            ct,
            HashText($"ap-advance:{item.Id:N}:{amount}:{item.CurrencyCode}"));
        if (!journalResult.Success || journalResult.Id is null)
            return Failure(journalResult.Error ?? "Supplier advance journal could not be created.");
        var journalId = journalResult.Id.Value;
        var advance = new SupplierAdvance
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            SupplierId = item.SupplierId,
            PaymentRunItemId = item.Id,
            AccountId = advanceAccountId,
            JournalEntryId = journalId,
            CurrencyCode = item.CurrencyCode,
            OriginalAmount = amount,
            Balance = amount,
            OriginalBaseAmount = amount,
            BaseBalance = amount,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.SupplierAdvances.Add(advance);
        item.AdvanceId = advance.Id;
        await _db.SaveChangesAsync(ct);
        var posted = await PostJournalAsync(journalId, ct);
        if (!posted.Success)
            return Failure(posted.Error ?? "Supplier advance journal could not be posted.");
        item.JournalEntryId = journalId;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(advance.Id);
    }

    public async Task<FinanceOperationResult> ApplySupplierAdvanceAsync(
        ApplySupplierAdvanceRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty || request.AdvanceId == Guid.Empty ||
            request.InvoiceId == Guid.Empty || request.AppliedByUserId == Guid.Empty ||
            request.Amount <= 0 || decimal.Round(request.Amount, 4) != request.Amount)
            return Failure("Advance application requires an idempotency key, invoice, positive amount, and actor.");

        var existing = await _db.SupplierAdvanceApplications.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return existing.AdvanceId == request.AdvanceId && existing.InvoiceId == request.InvoiceId &&
                   existing.Amount == request.Amount
                ? Success(existing.Id, alreadyApplied: true)
                : Failure("This advance application key was already used for a different request.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var advance = await _db.SupplierAdvances
            .FromSqlInterpolated($"SELECT * FROM supplier_advances WHERE id = {request.AdvanceId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        var invoice = await _db.ApInvoices
            .FromSqlInterpolated($"SELECT * FROM ap_invoices WHERE id = {request.InvoiceId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (advance is null || invoice is null)
            return Failure("Supplier advance or AP invoice not found.", notFound: true);
        if (invoice.SupplierId != advance.SupplierId || invoice.Status is not ("Open" or "Partial") ||
            invoice.AccountingBasis != "Accrual" || invoice.PayableAccountId is not Guid payableAccountId)
            return Failure("Advance and invoice must belong to the same supplier and the invoice must have an accrual payable balance.");

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null || invoice.InvoiceFxRate is null ||
            invoice.CurrencyCode != settings.BaseCurrencyCode ||
            advance.CurrencyCode != settings.BaseCurrencyCode)
            return Failure("Advance applications currently require the tenant base currency.");
        var scale = await GetCurrencyScaleAsync(invoice.CurrencyCode, ct);
        if (scale is null || !HasScale(request.Amount, scale.Value) ||
            request.Amount > invoice.Balance || request.Amount > advance.Balance)
            return Failure("Advance application amount exceeds an available balance or currency precision.");
        var baseAmount = decimal.Round(request.Amount * invoice.InvoiceFxRate!.Value, 4, MidpointRounding.AwayFromZero);
        if (baseAmount > (invoice.BaseBalance ?? 0m) || baseAmount > advance.BaseBalance)
            return Failure("Advance application exceeds an available base-currency balance.");
        if (!await AccountMatchesAsync(payableAccountId, "Liability", "Credit", invoice.VenueId, ct) ||
            !await AccountMatchesAsync(advance.AccountId, "Asset", "Debit", invoice.VenueId, ct))
            return Failure("Advance or payable account is not active and available to the invoice venue.");
        if (await LockOpenPeriodAsync(request.ApplicationDate, ct) is null)
            return Failure("No open accounting period covers this advance application date.");

        var application = new SupplierAdvanceApplication
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            AdvanceId = advance.Id,
            InvoiceId = invoice.Id,
            IdempotencyKey = request.IdempotencyKey,
            Amount = request.Amount,
            BaseAmount = baseAmount,
            AppliedByUserId = request.AppliedByUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        var journalResult = await CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                request.IdempotencyKey,
                request.ApplicationDate,
                invoice.VenueId,
                $"Advance applied to {invoice.InvoiceNumber}",
                [
                    new JournalLineRequest(
                        payableAccountId, baseAmount, 0,
                        "Accounts payable settled by supplier advance",
                        invoice.CurrencyCode, request.Amount),
                    new JournalLineRequest(
                        advance.AccountId, 0, baseAmount,
                        "Supplier advance applied",
                        advance.CurrencyCode, -request.Amount)
                ],
                application.Id,
                "ap_advance_application"),
            "ap_advance_application",
            ct,
            HashText($"ap-advance-application:{request.IdempotencyKey:N}:{request.Amount}"));
        if (!journalResult.Success || journalResult.Id is null)
            return Failure(journalResult.Error ?? "Supplier advance application journal could not be created.");
        var journalId = journalResult.Id.Value;
        application.JournalEntryId = journalId;
        _db.SupplierAdvanceApplications.Add(application);
        invoice.Balance = decimal.Round(invoice.Balance - request.Amount, scale.Value, MidpointRounding.AwayFromZero);
        invoice.BaseBalance = (invoice.BaseBalance ?? 0m) - baseAmount;
        invoice.Status = invoice.Balance == 0 ? "Paid" : "Partial";
        advance.Balance = decimal.Round(advance.Balance - request.Amount, scale.Value, MidpointRounding.AwayFromZero);
        advance.BaseBalance -= baseAmount;
        await _db.SaveChangesAsync(ct);
        var posted = await PostJournalAsync(journalId, ct);
        if (!posted.Success)
            return Failure(posted.Error ?? "Supplier advance application journal could not be posted.");
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(application.Id);
    }
}
