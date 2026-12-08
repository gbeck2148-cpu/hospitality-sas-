using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Suppliers;

public sealed record ReceivePurchaseOrderLineRequest(
    Guid PurchaseOrderLineId,
    decimal QuantityReceived,
    decimal QuantityAccepted,
    string? RejectionNotes = null);

public sealed record ReceivePurchaseOrderRequest(
    Guid IdempotencyKey,
    DateOnly ReceiptDate,
    IReadOnlyList<ReceivePurchaseOrderLineRequest> Lines,
    bool CloseWithShortage = false,
    Guid? ReceivedByUserId = null);

public sealed record GoodsReceiptResult(
    bool Success,
    string? Error,
    Guid? Id = null,
    Guid? JournalEntryId = null,
    bool AlreadyApplied = false);

public sealed class GoodsReceiptService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IPostingService _postingService;

    public GoodsReceiptService(
        AppDbContext db,
        ITenantContext tenantContext,
        IPostingService postingService)
    {
        _db = db;
        _tenantContext = tenantContext;
        _postingService = postingService;
    }

    public async Task<GoodsReceiptResult> ReceiveRemainingAsync(Guid purchaseOrderId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");

        var existingReceipt = await _db.PurchaseOrderReceipts.AsNoTracking()
            .FirstOrDefaultAsync(item =>
                item.TenantId == tenantId && item.IdempotencyKey == purchaseOrderId, ct);
        if (existingReceipt is not null)
            return new GoodsReceiptResult(
                true,
                null,
                existingReceipt.Id,
                existingReceipt.JournalEntryId,
                AlreadyApplied: true);

        var order = await _db.PurchaseOrders.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == purchaseOrderId, ct);
        if (order is null)
            return Failure("Purchase order not found.");
        if (order.Status != PurchaseOrderStatus.Submitted)
            return Failure(order.Status == PurchaseOrderStatus.Received
                ? "Purchase order has already been fully received."
                : "Only a submitted purchase order can be received.");

        var remainingLines = await _db.PurchaseOrderLines.AsNoTracking()
            .Where(item => item.PurchaseOrderId == purchaseOrderId)
            .Select(item => new
            {
                item.Id,
                QuantityRemaining = item.QuantityOrdered - item.QuantityReceived
            })
            .Where(item => item.QuantityRemaining > 0)
            .ToArrayAsync(ct);
        var lines = remainingLines
            .Select(item => new ReceivePurchaseOrderLineRequest(
                item.Id,
                item.QuantityRemaining,
                item.QuantityRemaining))
            .ToArray();

        return await ReceiveAsync(
            purchaseOrderId,
            new ReceivePurchaseOrderRequest(purchaseOrderId, DateOnly.FromDateTime(DateTime.UtcNow), lines),
            ct);
    }

    public async Task<GoodsReceiptResult> ReceiveAsync(
        Guid purchaseOrderId,
        ReceivePurchaseOrderRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty)
            return Failure("A non-empty receipt idempotency key is required.");
        if (request.ReceiptDate == default)
            return Failure("Receipt date is required.");
        if (request.Lines is null || request.Lines.Count == 0 || request.Lines.Count > 500)
            return Failure("A receipt must contain between 1 and 500 lines.");
        if (request.Lines.Any(line =>
                line.PurchaseOrderLineId == Guid.Empty ||
                line.QuantityReceived <= 0 ||
                line.QuantityAccepted < 0 ||
                line.QuantityAccepted > line.QuantityReceived ||
                DecimalPlaces(line.QuantityReceived) > 4 ||
                DecimalPlaces(line.QuantityAccepted) > 4 ||
                (line.QuantityAccepted < line.QuantityReceived && string.IsNullOrWhiteSpace(line.RejectionNotes))))
            return Failure("Receipt quantities are invalid; rejected quantities require a quality note.");
        if (request.Lines.Select(line => line.PurchaseOrderLineId).Distinct().Count() != request.Lines.Count)
            return Failure("A purchase-order line may appear only once in a receipt.");

        var requestHash = ComputeRequestHash(request);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var order = await _db.PurchaseOrders
            .FromSqlInterpolated($"SELECT * FROM purchase_orders WHERE id = {purchaseOrderId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (order is null)
        {
            await transaction.RollbackAsync(ct);
            return Failure("Purchase order not found.");
        }

        var existing = await _db.PurchaseOrderReceipts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
        {
            await transaction.RollbackAsync(ct);
            return existing.RequestHash == requestHash
                ? new GoodsReceiptResult(true, null, existing.Id, existing.JournalEntryId, AlreadyApplied: true)
                : Failure("This idempotency key was already used with a different receipt.");
        }
        if (order.Status != PurchaseOrderStatus.Submitted)
        {
            await transaction.RollbackAsync(ct);
            return Failure(order.Status == PurchaseOrderStatus.Received
                ? "Purchase order has already been fully received."
                : "Only a submitted purchase order can be received.");
        }

        var orderLines = await _db.PurchaseOrderLines
            .Where(line => line.PurchaseOrderId == purchaseOrderId)
            .OrderBy(line => line.Id)
            .ToListAsync(ct);
        var orderLineById = orderLines.ToDictionary(line => line.Id);
        if (orderLines.Count == 0 ||
            request.Lines.Any(line => !orderLineById.ContainsKey(line.PurchaseOrderLineId)))
        {
            await transaction.RollbackAsync(ct);
            return Failure("Every receipt line must belong to this purchase order.");
        }

        var mapping = await _db.ProcurementAccountMappings.AsNoTracking()
            .Where(item => item.VenueId == order.VenueId || item.VenueId == null)
            .OrderByDescending(item => item.VenueId != null)
            .FirstOrDefaultAsync(ct);
        if (mapping is null)
        {
            await transaction.RollbackAsync(ct);
            return Failure("Configure procurement inventory, GRNI, and variance accounts before receiving purchase orders.");
        }
        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (financeSettings is null || !string.Equals(
                financeSettings.BaseCurrencyCode,
                order.CurrencyCode,
                StringComparison.OrdinalIgnoreCase))
        {
            await transaction.RollbackAsync(ct);
            return Failure("Purchase-order currency must match the tenant finance base currency for GRNI posting.");
        }

        var receiptHistory = await (
                from receiptLine in _db.PurchaseOrderReceiptLines.AsNoTracking()
                join receipt in _db.PurchaseOrderReceipts.AsNoTracking()
                    on receiptLine.ReceiptId equals receipt.Id
                where receipt.PurchaseOrderId == purchaseOrderId && receipt.Status == "Posted"
                group receiptLine by receiptLine.PurchaseOrderLineId into grouped
                select new { PurchaseOrderLineId = grouped.Key, QuantityAccepted = grouped.Sum(line => line.QuantityAccepted) })
            .ToDictionaryAsync(item => item.PurchaseOrderLineId, item => item.QuantityAccepted, ct);

        var linesByPoId = request.Lines.ToDictionary(line => line.PurchaseOrderLineId);
        foreach (var orderLine in orderLines)
        {
            var previouslyAccepted = receiptHistory.GetValueOrDefault(orderLine.Id);
            var receiptInput = linesByPoId.GetValueOrDefault(orderLine.Id);
            var cumulativeAccepted = orderLine.QuantityReceived + (receiptInput?.QuantityAccepted ?? 0m);
            var overLimit = orderLine.QuantityOrdered *
                (1m + mapping.QuantityOverTolerancePercent / 100m);
            if (cumulativeAccepted > overLimit)
            {
                await transaction.RollbackAsync(ct);
                return Failure($"Receipt quantity exceeds the configured over-receipt tolerance for PO line {orderLine.Id}.");
            }
            if (previouslyAccepted != orderLine.QuantityReceived)
            {
                await transaction.RollbackAsync(ct);
                return Failure("Purchase-order received quantities do not reconcile to prior receipt documents.");
            }
            if (request.CloseWithShortage && cumulativeAccepted < orderLine.QuantityOrdered *
                (1m - mapping.QuantityUnderTolerancePercent / 100m))
            {
                await transaction.RollbackAsync(ct);
                return Failure($"Short delivery exceeds the configured under-receipt tolerance for PO line {orderLine.Id}.");
            }
        }

        var receiptId = Guid.NewGuid();
        var receiptLines = new List<PurchaseOrderReceiptLine>();
        var stockMovements = new List<StockMovement>();
        var inventoryUpdates = new List<(InventoryItem Item, PurchaseOrderLine OrderLine, decimal Accepted)>();
        decimal receiptValue = 0m;
        decimal inventoryStandardValue = 0m;

        foreach (var input in request.Lines)
        {
            var orderLine = orderLineById[input.PurchaseOrderLineId];
            var rejected = input.QuantityReceived - input.QuantityAccepted;
            var lineValue = decimal.Round(input.QuantityAccepted * orderLine.UnitCost, 4, MidpointRounding.AwayFromZero);
            receiptValue += lineValue;
            var receiptLineId = Guid.NewGuid();
            receiptLines.Add(new PurchaseOrderReceiptLine
            {
                Id = receiptLineId,
                TenantId = tenantId,
                ReceiptId = receiptId,
                PurchaseOrderLineId = orderLine.Id,
                QuantityReceived = input.QuantityReceived,
                QuantityAccepted = input.QuantityAccepted,
                QuantityRejected = rejected,
                UnitCost = orderLine.UnitCost,
                ExtendedCost = lineValue,
                QualityStatus = rejected == 0
                    ? "Accepted"
                    : input.QuantityAccepted == 0 ? "Rejected" : "Partial",
                RejectionNotes = rejected == 0 ? null : input.RejectionNotes?.Trim(),
                CreatedAt = DateTimeOffset.UtcNow
            });

            var inventoryItem = await _db.InventoryItems
                .FromSqlInterpolated($"SELECT * FROM inventory_items WHERE id = {orderLine.InventoryItemId} FOR UPDATE")
                .FirstOrDefaultAsync(ct);
            if (inventoryItem is null || inventoryItem.VenueId != order.VenueId)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return Failure("A purchase-order inventory item no longer exists in the order venue.");
            }
            if (input.QuantityAccepted > 0)
            {
                if (inventoryItem.UnitCost is null)
                    inventoryItem.UnitCost = orderLine.UnitCost;
                var standardCost = inventoryItem.UnitCost.Value;
                inventoryStandardValue += decimal.Round(
                    input.QuantityAccepted * standardCost,
                    4,
                    MidpointRounding.AwayFromZero);
                inventoryUpdates.Add((inventoryItem, orderLine, input.QuantityAccepted));
                stockMovements.Add(new StockMovement
                {
                    Id = Guid.NewGuid(),
                    TenantId = tenantId,
                    InventoryItemId = inventoryItem.Id,
                    MovementType = StockMovementType.Received,
                    QuantityDelta = input.QuantityAccepted,
                    SourceType = "goods_receipt",
                    SourceId = receiptId,
                    IdempotencyKey = receiptLineId,
                    Notes = $"Goods receipt {receiptId}",
                    CreatedAt = DateTimeOffset.UtcNow
                });
            }
        }

        Guid? journalEntryId = null;
        if (receiptValue > 0 || inventoryStandardValue > 0)
        {
            var journalLines = new List<JournalLineRequest>();
            if (inventoryStandardValue > 0)
                journalLines.Add(new JournalLineRequest(
                    mapping.InventoryAssetAccountId, inventoryStandardValue, 0m, "Inventory received at standard cost"));
            var priceVariance = decimal.Round(
                receiptValue - inventoryStandardValue,
                4,
                MidpointRounding.AwayFromZero);
            if (priceVariance > 0)
                journalLines.Add(new JournalLineRequest(
                    mapping.PriceVarianceAccountId, priceVariance, 0m, "Unfavorable purchase-price variance"));
            else if (priceVariance < 0)
                journalLines.Add(new JournalLineRequest(
                    mapping.PriceVarianceAccountId, 0m, -priceVariance, "Favorable purchase-price variance"));
            journalLines.Add(new JournalLineRequest(
                mapping.GrniAccountId, 0m, receiptValue, "Goods received not invoiced at actual receipt cost"));

            var journalResult = await _postingService.CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    request.IdempotencyKey,
                    request.ReceiptDate,
                    order.VenueId,
                    $"Goods receipt for purchase order {purchaseOrderId}",
                    journalLines,
                    receiptId,
                    "purchase_order_receipt"),
                ct);
            if (!journalResult.Success || journalResult.Id is not Guid draftJournalId)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return Failure(journalResult.Error ?? "Could not create the GRNI journal.");
            }
            var posted = await _postingService.PostJournalAsync(draftJournalId, ct);
            if (!posted.Success || posted.Id is not Guid postedJournalId)
            {
                await transaction.RollbackAsync(ct);
                _db.ChangeTracker.Clear();
                return Failure(posted.Error ?? "Could not post the GRNI journal.");
            }
            journalEntryId = postedJournalId;
        }

        foreach (var update in inventoryUpdates)
        {
            update.Item.CurrentQuantity += update.Accepted;
            update.OrderLine.QuantityReceived += update.Accepted;
        }

        var allOrderLinesReceived = orderLines.All(line => line.QuantityReceived >= line.QuantityOrdered);
        var finalShortageWithinTolerance = request.CloseWithShortage && orderLines.All(line =>
            line.QuantityReceived >= line.QuantityOrdered *
            (1m - mapping.QuantityUnderTolerancePercent / 100m));

        if (allOrderLinesReceived || finalShortageWithinTolerance)
        {
            order.Status = PurchaseOrderStatus.Received;
            order.ReceivedAt = DateTimeOffset.UtcNow;
        }

        var receiptDocument = new PurchaseOrderReceipt
        {
            Id = receiptId,
            TenantId = tenantId,
            VenueId = order.VenueId,
            PurchaseOrderId = order.Id,
            ReceiptDate = request.ReceiptDate,
            CurrencyCode = order.CurrencyCode,
            Status = journalEntryId is null ? "Rejected" : "Posted",
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            JournalEntryId = journalEntryId,
            ReceivedByUserId = request.ReceivedByUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.PurchaseOrderReceipts.Add(receiptDocument);
        _db.PurchaseOrderReceiptLines.AddRange(receiptLines);
        _db.StockMovements.AddRange(stockMovements);
        if (order.Status == PurchaseOrderStatus.Received &&
            receiptValue > 0 &&
            string.Equals(
                financeSettings.PurchaseOrderReceiveFinanceMode,
                "AutoDraftAp",
                StringComparison.OrdinalIgnoreCase) &&
            !await _db.ApInvoices.AnyAsync(item => item.PurchaseOrderId == order.Id, ct))
        {
            await _db.SaveChangesAsync(ct);
            _db.ApInvoices.Add(new ApInvoice
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                VenueId = order.VenueId,
                SupplierId = order.SupplierId,
                InvoiceNumber = $"PO-{order.Id:N}".ToUpperInvariant()[..20],
                CurrencyCode = order.CurrencyCode,
                Subtotal = receiptValue,
                Tax = 0m,
                Total = receiptValue,
                Balance = receiptValue,
                DueDate = DateOnly.FromDateTime(order.ExpectedDeliveryDate.UtcDateTime),
                Status = "Draft",
                IssuedAt = DateTimeOffset.UtcNow,
                InvoiceDate = request.ReceiptDate,
                AccountingBasis = financeSettings.AccountingBasis,
                BaseTotal = receiptValue,
                BaseBalance = 0m,
                ExpenseAccountId = mapping.InventoryAssetAccountId,
                PurchaseOrderId = order.Id,
                CreatedByUserId = order.CreatedByUserId,
                Memo = "Auto-created draft AP from goods receipt; verify supplier invoice and payable account before posting."
            });
        }
        if (receiptValue > 0)
        {
            _db.PurchaseOrderCommitments.Add(new PurchaseOrderCommitment
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                PurchaseOrderId = order.Id,
                MovementType = "Receive",
                Amount = receiptValue,
                CurrencyCode = order.CurrencyCode,
                SourceType = "goods_receipt",
                SourceId = receiptId,
                IdempotencyKey = receiptId,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        try
        {
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
            return new GoodsReceiptResult(true, null, receiptDocument.Id, receiptDocument.JournalEntryId);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            await transaction.RollbackAsync(ct);
            _db.ChangeTracker.Clear();
            var concurrentReceipt = await _db.PurchaseOrderReceipts.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReceipt is null)
                throw;
            return concurrentReceipt.RequestHash == requestHash
                ? new GoodsReceiptResult(
                    true,
                    null,
                    concurrentReceipt.Id,
                    concurrentReceipt.JournalEntryId,
                    AlreadyApplied: true)
                : Failure("This idempotency key was already used with a different receipt.");
        }
    }

    private static int DecimalPlaces(decimal value)
    {
        var bits = decimal.GetBits(value);
        return (bits[3] >> 16) & 0x7F;
    }

    private static string ComputeRequestHash(ReceivePurchaseOrderRequest request)
    {
        var canonical = JsonSerializer.Serialize(new
        {
            request.ReceiptDate,
            request.CloseWithShortage,
            Lines = request.Lines.OrderBy(line => line.PurchaseOrderLineId).Select(line => new
            {
                line.PurchaseOrderLineId,
                line.QuantityReceived,
                line.QuantityAccepted,
                RejectionNotes = line.RejectionNotes?.Trim()
            })
        });
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
    }

    private static GoodsReceiptResult Failure(string error) => new(false, error);
}
