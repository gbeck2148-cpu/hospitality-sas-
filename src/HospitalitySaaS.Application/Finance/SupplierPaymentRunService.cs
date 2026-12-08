using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Application.Payments;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed record CreateSupplierPaymentRunItemRequest(
    Guid SupplierId,
    Guid BeneficiaryId,
    decimal Amount,
    Guid? InvoiceId = null,
    bool IsAdvance = false);

public sealed record CreateSupplierPaymentRunRequest(
    Guid IdempotencyKey,
    Guid BankAccountId,
    Guid VenueId,
    string CurrencyCode,
    DateOnly PaymentDate,
    IReadOnlyList<CreateSupplierPaymentRunItemRequest> Items);

public sealed class SupplierPaymentRunService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly FinanceService _financeService;
    private readonly ISupplierPayoutGateway _payoutGateway;

    public SupplierPaymentRunService(
        AppDbContext db,
        ITenantContext tenantContext,
        FinanceService financeService,
        ISupplierPayoutGateway payoutGateway)
    {
        _db = db;
        _tenantContext = tenantContext;
        _financeService = financeService;
        _payoutGateway = payoutGateway;
    }

    public async Task<FinanceOperationResult> CreateAsync(
        CreateSupplierPaymentRunRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || request.IdempotencyKey == Guid.Empty ||
            request.BankAccountId == Guid.Empty || request.VenueId == Guid.Empty ||
            request.Items is null || request.Items.Count == 0 || request.Items.Count > 500)
            return Failure("A payment run requires a creator, idempotency key, venue, bank account, and at least one payment.");

        var currencyCode = request.CurrencyCode?.Trim().ToUpperInvariant();
        var currencyScale = await GetCurrencyScaleAsync(currencyCode, ct);
        if (currencyScale is null || request.Items.Any(item =>
                item.SupplierId == Guid.Empty || item.BeneficiaryId == Guid.Empty ||
                item.Amount <= 0 || !HasScale(item.Amount, currencyScale.Value) ||
                item.IsAdvance == item.InvoiceId.HasValue))
            return Failure("Payment-run items contain an invalid supplier, beneficiary, invoice/advance selection, or amount.");

        if (request.Items.Where(item => item.InvoiceId.HasValue)
            .Select(item => item.InvoiceId!.Value).Distinct().Count() != request.Items.Count(item => item.InvoiceId.HasValue))
            return Failure("An AP invoice can appear only once in a payment run.");

        var requestHash = HashText(JsonSerializer.Serialize(new
        {
            request.BankAccountId,
            request.VenueId,
            CurrencyCode = currencyCode,
            request.PaymentDate,
            Items = request.Items.OrderBy(item => item.InvoiceId).ThenBy(item => item.SupplierId)
        }));
        var existing = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return existing.RequestHash == requestHash
                ? new FinanceOperationResult(true, null, existing.Id, AlreadyApplied: true)
                : Failure("This payment-run idempotency key was already used for a different request.");

        var venue = await _db.Venues.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.VenueId && item.IsActive, ct);
        if (venue is null)
            return Failure("Select an active venue belonging to this tenant.");
        var bankAccount = await _db.BankAccounts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.BankAccountId, ct);
        if (bankAccount is null || !bankAccount.IsActive || bankAccount.GlAccountId is null ||
            bankAccount.VenueId is Guid bankVenueId && bankVenueId != request.VenueId)
            return Failure("Payment run bank account must be active and tenant/venue scoped.");
        if (!string.Equals(bankAccount.CurrencyCode, currencyCode, StringComparison.OrdinalIgnoreCase))
            return Failure("Payment run currency must match the selected bank account currency.");

        var run = new SupplierPaymentRun
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BankAccountId = bankAccount.Id,
            VenueId = venue.Id,
            CurrencyCode = currencyCode!,
            PaymentDate = request.PaymentDate,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            Status = "Draft",
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        var runItems = new List<SupplierPaymentRunItem>();

        foreach (var requestedItem in request.Items)
        {
            var supplier = await _db.Suppliers.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == requestedItem.SupplierId, ct);
            if (supplier is null || !supplier.IsActive || supplier.Status != "Active")
                return Failure("Every payment-run supplier must be active in this tenant.");
            var beneficiary = await _db.SupplierPaymentBeneficiaries.AsNoTracking()
                .FirstOrDefaultAsync(item =>
                    item.Id == requestedItem.BeneficiaryId &&
                    item.SupplierId == supplier.Id &&
                    item.IsActive, ct);
            if (beneficiary is null ||
                !string.Equals(beneficiary.CurrencyCode, currencyCode, StringComparison.OrdinalIgnoreCase))
                return Failure("Every payment requires an active approved supplier beneficiary in the run currency.");

            var withholdingAmount = 0m;
            if (!requestedItem.IsAdvance)
            {
                var invoice = await _db.ApInvoices.AsNoTracking()
                    .FirstOrDefaultAsync(item => item.Id == requestedItem.InvoiceId, ct);
                if (invoice is null || invoice.SupplierId != supplier.Id ||
                    invoice.Status is not ("Open" or "Partial") || invoice.DocumentType == "CreditNote" ||
                    invoice.Balance <= 0 || invoice.CurrencyCode != currencyCode ||
                    invoice.VenueId is Guid invoiceVenueId && invoiceVenueId != request.VenueId ||
                    requestedItem.Amount > invoice.Balance)
                    return Failure("Each invoice must be an open payable for this supplier, venue, and payment currency.");

                if (supplier.WithholdingTaxRate > 0)
                {
                    var mapping = await ResolveMappingAsync(request.VenueId, ct);
                    if (mapping?.WithholdingLiabilityAccountId is null)
                        return Failure("Configure an active withholding-tax liability account before paying suppliers subject to withholding.");
                    if (invoice.Total <= 0 || invoice.Subtotal < 0)
                        return Failure("Supplier invoice does not have a valid withholding tax base.");
                    var taxableAmount = invoice.Subtotal * requestedItem.Amount / invoice.Total;
                    withholdingAmount = decimal.Round(
                        taxableAmount * supplier.WithholdingTaxRate / 100m,
                        currencyScale.Value,
                        MidpointRounding.AwayFromZero);
                    if (withholdingAmount >= requestedItem.Amount)
                        return Failure("Calculated withholding must be less than the payment amount.");
                }
            }
            else
            {
                var financeSettings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
                if (financeSettings is null || !string.Equals(
                        currencyCode, financeSettings.BaseCurrencyCode, StringComparison.OrdinalIgnoreCase))
                    return Failure("Supplier advances currently require the tenant base currency.");
                if (await ResolveMappingAsync(request.VenueId, ct) is not { SupplierAdvanceAccountId: not null })
                    return Failure("Configure a supplier-advance asset account before creating prepayments.");
            }

            runItems.Add(new SupplierPaymentRunItem
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                PaymentRunId = run.Id,
                SupplierId = supplier.Id,
                InvoiceId = requestedItem.InvoiceId,
                BeneficiaryId = beneficiary.Id,
                IsAdvance = requestedItem.IsAdvance,
                InvoiceAmount = requestedItem.Amount,
                WithholdingAmount = withholdingAmount,
                NetAmount = requestedItem.Amount - withholdingAmount,
                CurrencyCode = currencyCode!,
                Status = "Pending",
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        _db.SupplierPaymentRuns.Add(run);
        await _db.SaveChangesAsync(ct);
        _db.SupplierPaymentRunItems.AddRange(runItems);
        try
        {
            await _db.SaveChangesAsync(ct);
            return new FinanceOperationResult(true, null, run.Id);
        }
        catch (DbUpdateException exception) when (IsUniqueViolation(exception))
        {
            var concurrentRun = await _db.SupplierPaymentRuns.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            return concurrentRun?.RequestHash == requestHash
                ? new FinanceOperationResult(true, null, concurrentRun.Id, AlreadyApplied: true)
                : Failure("Payment run conflicts with an existing run or invoice selection.");
        }
    }

    public async Task<FinanceOperationResult> ApproveAsync(
        Guid runId,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty)
            return Failure("An authenticated approver is required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var run = await _db.SupplierPaymentRuns
            .FromSqlInterpolated($"SELECT * FROM supplier_payment_runs WHERE id = {runId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (run is null)
            return Failure("Supplier payment run not found.", notFound: true);
        if (run.CreatedByUserId == actorUserId)
            return Failure("The payment-run creator cannot approve the same run.");
        if (run.Status == "Approved" && run.ApprovedByUserId == actorUserId)
            return new FinanceOperationResult(true, null, run.Id, AlreadyApplied: true);
        if (run.Status != "Draft")
            return Failure("Only a draft payment run can be approved.");

        run.Status = "Approved";
        run.ApprovedByUserId = actorUserId;
        run.ApprovedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new FinanceOperationResult(true, null, run.Id);
    }

    public async Task<FinanceOperationResult> ReleaseAsync(
        Guid runId,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty)
            return Failure("An authenticated releaser is required.");

        await using (var transaction = await _db.Database.BeginTransactionAsync(ct))
        {
            var run = await _db.SupplierPaymentRuns
                .FromSqlInterpolated($"SELECT * FROM supplier_payment_runs WHERE id = {runId} FOR UPDATE")
                .FirstOrDefaultAsync(ct);
            if (run is null)
                return Failure("Supplier payment run not found.", notFound: true);
            if (run.CreatedByUserId == actorUserId ||
                run.ApprovedByUserId == actorUserId ||
                run.ReleasedByUserId == actorUserId)
                return Failure("The payment-run creator, approver, and releaser cannot retry the same run.");
            if (run.Status == "Approved")
            {
                run.Status = "Released";
                run.ReleasedByUserId = actorUserId;
                run.ReleasedAt = DateTimeOffset.UtcNow;
                await _db.SaveChangesAsync(ct);
                await transaction.CommitAsync(ct);
            }
            else if (run.Status is not ("Released" or "Partial" or "Failed"))
            {
                return Failure("Only an approved payment run can be released.");
            }
        }

        var items = await _db.SupplierPaymentRunItems.AsNoTracking()
            .Where(item => item.PaymentRunId == runId)
            .Select(item => item.Id)
            .ToListAsync(ct);
        foreach (var itemId in items)
        {
            var item = await _db.SupplierPaymentRunItems.AsNoTracking()
                .FirstOrDefaultAsync(value => value.Id == itemId, ct);
            if (item?.Status == "Pending")
                await StartAttemptAsync(item.Id, actorUserId, ct);
            else if (item?.Status == "Confirmed" && item.JournalEntryId is null)
                await PostConfirmedItemAsync(item.Id, actorUserId, ct);
        }
        await UpdateRunStatusAsync(runId, ct);
        return new FinanceOperationResult(true, null, runId);
    }

    public async Task<FinanceOperationResult> RetryFailedItemAsync(
        Guid runId,
        Guid itemId,
        Guid actorUserId,
        CancellationToken ct)
    {
        var run = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == runId, ct);
        if (run is null)
            return Failure("Supplier payment run not found.", notFound: true);
        if (run.CreatedByUserId == actorUserId || run.ApprovedByUserId == actorUserId)
            return Failure("The payment-run creator and approver cannot release the same run.");
        var item = await _db.SupplierPaymentRunItems.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == itemId && value.PaymentRunId == runId, ct);
        if (item is null)
            return Failure("Supplier payment run item not found.", notFound: true);
        if (item.Status != "Failed" || item.JournalEntryId is not null)
            return Failure("Only a definitively failed, unposted payment can be retried.");
        var lastAttempt = await _db.SupplierPaymentAttempts.AsNoTracking()
            .Where(attempt => attempt.PaymentRunItemId == itemId)
            .OrderByDescending(attempt => attempt.AttemptNumber)
            .FirstOrDefaultAsync(ct);
        if (lastAttempt is not null && lastAttempt.Status != "failed")
            return Failure("An in-flight or confirmed payout cannot be retried.");

        await StartAttemptAsync(itemId, actorUserId, ct);
        await UpdateRunStatusAsync(runId, ct);
        return new FinanceOperationResult(true, null, runId);
    }

    public async Task<FinanceOperationResult> RefreshItemAsync(
        Guid runId,
        Guid itemId,
        Guid actorUserId,
        CancellationToken ct)
    {
        var item = await _db.SupplierPaymentRunItems.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == itemId && value.PaymentRunId == runId, ct);
        if (item is null)
            return Failure("Supplier payment run item not found.", notFound: true);
        var attempt = await _db.SupplierPaymentAttempts
            .Where(value => value.PaymentRunItemId == itemId)
            .OrderByDescending(value => value.AttemptNumber)
            .FirstOrDefaultAsync(ct);
        if (attempt is null)
            return Failure("No payout attempt exists for this payment item.");
        if (attempt.Status is "confirmed" && item.JournalEntryId is null)
        {
            var posting = await PostConfirmedItemAsync(itemId, actorUserId, ct);
            await UpdateRunStatusAsync(runId, ct);
            return posting;
        }
        if (attempt.Status != "submitted" && attempt.Status != "pending")
            return new FinanceOperationResult(true, null, itemId, AlreadyApplied: true);

        var status = await _payoutGateway.CheckAsync(
            attempt.TenantId, attempt.GatewayConfigId, attempt.TransactionId, ct);
        if (status is null)
            return Failure("The tenant payout provider could not determine the current payment status. The attempt remains pending.");
        await RecordAttemptStatusAsync(attempt, itemId, status.Status, status.Error, actorUserId, ct);
        if (status.Status == "confirmed")
        {
            var posting = await PostConfirmedItemAsync(itemId, actorUserId, ct);
            if (!posting.Success)
                return posting;
        }
        await UpdateRunStatusAsync(runId, ct);
        return new FinanceOperationResult(true, null, itemId);
    }

    public async Task<FinanceOperationResult> ReconcileItemAsync(
        Guid runId,
        Guid itemId,
        Guid bankTransactionId,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || bankTransactionId == Guid.Empty)
            return Failure("An authenticated reconciler and matched bank transaction are required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var item = await _db.SupplierPaymentRunItems
            .FromSqlInterpolated($"SELECT * FROM supplier_payment_run_items WHERE id = {itemId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (item is null || item.PaymentRunId != runId)
            return Failure("Supplier payment run item not found.", notFound: true);
        if (item.Status == "Reconciled")
            return item.BankTransactionId == bankTransactionId
                ? new FinanceOperationResult(true, null, item.Id, AlreadyApplied: true)
                : Failure("Supplier payment is already reconciled to another bank transaction.");
        if (item.Status != "Confirmed" || item.JournalEntryId is not Guid journalEntryId)
            return Failure("Only an accounting-posted, provider-confirmed supplier payment can be reconciled.");

        var run = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == runId, ct);
        if (run is null)
            return Failure("Supplier payment run not found.", notFound: true);
        if (actorUserId == run.CreatedByUserId ||
            actorUserId == run.ApprovedByUserId ||
            actorUserId == run.ReleasedByUserId)
            return Failure("The payment-run creator, approver, and releaser cannot reconcile its payment.");

        var bankTransaction = await _db.BankTransactions
            .FromSqlInterpolated($"SELECT * FROM bank_transactions WHERE id = {bankTransactionId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (bankTransaction is null)
            return Failure("Matched bank transaction not found.", notFound: true);
        if (bankTransaction.BankAccountId != run.BankAccountId ||
            bankTransaction.MatchedJournalLineId is not Guid journalLineId ||
            bankTransaction.ReconciledAt is null)
            return Failure("Bank transaction must be matched to a journal line and belong to this payment run's bank account.");

        var matchedJournal = await _db.JournalLines.AsNoTracking()
            .Where(line => line.Id == journalLineId)
            .Select(line => new { line.JournalEntryId })
            .FirstOrDefaultAsync(ct);
        if (matchedJournal?.JournalEntryId != journalEntryId)
            return Failure("Bank transaction is not matched to this supplier payment's journal entry.");
        if (await _db.SupplierPaymentRunItems.AsNoTracking()
            .AnyAsync(value => value.BankTransactionId == bankTransactionId, ct))
            return Failure("Bank transaction is already linked to another supplier payment.");

        item.BankTransactionId = bankTransactionId;
        item.ReconciledByUserId = actorUserId;
        item.ReconciledAt = DateTimeOffset.UtcNow;
        item.Status = "Reconciled";
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        await UpdateRunStatusAsync(runId, ct);
        return new FinanceOperationResult(true, null, item.Id);
    }

    private async Task StartAttemptAsync(Guid itemId, Guid actorUserId, CancellationToken ct)
    {
        var tenantId = _tenantContext.TenantId!.Value;
        var item = await _db.SupplierPaymentRunItems
            .FirstOrDefaultAsync(value => value.Id == itemId, ct);
        if (item is null || item.Status != "Pending" && item.Status != "Failed")
            return;
        var beneficiary = await _db.SupplierPaymentBeneficiaries.AsNoTracking()
            .FirstOrDefaultAsync(value =>
                value.TenantId == tenantId &&
                value.Id == item.BeneficiaryId &&
                value.SupplierId == item.SupplierId &&
                value.IsActive, ct);
        if (beneficiary is null)
        {
            item.Status = "Failed";
            item.Error = "The approved supplier beneficiary is no longer active.";
            await _db.SaveChangesAsync(ct);
            return;
        }
        var configuration = await _payoutGateway.ResolveAsync(tenantId, ct);
        if (configuration is null)
        {
            item.Status = "Failed";
            item.Error = "No active tenant payout integration is configured.";
            await _db.SaveChangesAsync(ct);
            return;
        }
        if (!string.Equals(configuration.Provider, beneficiary.Provider, StringComparison.OrdinalIgnoreCase))
        {
            item.Status = "Failed";
            item.Error = "The beneficiary provider does not match the tenant's active payout integration.";
            await _db.SaveChangesAsync(ct);
            return;
        }

        var previousAttemptNumber = await _db.SupplierPaymentAttempts.AsNoTracking()
            .Where(value => value.PaymentRunItemId == itemId)
            .Select(value => (int?)value.AttemptNumber)
            .MaxAsync(ct) ?? 0;
        var attempt = new SupplierPaymentAttempt
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            PaymentRunItemId = item.Id,
            AttemptNumber = previousAttemptNumber + 1,
            GatewayConfigId = configuration.Id,
            Provider = configuration.Provider,
            TransactionId = string.Empty,
            Amount = item.NetAmount,
            CurrencyCode = item.CurrencyCode,
            Status = "pending",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        attempt.TransactionId = attempt.Id.ToString("N");
        _db.SupplierPaymentAttempts.Add(attempt);
        await _db.SaveChangesAsync(ct);
        _db.SupplierPaymentAttemptEvents.Add(NewAttemptEvent(
            tenantId, attempt.Id, actorUserId, "pending", "Payout attempt created."));
        item.Status = "Submitted";
        item.Error = null;
        await _db.SaveChangesAsync(ct);

        SupplierPayoutGatewayResult result;
        try
        {
            result = await _payoutGateway.SubmitAsync(
                tenantId,
                configuration.Id,
                beneficiary.Id,
                attempt.Id,
                attempt.Amount,
                attempt.CurrencyCode,
                $"Supplier payment run {item.PaymentRunId:N}",
                ct);
        }
        catch (HttpRequestException exception)
        {
            await RecordAttemptStatusAsync(
                attempt, item.Id, "submitted",
                $"Provider response was unavailable; status must be checked before retry. {exception.Message}",
                actorUserId, ct);
            return;
        }
        catch (TaskCanceledException exception) when (!ct.IsCancellationRequested)
        {
            await RecordAttemptStatusAsync(
                attempt, item.Id, "submitted",
                $"Provider response timed out; status must be checked before retry. {exception.Message}",
                actorUserId, ct);
            return;
        }

        attempt.ProviderReference = result.ProviderReference;
        await RecordAttemptStatusAsync(attempt, item.Id, result.Status, result.Error, actorUserId, ct);
        if (result.Status == "confirmed")
            await PostConfirmedItemAsync(item.Id, actorUserId, ct);
    }

    private async Task<FinanceOperationResult> PostConfirmedItemAsync(
        Guid itemId,
        Guid actorUserId,
        CancellationToken ct)
    {
        var item = await _db.SupplierPaymentRunItems.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == itemId, ct);
        if (item is null)
            return Failure("Supplier payment run item not found.", notFound: true);
        if (item.JournalEntryId is not null)
            return new FinanceOperationResult(true, null, item.JournalEntryId, AlreadyApplied: true);
        var run = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(value => value.Id == item.PaymentRunId, ct);
        var attempt = await _db.SupplierPaymentAttempts.AsNoTracking()
            .Where(value => value.PaymentRunItemId == itemId)
            .OrderByDescending(value => value.AttemptNumber)
            .FirstOrDefaultAsync(ct);
        if (run is null || attempt is null || attempt.Status != "confirmed")
            return Failure("Only a provider-confirmed payment can be posted to the ledger.");

        FinanceOperationResult result;
        if (item.IsAdvance)
        {
            result = await _financeService.PostSupplierAdvanceAsync(item.Id, attempt.Id, ct);
            if (result.Success)
            {
                var advance = await _db.SupplierAdvances.AsNoTracking()
                    .FirstOrDefaultAsync(value => value.PaymentRunItemId == item.Id, ct);
                item = await _db.SupplierPaymentRunItems
                    .FirstOrDefaultAsync(value => value.Id == itemId, ct) ?? item;
                if (advance is not null)
                {
                    item.AdvanceId = advance.Id;
                    item.JournalEntryId = advance.JournalEntryId;
                }
            }
        }
        else
        {
            var mapping = await ResolveMappingAsync(run.VenueId, ct);
            var request = new SettleInvoiceRequest(
                attempt.Id,
                run.BankAccountId,
                item.InvoiceAmount,
                item.NetAmount,
                run.PaymentDate,
                "TenantPaymentGateway",
                attempt.ProviderReference ?? attempt.TransactionId,
                item.WithholdingAmount,
                item.WithholdingAmount > 0 ? mapping?.WithholdingLiabilityAccountId : null);
            result = await _financeService.PayApInvoiceAsync(item.InvoiceId!.Value, request, ct);
            if (result.Success)
            {
                var payment = await _db.ApPayments.AsNoTracking()
                    .FirstOrDefaultAsync(value => value.IdempotencyKey == attempt.Id, ct);
                if (payment is not null)
                {
                    var trackedItem = await _db.SupplierPaymentRunItems
                        .FirstOrDefaultAsync(value => value.Id == itemId, ct);
                    if (trackedItem is not null)
                    {
                        trackedItem.JournalEntryId = payment.JournalEntryId;
                        trackedItem.Status = "Confirmed";
                        trackedItem.Error = null;
                        await _db.SaveChangesAsync(ct);
                    }
                }
            }
        }

        if (!result.Success)
        {
            var trackedAttempt = await _db.SupplierPaymentAttempts
                .FirstOrDefaultAsync(value => value.Id == attempt.Id, ct);
            if (trackedAttempt is not null)
            {
                trackedAttempt.Error = $"Payout confirmed, but AP accounting failed: {result.Error}";
                trackedAttempt.UpdatedAt = DateTimeOffset.UtcNow;
                await _db.SaveChangesAsync(ct);
            }
            return Failure($"Payout was confirmed by the provider, but accounting could not be posted: {result.Error}");
        }
        return new FinanceOperationResult(true, null, result.Id);
    }

    private async Task RecordAttemptStatusAsync(
        SupplierPaymentAttempt attempt,
        Guid itemId,
        string status,
        string? detail,
        Guid actorUserId,
        CancellationToken ct)
    {
        var normalized = status is "confirmed" or "failed" or "reversed" ? status : "submitted";
        var trackedAttempt = await _db.SupplierPaymentAttempts
            .FirstOrDefaultAsync(value => value.Id == attempt.Id, ct);
        var trackedItem = await _db.SupplierPaymentRunItems
            .FirstOrDefaultAsync(value => value.Id == itemId, ct);
        if (trackedAttempt is null || trackedItem is null)
            return;
        trackedAttempt.Status = normalized;
        trackedAttempt.Error = detail;
        trackedAttempt.UpdatedAt = DateTimeOffset.UtcNow;
        trackedItem.Status = normalized switch
        {
            "confirmed" => "Confirmed",
            "failed" => "Failed",
            "reversed" => "Failed",
            _ => "Submitted"
        };
        trackedItem.Error = detail;
        _db.SupplierPaymentAttemptEvents.Add(NewAttemptEvent(
            attempt.TenantId, attempt.Id, actorUserId, normalized, detail));
        await _db.SaveChangesAsync(ct);
    }

    private async Task UpdateRunStatusAsync(Guid runId, CancellationToken ct)
    {
        var run = await _db.SupplierPaymentRuns.FirstOrDefaultAsync(value => value.Id == runId, ct);
        if (run is null)
            return;
        var statuses = await _db.SupplierPaymentRunItems.AsNoTracking()
            .Where(item => item.PaymentRunId == runId)
            .Select(item => item.Status)
            .ToListAsync(ct);
        if (statuses.Count == 0)
            return;
        run.Status = statuses.All(value => value is "Confirmed" or "Reconciled")
            ? "Completed"
            : statuses.All(value => value == "Failed")
                ? "Failed"
                : statuses.Any(value => value is "Confirmed" or "Reconciled")
                    ? "Partial"
                    : "Released";
        await _db.SaveChangesAsync(ct);
    }

    private async Task<ProcurementAccountMapping?> ResolveMappingAsync(Guid? venueId, CancellationToken ct) =>
        await _db.ProcurementAccountMappings.AsNoTracking()
            .Where(item => item.VenueId == venueId || item.VenueId == null)
            .OrderByDescending(item => item.VenueId == venueId && venueId != null)
            .FirstOrDefaultAsync(ct);

    private async Task<int?> GetCurrencyScaleAsync(string? currencyCode, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(currencyCode))
            return null;
        var minorUnits = await _db.IsoCurrencies.AsNoTracking()
            .Where(item => item.Code == currencyCode)
            .Select(item => item.MinorUnits)
            .FirstOrDefaultAsync(ct);
        return int.TryParse(minorUnits, out var scale) && scale is >= 0 and <= 4 ? scale : null;
    }

    private static SupplierPaymentAttemptEvent NewAttemptEvent(
        Guid tenantId,
        Guid attemptId,
        Guid actorUserId,
        string status,
        string? detail) =>
        new()
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            AttemptId = attemptId,
            ActorUserId = actorUserId,
            Status = status,
            Detail = detail,
            CreatedAt = DateTimeOffset.UtcNow
        };

    private static bool HasScale(decimal amount, int scale) =>
        decimal.Round(amount, scale, MidpointRounding.AwayFromZero) == amount;

    private static string HashText(string value) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));

    private static bool IsUniqueViolation(DbUpdateException exception) =>
        exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };

    private static FinanceOperationResult Failure(string error, bool notFound = false) =>
        new(false, error, NotFound: notFound);
}
