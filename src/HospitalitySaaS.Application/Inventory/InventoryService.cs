using System.Text.Json;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Inventory;

public record StockAdjustmentResult(bool Success, string? Error, Guid? StockMovementId = null);

/// <summary>
/// The one rule that matters here: CurrentQuantity is NEVER read,
/// decremented in C#, and written back. That's a check-then-act race —
/// two concurrent orders both read quantity=1, both decide "there's
/// enough," both write 0, and you've sold something you didn't have.
/// Same failure class as the shift double-booking bug from earlier
/// rounds, same fix shape: push the guard into a single atomic
/// statement the database executes indivisibly.
///
/// EF Core's ExecuteUpdateAsync compiles to exactly one UPDATE with
/// the sufficiency check as part of the WHERE clause of that same
/// statement — there is no read-then-decide step in the application at
/// all. The CHECK (current_quantity >= 0) constraint in
/// 016_inventory_items.sql is the last-resort backstop if this
/// WHERE-clause guard is ever bypassed by different code.
///
/// IMPORTANT FOR CALLERS: ExecuteUpdateAsync executes immediately
/// against the database — it does NOT wait for SaveChangesAsync the
/// way normal tracked-entity changes do. For a multi-ingredient order
/// (multiple TryDecrementAsync calls), the caller MUST wrap the whole
/// sequence in an explicit `_db.Database.BeginTransactionAsync()` so
/// that if ingredient 3 of 5 fails, ingredients 1-2's already-applied
/// decrements roll back too. See OrderService.PlaceOrderAsync for the
/// pattern. This is a deliberate, narrowly-scoped exception to the "no
/// explicit request-level transactions" rule established for
/// TenantSessionCommandInterceptor — that rule was about not holding a
/// transaction open for a whole HTTP request; this is a short-lived
/// transaction around one specific atomic multi-statement business
/// operation, a legitimate and different use case.
/// </summary>
public class InventoryService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly BusinessMetrics _metrics;
    private readonly InventoryActionIdempotencyService? _idempotency;

    public InventoryService(
        AppDbContext db,
        ITenantContext tenantContext,
        BusinessMetrics metrics,
        InventoryActionIdempotencyService? idempotency = null)
    {
        _db = db;
        _tenantContext = tenantContext;
        _metrics = metrics;
        _idempotency = idempotency;
    }

    /// <summary>
    /// Attempts to decrement stock by exactly `quantity`. Returns
    /// failure (without throwing) if insufficient stock — callers
    /// combine this with a transaction so a multi-ingredient order
    /// that fails partway rolls back everything, not just the failed
    /// ingredient.
    /// </summary>
    public async Task<StockAdjustmentResult> TryDecrementAsync(
        Guid inventoryItemId, decimal quantity, Guid? referenceOrderId, CancellationToken ct)
    {
        if (quantity <= 0)
            return new StockAdjustmentResult(false, "Quantity must be positive.");

        var rowsAffected = await _db.Set<InventoryItem>()
            .Where(i => i.Id == inventoryItemId && i.CurrentQuantity >= quantity)
            .ExecuteUpdateAsync(s => s.SetProperty(i => i.CurrentQuantity, i => i.CurrentQuantity - quantity), ct);

        if (rowsAffected == 0)
        {
            // Could be "doesn't exist" or "insufficient stock" — a
            // targeted lookup gives the caller a useful message either way.
            var exists = await _db.Set<InventoryItem>().AsNoTracking().AnyAsync(i => i.Id == inventoryItemId, ct);
            return new StockAdjustmentResult(false, exists ? "Insufficient stock." : "Inventory item not found.");
        }

        var locationId = await GetDefaultLocationIdAsync(inventoryItemId, ct);
        var balanceRows = await _db.InventoryBalances
            .Where(balance => balance.InventoryItemId == inventoryItemId
                && balance.LocationId == locationId
                && balance.Quantity >= quantity)
            .ExecuteUpdateAsync(update => update
                .SetProperty(balance => balance.Quantity, balance => balance.Quantity - quantity)
                .SetProperty(balance => balance.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (balanceRows != 1)
            throw new InvalidOperationException($"Inventory balance for item {inventoryItemId} is inconsistent with its aggregate quantity.");

        var movementId = Guid.NewGuid();
        var issueCost = await ConsumeCostLayersAsync(
            inventoryItemId, locationId, quantity, movementId, "pos_sale", referenceOrderId, ct);
        _db.Set<StockMovement>().Add(new StockMovement
        {
            Id = movementId,
            TenantId = _tenantContext.TenantId!.Value,
            InventoryItemId = inventoryItemId,
            MovementType = StockMovementType.Sold,
            QuantityDelta = -quantity,
            ReferenceOrderId = referenceOrderId,
            LocationId = locationId,
            UnitCost = issueCost.UnitCost,
            ValueDelta = issueCost.ValueDelta,
            CreatedAt = DateTimeOffset.UtcNow
        });

        await CheckLowStockAsync(inventoryItemId, ct);

        return new StockAdjustmentResult(true, null);
    }

    /// <summary>
    /// Reverses a prior decrement — used on order cancellation. Unlike
    /// TryDecrementAsync there's no "insufficient stock" failure mode
    /// (you can always add stock back), but it's still one atomic
    /// UPDATE, not read-then-write, purely for consistency of pattern.
    /// </summary>
    public async Task RestockAsync(Guid inventoryItemId, decimal quantity, Guid? referenceOrderId, StockMovementType movementType, string? notes, CancellationToken ct)
    {
        var rowsAffected = await _db.Set<InventoryItem>()
            .Where(i => i.Id == inventoryItemId)
            .ExecuteUpdateAsync(s => s.SetProperty(i => i.CurrentQuantity, i => i.CurrentQuantity + quantity), ct);
        if (rowsAffected != 1)
            throw new InvalidOperationException($"Inventory item {inventoryItemId} was not found while restocking.");

        var locationId = await GetDefaultLocationIdAsync(inventoryItemId, ct);
        var balanceRows = await _db.InventoryBalances
            .Where(balance => balance.InventoryItemId == inventoryItemId && balance.LocationId == locationId)
            .ExecuteUpdateAsync(update => update
                .SetProperty(balance => balance.Quantity, balance => balance.Quantity + quantity)
                .SetProperty(balance => balance.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (balanceRows != 1)
            throw new InvalidOperationException($"Inventory balance for item {inventoryItemId} is missing.");

        var movementId = Guid.NewGuid();
        var saleTransactions = referenceOrderId is Guid orderId
            ? await _db.InventoryCostTransactions.AsNoTracking()
                .Where(entry => entry.SourceId == orderId
                    && entry.InventoryItemId == inventoryItemId
                    && entry.SourceType == "pos_sale"
                    && entry.QuantityDelta < 0)
                .OrderBy(entry => entry.CreatedAt)
                .ToListAsync(ct)
            : [];
        var existingRestockedQuantity = referenceOrderId is Guid referenceId
            ? await _db.InventoryCostTransactions.AsNoTracking()
                .Where(entry => entry.SourceId == referenceId
                    && entry.InventoryItemId == inventoryItemId
                    && entry.SourceType == "restock")
                .SumAsync(entry => (decimal?)entry.QuantityDelta, ct) ?? 0m
            : 0m;
        var saleQuantityToSkip = existingRestockedQuantity;
        var remainingToRestore = quantity;
        var restorationLayers = new List<(decimal Quantity, decimal UnitCost, bool IsValued)>();
        foreach (var sale in saleTransactions)
        {
            var soldQuantity = -sale.QuantityDelta;
            var skipped = Math.Min(saleQuantityToSkip, soldQuantity);
            saleQuantityToSkip -= skipped;
            var available = soldQuantity - skipped;
            if (available <= 0 || remainingToRestore <= 0)
                continue;
            var allocated = Math.Min(available, remainingToRestore);
            restorationLayers.Add((allocated, sale.UnitCost, true));
            remainingToRestore -= allocated;
        }
        if (saleTransactions.Count > 0 && remainingToRestore > 0)
            throw new InvalidOperationException("The order has no remaining sold quantity to restore.");

        if (saleTransactions.Count == 0)
        {
            var itemCost = await _db.InventoryItems.AsNoTracking()
                .Where(item => item.Id == inventoryItemId)
                .Select(item => item.UnitCost)
                .FirstOrDefaultAsync(ct);
            if (itemCost is decimal knownCost)
                restorationLayers.Add((quantity, knownCost, true));
            else
                restorationLayers.Add((quantity, 0m, false));
        }

        foreach (var restoration in restorationLayers)
        {
            var value = decimal.Round(
                restoration.Quantity * restoration.UnitCost,
                4,
                MidpointRounding.AwayFromZero);
            _db.InventoryCostLayers.Add(new InventoryCostLayer
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId!.Value,
                InventoryItemId = inventoryItemId,
                LocationId = locationId,
                SourceType = restoration.IsValued ? "restock" : "opening_unknown",
                SourceId = referenceOrderId,
                ReceivedAt = DateTimeOffset.UtcNow,
                OriginalQuantity = restoration.Quantity,
                RemainingQuantity = restoration.Quantity,
                UnitCost = restoration.UnitCost,
                LandedCost = 0m
            });
            if (restoration.IsValued)
            {
                _db.InventoryCostTransactions.Add(new InventoryCostTransaction
                {
                    Id = Guid.NewGuid(),
                    TenantId = _tenantContext.TenantId!.Value,
                    InventoryItemId = inventoryItemId,
                    LocationId = locationId,
                    StockMovementId = movementId,
                    SourceType = "restock",
                    SourceId = referenceOrderId,
                    QuantityDelta = restoration.Quantity,
                    ValueDelta = value,
                    UnitCost = restoration.UnitCost,
                    CreatedAt = DateTimeOffset.UtcNow
                });
            }
        }

        _db.Set<StockMovement>().Add(new StockMovement
        {
            Id = movementId,
            TenantId = _tenantContext.TenantId!.Value,
            InventoryItemId = inventoryItemId,
            MovementType = movementType,
            QuantityDelta = quantity,
            ReferenceOrderId = referenceOrderId,
            LocationId = locationId,
            Notes = notes,
            CreatedAt = DateTimeOffset.UtcNow
        });
    }

    /// <summary>
    /// Direct manual adjustment (receiving stock, waste/breakage, a
    /// recount correction) — distinct from TryDecrementAsync/RestockAsync,
    /// which are called by OrderService as part of a larger transaction.
    /// This one commits on its own.
    /// </summary>
    public async Task<StockAdjustmentResult> AdjustAsync(
        Guid inventoryItemId,
        StockMovementType movementType,
        decimal quantityDelta,
        string? notes,
        CancellationToken ct,
        Guid? locationId = null,
        Guid? sourceDocumentId = null,
        Guid? lotId = null)
    {
        if (_tenantContext.TenantId is null)
            return new StockAdjustmentResult(false, "No tenant resolved for this request.");

        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var effectiveLocationId = locationId ?? await GetDefaultLocationIdAsync(inventoryItemId, ct);
        var itemLocationExists = await (
                from item in _db.InventoryItems.AsNoTracking()
                join location in _db.InventoryLocations.AsNoTracking() on item.VenueId equals location.VenueId
                where item.Id == inventoryItemId && location.Id == effectiveLocationId && location.IsActive
                select item.Id)
            .AnyAsync(ct);
        if (!itemLocationExists)
            return new StockAdjustmentResult(false, "Inventory item and location must belong to the same venue.");
        if (lotId is Guid requestedLotId &&
            !await _db.InventoryLots.AsNoTracking().AnyAsync(lot =>
                lot.Id == requestedLotId &&
                lot.InventoryItemId == inventoryItemId &&
                lot.LocationId == effectiveLocationId &&
                lot.RemainingQuantity >= -quantityDelta, ct))
            return new StockAdjustmentResult(false, "The selected lot does not contain enough stock for this adjustment.");

        int rowsAffected;
        if (quantityDelta >= 0)
        {
            rowsAffected = await _db.Set<InventoryItem>()
                .Where(i => i.Id == inventoryItemId)
                .ExecuteUpdateAsync(s => s.SetProperty(i => i.CurrentQuantity, i => i.CurrentQuantity + quantityDelta), ct);
        }
        else
        {
            rowsAffected = await _db.Set<InventoryItem>()
                .Where(i => i.Id == inventoryItemId && i.CurrentQuantity >= -quantityDelta)
                .ExecuteUpdateAsync(s => s.SetProperty(i => i.CurrentQuantity, i => i.CurrentQuantity + quantityDelta), ct);
        }

        if (rowsAffected == 0)
        {
            var exists = await _db.Set<InventoryItem>().AsNoTracking().AnyAsync(i => i.Id == inventoryItemId, ct);
            return new StockAdjustmentResult(false, exists ? "Adjustment would take stock below zero." : "Inventory item not found.");
        }

        Guid? stockMovementId = Guid.NewGuid();
        decimal? unitCost = null;
        decimal? valueDelta = null;
        if (quantityDelta < 0)
        {
            var cost = await ConsumeCostLayersAsync(
                inventoryItemId,
                effectiveLocationId,
                -quantityDelta,
                stockMovementId.Value,
                movementType == StockMovementType.Wasted ? "waste_writeoff" : "stock_adjustment",
                sourceDocumentId ?? stockMovementId,
                ct,
                lotId);
            unitCost = cost.UnitCost;
            valueDelta = cost.ValueDelta;
        }
        else if (quantityDelta > 0)
        {
            var itemCost = await _db.InventoryItems.AsNoTracking()
                .Where(item => item.Id == inventoryItemId)
                .Select(item => item.UnitCost)
                .FirstOrDefaultAsync(ct);
            var layer = new InventoryCostLayer
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId.Value,
                InventoryItemId = inventoryItemId,
                LocationId = effectiveLocationId,
                SourceType = itemCost is null ? "opening_unknown" :
                    movementType == StockMovementType.Adjusted ? "stock_adjustment" : "manual_adjustment",
                SourceId = sourceDocumentId ?? stockMovementId,
                ReceivedAt = DateTimeOffset.UtcNow,
                OriginalQuantity = quantityDelta,
                RemainingQuantity = quantityDelta,
                UnitCost = itemCost ?? 0m,
                LandedCost = 0m
            };
            _db.InventoryCostLayers.Add(layer);
            if (itemCost is decimal knownCost)
            {
                unitCost = knownCost;
                valueDelta = decimal.Round(quantityDelta * knownCost, 4, MidpointRounding.AwayFromZero);
                _db.InventoryCostTransactions.Add(new InventoryCostTransaction
                {
                    Id = Guid.NewGuid(),
                    TenantId = _tenantContext.TenantId.Value,
                    InventoryItemId = inventoryItemId,
                    LocationId = effectiveLocationId,
                    StockMovementId = stockMovementId,
                    SourceType = movementType == StockMovementType.Adjusted ? "stock_adjustment" : "manual_adjustment",
                    SourceId = sourceDocumentId ?? stockMovementId,
                    QuantityDelta = quantityDelta,
                    ValueDelta = valueDelta.Value,
                    UnitCost = knownCost,
                    CreatedAt = DateTimeOffset.UtcNow
                });
            }
        }

        var balanceRows = quantityDelta >= 0
            ? await _db.InventoryBalances
                .Where(balance => balance.InventoryItemId == inventoryItemId && balance.LocationId == effectiveLocationId)
                .ExecuteUpdateAsync(update => update
                    .SetProperty(balance => balance.Quantity, balance => balance.Quantity + quantityDelta)
                    .SetProperty(balance => balance.UpdatedAt, DateTimeOffset.UtcNow), ct)
            : await _db.InventoryBalances
                .Where(balance => balance.InventoryItemId == inventoryItemId
                    && balance.LocationId == effectiveLocationId
                    && balance.Quantity >= -quantityDelta)
                .ExecuteUpdateAsync(update => update
                    .SetProperty(balance => balance.Quantity, balance => balance.Quantity + quantityDelta)
                    .SetProperty(balance => balance.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (balanceRows != 1)
            throw new InvalidOperationException($"Inventory balance for item {inventoryItemId} is missing or inconsistent.");

        _db.Set<StockMovement>().Add(new StockMovement
        {
            Id = stockMovementId.Value,
            TenantId = _tenantContext.TenantId.Value,
            InventoryItemId = inventoryItemId,
            MovementType = movementType,
            QuantityDelta = quantityDelta,
            LocationId = effectiveLocationId,
            UnitCost = unitCost,
            ValueDelta = valueDelta,
            Notes = notes,
            CreatedAt = DateTimeOffset.UtcNow
        });

        await CheckLowStockAsync(inventoryItemId, ct);
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);

        return new StockAdjustmentResult(true, null, stockMovementId);
    }

    public async Task<StockAdjustmentResult> RestoreAtCostAsync(
        Guid inventoryItemId,
        Guid locationId,
        decimal quantity,
        decimal unitCost,
        string sourceType,
        Guid sourceId,
        Guid? journalEntryId,
        Guid? lotId,
        string? notes,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new StockAdjustmentResult(false, "No tenant resolved for this request.");
        if (quantity <= 0m || decimal.Round(quantity, 4) != quantity ||
            unitCost < 0m || decimal.Round(unitCost, 4) != unitCost ||
            string.IsNullOrWhiteSpace(sourceType) || sourceId == Guid.Empty)
            return new StockAdjustmentResult(false, "Reversal quantity, cost, and source are invalid.");

        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var itemLocationExists = await (
                from item in _db.InventoryItems.AsNoTracking()
                join location in _db.InventoryLocations.AsNoTracking() on item.VenueId equals location.VenueId
                where item.Id == inventoryItemId && location.Id == locationId && location.IsActive
                select item.Id)
            .AnyAsync(ct);
        if (!itemLocationExists)
            return new StockAdjustmentResult(false, "Inventory item and location must belong to the same venue.");

        if (lotId is Guid requestedLotId)
        {
            var lotRows = await _db.InventoryLots
                .Where(lot => lot.Id == requestedLotId &&
                    lot.InventoryItemId == inventoryItemId &&
                    lot.LocationId == locationId &&
                    lot.RemainingQuantity + quantity <= lot.ReceivedQuantity)
                .ExecuteUpdateAsync(update => update
                    .SetProperty(lot => lot.RemainingQuantity, lot => lot.RemainingQuantity + quantity), ct);
            if (lotRows != 1)
                return new StockAdjustmentResult(false, "The original lot cannot accept the reversed quantity.");
        }

        var itemRows = await _db.InventoryItems
            .Where(item => item.Id == inventoryItemId)
            .ExecuteUpdateAsync(update => update
                .SetProperty(item => item.CurrentQuantity, item => item.CurrentQuantity + quantity), ct);
        if (itemRows != 1)
            return new StockAdjustmentResult(false, "Inventory item not found.");

        var balanceRows = await _db.InventoryBalances
            .Where(balance => balance.InventoryItemId == inventoryItemId && balance.LocationId == locationId)
            .ExecuteUpdateAsync(update => update
                .SetProperty(balance => balance.Quantity, balance => balance.Quantity + quantity)
                .SetProperty(balance => balance.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (balanceRows != 1)
            throw new InvalidOperationException($"Inventory balance for item {inventoryItemId} is missing or inconsistent.");

        var movementId = Guid.NewGuid();
        var valueDelta = decimal.Round(quantity * unitCost, 4, MidpointRounding.AwayFromZero);
        _db.InventoryCostLayers.Add(new InventoryCostLayer
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            InventoryItemId = inventoryItemId,
            LocationId = locationId,
            LotId = lotId,
            SourceType = sourceType,
            SourceId = sourceId,
            ReceivedAt = DateTimeOffset.UtcNow,
            OriginalQuantity = quantity,
            RemainingQuantity = quantity,
            UnitCost = unitCost
        });
        _db.InventoryCostTransactions.Add(new InventoryCostTransaction
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            InventoryItemId = inventoryItemId,
            LocationId = locationId,
            StockMovementId = movementId,
            SourceType = sourceType,
            SourceId = sourceId,
            QuantityDelta = quantity,
            ValueDelta = valueDelta,
            UnitCost = unitCost,
            JournalEntryId = journalEntryId,
            CreatedAt = DateTimeOffset.UtcNow
        });
        _db.StockMovements.Add(new StockMovement
        {
            Id = movementId,
            TenantId = tenantId,
            InventoryItemId = inventoryItemId,
            MovementType = StockMovementType.Adjusted,
            QuantityDelta = quantity,
            LocationId = locationId,
            LotId = lotId,
            UnitCost = unitCost,
            ValueDelta = valueDelta,
            SourceType = sourceType,
            SourceId = sourceId,
            SourceDocumentType = sourceType,
            SourceDocumentId = sourceId,
            Notes = notes,
            CreatedAt = DateTimeOffset.UtcNow
        });

        await CheckLowStockAsync(inventoryItemId, ct);
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new StockAdjustmentResult(true, null);
    }

    private async Task<Guid> GetDefaultLocationIdAsync(Guid inventoryItemId, CancellationToken ct)
    {
        var locationId = await (
                from item in _db.InventoryItems.AsNoTracking()
                join location in _db.InventoryLocations.AsNoTracking()
                    on item.VenueId equals location.VenueId
                where item.Id == inventoryItemId && location.IsDefault && location.IsActive
                select (Guid?)location.Id)
            .FirstOrDefaultAsync(ct);

        return locationId
            ?? throw new InvalidOperationException($"No active default inventory location exists for item {inventoryItemId}.");
    }

    private async Task<(decimal? UnitCost, decimal? ValueDelta)> ConsumeCostLayersAsync(
        Guid inventoryItemId,
        Guid locationId,
        decimal quantity,
        Guid stockMovementId,
        string sourceType,
        Guid? sourceId,
        CancellationToken ct,
        Guid? lotId = null)
    {
        var method = await _db.InventoryCostSettings.AsNoTracking()
            .Select(setting => setting.ValuationMethod)
            .FirstOrDefaultAsync(ct) ?? "WeightedAverage";
        var itemCost = await _db.InventoryItems.AsNoTracking()
            .Where(item => item.Id == inventoryItemId)
            .Select(item => item.UnitCost)
            .FirstOrDefaultAsync(ct);
        var layers = lotId is Guid selectedLotId
            ? await _db.InventoryCostLayers
                .FromSqlInterpolated($"""
                    SELECT * FROM inventory_cost_layers
                    WHERE inventory_item_id = {inventoryItemId}
                      AND location_id = {locationId}
                      AND lot_id = {selectedLotId}
                      AND remaining_quantity > 0
                    ORDER BY received_at, id
                    FOR UPDATE
                    """)
                .ToListAsync(ct)
            : await _db.InventoryCostLayers
                .FromSqlInterpolated($"""
                    SELECT * FROM inventory_cost_layers
                    WHERE inventory_item_id = {inventoryItemId}
                      AND location_id = {locationId}
                      AND remaining_quantity > 0
                    ORDER BY (SELECT lot.expires_at FROM inventory_lots lot WHERE lot.id = inventory_cost_layers.lot_id) NULLS LAST,
                             received_at, id
                    FOR UPDATE
                    """)
                .ToListAsync(ct);

        var remaining = quantity;
        var allLayersValued = true;
        var fifoValue = 0m;
        var fifoTransactions = new List<InventoryCostTransaction>();
        foreach (var layer in layers)
        {
            if (remaining <= 0)
                break;
            var allocated = Math.Min(remaining, layer.RemainingQuantity);
            layer.RemainingQuantity -= allocated;
            remaining -= allocated;

            if (layer.LotId is Guid layerLotId)
            {
                var lotRows = await _db.InventoryLots
                    .Where(lot => lot.Id == layerLotId && lot.RemainingQuantity >= allocated)
                    .ExecuteUpdateAsync(update => update
                        .SetProperty(lot => lot.RemainingQuantity, lot => lot.RemainingQuantity - allocated), ct);
                if (lotRows != 1)
                    throw new InvalidOperationException($"Inventory lot {layerLotId} is inconsistent with its cost layer.");
            }

            if (method == "FIFO")
            {
                if (layer.SourceType == "opening_unknown")
                {
                    allLayersValued = false;
                    continue;
                }

                var unitCost = layer.UnitCost + layer.LandedCost / layer.OriginalQuantity;
                var value = decimal.Round(allocated * unitCost, 4, MidpointRounding.AwayFromZero);
                fifoValue += value;
                fifoTransactions.Add(new InventoryCostTransaction
                {
                    Id = Guid.NewGuid(),
                    TenantId = _tenantContext.TenantId!.Value,
                    InventoryItemId = inventoryItemId,
                    LocationId = locationId,
                    StockMovementId = stockMovementId,
                    SourceType = sourceType,
                    SourceId = sourceId,
                    QuantityDelta = -allocated,
                    ValueDelta = -value,
                    UnitCost = unitCost,
                    CreatedAt = DateTimeOffset.UtcNow
                });
            }
        }

        if (remaining > 0)
            throw new InvalidOperationException($"Inventory cost layers for item {inventoryItemId} are short by {remaining} units.");

        if (method == "FIFO")
        {
            if (!allLayersValued)
            {
                _db.InventoryCostTransactions.AddRange(fifoTransactions);
                return (null, null);
            }
            _db.InventoryCostTransactions.AddRange(fifoTransactions);
            return (decimal.Round(fifoValue / quantity, 4, MidpointRounding.AwayFromZero), -fifoValue);
        }

        if (itemCost is not decimal averageCost)
            return (null, null);

        var weightedValue = decimal.Round(quantity * averageCost, 4, MidpointRounding.AwayFromZero);
        _db.InventoryCostTransactions.Add(new InventoryCostTransaction
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId!.Value,
            InventoryItemId = inventoryItemId,
            LocationId = locationId,
            StockMovementId = stockMovementId,
            SourceType = sourceType,
            SourceId = sourceId,
            QuantityDelta = -quantity,
            ValueDelta = -weightedValue,
            UnitCost = averageCost,
            CreatedAt = DateTimeOffset.UtcNow
        });
        return (averageCost, -weightedValue);
    }

    private async Task CheckLowStockAsync(Guid inventoryItemId, CancellationToken ct)
    {
        var item = await _db.Set<InventoryItem>().AsNoTracking().FirstOrDefaultAsync(i => i.Id == inventoryItemId, ct);
        if (item is null)
            return;

        if (item.CurrentQuantity <= item.ReorderThreshold)
        {
            _db.PublishOutboxEvent(item.TenantId, "Inventory.LowStock", new
            {
                InventoryItemId = item.Id,
                item.VenueId,
                item.Name,
                item.CurrentQuantity,
                item.ReorderThreshold
            });
            _metrics.LowStockEvent(item.TenantId, item.VenueId);
        }
    }

    /// <summary>
    /// Closes "Par levels / auto-reorder." Generates one DRAFT
    /// PurchaseOrder per supplier (never auto-submits — see the
    /// return shape's doc comment below) covering every below-threshold
    /// item that supplier is the PreferredSupplierId for. An item
    /// missing either ParLevel or PreferredSupplierId is SKIPPED, not
    /// defaulted — auto-reorder has no honest way to guess either of
    /// those, and guessing a reorder quantity or vendor wrong is worse
    /// than not generating an order at all. Skipped items are returned
    /// so a manager can see exactly what needs those two fields set
    /// before this can help them.
    /// </summary>
    public async Task<AutoReorderResult> GenerateAutoReorderAsync(Guid venueId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new AutoReorderResult(new List<Guid>(), new List<AutoReorderSkippedItem>());

        var candidates = await _db.Set<InventoryItem>().AsNoTracking()
            .Where(i => i.VenueId == venueId && i.IsActive && i.CurrentQuantity <= i.ReorderThreshold)
            .ToListAsync(ct);
        var outstandingPurchaseOrderItemIds = await (
                from line in _db.Set<PurchaseOrderLine>().AsNoTracking()
                join order in _db.Set<PurchaseOrder>().AsNoTracking()
                    on line.PurchaseOrderId equals order.Id
                where order.VenueId == venueId
                    && (order.Status == PurchaseOrderStatus.Draft
                        || order.Status == PurchaseOrderStatus.Submitted)
                select line.InventoryItemId)
            .Distinct()
            .ToHashSetAsync(ct);

        var skipped = new List<AutoReorderSkippedItem>();
        var eligible = new List<InventoryItem>();

        foreach (var item in candidates)
        {
            if (outstandingPurchaseOrderItemIds.Contains(item.Id))
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "Already included in an outstanding purchase order."));
            else if (item.PreferredSupplierId is null)
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "No PreferredSupplierId set."));
            else if (item.ParLevel is null)
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "No ParLevel set."));
            else if (item.ParLevel <= item.CurrentQuantity)
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "ParLevel is not above current quantity — nothing to order."));
            else
                eligible.Add(item);
        }

        var createdOrderIds = new List<Guid>();
        var supplierGroups = eligible.GroupBy(item => item.PreferredSupplierId!.Value).ToArray();
        if (supplierGroups.Length == 0)
            return new AutoReorderResult(createdOrderIds, skipped);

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
            return new AutoReorderResult(createdOrderIds, skipped, "Finance base currency is not configured for this tenant.");
        var minorUnits = await _db.Set<IsoCurrency>().AsNoTracking()
            .Where(currency => currency.Code == baseCurrencyCode)
            .Select(currency => currency.MinorUnits)
            .FirstOrDefaultAsync(ct);
        if (!int.TryParse(minorUnits, out var currencyScale) || currencyScale is < 0 or > 4)
            return new AutoReorderResult(createdOrderIds, skipped, "The tenant base currency has an invalid minor-unit configuration.");

        foreach (var supplierGroup in supplierGroups)
        {
            var order = new PurchaseOrder
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId.Value,
                VenueId = venueId,
                SupplierId = supplierGroup.Key,
                CurrencyCode = baseCurrencyCode,
                Status = PurchaseOrderStatus.Draft,
                Notes = "Auto-generated by par-level reorder.",
                ExpectedDeliveryDate = DateTimeOffset.UtcNow.AddDays(3), // no lead-time data exists per supplier to base this on — a reasonable default, not a real estimate
                CreatedAt = DateTimeOffset.UtcNow
            };

            decimal orderTotal = 0;
            foreach (var item in supplierGroup)
            {
                var quantityToOrder = item.ParLevel!.Value - item.CurrentQuantity;
                var unitCost = item.UnitCost ?? 0; // unknown cost still generates the order — a $0-costed line is visibly wrong and promptable to fix, silently skipping the whole order because one item lacks a cost would defeat the point of auto-reorder
                var lineTotal = decimal.Round(
                    quantityToOrder * unitCost,
                    currencyScale,
                    MidpointRounding.AwayFromZero);
                orderTotal += lineTotal;

                _db.Set<PurchaseOrderLine>().Add(new PurchaseOrderLine
                {
                    Id = Guid.NewGuid(),
                    TenantId = _tenantContext.TenantId.Value,
                    PurchaseOrderId = order.Id,
                    InventoryItemId = item.Id,
                    QuantityOrdered = quantityToOrder,
                    UnitCost = unitCost,
                    LineTotal = lineTotal
                });
            }

            order.TotalCost = orderTotal;
            _db.Set<PurchaseOrder>().Add(order);
            createdOrderIds.Add(order.Id);
        }

        await _db.SaveChangesAsync(ct);
        return new AutoReorderResult(createdOrderIds, skipped);
    }

    public async Task<PurchaseSuggestionResult> GeneratePurchaseSuggestionsAsync(
        Guid venueId,
        Guid requestedByUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new PurchaseSuggestionResult(null, new List<AutoReorderSkippedItem>(), "No tenant resolved for this request.");
        if (requestedByUserId == Guid.Empty)
            return new PurchaseSuggestionResult(null, new List<AutoReorderSkippedItem>(), "An authenticated requester is required.");

        var candidates = await _db.InventoryItems.AsNoTracking()
            .Where(item => item.VenueId == venueId && item.IsActive)
            .ToListAsync(ct);
        var itemIds = candidates.Select(item => item.Id).ToArray();
        var salesSince = DateTimeOffset.UtcNow.AddDays(-28);
        var dailyUsageByItem = await _db.StockMovements.AsNoTracking()
            .Where(movement => itemIds.Contains(movement.InventoryItemId)
                && movement.MovementType == StockMovementType.Sold
                && movement.CreatedAt >= salesSince)
            .GroupBy(movement => movement.InventoryItemId)
            .Select(group => new
            {
                InventoryItemId = group.Key,
                DailyUsage = group.Sum(movement => -movement.QuantityDelta) / 28m
            })
            .ToDictionaryAsync(row => row.InventoryItemId, row => row.DailyUsage, ct);
        var outstandingRequisitionItemIds = await (
                from line in _db.ProcurementRequisitionLines.AsNoTracking()
                join activeRequisition in _db.ProcurementRequisitions.AsNoTracking()
                    on line.RequisitionId equals activeRequisition.Id
                where activeRequisition.VenueId == venueId
                    && (activeRequisition.Status == "Draft" || activeRequisition.Status == "PendingApproval" ||
                        activeRequisition.Status == "Approved")
                select line.InventoryItemId)
            .Where(itemId => itemId.HasValue)
            .Select(itemId => itemId!.Value)
            .Distinct()
            .ToHashSetAsync(ct);

        var lastSupplierPrices = await (
                from line in _db.PurchaseOrderLines.AsNoTracking()
                join order in _db.PurchaseOrders.AsNoTracking() on line.PurchaseOrderId equals order.Id
                where itemIds.Contains(line.InventoryItemId)
                    && order.Status == PurchaseOrderStatus.Received
                select new
                {
                    line.InventoryItemId,
                    order.SupplierId,
                    order.ReceivedAt,
                    line.UnitCost
                })
            .ToListAsync(ct);
        var skipped = new List<AutoReorderSkippedItem>();
        var lines = new List<ProcurementRequisitionLine>();
        foreach (var item in candidates)
        {
            if (outstandingRequisitionItemIds.Contains(item.Id))
            {
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "Already included in an outstanding requisition."));
                continue;
            }
            if (item.PreferredSupplierId is null)
            {
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "No preferred supplier is set."));
                continue;
            }
            if (item.ParLevel is null)
            {
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "No par level is set."));
                continue;
            }

            var supplierPrice = lastSupplierPrices
                .Where(price => price.InventoryItemId == item.Id && price.SupplierId == item.PreferredSupplierId)
                .OrderByDescending(price => price.ReceivedAt)
                .Select(price => (decimal?)price.UnitCost)
                .FirstOrDefault();
            var estimate = item.UnitCost ?? supplierPrice;
            if (estimate is null)
            {
                skipped.Add(new AutoReorderSkippedItem(item.Id, item.Name, "No usable current or preferred-supplier price is available."));
                continue;
            }

            var forecastForLeadTime = dailyUsageByItem.GetValueOrDefault(item.Id) * 7m;
            var targetQuantity = Math.Max(item.ParLevel.Value, forecastForLeadTime);
            var suggestedQuantity = decimal.Ceiling(Math.Max(0, targetQuantity - item.CurrentQuantity) * 10_000m) / 10_000m;
            if (suggestedQuantity <= 0)
                continue;

            lines.Add(new ProcurementRequisitionLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InventoryItemId = item.Id,
                PreferredSupplierId = item.PreferredSupplierId,
                Description = item.Name,
                Quantity = suggestedQuantity,
                Unit = item.Unit.ToString(),
                EstimatedUnitCost = estimate.Value,
                EstimatedLineTotal = decimal.Round(
                    suggestedQuantity * estimate.Value,
                    4,
                    MidpointRounding.AwayFromZero),
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        if (lines.Count == 0)
            return new PurchaseSuggestionResult(null, skipped);

        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        var currencyCode = financeSettings?.BaseCurrencyCode;
        if (string.IsNullOrWhiteSpace(currencyCode))
            currencyCode = await _db.Tenants.AsNoTracking()
                .Where(tenant => tenant.Id == tenantId)
                .Select(tenant => tenant.CurrencyCode)
                .FirstOrDefaultAsync(ct);
        if (string.IsNullOrWhiteSpace(currencyCode))
            return new PurchaseSuggestionResult(null, skipped, "Tenant base currency is not configured.");

        var requisition = new ProcurementRequisition
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = venueId,
            RequestedByUserId = requestedByUserId,
            CurrencyCode = currencyCode,
            EstimatedTotal = lines.Sum(line => line.EstimatedLineTotal),
            Title = $"Inventory reorder suggestions - {DateOnly.FromDateTime(DateTime.UtcNow):yyyy-MM-dd}",
            Notes = "Forecast-aware quantities based on a seven-day lead-time estimate. Review before submitting for approval.",
            Status = "Draft",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow,
            Lines = lines
        };
        foreach (var line in lines)
            line.RequisitionId = requisition.Id;
        _db.ProcurementRequisitions.Add(requisition);
        await _db.SaveChangesAsync(ct);
        return new PurchaseSuggestionResult(requisition.Id, skipped);
    }

    /// <summary>
    /// Closes "Inventory counts / audits" (start side). Pre-populates
    /// one line per active item at its CURRENT system quantity —
    /// staff then overwrite CountedQuantity per line as they physically
    /// count (via RecordCountLineAsync), rather than starting from an
    /// empty list they'd have to add every item to by hand.
    /// </summary>
    public async Task<Guid?> StartCountAsync(
        Guid venueId,
        string? notes,
        CancellationToken ct,
        bool blindCount = false,
        DateTimeOffset? scheduledFor = null)
    {
        // Force-unwrap deliberate, not lazy: every caller reaches this
        // through [Authorize]-gated controller actions, so a null
        // tenant here means TenantResolutionMiddleware/ITenantContext
        // is broken, not a normal user-facing error this Task<Guid>
        // signature has room to report gracefully — failing loudly
        // with a clear message beats a bare NullReferenceException.
        if (_tenantContext.TenantId is null)
            throw new InvalidOperationException("No tenant resolved for this request.");

        if (!await _db.Venues.AnyAsync(v => v.Id == venueId, ct))
            return null;

        var tenantId = _tenantContext.TenantId.Value;

        var items = await _db.Set<InventoryItem>().AsNoTracking()
            .Where(i => i.VenueId == venueId && i.IsActive)
            .Select(i => new { i.Id, i.CurrentQuantity })
            .ToListAsync(ct);

        var count = new InventoryCount
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = venueId,
            Status = "Draft",
            Notes = notes,
            CreatedAt = DateTimeOffset.UtcNow,
            BlindCount = blindCount,
            ScheduledFor = scheduledFor
        };
        _db.Set<InventoryCount>().Add(count);

        foreach (var item in items)
        {
            _db.Set<InventoryCountLine>().Add(new InventoryCountLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InventoryCountId = count.Id,
                InventoryItemId = item.Id,
                SystemQuantity = item.CurrentQuantity,
                CountedQuantity = blindCount ? 0m : item.CurrentQuantity,
                IsCounted = false,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        await _db.SaveChangesAsync(ct);
        return count.Id;
    }

    public async Task<RecordCountLineResult> RecordCountLineAsync(
        Guid countId,
        Guid inventoryItemId,
        decimal countedQuantity,
        CancellationToken ct,
        Guid? countedByUserId = null)
    {
        if (countedQuantity < 0)
            return new RecordCountLineResult(false, "Counted quantity cannot be negative.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var count = await GetCountForUpdateAsync(countId, ct);
        if (count is null)
            return new RecordCountLineResult(false, "Inventory count not found.", NotFound: true);
        if (count.Status != "Draft")
            return new RecordCountLineResult(false, $"Count is already '{count.Status}'.");

        var line = await _db.Set<InventoryCountLine>()
            .FirstOrDefaultAsync(l => l.InventoryCountId == countId && l.InventoryItemId == inventoryItemId, ct);
        if (line is null)
            return new RecordCountLineResult(false, "Inventory count line not found.", NotFound: true);

        line.CountedQuantity = countedQuantity;
        line.IsCounted = true;
        line.CountedByUserId = countedByUserId;
        line.CountedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new RecordCountLineResult(true, null);
    }

    /// <summary>
    /// Reconciles every line whose CountedQuantity differs from
    /// SystemQuantity by calling THIS SAME CLASS's AdjustAsync
    /// (MovementType.Adjusted) — so a count-driven correction shows up
    /// in ordinary stock movement history exactly like a manual
    /// adjustment would, not as some separate, harder-to-audit
    /// mechanism. Lines that match need no adjustment and are skipped.
    /// </summary>
    public async Task<CompleteCountResult> CompleteCountAsync(Guid countId, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var count = await GetCountForUpdateAsync(countId, ct);
        if (count is null)
        {
            await transaction.RollbackAsync(ct);
            return new CompleteCountResult(false, "Inventory count not found.", 0);
        }
        if (count.Status != "Draft")
        {
            await transaction.RollbackAsync(ct);
            return new CompleteCountResult(false, $"Count is already '{count.Status}'.", 0);
        }

        var lines = await _db.Set<InventoryCountLine>().AsNoTracking()
            .Where(l => l.InventoryCountId == countId)
            .OrderBy(l => l.InventoryItemId)
            .ToListAsync(ct);

        if (lines.Any(line => !line.IsCounted))
        {
            await transaction.RollbackAsync(ct);
            return new CompleteCountResult(false, "Every inventory count line must be recorded before completion.", 0);
        }

        if (lines.Any(line => line.CountedQuantity < 0))
        {
            await transaction.RollbackAsync(ct);
            return new CompleteCountResult(false, "Counted quantities cannot be negative.", 0);
        }

        var adjustedCount = 0;
        foreach (var line in lines)
        {
            var item = await GetInventoryItemForUpdateAsync(line.InventoryItemId, ct);
            if (item is null)
            {
                await transaction.RollbackAsync(ct);
                return new CompleteCountResult(false, "An inventory item in this count no longer exists.", 0);
            }

            var delta = line.CountedQuantity - item.CurrentQuantity;
            if (delta == 0)
                continue;

            var adjustment = await AdjustAsync(
                line.InventoryItemId,
                StockMovementType.Adjusted,
                delta,
                $"Inventory count reconciliation ({countId})",
                ct);
            if (!adjustment.Success)
            {
                await transaction.RollbackAsync(ct);
                return new CompleteCountResult(false, adjustment.Error, 0);
            }
            adjustedCount++;
        }

        count.Status = "Completed";
        count.CompletedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);

        return new CompleteCountResult(true, null, adjustedCount);
    }

    public async Task<CompleteCountResult> SubmitCountForApprovalAsync(Guid countId, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var count = await GetCountForUpdateAsync(countId, ct);
        if (count is null)
            return new CompleteCountResult(false, "Inventory count not found.", 0);
        if (count.Status != "Draft")
            return new CompleteCountResult(false, $"Count is already '{count.Status}'.", 0);
        var lines = await _db.InventoryCountLines
            .Where(line => line.InventoryCountId == countId)
            .ToListAsync(ct);
        if (lines.Count == 0 || lines.Any(line => !line.IsCounted))
            return new CompleteCountResult(false, "Every inventory count line must be recorded before submission.", 0);

        var itemCosts = await _db.InventoryItems.AsNoTracking()
            .Where(item => lines.Select(line => line.InventoryItemId).Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, item => item.UnitCost, ct);
        foreach (var line in lines)
        {
            line.VarianceQuantity = line.CountedQuantity - line.SystemQuantity;
            line.VarianceValue = itemCosts.GetValueOrDefault(line.InventoryItemId) is decimal cost
                ? decimal.Round(line.VarianceQuantity.Value * cost, 4, MidpointRounding.AwayFromZero)
                : null;
        }
        count.Status = "PendingApproval";
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new CompleteCountResult(true, null, lines.Count(line => line.VarianceQuantity != 0));
    }

    public async Task<CompleteCountResult> ApproveCountAsync(
        Guid countId,
        Guid approverId,
        IPostingService postingService,
        CancellationToken ct,
        Guid? idempotencyKey = null)
    {
        if (approverId == Guid.Empty)
            return new CompleteCountResult(false, "An authenticated approver is required.", 0);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        InventoryActionStart? action = null;
        if (idempotencyKey is Guid key)
        {
            if (_idempotency is null)
                throw new InvalidOperationException("Idempotency service is required for stocktake approval.");
            action = await _idempotency.BeginAsync(key, "count.approve", new { countId, approverId }, ct);
            if (action.Error is not null)
                return new CompleteCountResult(false, action.Error, 0);
            if (action.Replay is InventoryActionReplay replay)
            {
                var previousResult = JsonSerializer.Deserialize<CompleteCountResult>(
                    replay.ResponseJson,
                    new JsonSerializerOptions(JsonSerializerDefaults.Web));
                return previousResult ?? throw new InvalidOperationException("Stored stocktake response is invalid.");
            }
        }
        var count = await GetCountForUpdateAsync(countId, ct);
        if (count is null)
            return new CompleteCountResult(false, "Inventory count not found.", 0);
        if (count.Status != "PendingApproval")
            return new CompleteCountResult(false, $"Count is '{count.Status}', not pending approval.", 0);

        var lines = await _db.InventoryCountLines
            .Where(line => line.InventoryCountId == countId)
            .OrderBy(line => line.InventoryItemId)
            .ToListAsync(ct);
        if (lines.Any(line => line.CountedByUserId == approverId))
            return new CompleteCountResult(false, "A counter cannot approve their own stocktake.", 0);
        var adjustedCount = 0;
        var adjustedItemIds = new HashSet<Guid>();
        foreach (var line in lines)
        {
            var item = await GetInventoryItemForUpdateAsync(line.InventoryItemId, ct);
            if (item is null)
                return new CompleteCountResult(false, "An inventory item in this count no longer exists.", 0);
            var delta = line.CountedQuantity - item.CurrentQuantity;
            if (delta == 0)
                continue;
            var adjustment = await AdjustAsync(
                line.InventoryItemId,
                StockMovementType.Adjusted,
                delta,
                $"Approved stocktake reconciliation ({countId})",
                ct,
                sourceDocumentId: countId);
            if (!adjustment.Success)
                return new CompleteCountResult(false, adjustment.Error, 0);
            adjustedCount++;
            adjustedItemIds.Add(line.InventoryItemId);
        }

        var costTransactions = await _db.InventoryCostTransactions
            .Where(entry => entry.SourceType == "stock_adjustment" && entry.SourceId == countId)
            .ToListAsync(ct);
        if (adjustedItemIds.Any(itemId =>
                !costTransactions.Any(entry => entry.InventoryItemId == itemId)))
            return new CompleteCountResult(false, "A stocktake variance has no usable item cost; establish costs before approval.", 0);
        var valueDelta = decimal.Round(costTransactions.Sum(entry => entry.ValueDelta), 4, MidpointRounding.AwayFromZero);
        if (valueDelta != 0)
        {
            var mapping = await _db.TenantPaymentAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
            if (mapping?.InventoryAssetAccountId is not Guid inventoryAccountId ||
                mapping.CostOfGoodsSoldAccountId is not Guid cogsAccountId)
                return new CompleteCountResult(false, "Configure both inventory asset and COGS accounts before posting count adjustments.", 0);
            var amount = Math.Abs(valueDelta);
            var linesToPost = valueDelta > 0
                ? new[]
                {
                    new JournalLineRequest(inventoryAccountId, amount, 0m, "Inventory count increase"),
                    new JournalLineRequest(cogsAccountId, 0m, amount, "Stocktake variance reversal")
                }
                : new[]
                {
                    new JournalLineRequest(cogsAccountId, amount, 0m, "Inventory count shortage"),
                    new JournalLineRequest(inventoryAccountId, 0m, amount, "Inventory written off by stocktake")
                };
            var draft = await postingService.CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    countId,
                    DateOnly.FromDateTime(DateTime.UtcNow),
                    count.VenueId,
                    $"Approved inventory count {countId}",
                    linesToPost,
                    countId,
                    "stocktake_adjustment"),
                ct);
            if (!draft.Success || draft.Id is not Guid draftId)
                return new CompleteCountResult(false, draft.Error ?? "Could not create the stocktake journal.", 0);
            var posted = await postingService.PostJournalAsync(draftId, ct);
            if (!posted.Success || posted.Id is not Guid journalEntryId)
                return new CompleteCountResult(false, posted.Error ?? "Could not post the stocktake journal.", 0);
            count.JournalEntryId = journalEntryId;
        }

        count.Status = "Completed";
        count.CompletedAt = DateTimeOffset.UtcNow;
        count.ApprovedByUserId = approverId;
        count.ApprovedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        var result = new CompleteCountResult(true, null, adjustedCount);
        if (action is not null)
            await _idempotency!.CompleteAsync(action, 200, result, ct);
        await transaction.CommitAsync(ct);
        return result;
    }

    private Task<InventoryCount?> GetCountForUpdateAsync(Guid countId, CancellationToken ct) =>
        _db.InventoryCounts
            .FromSqlInterpolated($"SELECT * FROM inventory_counts WHERE id = {countId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);

    private Task<InventoryItem?> GetInventoryItemForUpdateAsync(Guid inventoryItemId, CancellationToken ct) =>
        _db.InventoryItems
            .FromSqlInterpolated($"SELECT * FROM inventory_items WHERE id = {inventoryItemId} FOR UPDATE")
            .AsNoTracking()
            .FirstOrDefaultAsync(ct);
}

public record AutoReorderSkippedItem(Guid InventoryItemId, string Name, string Reason);
public record RecordCountLineResult(bool Success, string? Error, bool NotFound = false);

/// <summary>
/// CreatedPurchaseOrderIds are all DRAFT — this never auto-submits a
/// PO to a supplier. Submitting is a deliberate, separate action —
/// SuppliersController.SubmitPurchaseOrder, added alongside this
/// feature specifically because auto-reorder generating Draft orders
/// with no existing way to move them to Submitted would have been a
/// dead end otherwise (checked first: this codebase had Create/
/// Receive/Cancel for purchase orders but no submit transition at
/// all). A human still decides WHETHER to actually send an order —
/// auto-reorder only decides WHAT to order.
/// </summary>
public record AutoReorderResult(
    List<Guid> CreatedPurchaseOrderIds,
    List<AutoReorderSkippedItem> SkippedItems,
    string? Error = null);
public record PurchaseSuggestionResult(
    Guid? RequisitionId,
    List<AutoReorderSkippedItem> SkippedItems,
    string? Error = null);

public record CompleteCountResult(bool Success, string? Error, int AdjustedLineCount);
