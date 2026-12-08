using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed partial class FinanceService
{
    private sealed record ProcurementReceiptLineMatch(
        Guid ReceiptLineId,
        Guid PurchaseOrderLineId,
        decimal QuantityAccepted,
        decimal UnitCost);

    private sealed record ProcurementInvoiceLineDraft(
        Guid PurchaseOrderLineId,
        Guid ReceiptLineId,
        decimal Quantity,
        decimal UnitPrice,
        decimal LineTotal);

    private async Task<FinanceOperationResult> CreateProcurementApInvoiceAsync(
        CreateApInvoiceRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");

        var validation = await ValidateInvoiceRequestAsync(
            request.IdempotencyKey,
            request.InvoiceNumber,
            request.CurrencyCode,
            request.InvoiceDate,
            request.Subtotal,
            request.Tax,
            request.DueDate,
            request.Memo,
            ct);
        if (validation.Error is not null)
            return Failure(validation.Error);

        var currencyCode = validation.CurrencyCode!;
        var financeSettings = validation.Settings!;
        var invoiceNumber = request.InvoiceNumber.Trim();
        var supplier = await _db.Suppliers.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.SupplierId, ct);
        if (supplier is null)
            return Failure("Supplier not found in this tenant.", notFound: true);
        if (!await ValidateVenueAsync(request.VenueId, ct))
            return Failure("Venue not found in this tenant.");

        var order = await _db.PurchaseOrders.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.PurchaseOrderId, ct);
        if (order is null)
            return Failure("Purchase order not found.", notFound: true);
        if (order.Status != PurchaseOrderStatus.Received)
            return Failure("A linked supplier invoice requires a fully received or tolerance-closed purchase order.");
        if (order.SupplierId != request.SupplierId || order.VenueId != request.VenueId)
            return Failure("Purchase order supplier and venue must match the AP invoice.");
        if (!string.Equals(currencyCode, financeSettings.BaseCurrencyCode, StringComparison.OrdinalIgnoreCase) ||
            !string.Equals(currencyCode, order.CurrencyCode, StringComparison.OrdinalIgnoreCase))
            return Failure("A linked AP invoice and purchase order must use the tenant base currency.");

        var mapping = await ResolveProcurementAccountMappingAsync(order.VenueId, ct);
        if (mapping is null)
            return Failure("Configure procurement inventory, GRNI, and variance accounts before matching supplier invoices.");
        if (request.ExpenseAccountId != mapping.InventoryAssetAccountId ||
            !await AccountMatchesAsync(mapping.InventoryAssetAccountId, "Asset", "Debit", order.VenueId, ct))
            return Failure("The AP invoice inventory account must match the active procurement inventory mapping.");
        if (request.PayableAccountId is not Guid payableAccountId ||
            !await AccountMatchesAsync(payableAccountId, "Liability", "Credit", order.VenueId, ct))
            return Failure("A linked AP invoice requires an active credit-balance payable account.");
        if (request.Tax > 0 &&
            (request.TaxAccountId is not Guid taxAccountId ||
             !await AccountMatchesAsync(taxAccountId, "Asset", "Debit", order.VenueId, ct)))
            return Failure("Tax requires an active debit-balance recoverable tax account for this venue.");

        var receiptMatches = await (
                from receiptLine in _db.PurchaseOrderReceiptLines.AsNoTracking()
                join receipt in _db.PurchaseOrderReceipts.AsNoTracking()
                    on receiptLine.ReceiptId equals receipt.Id
                where receipt.PurchaseOrderId == order.Id && receipt.Status == "Posted"
                select new ProcurementReceiptLineMatch(
                    receiptLine.Id,
                    receiptLine.PurchaseOrderLineId,
                    receiptLine.QuantityAccepted,
                    receiptLine.UnitCost))
            .ToListAsync(ct);
        if (receiptMatches.Count == 0)
            return Failure("No posted goods receipt lines are available for this purchase order.");

        var receiptById = receiptMatches.ToDictionary(line => line.ReceiptLineId);
        var invoiceLines = new List<ProcurementInvoiceLineDraft>();
        if (request.Lines is null)
        {
            invoiceLines.AddRange(receiptMatches
                .Where(line => line.QuantityAccepted > 0)
                .Select(line => new ProcurementInvoiceLineDraft(
                    line.PurchaseOrderLineId,
                    line.ReceiptLineId,
                    line.QuantityAccepted,
                    line.UnitCost,
                    decimal.Round(line.QuantityAccepted * line.UnitCost, 4, MidpointRounding.AwayFromZero))));
        }
        else
        {
            if (request.Lines.Count == 0 || request.Lines.Count > 500 ||
                request.Lines.Any(line =>
                    line.PurchaseOrderLineId == Guid.Empty ||
                    line.ReceiptLineId == Guid.Empty ||
                    line.Quantity <= 0 ||
                    line.UnitPrice < 0 ||
                    DecimalPlaces(line.Quantity) > 4 ||
                    DecimalPlaces(line.UnitPrice) > 4))
                return Failure("AP invoice lines contain invalid quantities or unit prices.");

            foreach (var line in request.Lines)
            {
                if (!receiptById.TryGetValue(line.ReceiptLineId, out var receiptLine) ||
                    receiptLine.PurchaseOrderLineId != line.PurchaseOrderLineId)
                    return Failure("Every AP invoice line must match a receipt line and PO line for the linked order.");
                invoiceLines.Add(new ProcurementInvoiceLineDraft(
                    line.PurchaseOrderLineId,
                    line.ReceiptLineId,
                    line.Quantity,
                    line.UnitPrice,
                    decimal.Round(line.Quantity * line.UnitPrice, 4, MidpointRounding.AwayFromZero)));
            }
        }
        if (invoiceLines.Count == 0)
            return Failure("The linked purchase order has no accepted receipt quantities to invoice.");

        var lineSubtotal = decimal.Round(invoiceLines.Sum(line => line.LineTotal), 4, MidpointRounding.AwayFromZero);
        var clearedGrni = decimal.Round(invoiceLines
            .GroupBy(line => line.ReceiptLineId)
            .Sum(group =>
            {
                var receipt = receiptById[group.Key];
                var billedQuantity = Math.Min(group.Sum(line => line.Quantity), receipt.QuantityAccepted);
                return billedQuantity * receipt.UnitCost;
            }), 4, MidpointRounding.AwayFromZero);

        var exceptions = new List<(string Type, string Details)>();
        if (lineSubtotal != request.Subtotal)
            exceptions.Add(("PriceVariance", $"Invoice header subtotal {request.Subtotal:0.0000} does not equal line subtotal {lineSubtotal:0.0000}."));

        var quantityVariance = invoiceLines
            .GroupBy(line => line.ReceiptLineId)
            .Any(group =>
            {
                var received = receiptById[group.Key].QuantityAccepted;
                var invoiced = group.Sum(line => line.Quantity);
                return invoiced > received * (1m + mapping.QuantityOverTolerancePercent / 100m) ||
                       invoiced < received * (1m - mapping.QuantityUnderTolerancePercent / 100m);
            });
        if (quantityVariance)
            exceptions.Add(("QuantityVariance", "Invoiced quantities exceed configured receipt-to-invoice tolerances."));

        var priceVariance = request.Subtotal - clearedGrni;
        if (Math.Abs(priceVariance) > clearedGrni * mapping.PriceTolerancePercent / 100m)
            exceptions.Add(("PriceVariance", $"Invoice subtotal differs from accrued GRNI by {priceVariance:0.0000}, beyond the configured price tolerance."));

        var requestHash = HashText(JsonSerializer.Serialize(new
        {
            Type = "AP",
            request.SupplierId,
            request.VenueId,
            InvoiceNumber = invoiceNumber,
            CurrencyCode = currencyCode,
            request.InvoiceDate,
            request.Subtotal,
            request.Tax,
            request.PayableAccountId,
            request.ExpenseAccountId,
            request.TaxAccountId,
            request.DueDate,
            Memo = request.Memo?.Trim(),
            request.PurchaseOrderId,
            Lines = invoiceLines
        }));

        var existingIdempotency = await _db.ApInvoices.AsNoTracking()
            .FirstOrDefaultAsync(invoice => invoice.IdempotencyKey == request.IdempotencyKey, ct);
        if (existingIdempotency is not null)
            return existingIdempotency.RequestHash == requestHash
                ? Success(existingIdempotency.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different AP invoice.");

        if (await _db.ApInvoices.AnyAsync(invoice => invoice.PurchaseOrderId == order.Id, ct))
            return Failure("This purchase order already has a linked AP invoice.");

        var duplicateNumber = await _db.ApInvoices.AsNoTracking()
            .FirstOrDefaultAsync(invoice =>
                invoice.SupplierId == request.SupplierId &&
                invoice.InvoiceNumber != null &&
                invoice.InvoiceNumber.ToLower() == invoiceNumber.ToLower(), ct);
        if (duplicateNumber is not null)
            return duplicateNumber.Subtotal == request.Subtotal && duplicateNumber.Tax == request.Tax
                ? Failure("Duplicate supplier invoice detected for this supplier, invoice number, and amount.")
                : Failure("This supplier invoice number is already in use with a different amount.");

        var invoiceRate = await GetApprovedRateAsync(currencyCode, financeSettings.BaseCurrencyCode, request.InvoiceDate, ct);
        if (invoiceRate is null)
            return Failure($"No approved {currencyCode} to {financeSettings.BaseCurrencyCode} rate is effective on the invoice date.");
        var total = decimal.Round(request.Subtotal + request.Tax, validation.CurrencyScale, MidpointRounding.AwayFromZero);
        var baseTotal = ConvertToBase(total, invoiceRate.Value, validation.BaseCurrencyScale);
        var baseSubtotal = ConvertToBase(request.Subtotal, invoiceRate.Value, validation.BaseCurrencyScale);
        if (baseTotal <= 0 || baseTotal > MaximumJournalLineAmount ||
            baseSubtotal <= 0 || baseSubtotal > MaximumJournalLineAmount)
            return Failure("Invoice amounts are too small to post at the tenant's base-currency precision.");

        var shouldPost = exceptions.Count == 0;
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        if (shouldPost && await LockOpenPeriodAsync(request.InvoiceDate, ct) is null)
            return Failure("No open accounting period covers this invoice date.");

        var invoice = new ApInvoice
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = order.VenueId,
            SupplierId = order.SupplierId,
            InvoiceNumber = invoiceNumber,
            CurrencyCode = currencyCode,
            Subtotal = request.Subtotal,
            Tax = request.Tax,
            Total = total,
            Balance = total,
            DueDate = request.DueDate,
            Status = "Draft",
            IssuedAt = DateTimeOffset.UtcNow,
            InvoiceDate = request.InvoiceDate,
            AccountingBasis = "Accrual",
            InvoiceFxRate = invoiceRate.Value,
            BaseTotal = baseTotal,
            BaseBalance = 0m,
            PayableAccountId = payableAccountId,
            ExpenseAccountId = mapping.InventoryAssetAccountId,
            TaxAccountId = request.TaxAccountId,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            PurchaseOrderId = order.Id,
            CreatedByUserId = request.CreatedByUserId,
            Memo = request.Memo?.Trim()
        };
        _db.ApInvoices.Add(invoice);
        _db.ApInvoiceLines.AddRange(invoiceLines.Select((line, index) => new ApInvoiceLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            InvoiceId = invoice.Id,
            LineNumber = index + 1,
            PurchaseOrderLineId = line.PurchaseOrderLineId,
            ReceiptLineId = line.ReceiptLineId,
            Quantity = line.Quantity,
            UnitPrice = line.UnitPrice,
            LineTotal = line.LineTotal,
            CreatedAt = DateTimeOffset.UtcNow
        }));
        foreach (var matchException in exceptions)
        {
            _db.ApInvoiceMatchExceptions.Add(new ApInvoiceMatchException
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InvoiceId = invoice.Id,
                ExceptionType = matchException.Type,
                Details = matchException.Details,
                Status = "Open",
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        try
        {
            await _db.SaveChangesAsync(ct);
            if (shouldPost)
            {
                var posting = await PostMatchedProcurementInvoiceAsync(invoice, ct);
                if (!posting.Success)
                {
                    await transaction.RollbackAsync(ct);
                    _db.ChangeTracker.Clear();
                    return posting;
                }
            }
            await transaction.CommitAsync(ct);
            return Success(invoice.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            await transaction.RollbackAsync(ct);
            _db.ChangeTracker.Clear();
            return await ResolveInvoiceDuplicateAsync(request.IdempotencyKey, requestHash, ct, isAp: true);
        }
    }

    public async Task<FinanceOperationResult> ResolveApInvoiceMatchExceptionAsync(
        Guid exceptionId,
        Guid actorUserId,
        string reason,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (exceptionId == Guid.Empty || actorUserId == Guid.Empty ||
            string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500)
            return Failure("An exception, approver, and resolution reason are required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var exception = await _db.ApInvoiceMatchExceptions
            .FromSqlInterpolated($"SELECT * FROM ap_invoice_match_exceptions WHERE id = {exceptionId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (exception is null)
        {
            await transaction.RollbackAsync(ct);
            return Failure("AP invoice match exception not found.", notFound: true);
        }
        var invoice = await _db.ApInvoices
            .FromSqlInterpolated($"SELECT * FROM ap_invoices WHERE id = {exception.InvoiceId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (invoice is null || invoice.PurchaseOrderId is null)
        {
            await transaction.RollbackAsync(ct);
            return Failure("The AP invoice is not linked to a purchase order.");
        }
        if (invoice.Status != "Draft")
        {
            await transaction.RollbackAsync(ct);
            return Failure("Only a draft AP invoice with unresolved matching exceptions can be resolved.");
        }
        if (invoice.CreatedByUserId is null)
        {
            await transaction.RollbackAsync(ct);
            return Failure("The AP invoice creator must be recorded before a match exception can be approved.");
        }
        if (invoice.CreatedByUserId == actorUserId)
        {
            await transaction.RollbackAsync(ct);
            return Failure("The invoice creator cannot approve its match exception.");
        }
        if (exception.Status == "Resolved")
        {
            await transaction.RollbackAsync(ct);
            return Success(invoice.Id, alreadyApplied: true);
        }
        if (!await _db.UserAccounts.AnyAsync(user => user.Id == actorUserId && user.TenantId == tenantId, ct))
        {
            await transaction.RollbackAsync(ct);
            return Failure("Approver not found in this tenant.");
        }

        exception.Status = "Resolved";
        exception.ResolutionReason = reason.Trim();
        exception.ResolvedByUserId = actorUserId;
        exception.ResolvedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);

        if (!await _db.ApInvoiceMatchExceptions.AnyAsync(
                item => item.InvoiceId == invoice.Id && item.Status == "Open", ct))
        {
            var posting = await PostMatchedProcurementInvoiceAsync(invoice, ct);
            if (!posting.Success)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return posting;
            }
        }

        await transaction.CommitAsync(ct);
        return Success(invoice.Id);
    }

    public async Task<FinanceOperationResult> CreateApAdjustmentAsync(
        CreateApAdjustmentRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        var documentType = request.DocumentType?.Trim();
        if (request.IdempotencyKey == Guid.Empty ||
            request.OriginalInvoiceId == Guid.Empty ||
            documentType is not ("CreditNote" or "DebitNote") ||
            string.IsNullOrWhiteSpace(request.InvoiceNumber) ||
            request.InvoiceNumber.Trim().Length > 120 ||
            request.InvoiceDate == default ||
            request.Subtotal <= 0 ||
            request.Tax < 0 ||
            decimal.Round(request.Subtotal, 4) != request.Subtotal ||
            decimal.Round(request.Tax, 4) != request.Tax)
            return Failure("A valid credit or debit note, original invoice, date, and positive rounded amounts are required.");

        var original = await _db.ApInvoices.AsNoTracking()
            .FirstOrDefaultAsync(invoice => invoice.Id == request.OriginalInvoiceId, ct);
        if (original is null)
            return Failure("Original AP invoice not found.", notFound: true);
        if (original.DocumentType != "Invoice" || original.JournalEntryId is null)
            return Failure("Only a posted supplier invoice can be adjusted.");
        if (original.PayableAccountId is not Guid payableAccountId ||
            original.ExpenseAccountId is not Guid expenseAccountId)
            return Failure("The original invoice is missing required posting accounts.");
        if (request.Tax > 0 && original.TaxAccountId is null)
            return Failure("The original invoice has no recoverable tax account for this adjustment.");

        var invoiceNumber = request.InvoiceNumber.Trim();
        var requestHash = HashText(JsonSerializer.Serialize(new
        {
            Type = documentType,
            request.OriginalInvoiceId,
            InvoiceNumber = invoiceNumber,
            request.InvoiceDate,
            request.Subtotal,
            request.Tax,
            Memo = request.Memo?.Trim()
        }));
        var existing = await _db.ApInvoices.AsNoTracking()
            .FirstOrDefaultAsync(invoice => invoice.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return existing.RequestHash == requestHash
                ? Success(existing.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different supplier adjustment.");
        if (await _db.ApInvoices.AnyAsync(invoice =>
                invoice.SupplierId == original.SupplierId &&
                invoice.InvoiceNumber != null &&
                invoice.InvoiceNumber.ToLower() == invoiceNumber.ToLower(), ct))
            return Failure("This supplier invoice number is already in use.");

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        var currencyScale = await GetCurrencyScaleAsync(original.CurrencyCode, ct);
        var baseScale = await GetCurrencyScaleAsync(settings.BaseCurrencyCode, ct);
        if (currencyScale is null || baseScale is null || original.InvoiceFxRate is null)
            return Failure("Original invoice or tenant base currency is not supported.");
        var total = decimal.Round(request.Subtotal + request.Tax, currencyScale.Value, MidpointRounding.AwayFromZero);
        var baseTotal = ConvertToBase(total, original.InvoiceFxRate.Value, baseScale.Value);
        var baseSubtotal = ConvertToBase(request.Subtotal, original.InvoiceFxRate.Value, baseScale.Value);
        var baseTax = baseTotal - baseSubtotal;
        if (baseTotal <= 0 || baseTotal > MaximumJournalLineAmount ||
            baseSubtotal <= 0 || baseSubtotal > MaximumJournalLineAmount)
            return Failure("Adjustment amounts are too small to post at the tenant's base-currency precision.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        if (await LockOpenPeriodAsync(request.InvoiceDate, ct) is null)
            return Failure("No open accounting period covers this adjustment date.");

        var adjustment = new ApInvoice
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = original.VenueId,
            SupplierId = original.SupplierId,
            InvoiceNumber = invoiceNumber,
            CurrencyCode = original.CurrencyCode,
            Subtotal = request.Subtotal,
            Tax = request.Tax,
            Total = total,
            Balance = total,
            DueDate = original.DueDate,
            Status = "Draft",
            IssuedAt = DateTimeOffset.UtcNow,
            InvoiceDate = request.InvoiceDate,
            AccountingBasis = "Accrual",
            InvoiceFxRate = original.InvoiceFxRate,
            BaseTotal = baseTotal,
            BaseBalance = 0m,
            PayableAccountId = payableAccountId,
            ExpenseAccountId = expenseAccountId,
            TaxAccountId = original.TaxAccountId,
            DocumentType = documentType,
            OriginalInvoiceId = original.Id,
            CreatedByUserId = request.CreatedByUserId,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            Memo = request.Memo?.Trim()
        };
        _db.ApInvoices.Add(adjustment);

        var lines = documentType == "CreditNote"
            ? new List<JournalLineRequest>
            {
                new(payableAccountId, baseTotal, 0m, $"Supplier credit note {invoiceNumber}"),
                new(expenseAccountId, 0m, baseSubtotal, adjustment.Memo)
            }
            : new List<JournalLineRequest>
            {
                new(expenseAccountId, baseSubtotal, 0m, adjustment.Memo),
                new(payableAccountId, 0m, baseTotal, $"Supplier debit note {invoiceNumber}")
            };
        if (baseTax > 0)
        {
            lines.Add(documentType == "CreditNote"
                ? new JournalLineRequest(original.TaxAccountId!.Value, 0m, baseTax, "Reverse recoverable supplier tax")
                : new JournalLineRequest(original.TaxAccountId!.Value, baseTax, 0m, "Additional recoverable supplier tax"));
        }

        try
        {
            await _db.SaveChangesAsync(ct);
            var draft = await CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    request.IdempotencyKey,
                    request.InvoiceDate,
                    original.VenueId,
                    $"{documentType} {invoiceNumber} against AP invoice {original.InvoiceNumber}",
                    lines,
                    adjustment.Id,
                    documentType == "CreditNote" ? "ap_credit_note" : "ap_debit_note"),
                ct);
            if (!draft.Success || draft.Id is not Guid draftJournalId)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return Failure(draft.Error ?? "Could not create the supplier adjustment journal.");
            }
            var posted = await PostJournalAsync(draftJournalId, ct);
            if (!posted.Success || posted.Id is not Guid postedJournalId)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return Failure(posted.Error ?? "Could not post the supplier adjustment journal.");
            }

            adjustment.JournalEntryId = postedJournalId;
            adjustment.Status = "Open";
            adjustment.BaseBalance = baseTotal;
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
            return Success(adjustment.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            await transaction.RollbackAsync(ct);
            _db.ChangeTracker.Clear();
            var duplicate = await _db.ApInvoices.AsNoTracking()
                .FirstOrDefaultAsync(invoice => invoice.IdempotencyKey == request.IdempotencyKey, ct);
            if (duplicate is not null)
                return duplicate.RequestHash == requestHash
                    ? Success(duplicate.Id, alreadyApplied: true)
                    : Failure("This idempotency key was already used with a different supplier adjustment.");
            return Failure("This supplier invoice number is already in use.");
        }
    }

    private async Task<FinanceOperationResult> MatchExistingProcurementDraftInvoiceAsync(
        ApInvoice invoice,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId ||
            invoice.PurchaseOrderId is not Guid purchaseOrderId)
            return Failure("The draft AP invoice is not linked to a purchase order.");
        if (invoice.DocumentType != "Invoice" || invoice.Status != "Draft")
            return Failure("Only draft supplier invoices can enter the procurement matching workflow.");

        var existingLines = await _db.ApInvoiceLines
            .Where(line => line.InvoiceId == invoice.Id)
            .ToListAsync(ct);
        if (existingLines.Count > 0)
        {
            if (await _db.ApInvoiceMatchExceptions.AnyAsync(
                    item => item.InvoiceId == invoice.Id && item.Status == "Open", ct))
                return Failure("Resolve all open match exceptions before posting this invoice.");
            return await PostMatchedProcurementInvoiceAsync(invoice, ct);
        }

        var order = await _db.PurchaseOrders.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == purchaseOrderId, ct);
        if (order is null || order.Status != PurchaseOrderStatus.Received)
            return Failure("A linked supplier invoice requires a received purchase order.");
        var mapping = await ResolveProcurementAccountMappingAsync(order.VenueId, ct);
        if (mapping is null || invoice.ExpenseAccountId != mapping.InventoryAssetAccountId)
            return Failure("Configure and assign the mapped procurement inventory account before posting this invoice.");
        if (invoice.PayableAccountId is not Guid payableAccountId ||
            !await AccountMatchesAsync(payableAccountId, "Liability", "Credit", order.VenueId, ct))
            return Failure("A linked AP invoice requires an active credit-balance payable account.");
        if (invoice.Tax > 0 &&
            (invoice.TaxAccountId is not Guid taxAccountId ||
             !await AccountMatchesAsync(taxAccountId, "Asset", "Debit", order.VenueId, ct)))
            return Failure("Tax requires an active debit-balance recoverable tax account.");
        if (!string.Equals(invoice.CurrencyCode, order.CurrencyCode, StringComparison.OrdinalIgnoreCase))
            return Failure("AP invoice and purchase-order currencies must match.");

        var receiptLines = await (
                from receiptLine in _db.PurchaseOrderReceiptLines.AsNoTracking()
                join receipt in _db.PurchaseOrderReceipts.AsNoTracking()
                    on receiptLine.ReceiptId equals receipt.Id
                where receipt.PurchaseOrderId == purchaseOrderId &&
                      receipt.Status == "Posted" &&
                      receiptLine.QuantityAccepted > 0
                select receiptLine)
            .ToListAsync(ct);
        if (receiptLines.Count == 0)
            return Failure("No accepted receipt lines are available for this AP invoice.");

        var invoiceLines = receiptLines.Select((line, index) => new ApInvoiceLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            InvoiceId = invoice.Id,
            LineNumber = index + 1,
            PurchaseOrderLineId = line.PurchaseOrderLineId,
            ReceiptLineId = line.Id,
            Quantity = line.QuantityAccepted,
            UnitPrice = line.UnitCost,
            LineTotal = decimal.Round(line.QuantityAccepted * line.UnitCost, 4, MidpointRounding.AwayFromZero),
            CreatedAt = DateTimeOffset.UtcNow
        }).ToArray();
        var receiptValue = decimal.Round(invoiceLines.Sum(line => line.LineTotal), 4, MidpointRounding.AwayFromZero);
        var exceptionDetails = new List<string>();
        if (receiptValue != invoice.Subtotal)
            exceptionDetails.Add($"Invoice subtotal {invoice.Subtotal:0.0000} differs from accepted receipt value {receiptValue:0.0000}.");
        if (Math.Abs(invoice.Subtotal - receiptValue) >
            receiptValue * mapping.PriceTolerancePercent / 100m)
            exceptionDetails.Add($"Price variance exceeds the configured {mapping.PriceTolerancePercent:0.####}% tolerance.");

        _db.ApInvoiceLines.AddRange(invoiceLines);
        if (exceptionDetails.Count > 0)
        {
            _db.ApInvoiceMatchExceptions.Add(new ApInvoiceMatchException
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InvoiceId = invoice.Id,
                ExceptionType = "PriceVariance",
                Details = string.Join(" ", exceptionDetails),
                Status = "Open",
                CreatedAt = DateTimeOffset.UtcNow
            });
            await _db.SaveChangesAsync(ct);
            return Success(invoice.Id);
        }

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        var rate = await GetApprovedRateAsync(
            invoice.CurrencyCode, settings.BaseCurrencyCode, invoice.InvoiceDate, ct);
        if (rate is null)
            return Failure($"No approved {invoice.CurrencyCode} to {settings.BaseCurrencyCode} rate is effective on the invoice date.");
        var scale = await GetCurrencyScaleAsync(invoice.CurrencyCode, ct);
        var baseScale = await GetCurrencyScaleAsync(settings.BaseCurrencyCode, ct);
        if (scale is null || baseScale is null)
            return Failure("Invoice or tenant base currency is not supported.");
        var total = decimal.Round(invoice.Subtotal + invoice.Tax, scale.Value, MidpointRounding.AwayFromZero);
        invoice.Total = total;
        invoice.Balance = total;
        invoice.InvoiceFxRate = rate.Value;
        invoice.BaseTotal = ConvertToBase(total, rate.Value, baseScale.Value);
        invoice.BaseBalance = invoice.BaseTotal;
        invoice.AccountingBasis = "Accrual";
        if (await LockOpenPeriodAsync(invoice.InvoiceDate, ct) is null)
            return Failure("No open accounting period covers this invoice date.");
        await _db.SaveChangesAsync(ct);
        return await PostMatchedProcurementInvoiceAsync(invoice, ct);
    }

    private async Task<FinanceOperationResult> PostMatchedProcurementInvoiceAsync(
        ApInvoice invoice,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId ||
            invoice.PurchaseOrderId is not Guid purchaseOrderId ||
            invoice.PayableAccountId is not Guid payableAccountId ||
            invoice.ExpenseAccountId is not Guid inventoryAccountId ||
            invoice.BaseTotal is not decimal baseTotal)
            return Failure("The matched AP invoice is missing required posting fields.");
        if (invoice.Status != "Draft")
            return Failure("Only a draft AP invoice can be posted by the procurement matcher.");
        if (invoice.JournalEntryId is not null)
            return Success(invoice.Id, alreadyApplied: true);

        var mapping = await ResolveProcurementAccountMappingAsync(invoice.VenueId, ct);
        if (mapping is null || mapping.InventoryAssetAccountId != inventoryAccountId)
            return Failure("The procurement inventory and GRNI account mapping is unavailable.");
        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");

        var matchedLines = await (
                from line in _db.ApInvoiceLines.AsNoTracking()
                join receiptLine in _db.PurchaseOrderReceiptLines.AsNoTracking()
                    on line.ReceiptLineId equals receiptLine.Id
                where line.InvoiceId == invoice.Id && line.TenantId == tenantId
                select new
                {
                    line.ReceiptLineId,
                    line.Quantity,
                    ReceiptQuantity = receiptLine.QuantityAccepted,
                    receiptLine.UnitCost
                })
            .ToListAsync(ct);
        if (matchedLines.Count == 0)
            return Failure("The matched AP invoice has no receipt-linked lines.");

        var clearedGrni = decimal.Round(matchedLines
            .GroupBy(line => line.ReceiptLineId)
            .Sum(group =>
            {
                var line = group.First();
                return Math.Min(group.Sum(item => item.Quantity), line.ReceiptQuantity) * line.UnitCost;
            }), 4, MidpointRounding.AwayFromZero);
        var currencyScale = await GetCurrencyScaleAsync(invoice.CurrencyCode, ct);
        var baseScale = await GetCurrencyScaleAsync(settings.BaseCurrencyCode, ct);
        if (currencyScale is null || baseScale is null || invoice.InvoiceFxRate is null)
            return Failure("Invoice or tenant base currency is not supported.");
        var roundedTotal = decimal.Round(invoice.Subtotal + invoice.Tax, currencyScale.Value, MidpointRounding.AwayFromZero);
        var computedBaseTotal = ConvertToBase(roundedTotal, invoice.InvoiceFxRate.Value, baseScale.Value);
        var baseSubtotal = ConvertToBase(invoice.Subtotal, invoice.InvoiceFxRate.Value, baseScale.Value);
        var baseTax = computedBaseTotal - baseSubtotal;
        if (baseTax > 0 && invoice.TaxAccountId is null)
            return Failure("Recoverable tax requires an invoice tax account.");
        var variance = decimal.Round(baseSubtotal - clearedGrni, 4, MidpointRounding.AwayFromZero);
        var lines = new List<JournalLineRequest>();
        if (clearedGrni > 0)
            lines.Add(new JournalLineRequest(mapping.GrniAccountId, clearedGrni, 0m, "Clear goods received not invoiced"));
        if (baseTax > 0)
            lines.Add(new JournalLineRequest(invoice.TaxAccountId!.Value, baseTax, 0m, "Recoverable supplier invoice tax"));
        if (variance > 0)
            lines.Add(new JournalLineRequest(mapping.PriceVarianceAccountId, variance, 0m, "Supplier price variance"));
        else if (variance < 0)
            lines.Add(new JournalLineRequest(mapping.PriceVarianceAccountId, 0m, -variance, "Supplier price variance"));
        lines.Add(new JournalLineRequest(payableAccountId, 0m, computedBaseTotal, invoice.Memo));

        var draft = await CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                invoice.IdempotencyKey ?? invoice.Id,
                invoice.InvoiceDate,
                invoice.VenueId,
                $"Matched AP invoice {invoice.InvoiceNumber}",
                lines,
                invoice.Id,
                "ap_invoice"),
            ct);
        if (!draft.Success || draft.Id is not Guid journalId)
            return Failure(draft.Error ?? "Could not create the matched AP journal.");
        var posted = await PostJournalAsync(journalId, ct);
        if (!posted.Success || posted.Id is not Guid postedJournalId)
            return Failure(posted.Error ?? "Could not post the matched AP journal.");

        invoice.JournalEntryId = postedJournalId;
        invoice.Status = "Open";
        invoice.AccountingBasis = "Accrual";
        invoice.BaseTotal = computedBaseTotal;
        invoice.BaseBalance = computedBaseTotal;
        invoice.Total = roundedTotal;
        invoice.Balance = roundedTotal;
        await _db.SaveChangesAsync(ct);
        return Success(invoice.Id, posted.AlreadyApplied);
    }

    private Task<ProcurementAccountMapping?> ResolveProcurementAccountMappingAsync(
        Guid? venueId,
        CancellationToken ct) =>
        _db.ProcurementAccountMappings.AsNoTracking()
            .Where(item => item.VenueId == venueId || item.VenueId == null)
            .OrderByDescending(item => item.VenueId != null)
            .FirstOrDefaultAsync(ct);

    private static int DecimalPlaces(decimal value)
    {
        var bits = decimal.GetBits(value);
        return (bits[3] >> 16) & 0x7F;
    }
}
