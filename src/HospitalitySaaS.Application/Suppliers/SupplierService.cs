using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Suppliers;

public record CreateSupplierRequest(
    string Name,
    string? ContactName,
    string? Email,
    string? Phone,
    string? Address,
    string? Notes,
    short PaymentTermsDays = 0,
    string? TaxRegistrationNumber = null,
    string? DefaultTaxCode = null,
    decimal DefaultTaxRate = 0,
    decimal WithholdingTaxRate = 0,
    string Status = "Active");
public record CreatePurchaseOrderRequest(
    Guid VenueId, Guid SupplierId, DateTimeOffset ExpectedDeliveryDate, string? Notes,
    List<PurchaseOrderLineRequest> Lines,
    Guid? RequisitionId = null);
public record PurchaseOrderLineRequest(Guid InventoryItemId, decimal QuantityOrdered, decimal UnitCost);
public record SupplierOperationResult(bool Success, string? Error, Guid? Id = null, bool AlreadyApplied = false);

/// <summary>
/// Supplier and purchase order management. Purchase orders track
/// what's been ordered from suppliers; receiving a PO updates
/// inventory quantities automatically via the existing stock
/// movement ledger pattern.
/// </summary>
public class SupplierService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly GoodsReceiptService? _goodsReceiptService;

    public SupplierService(AppDbContext db, ITenantContext tenantContext)
        : this(db, tenantContext, null)
    {
    }

    public SupplierService(
        AppDbContext db,
        ITenantContext tenantContext,
        GoodsReceiptService? goodsReceiptService)
    {
        _db = db;
        _tenantContext = tenantContext;
        _goodsReceiptService = goodsReceiptService;
    }

    public async Task<SupplierOperationResult> CreateSupplierAsync(CreateSupplierRequest request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new SupplierOperationResult(false, "No tenant resolved for this request.");
        if (string.IsNullOrWhiteSpace(request.Name))
            return new SupplierOperationResult(false, "Supplier name is required.");

        if (request.PaymentTermsDays is < 0 or > 365)
            return new SupplierOperationResult(false, "Supplier payment terms must be between 0 and 365 days.");
        if (request.DefaultTaxRate is < 0 or > 100 || request.WithholdingTaxRate is < 0 or > 100)
            return new SupplierOperationResult(false, "Supplier tax rates must be between 0 and 100 percent.");
        var supplierStatus = NormalizeSupplierStatus(request.Status);
        if (supplierStatus is null)
            return new SupplierOperationResult(false, "Supplier status must be Active or Blocked.");

        var supplier = new Supplier
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId.Value,
            Name = request.Name,
            ContactName = request.ContactName,
            Email = request.Email,
            Phone = request.Phone,
            Address = request.Address,
            Notes = request.Notes,
            PaymentTermsDays = request.PaymentTermsDays,
            TaxRegistrationNumber = request.TaxRegistrationNumber?.Trim(),
            DefaultTaxCode = request.DefaultTaxCode?.Trim(),
            DefaultTaxRate = request.DefaultTaxRate,
            WithholdingTaxRate = request.WithholdingTaxRate,
            Status = supplierStatus,
            IsActive = supplierStatus == "Active",
            CreatedAt = DateTimeOffset.UtcNow
        };

        _db.Suppliers.Add(supplier);
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, supplier.Id);
    }

    public async Task<SupplierOperationResult> SetSupplierStatusAsync(
        Guid supplierId,
        string status,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new SupplierOperationResult(false, "No tenant resolved for this request.");
        var supplierStatus = NormalizeSupplierStatus(status);
        if (supplierStatus is null)
            return new SupplierOperationResult(false, "Supplier status must be Active or Blocked.");

        var supplier = await _db.Suppliers.FirstOrDefaultAsync(item => item.Id == supplierId, ct);
        if (supplier is null)
            return new SupplierOperationResult(false, "Supplier not found.");
        if (supplier.Status == supplierStatus)
            return new SupplierOperationResult(true, null, supplier.Id, AlreadyApplied: true);

        supplier.Status = supplierStatus;
        supplier.IsActive = supplierStatus == "Active";
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, supplier.Id);
    }

    private static string? NormalizeSupplierStatus(string status) =>
        string.Equals(status?.Trim(), "Active", StringComparison.OrdinalIgnoreCase) ? "Active" :
        string.Equals(status?.Trim(), "Blocked", StringComparison.OrdinalIgnoreCase) ? "Blocked" :
        null;

    public Task<SupplierOperationResult> CreatePurchaseOrderAsync(
        CreatePurchaseOrderRequest request,
        CancellationToken ct) =>
        CreatePurchaseOrderAsync(request, null, ct);

    public async Task<SupplierOperationResult> CreatePurchaseOrderAsync(
        CreatePurchaseOrderRequest request,
        Guid? createdByUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new SupplierOperationResult(false, "No tenant resolved for this request.");

        if (request.Lines is null || request.Lines.Count == 0)
            return new SupplierOperationResult(false, "Purchase order must have at least one line.");
        if (request.Lines.Any(line => line.InventoryItemId == Guid.Empty || line.QuantityOrdered <= 0 || line.UnitCost < 0))
            return new SupplierOperationResult(false, "Each line must have an inventory item, a positive quantity, and a nonnegative unit cost.");
        if (request.Lines.Select(line => line.InventoryItemId).Distinct().Count() != request.Lines.Count)
            return new SupplierOperationResult(false, "An inventory item can appear only once on a purchase order.");

        if (!await _db.Venues.AnyAsync(venue => venue.Id == request.VenueId, ct))
            return new SupplierOperationResult(false, "Venue not found.");
        if (!await _db.Suppliers.AnyAsync(supplier => supplier.Id == request.SupplierId && supplier.IsActive, ct))
            return new SupplierOperationResult(false, "Active supplier not found.");

        var inventoryItemIds = request.Lines.Select(line => line.InventoryItemId).ToList();
        var validItemCount = await _db.InventoryItems
            .CountAsync(item => item.VenueId == request.VenueId && inventoryItemIds.Contains(item.Id), ct);
        if (validItemCount != inventoryItemIds.Count)
            return new SupplierOperationResult(false, "Every purchase order item must belong to the selected venue.");

        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        var baseCurrencyCode = financeSettings?.BaseCurrencyCode;
        if (string.IsNullOrWhiteSpace(baseCurrencyCode))
        {
            baseCurrencyCode = await _db.Tenants.AsNoTracking()
                .Where(tenant => tenant.Id == _tenantContext.TenantId.Value)
                .Select(tenant => tenant.CurrencyCode)
                .FirstOrDefaultAsync(ct);
        }
        baseCurrencyCode = baseCurrencyCode?.Trim().ToUpperInvariant();
        if (string.IsNullOrWhiteSpace(baseCurrencyCode))
            return new SupplierOperationResult(false, "Finance base currency is not configured for this tenant.");

        var minorUnits = await _db.Set<IsoCurrency>().AsNoTracking()
            .Where(currency => currency.Code == baseCurrencyCode)
            .Select(currency => currency.MinorUnits)
            .FirstOrDefaultAsync(ct);
        if (!int.TryParse(minorUnits, out var currencyScale) || currencyScale is < 0 or > 4)
            return new SupplierOperationResult(false, "The tenant base currency has an invalid minor-unit configuration.");

        ProcurementRequisition? requisition = null;
        if (request.RequisitionId is not null)
        {
            requisition = await _db.ProcurementRequisitions
                .Include(item => item.Lines)
                .FirstOrDefaultAsync(item => item.Id == request.RequisitionId, ct);
            if (requisition is null)
                return new SupplierOperationResult(false, "Approved requisition not found.");
            if (requisition.Status != "Approved" || requisition.VenueId != request.VenueId ||
                !string.Equals(
                    requisition.CurrencyCode,
                    baseCurrencyCode,
                    StringComparison.OrdinalIgnoreCase))
                return new SupplierOperationResult(false, "Purchase order must match an approved requisition's venue and currency.");
            if (requisition.Lines.Count != request.Lines.Count ||
                requisition.Lines.Any(line => line.InventoryItemId is null ||
                    !request.Lines.Any(poLine =>
                        poLine.InventoryItemId == line.InventoryItemId &&
                        poLine.QuantityOrdered == line.Quantity &&
                        poLine.UnitCost == line.EstimatedUnitCost)))
                return new SupplierOperationResult(false, "Purchase order lines must exactly match the approved requisition.");
        }

        var lineTotals = request.Lines
            .Select(line => decimal.Round(
                line.QuantityOrdered * line.UnitCost,
                currencyScale,
                MidpointRounding.AwayFromZero))
            .ToArray();
        var totalCost = lineTotals.Sum();

        var po = new PurchaseOrder
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId.Value,
            VenueId = request.VenueId,
            SupplierId = request.SupplierId,
            RequisitionId = requisition?.Id,
            CreatedByUserId = createdByUserId,
            CurrencyCode = baseCurrencyCode,
            ExpectedDeliveryDate = request.ExpectedDeliveryDate,
            Notes = request.Notes,
            TotalCost = totalCost,
            CreatedAt = DateTimeOffset.UtcNow
        };

        for (var index = 0; index < request.Lines.Count; index++)
        {
            var line = request.Lines[index];
            po.Lines.Add(new PurchaseOrderLine
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId.Value,
                InventoryItemId = line.InventoryItemId,
                QuantityOrdered = line.QuantityOrdered,
                UnitCost = line.UnitCost,
                LineTotal = lineTotals[index]
            });
        }

        if (requisition is not null)
        {
            requisition.Status = "ConvertedToPurchaseOrder";
            requisition.UpdatedAt = DateTimeOffset.UtcNow;
        }

        _db.PurchaseOrders.Add(po);
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, po.Id);
    }

    public async Task<SupplierOperationResult> SubmitPurchaseOrderAsync(Guid purchaseOrderId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new SupplierOperationResult(false, "No tenant resolved for this request.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var po = await _db.PurchaseOrders
            .FromSqlInterpolated($"SELECT * FROM purchase_orders WHERE id = {purchaseOrderId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (po is null)
            return new SupplierOperationResult(false, "Purchase order not found.");
        if (po.Status == PurchaseOrderStatus.Submitted)
            return new SupplierOperationResult(true, null, po.Id, AlreadyApplied: true);
        if (po.Status != PurchaseOrderStatus.Draft)
            return new SupplierOperationResult(false, "Only a Draft purchase order can be submitted.");

        po.Status = PurchaseOrderStatus.Submitted;
        var commitmentAmount = decimal.Round(po.TotalCost, 2, MidpointRounding.AwayFromZero);
        if (commitmentAmount > 0)
        {
            _db.PurchaseOrderCommitments.Add(new PurchaseOrderCommitment
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId.Value,
                PurchaseOrderId = po.Id,
                MovementType = "Commit",
                Amount = commitmentAmount,
                CurrencyCode = po.CurrencyCode,
                SourceType = "purchase_order",
                SourceId = po.Id,
                IdempotencyKey = po.Id,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new SupplierOperationResult(true, null, po.Id);
    }

    public async Task<SupplierOperationResult> ReceivePurchaseOrderAsync(Guid purchaseOrderId, CancellationToken ct)
    {
        if (_goodsReceiptService is null)
            return new SupplierOperationResult(false, "Goods receipt posting is not configured.");

        var result = await _goodsReceiptService.ReceiveRemainingAsync(purchaseOrderId, ct);
        return new SupplierOperationResult(result.Success, result.Error, result.Id, result.AlreadyApplied);
    }

    public async Task<SupplierOperationResult> CancelPurchaseOrderAsync(Guid purchaseOrderId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new SupplierOperationResult(false, "No tenant resolved for this request.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var po = await _db.PurchaseOrders
            .FromSqlInterpolated($"SELECT * FROM purchase_orders WHERE id = {purchaseOrderId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (po is null)
        {
            await transaction.RollbackAsync(ct);
            return new SupplierOperationResult(false, "Purchase order not found.");
        }

        if (po.Status == PurchaseOrderStatus.Received)
        {
            await transaction.RollbackAsync(ct);
            return new SupplierOperationResult(false, "Cannot cancel a received purchase order.");
        }
        if (po.Status == PurchaseOrderStatus.Cancelled)
        {
            await transaction.RollbackAsync(ct);
            return new SupplierOperationResult(false, "Purchase order has already been cancelled.");
        }

        po.Status = PurchaseOrderStatus.Cancelled;
        var committedAmount = await _db.PurchaseOrderCommitments.AsNoTracking()
            .Where(item => item.PurchaseOrderId == po.Id && item.MovementType == "Commit")
            .SumAsync(item => (decimal?)item.Amount, ct) ?? 0m;
        if (committedAmount > 0)
        {
            _db.PurchaseOrderCommitments.Add(new PurchaseOrderCommitment
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId.Value,
                PurchaseOrderId = po.Id,
                MovementType = "Release",
                Amount = committedAmount,
                CurrencyCode = po.CurrencyCode,
                SourceType = "purchase_order_cancellation",
                SourceId = po.Id,
                IdempotencyKey = Guid.NewGuid(),
                CreatedAt = DateTimeOffset.UtcNow
            });
        }
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new SupplierOperationResult(true, null, purchaseOrderId);
    }
}
