using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using HospitalitySaaS.Api.Storefront;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Application.Automations;

namespace HospitalitySaaS.Api.Controllers;

public sealed record SetInventoryValuationMethodDto(string Method);
public sealed record InventoryUnitConversionDto(string UnitCode, string Dimension, decimal BaseUnitsPerUnit);
public sealed record UpsertInventoryUnitConversionsDto(IReadOnlyList<InventoryUnitConversionDto> Conversions);
public sealed record CreatePrepItemDto(Guid VenueId, string Name, string OutputUnitCode);
public sealed record RecipeIngredientInput(
    Guid? InventoryItemId,
    Guid? PrepItemId,
    decimal Quantity,
    string UnitCode,
    decimal YieldFactor = 1,
    decimal TrimFactor = 1);
public sealed record CreateRecipeVersionDto(
    Guid? MenuItemId,
    Guid? PrepItemId,
    DateTimeOffset EffectiveFrom,
    decimal YieldQuantity,
    decimal PortionQuantity,
    IReadOnlyList<string>? Allergens,
    IReadOnlyList<RecipeIngredientInput> Ingredients);
public sealed record InventoryWasteLineInput(Guid InventoryItemId, Guid? LotId, decimal Quantity);
public sealed record CreateInventoryWasteDto(
    Guid LocationId,
    string ReasonCode,
    string? Notes,
    string? PhotoUrl,
    IReadOnlyList<InventoryWasteLineInput> Lines);
public sealed record InventoryTransferLineInput(Guid InventoryItemId, decimal Quantity, Guid? LotId = null);
public sealed record CreateInventoryTransferDto(
    Guid SourceLocationId,
    Guid DestinationLocationId,
    string? Notes,
    IReadOnlyList<InventoryTransferLineInput> Lines);
public sealed record ReceiveInventoryTransferDto(IReadOnlyList<InventoryTransferReceiptLineInput> Lines);
public sealed record InventoryTransferReceiptLineInput(Guid InventoryTransferLineId, decimal ReceivedQuantity, string? VarianceReason = null);
public sealed record ApplyMenuPriceDto(decimal ProposedPrice);
public sealed record ReverseInventoryDocumentDto(string Reason);

[ApiController]
[Route("api/v1/inventory-cost-control")]
[Authorize(Roles = "Owner,Manager")]
[RequireModuleEntitlement("inventory_stock")]
public sealed class InventoryCostControlController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly RecipeCostingService _recipeCosting;
    private readonly InventoryActionIdempotencyService _idempotency;
    private readonly InventoryService _inventory;
    private readonly IPostingService _postingService;
    private readonly StorefrontChannelSyncService _channelSync;
    private readonly AutomationService? _automations;

    public InventoryCostControlController(
        AppDbContext db,
        ITenantContext tenantContext,
        RecipeCostingService recipeCosting,
        InventoryActionIdempotencyService idempotency,
        InventoryService inventory,
        IPostingService postingService,
        StorefrontChannelSyncService channelSync,
        AutomationService? automations = null)
    {
        _db = db;
        _tenantContext = tenantContext;
        _recipeCosting = recipeCosting;
        _idempotency = idempotency;
        _inventory = inventory;
        _postingService = postingService;
        _channelSync = channelSync;
        _automations = automations;
    }

    [HttpGet("valuation-method")]
    public async Task<IActionResult> GetValuationMethod(CancellationToken ct)
    {
        var setting = await _db.InventoryCostSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        return Ok(new { method = setting?.ValuationMethod ?? "WeightedAverage" });
    }

    [HttpGet("reports/valuation")]
    public async Task<IActionResult> GetValuationReport([FromQuery] Guid? venueId, CancellationToken ct)
    {
        var method = await _db.InventoryCostSettings.AsNoTracking()
            .Select(setting => setting.ValuationMethod)
            .FirstOrDefaultAsync(ct) ?? "WeightedAverage";
        var balances = await (
                from balance in _db.InventoryBalances.AsNoTracking()
                join item in _db.InventoryItems.AsNoTracking() on balance.InventoryItemId equals item.Id
                join location in _db.InventoryLocations.AsNoTracking() on balance.LocationId equals location.Id
                join category in _db.InventoryCategories.AsNoTracking()
                    on item.InventoryCategoryId equals (Guid?)category.Id into categories
                from category in categories.DefaultIfEmpty()
                where venueId == null || item.VenueId == venueId
                select new
                {
                    item.Id,
                    item.Name,
                    item.VenueId,
                    LocationId = location.Id,
                    LocationName = location.Name,
                    CategoryName = category == null ? "(Uncategorized)" : category.Name,
                    balance.Quantity,
                    item.UnitCost
                })
            .ToListAsync(ct);

        var layerValues = new Dictionary<(Guid ItemId, Guid LocationId), decimal>();
        if (method == "FIFO")
        {
            var itemIds = balances.Select(balance => balance.Id).Distinct().ToList();
            var layers = await _db.InventoryCostLayers.AsNoTracking()
                .Where(layer => itemIds.Contains(layer.InventoryItemId) && layer.RemainingQuantity > 0)
                .Select(layer => new
                {
                    layer.InventoryItemId,
                    layer.LocationId,
                    layer.RemainingQuantity,
                    layer.OriginalQuantity,
                    layer.UnitCost,
                    layer.LandedCost
                })
                .ToListAsync(ct);
            foreach (var group in layers.GroupBy(layer => (layer.InventoryItemId, layer.LocationId)))
                layerValues[group.Key] = group.Sum(layer => layer.RemainingQuantity *
                    (layer.UnitCost + layer.LandedCost / layer.OriginalQuantity));
        }

        var rows = balances.Select(balance =>
        {
            var inventoryValue = method == "FIFO"
                ? layerValues.GetValueOrDefault((balance.Id, balance.LocationId))
                : balance.Quantity * (balance.UnitCost ?? 0m);
            return new
            {
                balance.VenueId,
                balance.LocationId,
                balance.LocationName,
                balance.CategoryName,
                balance.Id,
                balance.Name,
                balance.Quantity,
                InventoryValue = decimal.Round(inventoryValue, 4, MidpointRounding.AwayFromZero),
                IsUnvalued = balance.UnitCost is null && method != "FIFO"
            };
        }).ToList();
        var groups = rows.GroupBy(row => new { row.VenueId, row.LocationId, row.LocationName, row.CategoryName })
            .Select(group => new
            {
                group.Key.VenueId,
                group.Key.LocationId,
                StoreRoom = group.Key.LocationName,
                Category = group.Key.CategoryName,
                Quantity = group.Sum(row => row.Quantity),
                Value = decimal.Round(group.Sum(row => row.InventoryValue), 2, MidpointRounding.AwayFromZero),
                UnvaluedItemCount = group.Count(row => row.IsUnvalued)
            })
            .ToList();

        var mapping = await _db.TenantPaymentAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
        decimal? ledgerValue = null;
        if (mapping?.InventoryAssetAccountId is Guid assetAccountId)
        {
            ledgerValue = await (
                    from line in _db.JournalLines.AsNoTracking()
                    join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                    where entry.Status == "Posted" &&
                        line.AccountId == assetAccountId &&
                        (venueId == null || entry.VenueId == venueId)
                    select line.Debit - line.Credit)
                .SumAsync(ct);
            ledgerValue = decimal.Round(ledgerValue.Value, 2, MidpointRounding.AwayFromZero);
        }
        var inventoryValueTotal = decimal.Round(groups.Sum(group => group.Value), 2, MidpointRounding.AwayFromZero);
        return Ok(new
        {
            valuationMethod = method,
            asOf = DateTimeOffset.UtcNow,
            groups,
            inventoryValueTotal,
            ledgerInventoryControlBalance = ledgerValue,
            varianceToLedger = ledgerValue is null ? (decimal?)null : decimal.Round(inventoryValueTotal - ledgerValue.Value, 2),
            reconcilesToLedger = ledgerValue is not null && inventoryValueTotal == ledgerValue.Value
        });
    }

    [HttpGet("lots/expiry")]
    public async Task<IActionResult> GetExpiryAlerts([FromQuery] int days = 14, [FromQuery] Guid? venueId = null, CancellationToken ct = default)
    {
        if (days is < 0 or > 365)
            return BadRequest(new { error = "Days must be between 0 and 365." });
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var cutoff = today.AddDays(days);
        var lotsForPicking = await (
                from lot in _db.InventoryLots.AsNoTracking()
                join item in _db.InventoryItems.AsNoTracking() on lot.InventoryItemId equals item.Id
                join location in _db.InventoryLocations.AsNoTracking() on lot.LocationId equals location.Id
                where lot.RemainingQuantity > 0 &&
                    lot.ExpiresAt.HasValue &&
                    (venueId == null || item.VenueId == venueId)
                orderby lot.ExpiresAt, lot.ReceivedAt, lot.Id
                select new
                {
                    lot.Id,
                    lot.LotCode,
                    lot.InventoryItemId,
                    ItemName = item.Name,
                    item.VenueId,
                    lot.LocationId,
                    LocationName = location.Name,
                    lot.ExpiresAt,
                    lot.RemainingQuantity,
                    DaysUntilExpiry = lot.ExpiresAt!.Value.DayNumber - today.DayNumber
                })
            .ToListAsync(ct);
        var lots = lotsForPicking.Where(lot => lot.ExpiresAt <= cutoff).ToList();
        var fefo = lotsForPicking.GroupBy(lot => new { lot.InventoryItemId, lot.ItemName, lot.LocationId, lot.LocationName })
            .Select(group => new
            {
                group.Key.InventoryItemId,
                group.Key.ItemName,
                group.Key.LocationId,
                StoreRoom = group.Key.LocationName,
                SuggestedLotId = group.First().Id,
                SuggestedLotCode = group.First().LotCode,
                group.First().ExpiresAt,
                group.First().RemainingQuantity
            })
            .ToList();
        return Ok(new { alerts = lots, fefoSuggestions = fefo });
    }

    [HttpGet("locations")]
    public async Task<IActionResult> GetLocations([FromQuery] Guid? venueId, CancellationToken ct)
    {
        if (venueId == Guid.Empty)
            return BadRequest(new { error = "Venue ID cannot be empty." });
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        var locations = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.TenantId == tenantId &&
                (venueId == null || location.VenueId == venueId) && location.IsActive)
            .OrderBy(location => location.Name)
            .Select(location => new { location.Id, location.VenueId, location.Name, location.Code })
            .ToListAsync(ct);
        return Ok(locations);
    }

    [HttpGet("reports/cogs")]
    public async Task<IActionResult> GetCogsReport(
        [FromQuery] DateOnly fromDate,
        [FromQuery] DateOnly to,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (to < fromDate)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        if (to > DateOnly.FromDateTime(DateTime.UtcNow))
            return BadRequest(new { error = "The end date cannot be in the future." });

        var start = new DateTimeOffset(fromDate.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var endExclusive = new DateTimeOffset(to.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var valuationMethod = await _db.InventoryCostSettings.AsNoTracking()
            .Select(setting => setting.ValuationMethod)
            .FirstOrDefaultAsync(ct) ?? "WeightedAverage";
        var items = await _db.InventoryItems.AsNoTracking()
            .Where(item => venueId == null || item.VenueId == venueId)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.InventoryCategoryId,
                item.UnitCost,
                item.CurrentQuantity
            })
            .ToListAsync(ct);
        var itemIds = items.Select(item => item.Id).ToList();
        var currentValueByItem = items.ToDictionary(
            item => item.Id,
            item => item.CurrentQuantity * (item.UnitCost ?? 0m));
        if (valuationMethod == "FIFO")
        {
            var layers = await _db.InventoryCostLayers.AsNoTracking()
                .Where(layer => itemIds.Contains(layer.InventoryItemId) && layer.RemainingQuantity > 0)
                .Select(layer => new
                {
                    layer.InventoryItemId,
                    layer.RemainingQuantity,
                    layer.OriginalQuantity,
                    layer.UnitCost,
                    layer.LandedCost
                })
                .ToListAsync(ct);
            foreach (var group in layers.GroupBy(layer => layer.InventoryItemId))
                currentValueByItem[group.Key] = group.Sum(layer => layer.RemainingQuantity *
                    (layer.UnitCost + layer.LandedCost / layer.OriginalQuantity));
        }

        var transactions = await _db.InventoryCostTransactions.AsNoTracking()
            .Where(entry => itemIds.Contains(entry.InventoryItemId))
            .Select(entry => new
            {
                entry.Id,
                entry.InventoryItemId,
                entry.SourceType,
                entry.QuantityDelta,
                entry.ValueDelta,
                entry.UnitCost,
                entry.CreatedAt
            })
            .ToListAsync(ct);
        var periodReceipts = transactions
            .Where(entry => entry.SourceType == "goods_receipt" && entry.QuantityDelta > 0 &&
                entry.CreatedAt >= start && entry.CreatedAt < endExclusive)
            .ToArray();
        var standardCosts = await _db.InventoryStandardCostHistories.AsNoTracking()
            .Where(history => itemIds.Contains(history.InventoryItemId) &&
                history.EffectiveFrom < to.AddDays(1))
            .Select(history => new
            {
                history.InventoryItemId,
                history.StandardCost,
                history.EffectiveFrom,
                history.CreatedAt
            })
            .ToListAsync(ct);
        var purchasePriceVarianceByTransaction = new Dictionary<Guid, decimal>();
        var unpricedPurchaseTransactionIds = new HashSet<Guid>();
        foreach (var receipt in periodReceipts)
        {
            var receiptDate = DateOnly.FromDateTime(receipt.CreatedAt.UtcDateTime);
            var priorStandardCost = standardCosts
                .Where(history => history.InventoryItemId == receipt.InventoryItemId &&
                    history.EffectiveFrom < receiptDate)
                .OrderByDescending(history => history.EffectiveFrom)
                .ThenByDescending(history => history.CreatedAt)
                .FirstOrDefault();
            if (priorStandardCost is null)
            {
                unpricedPurchaseTransactionIds.Add(receipt.Id);
                continue;
            }

            purchasePriceVarianceByTransaction[receipt.Id] =
                (receipt.UnitCost - priorStandardCost.StandardCost) * receipt.QuantityDelta;
        }
        var categoryNames = await _db.InventoryCategories.AsNoTracking()
            .ToDictionaryAsync(category => category.Id, category => category.Name, ct);
        var categoryRows = items.GroupBy(item => item.InventoryCategoryId)
            .Select(group =>
            {
                var ids = group.Select(item => item.Id).ToHashSet();
                var categoryTransactions = transactions.Where(entry => ids.Contains(entry.InventoryItemId)).ToList();
                var closingValue = group.Sum(item => currentValueByItem.GetValueOrDefault(item.Id)) -
                    categoryTransactions.Where(entry => entry.CreatedAt >= endExclusive).Sum(entry => entry.ValueDelta);
                var periodTransactions = categoryTransactions
                    .Where(entry => entry.CreatedAt >= start && entry.CreatedAt < endExclusive)
                    .ToList();
                var purchases = periodTransactions
                    .Where(entry => entry.SourceType == "goods_receipt")
                    .Sum(entry => entry.ValueDelta);
                var theoreticalCogs = -periodTransactions
                    .Where(entry => entry.SourceType == "pos_sale")
                    .Sum(entry => entry.ValueDelta);
                var waste = -periodTransactions
                    .Where(entry => entry.SourceType == "waste_writeoff")
                    .Sum(entry => entry.ValueDelta);
                var stocktakeAdjustments = -periodTransactions
                    .Where(entry => entry.SourceType == "stock_adjustment")
                    .Sum(entry => entry.ValueDelta);
                var categoryReceipts = periodTransactions
                    .Where(entry => entry.SourceType == "goods_receipt" && entry.QuantityDelta > 0)
                    .ToArray();
                var unpricedReceipts = categoryReceipts.Count(entry =>
                    unpricedPurchaseTransactionIds.Contains(entry.Id));
                var purchasePriceVariance = categoryReceipts.Length == 0 || unpricedReceipts > 0
                    ? (decimal?)null
                    : categoryReceipts.Sum(entry => purchasePriceVarianceByTransaction[entry.Id]);
                var periodNetChange = periodTransactions.Sum(entry => entry.ValueDelta);
                var openingValue = closingValue - periodNetChange;
                var formulaCogs = openingValue + purchases - closingValue;
                return new
                {
                    Category = group.Key is Guid categoryId && categoryNames.TryGetValue(categoryId, out var name)
                        ? name
                        : "(Uncategorized)",
                    OpeningStock = decimal.Round(openingValue, 2),
                    Purchases = decimal.Round(purchases, 2),
                    ClosingStock = decimal.Round(closingValue, 2),
                    FormulaCogs = decimal.Round(formulaCogs, 2),
                    TheoreticalPosCogs = decimal.Round(theoreticalCogs, 2),
                    WasteWriteOffs = decimal.Round(waste, 2),
                    StocktakeAdjustments = decimal.Round(stocktakeAdjustments, 2),
                    UnrecordedUsageVariance = decimal.Round(formulaCogs - theoreticalCogs - waste - stocktakeAdjustments, 2),
                    PurchasePriceVariance = purchasePriceVariance is null
                        ? (decimal?)null
                        : decimal.Round(purchasePriceVariance.Value, 2),
                    PriceVarianceUnpricedReceipts = unpricedReceipts
                };
            })
            .ToList();

        var mapping = await _db.TenantPaymentAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
        decimal? ledgerCogs = null;
        if (mapping?.CostOfGoodsSoldAccountId is Guid cogsAccountId)
        {
            ledgerCogs = await (
                    from line in _db.JournalLines.AsNoTracking()
                    join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                    where entry.Status == "Posted" &&
                        entry.JournalDate >= fromDate &&
                        entry.JournalDate <= to &&
                        line.AccountId == cogsAccountId &&
                        (venueId == null || entry.VenueId == venueId)
                    select line.Debit - line.Credit)
                .SumAsync(ct);
        }

        return Ok(new
        {
            from = fromDate,
            to,
            venueId,
            valuationMethod,
            categories = categoryRows,
            totals = new
            {
                openingStock = categoryRows.Sum(row => row.OpeningStock),
                purchases = categoryRows.Sum(row => row.Purchases),
                closingStock = categoryRows.Sum(row => row.ClosingStock),
                formulaCogs = categoryRows.Sum(row => row.FormulaCogs),
                theoreticalPosCogs = categoryRows.Sum(row => row.TheoreticalPosCogs),
                wasteWriteOffs = categoryRows.Sum(row => row.WasteWriteOffs),
                stocktakeAdjustments = categoryRows.Sum(row => row.StocktakeAdjustments),
                unrecordedUsageVariance = categoryRows.Sum(row => row.UnrecordedUsageVariance),
                purchasePriceVariance = categoryRows.Any(row => row.PriceVarianceUnpricedReceipts > 0)
                    ? (decimal?)null
                    : categoryRows.Where(row => row.PurchasePriceVariance.HasValue)
                        .Sum(row => row.PurchasePriceVariance!.Value),
                priceVarianceUnpricedReceipts = categoryRows.Sum(row => row.PriceVarianceUnpricedReceipts),
                ledgerCogs,
                varianceToLedger = ledgerCogs is null
                    ? (decimal?)null
                    : decimal.Round(categoryRows.Sum(row => row.FormulaCogs) - ledgerCogs.Value, 2)
            }
        });
    }

    [HttpGet("reports/menu-margins")]
    public async Task<IActionResult> GetMenuMarginReport([FromQuery] Guid venueId, CancellationToken ct)
    {
        var menuItems = await _db.MenuItems.AsNoTracking()
            .Where(item => item.VenueId == venueId && item.IsActive)
            .Select(item => new { item.Id, item.Name, item.Price, item.Category })
            .ToListAsync(ct);
        var popularSince = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(-28));
        var popularity = await (
                from line in _db.OrderLineItems.AsNoTracking()
                join order in _db.Orders.AsNoTracking() on line.OrderId equals order.Id
                where order.VenueId == venueId &&
                    order.OrderDate >= popularSince &&
                    order.Status != OrderStatus.Cancelled &&
                    !line.IsVoided
                group line by line.MenuItemId into sales
                select new { MenuItemId = sales.Key, QuantitySold = sales.Sum(line => line.Quantity) })
            .ToDictionaryAsync(row => row.MenuItemId, row => row.QuantitySold, ct);

        var margins = new List<(Guid Id, string Name, string? Category, decimal Price, decimal? Cost, int QuantitySold)>();
        foreach (var item in menuItems)
        {
            RecipeCostQuote? quote;
            try
            {
                quote = await _recipeCosting.CalculateMenuItemCostAsync(item.Id, DateTimeOffset.UtcNow, ct);
            }
            catch (ArgumentException exception)
            {
                return Conflict(new { error = $"Recipe costing failed for '{item.Name}': {exception.Message}" });
            }
            margins.Add((item.Id, item.Name, item.Category, item.Price, quote?.CostPerPortion,
                popularity.GetValueOrDefault(item.Id)));
        }

        var pricedMargins = margins.Where(item => item.Cost is not null).Select(item => item.Price - item.Cost!.Value)
            .OrderBy(value => value).ToArray();
        var medianMargin = pricedMargins.Length == 0 ? 0m : pricedMargins[pricedMargins.Length / 2];
        var sortedPopularity = margins.Select(item => item.QuantitySold).OrderBy(value => value).ToArray();
        var medianPopularity = sortedPopularity.Length == 0 ? 0 : sortedPopularity[sortedPopularity.Length / 2];
        var report = margins.Select(item =>
        {
            var contributionMargin = item.Cost is decimal cost ? item.Price - cost : (decimal?)null;
            var foodCostPercent = item.Price > 0 && item.Cost is decimal itemCost
                ? decimal.Round(itemCost / item.Price * 100m, 2)
                : (decimal?)null;
            var popular = item.QuantitySold > 0 && item.QuantitySold >= medianPopularity;
            var profitable = contributionMargin is not null && contributionMargin >= medianMargin;
            var engineeringClass = (popular, profitable) switch
            {
                (true, true) => "Star",
                (true, false) => "Plowhorse",
                (false, true) => "Puzzle",
                _ => "Dog"
            };
            return new
            {
                item.Id,
                item.Name,
                item.Category,
                item.Price,
                Cost = item.Cost,
                ContributionMargin = contributionMargin,
                FoodCostPercent = foodCostPercent,
                QuantitySold = item.QuantitySold,
                MenuEngineeringClass = engineeringClass
            };
        }).OrderByDescending(item => item.QuantitySold).ToList();
        return Ok(new { venueId, periodDays = 28, medianContributionMargin = medianMargin, medianPopularity, items = report });
    }

    [HttpPost("reports/menu-price-impact")]
    public async Task<IActionResult> GetMenuPriceImpact(
        [FromQuery] Guid venueId,
        [FromQuery] Guid menuItemId,
        [FromQuery] decimal proposedPrice,
        CancellationToken ct)
    {
        if (proposedPrice < 0)
            return BadRequest(new { error = "Proposed price cannot be negative." });
        var item = await _db.MenuItems.AsNoTracking()
            .FirstOrDefaultAsync(candidate => candidate.Id == menuItemId && candidate.VenueId == venueId, ct);
        if (item is null)
            return NotFound();
        RecipeCostQuote? quote;
        try
        {
            quote = await _recipeCosting.CalculateMenuItemCostAsync(menuItemId, DateTimeOffset.UtcNow, ct);
        }
        catch (ArgumentException exception)
        {
            return Conflict(new { error = exception.Message });
        }
        if (quote?.CostPerPortion is not decimal cost)
            return Conflict(new { error = "A complete recipe cost is required before a price-impact scenario." });

        var since = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(-28));
        var quantitySold = await (
                from line in _db.OrderLineItems.AsNoTracking()
                join order in _db.Orders.AsNoTracking() on line.OrderId equals order.Id
                where order.VenueId == venueId &&
                    line.MenuItemId == menuItemId &&
                    order.OrderDate >= since &&
                    order.Status != OrderStatus.Cancelled &&
                    !line.IsVoided
                select (decimal?)line.Quantity)
            .SumAsync(ct) ?? 0m;
        var currentMargin = item.Price - cost;
        var proposedMargin = proposedPrice - cost;
        var priceDelta = proposedPrice - item.Price;
        var contributionAtCurrentPrice = quantitySold * currentMargin;
        var projectedContribution = quantitySold * proposedMargin;
        return Ok(new
        {
            item.Id,
            item.Name,
            CurrentPrice = item.Price,
            ProposedPrice = proposedPrice,
            RecipeCost = cost,
            QuantitySold28Days = quantitySold,
            CurrentContributionMargin = decimal.Round(currentMargin, 2),
            ProposedContributionMargin = decimal.Round(proposedMargin, 2),
            PriceChange = decimal.Round(priceDelta, 2),
            PriceChangePercent = item.Price == 0
                ? (decimal?)null
                : decimal.Round(priceDelta / item.Price * 100m, 2),
            Current28DayContribution = decimal.Round(contributionAtCurrentPrice, 2),
            Projected28DayContribution = decimal.Round(projectedContribution, 2),
            ContributionChange = decimal.Round(projectedContribution - contributionAtCurrentPrice, 2),
            Assumption = "Projection holds quantity sold constant; demand elasticity is not estimated."
        });
    }

    [HttpPost("menu-items/{menuItemId:guid}/price-impact/apply")]
    [RequireModuleEntitlement("menu_catalog")]
    public async Task<IActionResult> ApplyMenuPriceImpact(
        Guid menuItemId,
        [FromBody] ApplyMenuPriceDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (dto.ProposedPrice < 0)
            return BadRequest(new { error = "Proposed price cannot be negative." });
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        var actorId = GetCurrentUserId();
        if (actorId is null)
            return Unauthorized();

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "menu-price-impact.apply";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, menuItemId, actionType),
            actionType,
            new { menuItemId, dto.ProposedPrice, actorId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;

        var item = await _db.MenuItems.FirstOrDefaultAsync(candidate =>
            candidate.Id == menuItemId && candidate.TenantId == tenantId, ct);
        if (item is null)
            return NotFound();
        var quote = await _recipeCosting.CalculateMenuItemCostAsync(menuItemId, DateTimeOffset.UtcNow, ct);
        if (quote?.CostPerPortion is null)
            return Conflict(new { error = "A complete recipe cost is required before applying a menu price." });

        var previousPrice = item.Price;
        item.Price = dto.ProposedPrice;
        await _channelSync.StageMenuItemChangeAsync(item, "upsert", ct);
        var response = new
        {
            item.Id,
            item.Name,
            PreviousPrice = previousPrice,
            item.Price,
            RecipeCost = quote.CostPerPortion,
            ContributionMargin = decimal.Round(item.Price - quote.CostPerPortion.Value, 2, MidpointRounding.AwayFromZero)
        };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpGet("reports/price-movement")]
    public async Task<IActionResult> GetPriceMovementAlerts(
        [FromQuery] decimal thresholdPercent = 10m,
        [FromQuery] Guid? venueId = null,
        CancellationToken ct = default)
    {
        if (thresholdPercent <= 0 || thresholdPercent > 1000)
            return BadRequest(new { error = "Threshold percent must be greater than 0 and no more than 1000." });
        var receipts = await (
                from transaction in _db.InventoryCostTransactions.AsNoTracking()
                join item in _db.InventoryItems.AsNoTracking() on transaction.InventoryItemId equals item.Id
                where transaction.SourceType == "goods_receipt" &&
                    transaction.QuantityDelta > 0 &&
                    transaction.CreatedAt >= DateTimeOffset.UtcNow.AddDays(-365) &&
                    (venueId == null || item.VenueId == venueId)
                orderby transaction.CreatedAt descending
                select new
                {
                    item.Id,
                    item.Name,
                    item.VenueId,
                    item.PreferredSupplierId,
                    transaction.UnitCost,
                    transaction.CreatedAt
                })
            .ToListAsync(ct);
        var alerts = receipts.GroupBy(receipt => receipt.Id)
            .Select(group => group.Take(2).ToArray())
            .Where(latest => latest.Length == 2 && latest[1].UnitCost > 0)
            .Select(latest =>
            {
                var previousCost = latest[1].UnitCost;
                var latestCost = latest[0].UnitCost;
                var changePercent = decimal.Round((latestCost - previousCost) / previousCost * 100m, 2);
                return new
                {
                    latest[0].Id,
                    latest[0].Name,
                    latest[0].VenueId,
                    latest[0].PreferredSupplierId,
                    PreviousUnitCost = previousCost,
                    LatestUnitCost = latestCost,
                    ChangePercent = changePercent,
                    latest[0].CreatedAt
                };
            })
            .Where(alert => Math.Abs(alert.ChangePercent) >= thresholdPercent)
            .OrderByDescending(alert => Math.Abs(alert.ChangePercent))
            .ToList();
        return Ok(new { thresholdPercent, alerts });
    }

    [HttpPut("valuation-method")]
    public async Task<IActionResult> SetValuationMethod(
        [FromBody] SetInventoryValuationMethodDto dto,
        CancellationToken ct)
    {
        if (dto.Method is not ("WeightedAverage" or "FIFO"))
            return BadRequest(new { error = "Method must be WeightedAverage or FIFO." });
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });

        var setting = await _db.InventoryCostSettings.FirstOrDefaultAsync(ct);
        if (setting is null)
        {
            setting = new InventoryCostSetting
            {
                TenantId = tenantId,
                ValuationMethod = dto.Method,
                UpdatedAt = DateTimeOffset.UtcNow
            };
            _db.InventoryCostSettings.Add(setting);
        }
        else
        {
            setting.ValuationMethod = dto.Method;
            setting.UpdatedAt = DateTimeOffset.UtcNow;
        }

        await _db.SaveChangesAsync(ct);
        return Ok(new { method = setting.ValuationMethod });
    }

    [HttpGet("items/{inventoryItemId:guid}/unit-conversions")]
    public async Task<IActionResult> GetUnitConversions(Guid inventoryItemId, CancellationToken ct)
    {
        var item = await _db.InventoryItems.AsNoTracking()
            .FirstOrDefaultAsync(candidate => candidate.Id == inventoryItemId, ct);
        if (item is null)
            return NotFound();

        var conversions = await _db.InventoryItemUnitConversions.AsNoTracking()
            .Where(conversion => conversion.InventoryItemId == inventoryItemId)
            .OrderBy(conversion => conversion.UnitCode)
            .ToListAsync(ct);
        return Ok(new
        {
            item.BaseUnitCode,
            Conversions = conversions.Select(conversion => new InventoryUnitConversionDto(
                conversion.UnitCode,
                conversion.Dimension,
                conversion.BaseUnitsPerUnit))
        });
    }

    [HttpPut("items/{inventoryItemId:guid}/unit-conversions")]
    public async Task<IActionResult> UpsertUnitConversions(
        Guid inventoryItemId,
        [FromBody] UpsertInventoryUnitConversionsDto dto,
        CancellationToken ct)
    {
        var item = await _db.InventoryItems.FirstOrDefaultAsync(candidate => candidate.Id == inventoryItemId, ct);
        if (item is null)
            return NotFound();
        if (dto.Conversions.Count > 100)
            return BadRequest(new { error = "At most 100 conversions can be submitted at once." });

        var baseUnit = InventoryCostingMath.GetStandardUnit(item.BaseUnitCode);
        var normalized = new List<InventoryUnitConversionDto>();
        foreach (var conversion in dto.Conversions)
        {
            var unitCode = conversion.UnitCode.Trim();
            if (unitCode.Length is < 1 or > 40 ||
                !Enum.TryParse<UnitDimension>(conversion.Dimension, true, out var dimension))
                return BadRequest(new { error = "Unit code or dimension is invalid." });

            var measureUnit = new MeasureUnit(unitCode, dimension, conversion.BaseUnitsPerUnit);
            try
            {
                InventoryCostingMath.ValidateConversion(measureUnit);
            }
            catch (ArgumentOutOfRangeException exception)
            {
                return BadRequest(new { error = exception.Message });
            }
            catch (ArgumentException exception)
            {
                return BadRequest(new { error = exception.Message });
            }

            if (dimension != baseUnit.Dimension)
                return BadRequest(new { error = $"Unit '{unitCode}' must have the {baseUnit.Dimension} dimension for this item." });
            if (string.Equals(unitCode, item.BaseUnitCode, StringComparison.OrdinalIgnoreCase))
                return BadRequest(new { error = "The base unit does not need a conversion entry." });

            try
            {
                var standardUnit = InventoryCostingMath.GetStandardUnit(unitCode);
                var expectedFactor = standardUnit.BaseUnitsPerUnit / baseUnit.BaseUnitsPerUnit;
                if (standardUnit.Dimension != baseUnit.Dimension ||
                    Math.Abs(expectedFactor - conversion.BaseUnitsPerUnit) > 0.000001m)
                    return BadRequest(new { error = $"Standard unit '{unitCode}' must use conversion factor {expectedFactor}." });
            }
            catch (ArgumentException)
            {
                // Custom units are valid only when explicitly mapped to the item's base dimension.
            }

            normalized.Add(conversion with { UnitCode = unitCode, Dimension = dimension.ToString() });
        }

        if (normalized.Select(conversion => conversion.UnitCode).Distinct(StringComparer.OrdinalIgnoreCase).Count()
            != normalized.Count)
            return BadRequest(new { error = "Unit codes must be unique for an inventory item." });

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var existing = await _db.InventoryItemUnitConversions
            .Where(conversion => conversion.InventoryItemId == inventoryItemId)
            .ToListAsync(ct);
        foreach (var conversion in normalized)
        {
            var current = existing.FirstOrDefault(candidate =>
                string.Equals(candidate.UnitCode, conversion.UnitCode, StringComparison.OrdinalIgnoreCase));
            if (current is not null &&
                current.Dimension == conversion.Dimension &&
                current.BaseUnitsPerUnit == conversion.BaseUnitsPerUnit)
                continue;

            if (current is null)
            {
                current = new InventoryItemUnitConversion
                {
                    Id = Guid.NewGuid(),
                    TenantId = item.TenantId,
                    InventoryItemId = item.Id,
                    UnitCode = conversion.UnitCode,
                    Dimension = conversion.Dimension,
                    BaseUnitsPerUnit = conversion.BaseUnitsPerUnit,
                    CreatedAt = DateTimeOffset.UtcNow
                };
                _db.InventoryItemUnitConversions.Add(current);
            }
            else
            {
                current.Dimension = conversion.Dimension;
                current.BaseUnitsPerUnit = conversion.BaseUnitsPerUnit;
            }

            _db.InventoryItemUnitConversionHistories.Add(new InventoryItemUnitConversionHistory
            {
                Id = Guid.NewGuid(),
                TenantId = item.TenantId,
                InventoryItemId = item.Id,
                UnitCode = conversion.UnitCode,
                Dimension = conversion.Dimension,
                BaseUnitsPerUnit = conversion.BaseUnitsPerUnit,
                EffectiveAt = DateTimeOffset.UtcNow,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }

        await _db.SaveChangesAsync(ct);
        await _recipeCosting.RecordActiveMenuCostHistoryAsync(DateTimeOffset.UtcNow, ct);
        await transaction.CommitAsync(ct);
        return Ok();
    }

    [HttpPost("prep-items")]
    public async Task<IActionResult> CreatePrepItem([FromBody] CreatePrepItemDto dto, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (string.IsNullOrWhiteSpace(dto.Name) || dto.Name.Trim().Length > 200)
            return BadRequest(new { error = "Prep item name is required and must be at most 200 characters." });
        try
        {
            InventoryCostingMath.GetStandardUnit(dto.OutputUnitCode);
        }
        catch (ArgumentException exception)
        {
            return BadRequest(new { error = exception.Message });
        }
        if (!await _db.Venues.AnyAsync(venue => venue.Id == dto.VenueId, ct))
            return NotFound(new { error = "Venue not found." });

        var prepItem = new PrepItem
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = dto.VenueId,
            Name = dto.Name.Trim(),
            OutputUnitCode = dto.OutputUnitCode,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.PrepItems.Add(prepItem);
        await _db.SaveChangesAsync(ct);
        return CreatedAtAction(nameof(GetRecipeVersions), new { prepItemId = prepItem.Id }, new { id = prepItem.Id });
    }

    [HttpGet("prep-items")]
    public async Task<IActionResult> GetPrepItems([FromQuery] Guid venueId, CancellationToken ct)
    {
        if (venueId == Guid.Empty || _tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "A venue is required." });
        var prepItems = await _db.PrepItems.AsNoTracking()
            .Where(item => item.TenantId == tenantId && item.VenueId == venueId && item.IsActive)
            .OrderBy(item => item.Name)
            .Select(item => new { item.Id, item.VenueId, item.Name, item.OutputUnitCode })
            .ToListAsync(ct);
        return Ok(prepItems);
    }

    [HttpPost("recipes")]
    public async Task<IActionResult> CreateRecipeVersion(
        [FromBody] CreateRecipeVersionDto dto,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if ((dto.MenuItemId is null) == (dto.PrepItemId is null))
            return BadRequest(new { error = "Exactly one menu item or prep item must own the recipe." });
        if (dto.YieldQuantity <= 0 || dto.PortionQuantity <= 0 || dto.Ingredients.Count > 500)
            return BadRequest(new { error = "Recipe yield and portion must be positive, with no more than 500 ingredients." });
        if (dto.Ingredients.Any(ingredient =>
                ingredient.Quantity <= 0 ||
                ingredient.YieldFactor is <= 0 or > 1 ||
                ingredient.TrimFactor is <= 0 or > 1 ||
                (ingredient.InventoryItemId is null) == (ingredient.PrepItemId is null)))
            return BadRequest(new { error = "Recipe ingredient quantities, factors, or references are invalid." });

        var venueId = dto.MenuItemId is Guid menuItemId
            ? await _db.MenuItems.Where(item => item.Id == menuItemId).Select(item => (Guid?)item.VenueId).FirstOrDefaultAsync(ct)
            : await _db.PrepItems.Where(item => item.Id == dto.PrepItemId).Select(item => (Guid?)item.VenueId).FirstOrDefaultAsync(ct);
        if (venueId is null)
            return NotFound(new { error = "Recipe owner was not found." });

        var inventoryIds = dto.Ingredients.Where(ingredient => ingredient.InventoryItemId.HasValue)
            .Select(ingredient => ingredient.InventoryItemId!.Value).Distinct().ToList();
        var prepIds = dto.Ingredients.Where(ingredient => ingredient.PrepItemId.HasValue)
            .Select(ingredient => ingredient.PrepItemId!.Value).Distinct().ToList();
        var inventoryItems = await _db.InventoryItems.Where(item => inventoryIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        var prepItems = await _db.PrepItems.Where(item => prepIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        if (inventoryItems.Count != inventoryIds.Count || prepItems.Count != prepIds.Count)
            return BadRequest(new { error = "Every recipe ingredient must exist in this tenant." });

        foreach (var ingredient in dto.Ingredients)
        {
            try
            {
                if (ingredient.InventoryItemId is Guid inventoryItemId)
                {
                    var item = inventoryItems[inventoryItemId];
                    if (item.VenueId != venueId)
                        return BadRequest(new { error = $"Inventory item '{item.Name}' belongs to another venue." });
                    await ValidateInventoryUnitAsync(item, ingredient.UnitCode, ct);
                }
                else if (ingredient.PrepItemId is Guid prepItemId)
                {
                    var prepItem = prepItems[prepItemId];
                    if (prepItem.VenueId != venueId)
                        return BadRequest(new { error = $"Prep item '{prepItem.Name}' belongs to another venue." });
                    var from = InventoryCostingMath.GetStandardUnit(ingredient.UnitCode);
                    var to = InventoryCostingMath.GetStandardUnit(prepItem.OutputUnitCode);
                    if (from.Dimension != to.Dimension)
                        return BadRequest(new { error = $"Unit '{ingredient.UnitCode}' is incompatible with prep item '{prepItem.Name}'." });
                }
            }
            catch (ArgumentException exception)
            {
                return BadRequest(new { error = exception.Message });
            }
        }

        if (dto.PrepItemId is Guid ownerPrepId &&
            await WouldCreatePrepCycleAsync(ownerPrepId, prepIds, dto.EffectiveFrom, ct))
            return BadRequest(new { error = "Recipe contains a circular sub-recipe reference." });

        var latestVersion = await _db.RecipeVersions
            .Where(version => dto.MenuItemId.HasValue
                ? version.MenuItemId == dto.MenuItemId
                : version.PrepItemId == dto.PrepItemId)
            .OrderByDescending(version => version.VersionNumber)
            .FirstOrDefaultAsync(ct);
        if (latestVersion is not null && dto.EffectiveFrom <= latestVersion.EffectiveFrom)
            return Conflict(new { error = "A new recipe version must have a later effective date than existing versions." });

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        if (latestVersion is not null && latestVersion.EffectiveTo is null)
            latestVersion.EffectiveTo = dto.EffectiveFrom;

        var version = new RecipeVersion
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            MenuItemId = dto.MenuItemId,
            PrepItemId = dto.PrepItemId,
            VersionNumber = (latestVersion?.VersionNumber ?? 0) + 1,
            EffectiveFrom = dto.EffectiveFrom,
            YieldQuantity = dto.YieldQuantity,
            PortionQuantity = dto.PortionQuantity,
            Allergens = (dto.Allergens ?? Array.Empty<string>())
                .Select(allergen => allergen.Trim())
                .Where(allergen => allergen.Length > 0)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToArray(),
            IsPublished = true,
            CreatedAt = DateTimeOffset.UtcNow
        };
        foreach (var ingredient in dto.Ingredients)
        {
            version.Ingredients.Add(new RecipeIngredient
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                RecipeVersionId = version.Id,
                InventoryItemId = ingredient.InventoryItemId,
                PrepItemId = ingredient.PrepItemId,
                Quantity = ingredient.Quantity,
                UnitCode = ingredient.UnitCode.Trim(),
                YieldFactor = ingredient.YieldFactor,
                TrimFactor = ingredient.TrimFactor,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }
        _db.RecipeVersions.Add(version);
        await _db.SaveChangesAsync(ct);
        await _recipeCosting.RecordActiveMenuCostHistoryAsync(dto.EffectiveFrom, ct);
        await transaction.CommitAsync(ct);
        return CreatedAtAction(nameof(GetRecipeVersions), new
        {
            menuItemId = version.MenuItemId,
            prepItemId = version.PrepItemId
        }, new { id = version.Id, version = version.VersionNumber });
    }

    [HttpGet("recipes")]
    public async Task<IActionResult> GetRecipeVersions(
        [FromQuery] Guid? menuItemId,
        [FromQuery] Guid? prepItemId,
        CancellationToken ct)
    {
        if ((menuItemId is null) == (prepItemId is null))
            return BadRequest(new { error = "Specify exactly one menuItemId or prepItemId." });
        var query = _db.RecipeVersions.AsNoTracking().Include(version => version.Ingredients)
            .AsQueryable();
        query = menuItemId is Guid menuId
            ? query.Where(version => version.MenuItemId == menuId)
            : query.Where(version => version.PrepItemId == prepItemId);
        var versions = await query.OrderByDescending(version => version.VersionNumber).ToListAsync(ct);
        return Ok(versions);
    }

    [HttpGet("menu-items/{menuItemId:guid}/cost-history")]
    public async Task<IActionResult> GetRecipeCostHistory(Guid menuItemId, CancellationToken ct)
    {
        var versionIds = _db.RecipeVersions.Where(version => version.MenuItemId == menuItemId)
            .Select(version => version.Id);
        var history = await _db.RecipeCostHistories.AsNoTracking()
            .Where(entry => versionIds.Contains(entry.RecipeVersionId))
            .OrderByDescending(entry => entry.EffectiveAt)
            .ToListAsync(ct);
        return Ok(history);
    }

    [HttpPost("menu-items/{menuItemId:guid}/recalculate-cost")]
    public async Task<IActionResult> RecalculateMenuItemCost(Guid menuItemId, CancellationToken ct)
    {
        var now = DateTimeOffset.UtcNow;
        RecipeCostQuote? quote;
        try
        {
            quote = await _recipeCosting.CalculateMenuItemCostAsync(menuItemId, now, ct);
        }
        catch (ArgumentException exception)
        {
            return Conflict(new { error = exception.Message });
        }
        if (quote is null)
            return NotFound();
        if (quote.CostPerPortion is null)
            return Conflict(new { error = "Recipe cost is incomplete because one or more ingredients have no usable cost." });

        var recorded = await _recipeCosting.RecordCostHistoryAsync(quote, now, ct);
        return Ok(new { quote.RecipeVersionId, quote.VersionNumber, quote.CostPerPortion, recorded });
    }

    [HttpPost("waste")]
    public async Task<IActionResult> CreateWaste(
        [FromBody] CreateInventoryWasteDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (dto.LocationId == Guid.Empty || string.IsNullOrWhiteSpace(dto.ReasonCode) ||
            dto.Lines.Count == 0 || dto.Lines.Any(line => line.InventoryItemId == Guid.Empty || line.Quantity <= 0))
            return BadRequest(new { error = "A location, reason code, and positive item quantities are required." });
        if (dto.Lines.GroupBy(line => line.InventoryItemId).Any(group => group.Count() > 1))
            return BadRequest(new { error = "Each inventory item may appear only once in a waste document." });

        var location = await _db.InventoryLocations.AsNoTracking()
            .Where(candidate => candidate.Id == dto.LocationId && candidate.IsActive)
            .Select(candidate => new { candidate.Id, candidate.VenueId })
            .FirstOrDefaultAsync(ct);
        if (location is null)
            return NotFound(new { error = "Active inventory location not found." });

        var itemIds = dto.Lines.Select(line => line.InventoryItemId).ToList();
        var items = await _db.InventoryItems.AsNoTracking()
            .Where(item => itemIds.Contains(item.Id) && item.VenueId == location.VenueId)
            .Select(item => item.Id)
            .ToListAsync(ct);
        if (items.Count != itemIds.Count)
            return BadRequest(new { error = "All waste items must belong to the location's venue." });

        foreach (var line in dto.Lines.Where(line => line.LotId.HasValue))
        {
            var lotMatches = await _db.InventoryLots.AsNoTracking().AnyAsync(lot =>
                lot.Id == line.LotId &&
                lot.InventoryItemId == line.InventoryItemId &&
                lot.LocationId == dto.LocationId, ct);
            if (!lotMatches)
                return BadRequest(new { error = "Each selected lot must match its item and location." });
        }

        var userId = GetCurrentUserId();
        if (userId is null)
            return Unauthorized();
        if (idempotencyKey is not Guid wasteRequestKey || wasteRequestKey == Guid.Empty)
            return BadRequest(new { error = "An idempotency key is required." });
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "waste.create";
        var action = await _idempotency.BeginAsync(
            wasteRequestKey,
            actionType,
            new { dto.LocationId, dto.ReasonCode, dto.Notes, dto.PhotoUrl, Lines = dto.Lines.OrderBy(line => line.InventoryItemId).ToArray(), userId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var document = new InventoryWasteDocument
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = location.VenueId,
            LocationId = location.Id,
            ReasonCode = dto.ReasonCode.Trim(),
            Notes = dto.Notes?.Trim(),
            PhotoUrl = dto.PhotoUrl?.Trim(),
            CreatedByUserId = userId,
            CreatedAt = DateTimeOffset.UtcNow,
            Lines = dto.Lines.Select(line => new InventoryWasteLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InventoryItemId = line.InventoryItemId,
                LotId = line.LotId,
                Quantity = line.Quantity
            }).ToList()
        };
        _db.InventoryWasteDocuments.Add(document);
        var response = new { document.Id, document.Status, document.VenueId, document.LocationId };
        await _idempotency.CompleteAsync(action, StatusCodes.Status201Created, response, ct);
        await transaction.CommitAsync(ct);
        return CreatedAtAction(nameof(GetWaste), new { wasteId = document.Id }, response);
    }

    [HttpGet("waste/{wasteId:guid}")]
    public async Task<IActionResult> GetWaste(Guid wasteId, CancellationToken ct)
    {
        var document = await _db.InventoryWasteDocuments.AsNoTracking()
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == wasteId, ct);
        return document is null ? NotFound() : Ok(document);
    }

    [HttpGet("waste")]
    public async Task<IActionResult> ListWaste([FromQuery] Guid venueId, CancellationToken ct)
    {
        if (venueId == Guid.Empty || _tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "A venue is required." });
        var documents = await _db.InventoryWasteDocuments.AsNoTracking()
            .Include(document => document.Lines)
            .Where(document => document.TenantId == tenantId && document.VenueId == venueId)
            .OrderByDescending(document => document.CreatedAt)
            .ToListAsync(ct);
        return Ok(documents);
    }
    [HttpPost("waste/{wasteId:guid}/submit")]
    public async Task<IActionResult> SubmitWaste(
        Guid wasteId,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        var actorId = GetCurrentUserId();
        if (actorId is null)
            return Unauthorized();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "waste.submit";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, wasteId, actionType),
            actionType,
            new { wasteId, actorId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;

        var document = await _db.InventoryWasteDocuments.FirstOrDefaultAsync(candidate => candidate.Id == wasteId, ct);
        if (document is null)
            return NotFound();
        if (document.Status != "Draft")
            return Conflict(new { error = $"Waste document is already '{document.Status}'." });
        document.Status = "PendingApproval";
        var response = new { document.Id, document.Status };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpPost("waste/{wasteId:guid}/approve")]
    public async Task<IActionResult> ApproveWaste(
        Guid wasteId,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        [FromQuery] Guid? proposalId = null,
        CancellationToken ct = default)
    {
        var approverId = GetCurrentUserId();
        if (approverId is null)
            return Unauthorized();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "waste.approve";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, wasteId, actionType),
            actionType,
            new { wasteId, approverId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var document = await _db.InventoryWasteDocuments
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == wasteId, ct);
        if (document is null)
            return NotFound();
        if (document.Status != "PendingApproval")
            return Conflict(new { error = $"Waste document is '{document.Status}', not pending approval." });
        if (document.CreatedByUserId == approverId)
            return Conflict(new { error = "The requester cannot approve their own waste document." });
        if (proposalId is not Guid validProposalId)
            return Conflict(new { error = "A proposal ID is required to approve a stock write-off." });
        if (_automations is not null)
        {
            var gate = await _automations.ValidateHumanApprovalGateAsync(
                validProposalId, approverId.Value, "StockWriteOff", document.VenueId, 0m, null, ct);
            if (!gate.Success)
                return Conflict(new { error = gate.Error });
        }

        var mapping = await _db.TenantPaymentAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (mapping?.InventoryAssetAccountId is not Guid inventoryAccountId ||
            mapping.CostOfGoodsSoldAccountId is not Guid cogsAccountId)
            return Conflict(new { error = "Configure both inventory asset and COGS accounts before approving waste." });

        foreach (var line in document.Lines)
        {
            var result = await _inventory.AdjustAsync(
                line.InventoryItemId,
                StockMovementType.Wasted,
                -line.Quantity,
                $"Waste {document.ReasonCode}: {document.Notes}",
                ct,
                document.LocationId,
                document.Id,
                line.LotId);
            if (!result.Success)
                return Conflict(new { error = result.Error });
        }

        var costRows = await _db.InventoryCostTransactions
            .Where(entry => entry.SourceType == "waste_writeoff" && entry.SourceId == document.Id)
            .ToListAsync(ct);
        if (document.Lines.Any(line => !costRows.Any(entry => entry.InventoryItemId == line.InventoryItemId)))
            return Conflict(new { error = "A waste line has no usable inventory cost; establish item costs before write-off." });
        var totalValue = decimal.Round(-costRows.Sum(entry => entry.ValueDelta), 4, MidpointRounding.AwayFromZero);
        foreach (var line in document.Lines)
        {
            var lineRows = costRows.Where(entry => entry.InventoryItemId == line.InventoryItemId).ToList();
            var value = -lineRows.Sum(entry => entry.ValueDelta);
            line.UnitCost = decimal.Round(value / line.Quantity, 4, MidpointRounding.AwayFromZero);
        }

        if (totalValue > 0)
        {
            var draft = await _postingService.CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    document.Id,
                    DateOnly.FromDateTime(DateTime.UtcNow),
                    document.VenueId,
                    $"Inventory waste write-off: {document.ReasonCode}",
                    [
                        new JournalLineRequest(cogsAccountId, totalValue, 0m, "Inventory waste expense"),
                        new JournalLineRequest(inventoryAccountId, 0m, totalValue, "Inventory written off")
                    ],
                    document.Id,
                    "inventory_waste"),
                ct);
            if (!draft.Success || draft.Id is not Guid draftId)
                return Conflict(new { error = draft.Error ?? "Could not create the waste write-off journal." });
            var posted = await _postingService.PostJournalAsync(draftId, ct);
            if (!posted.Success || posted.Id is not Guid journalId)
                return Conflict(new { error = posted.Error ?? "Could not post the waste write-off journal." });
            document.JournalEntryId = journalId;
        }

        document.Status = "Posted";
        document.ApprovedByUserId = approverId;
        document.ApprovedAt = DateTimeOffset.UtcNow;
        var response = new { document.Id, document.Status, document.JournalEntryId, totalValue };
        if (_automations is not null)
        {
            await _automations.ExecuteApprovedProposalAsync(
                validProposalId,
                approverId.Value,
                new ExecuteErpProposalRequest(
                    "InventoryWasteDocument", document.Id,
                    document.JournalEntryId, null,
                    JsonSerializer.Serialize(response)),
                ct);
        }
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpPost("waste/{wasteId:guid}/reject")]
    public async Task<IActionResult> RejectWaste(
        Guid wasteId,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        var approverId = GetCurrentUserId();
        if (approverId is null)
            return Unauthorized();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "waste.reject";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, wasteId, actionType),
            actionType,
            new { wasteId, approverId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var document = await _db.InventoryWasteDocuments.FirstOrDefaultAsync(candidate => candidate.Id == wasteId, ct);
        if (document is null)
            return NotFound();
        if (document.Status != "PendingApproval")
            return Conflict(new { error = $"Waste document is '{document.Status}', not pending approval." });
        document.Status = "Rejected";
        document.ApprovedByUserId = approverId;
        document.ApprovedAt = DateTimeOffset.UtcNow;
        var response = new { document.Id, document.Status };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpPost("waste/{wasteId:guid}/reverse")]
    public async Task<IActionResult> ReverseWaste(
        Guid wasteId,
        [FromBody] ReverseInventoryDocumentDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (idempotencyKey is not Guid requestKey || requestKey == Guid.Empty)
            return BadRequest(new { error = "An idempotency key is required." });
        if (string.IsNullOrWhiteSpace(dto.Reason) || dto.Reason.Trim().Length > 500)
            return BadRequest(new { error = "A reversal reason of at most 500 characters is required." });
        var actorId = GetCurrentUserId();
        if (actorId is null)
            return Unauthorized();
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "waste.reverse";
        var action = await _idempotency.BeginAsync(
            requestKey,
            actionType,
            new { wasteId, reason = dto.Reason.Trim(), actorId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;

        var document = await _db.InventoryWasteDocuments
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == wasteId && candidate.TenantId == tenantId, ct);
        if (document is null)
            return NotFound();
        if (document.Status != "Posted")
            return Conflict(new { error = $"Only posted waste documents can be reversed; current status is '{document.Status}'." });
        if (document.CreatedByUserId == actorId || document.ApprovedByUserId == actorId)
            return Conflict(new { error = "The original requester or approver cannot reverse this waste document." });
        if (document.Lines.Any(line => line.UnitCost is null))
            return Conflict(new { error = "Every posted waste line must have a recorded cost before reversal." });

        Guid? reversalJournalEntryId = null;
        if (document.JournalEntryId is Guid originalJournalId)
        {
            var journalReversal = await _postingService.ReverseJournalAsync(
                originalJournalId,
                requestKey,
                null,
                dto.Reason.Trim(),
                ct);
            if (!journalReversal.Success || journalReversal.Id is not Guid journalId)
                return Conflict(new { error = journalReversal.Error ?? "Could not reverse the waste journal." });
            reversalJournalEntryId = journalId;
        }

        var reversalId = Guid.NewGuid();
        var lines = document.Lines.Select(line => new
        {
            line.Id,
            line.InventoryItemId,
            line.LotId,
            line.Quantity,
            UnitCost = line.UnitCost!.Value,
            Value = decimal.Round(line.Quantity * line.UnitCost.Value, 4, MidpointRounding.AwayFromZero)
        }).ToArray();
        _db.InventoryWasteReversals.Add(new InventoryWasteReversal
        {
            Id = reversalId,
            TenantId = tenantId,
            WasteDocumentId = document.Id,
            ActorUserId = actorId.Value,
            Reason = dto.Reason.Trim(),
            IdempotencyKey = requestKey,
            ReversalJournalEntryId = reversalJournalEntryId,
            LinesJson = JsonSerializer.Serialize(lines),
            CreatedAt = DateTimeOffset.UtcNow
        });
        document.Status = "Reversed";
        await _db.SaveChangesAsync(ct);

        foreach (var line in document.Lines)
        {
            var restored = await _inventory.RestoreAtCostAsync(
                line.InventoryItemId,
                document.LocationId,
                line.Quantity,
                line.UnitCost!.Value,
                "inventory_waste_reversal",
                reversalId,
                reversalJournalEntryId,
                line.LotId,
                $"Reversal of waste {document.Id}: {dto.Reason.Trim()}",
                ct);
            if (!restored.Success)
                return Conflict(new { error = restored.Error });
        }

        var response = new
        {
            reversalId,
            wasteDocumentId = document.Id,
            status = document.Status,
            reversalJournalEntryId
        };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    private Guid? GetCurrentUserId() =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var userId) ? userId : null;

    private Guid ResolveIdempotencyKey(Guid? key, Guid entityId, string action) =>
        key is Guid requestedKey && requestedKey != Guid.Empty
            ? requestedKey
            : new Guid(SHA256.HashData(Encoding.UTF8.GetBytes(
                $"{_tenantContext.TenantId:N}:{action}:{entityId:N}"))[..16]);

    private IActionResult? ReplayOrConflict(InventoryActionStart action)
    {
        if (action.Error is not null)
            return Conflict(new { error = action.Error });
        return action.Replay is InventoryActionReplay replay
            ? new ContentResult
            {
                StatusCode = replay.StatusCode,
                ContentType = "application/json",
                Content = replay.ResponseJson
            }
            : null;
    }

    [HttpPost("transfers")]
    public async Task<IActionResult> CreateTransfer(
        [FromBody] CreateInventoryTransferDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (dto.SourceLocationId == dto.DestinationLocationId ||
            dto.Lines.Count == 0 ||
            dto.Lines.Any(line => line.InventoryItemId == Guid.Empty || line.Quantity <= 0))
            return BadRequest(new { error = "Choose two different locations and positive transfer quantities." });
        var source = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.Id == dto.SourceLocationId && location.IsActive)
            .Select(location => new { location.Id, location.VenueId })
            .FirstOrDefaultAsync(ct);
        var destination = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.Id == dto.DestinationLocationId && location.IsActive)
            .Select(location => new { location.Id, location.VenueId })
            .FirstOrDefaultAsync(ct);
        if (source is null || destination is null)
            return NotFound(new { error = "Source or destination location was not found." });

        var itemIds = dto.Lines.Select(line => line.InventoryItemId).Distinct().ToList();
        var itemsExist = await _db.InventoryItems.AsNoTracking()
            .Where(item => itemIds.Contains(item.Id) && item.VenueId == source.VenueId)
            .Select(item => item.Id)
            .CountAsync(ct);
        if (itemsExist != itemIds.Count)
            return BadRequest(new { error = "Transfer items must belong to the source venue." });

        var requesterId = GetCurrentUserId();
        if (requesterId is null)
            return Unauthorized();
        if (idempotencyKey is not Guid transferRequestKey || transferRequestKey == Guid.Empty)
            return BadRequest(new { error = "An idempotency key is required." });
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "transfer.create";
        var action = await _idempotency.BeginAsync(
            transferRequestKey,
            actionType,
            new
            {
                dto.SourceLocationId,
                dto.DestinationLocationId,
                dto.Notes,
                Lines = dto.Lines.OrderBy(line => line.InventoryItemId).ToArray(),
                requesterId
            },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var transfer = new InventoryTransfer
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            SourceLocationId = source.Id,
            DestinationLocationId = destination.Id,
            Status = "Requested",
            RequestedByUserId = requesterId,
            RequestedAt = DateTimeOffset.UtcNow,
            Notes = dto.Notes?.Trim(),
            Lines = dto.Lines.Select(line => new InventoryTransferLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                InventoryItemId = line.InventoryItemId,
                LotId = line.LotId,
                RequestedQuantity = line.Quantity
            }).ToList()
        };
        _db.InventoryTransfers.Add(transfer);
        var response = new { transfer.Id, transfer.Status };
        await _idempotency.CompleteAsync(action, StatusCodes.Status201Created, response, ct);
        await transaction.CommitAsync(ct);
        return CreatedAtAction(nameof(ListTransfers), new { venueId = source.VenueId }, response);
    }

    [HttpGet("transfers")]
    public async Task<IActionResult> ListTransfers([FromQuery] Guid? venueId, CancellationToken ct)
    {
        var sourceIds = venueId is Guid venue
            ? await _db.InventoryLocations.AsNoTracking()
                .Where(location => location.VenueId == venue)
                .Select(location => location.Id)
                .ToListAsync(ct)
            : new List<Guid>();
        var transfers = await _db.InventoryTransfers.AsNoTracking()
            .Include(transfer => transfer.Lines)
            .Where(transfer => venueId == null || sourceIds.Contains(transfer.SourceLocationId)
                || _db.InventoryLocations.Any(location => location.Id == transfer.DestinationLocationId
                    && location.VenueId == venueId))
            .OrderByDescending(transfer => transfer.RequestedAt)
            .ToListAsync(ct);
        return Ok(transfers);
    }

    [HttpGet("reports/transfers")]
    public async Task<IActionResult> GetTransferReport(
        [FromQuery] DateOnly from,
        [FromQuery] DateOnly to,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        if (to > DateOnly.FromDateTime(DateTime.UtcNow))
            return BadRequest(new { error = "The end date cannot be in the future." });
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });

        var start = new DateTimeOffset(from.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var endExclusive = new DateTimeOffset(to.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var transfers = await _db.InventoryTransfers.AsNoTracking()
            .Include(transfer => transfer.Lines)
            .Where(transfer => transfer.TenantId == tenantId &&
                transfer.RequestedAt >= start &&
                transfer.RequestedAt < endExclusive &&
                (venueId == null ||
                    _db.InventoryLocations.Any(location =>
                        location.Id == transfer.SourceLocationId && location.VenueId == venueId) ||
                    _db.InventoryLocations.Any(location =>
                        location.Id == transfer.DestinationLocationId && location.VenueId == venueId)))
            .OrderByDescending(transfer => transfer.RequestedAt)
            .ToListAsync(ct);

        var locationIds = transfers
            .SelectMany(transfer => new[] { transfer.SourceLocationId, transfer.DestinationLocationId })
            .Distinct()
            .ToList();
        var locations = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.TenantId == tenantId && locationIds.Contains(location.Id))
            .Select(location => new { location.Id, location.Name })
            .ToDictionaryAsync(location => location.Id, ct);
        var rows = transfers.Select(transfer =>
        {
            var requested = transfer.Lines.Sum(line => line.RequestedQuantity);
            var dispatched = transfer.Lines.Sum(line => line.DispatchedQuantity ?? 0m);
            var received = transfer.Lines.Sum(line => line.ReceivedQuantity ?? 0m);
            var receivedValue = transfer.Lines.Sum(line =>
                decimal.Round((line.ReceivedQuantity ?? 0m) * (line.UnitCost ?? 0m), 4, MidpointRounding.AwayFromZero));
            return new
            {
                transfer.Id,
                transfer.Status,
                transfer.RequestedAt,
                SourceLocationId = transfer.SourceLocationId,
                SourceLocation = locations.GetValueOrDefault(transfer.SourceLocationId)?.Name,
                DestinationLocationId = transfer.DestinationLocationId,
                DestinationLocation = locations.GetValueOrDefault(transfer.DestinationLocationId)?.Name,
                RequestedQuantity = requested,
                DispatchedQuantity = dispatched,
                ReceivedQuantity = received,
                VarianceQuantity = dispatched - received,
                ReceivedValue = decimal.Round(receivedValue, 2, MidpointRounding.AwayFromZero),
                LineCount = transfer.Lines.Count
            };
        }).ToList();

        return Ok(new
        {
            from,
            to,
            venueId,
            transfers = rows,
            totals = new
            {
                transferCount = rows.Count,
                requestedQuantity = rows.Sum(row => row.RequestedQuantity),
                dispatchedQuantity = rows.Sum(row => row.DispatchedQuantity),
                receivedQuantity = rows.Sum(row => row.ReceivedQuantity),
                varianceQuantity = rows.Sum(row => row.VarianceQuantity),
                receivedValue = decimal.Round(rows.Sum(row => row.ReceivedValue), 2, MidpointRounding.AwayFromZero)
            }
        });
    }

    [HttpGet("reports/purchasing")]
    public async Task<IActionResult> GetPurchasingReport(
        [FromQuery] DateOnly from,
        [FromQuery] DateOnly to,
        [FromQuery] Guid? venueId,
        [FromQuery] string? status,
        CancellationToken ct)
    {
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        if (to > DateOnly.FromDateTime(DateTime.UtcNow))
            return BadRequest(new { error = "The end date cannot be in the future." });
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });

        var start = new DateTimeOffset(from.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var endExclusive = new DateTimeOffset(to.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var requisitions = await _db.ProcurementRequisitions.AsNoTracking()
            .Include(requisition => requisition.Lines)
            .Where(requisition => requisition.TenantId == tenantId &&
                requisition.CreatedAt >= start &&
                requisition.CreatedAt < endExclusive &&
                (venueId == null || requisition.VenueId == venueId) &&
                (status == null || requisition.Status == status))
            .OrderByDescending(requisition => requisition.CreatedAt)
            .ToListAsync(ct);
        var rows = requisitions.Select(requisition => new
        {
            requisition.Id,
            requisition.VenueId,
            requisition.Title,
            requisition.Status,
            requisition.CurrencyCode,
            requisition.EstimatedTotal,
            requisition.CreatedAt,
            lineCount = requisition.Lines.Count,
            lines = requisition.Lines.Select(line => new
            {
                line.InventoryItemId,
                line.PreferredSupplierId,
                line.Description,
                line.Quantity,
                line.Unit,
                line.EstimatedUnitCost,
                line.EstimatedLineTotal
            })
        }).ToList();

        return Ok(new
        {
            from,
            to,
            venueId,
            status,
            requisitions = rows,
            totals = new
            {
                requisitionCount = rows.Count,
                draftCount = rows.Count(row => row.Status == "Draft"),
                estimatedTotal = decimal.Round(rows.Sum(row => row.EstimatedTotal), 2, MidpointRounding.AwayFromZero),
                lineCount = rows.Sum(row => row.lineCount)
            }
        });
    }

    [HttpPost("transfers/{transferId:guid}/dispatch")]
    public async Task<IActionResult> DispatchTransfer(
        Guid transferId,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        var dispatcherId = GetCurrentUserId();
        if (dispatcherId is null)
            return Unauthorized();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "transfer.dispatch";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, transferId, actionType),
            actionType,
            new { transferId, dispatcherId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var transfer = await _db.InventoryTransfers
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == transferId, ct);
        if (transfer is null)
            return NotFound();
        if (transfer.Status != "Requested")
            return Conflict(new { error = $"Transfer is '{transfer.Status}' and cannot be dispatched." });
        foreach (var line in transfer.Lines)
        {
            var result = await _inventory.AdjustAsync(
                line.InventoryItemId,
                StockMovementType.Adjusted,
                -line.RequestedQuantity,
                $"Stock transfer dispatch {transfer.Id}",
                ct,
                transfer.SourceLocationId,
                transfer.Id,
                line.LotId);
            if (!result.Success)
                return Conflict(new { error = result.Error });
            line.DispatchedQuantity = line.RequestedQuantity;
        }
        transfer.Status = "InTransit";
        transfer.DispatchedByUserId = dispatcherId;
        transfer.DispatchedAt = DateTimeOffset.UtcNow;
        var response = new { transfer.Id, transfer.Status };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpPost("transfers/{transferId:guid}/receive")]
    public async Task<IActionResult> ReceiveTransfer(
        Guid transferId,
        [FromBody] ReceiveInventoryTransferDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        var receiverId = GetCurrentUserId();
        if (receiverId is null)
            return Unauthorized();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "transfer.receive";
        var action = await _idempotency.BeginAsync(
            ResolveIdempotencyKey(idempotencyKey, transferId, actionType),
            actionType,
            new
            {
                transferId,
                receiverId,
                Lines = dto.Lines.OrderBy(line => line.InventoryTransferLineId).ToArray()
            },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;
        var transfer = await _db.InventoryTransfers
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == transferId, ct);
        if (transfer is null)
            return NotFound();
        if (transfer.Status != "InTransit")
            return Conflict(new { error = $"Transfer is '{transfer.Status}' and cannot be received." });
        var receiptIds = dto.Lines.Select(line => line.InventoryTransferLineId).ToHashSet();
        if (receiptIds.Count != dto.Lines.Count ||
            dto.Lines.Any(line => line.ReceivedQuantity < 0 ||
                !transfer.Lines.Any(candidate => candidate.Id == line.InventoryTransferLineId)))
            return BadRequest(new { error = "Receipt lines must be unique and belong to this transfer." });

        var transferValue = 0m;
        foreach (var receipt in dto.Lines)
        {
            var line = transfer.Lines.Single(candidate => candidate.Id == receipt.InventoryTransferLineId);
            line.ReceivedQuantity = receipt.ReceivedQuantity;
            line.VarianceReason = receipt.VarianceReason?.Trim();
            var unitCost = await _db.InventoryCostTransactions.AsNoTracking()
                .Where(entry => entry.SourceId == transfer.Id &&
                    entry.InventoryItemId == line.InventoryItemId &&
                    entry.SourceType == "stock_adjustment")
                .Select(entry => (decimal?)entry.UnitCost)
                .FirstOrDefaultAsync(ct) ?? 0m;
            line.UnitCost = unitCost;
            if (receipt.ReceivedQuantity > 0)
            {
                var result = await _inventory.AdjustAsync(
                    line.InventoryItemId,
                    StockMovementType.Adjusted,
                    receipt.ReceivedQuantity,
                    $"Stock transfer receipt {transfer.Id}",
                    ct,
                    transfer.DestinationLocationId,
                    transfer.Id);
                if (!result.Success)
                    return Conflict(new { error = result.Error });
            }
            transferValue += decimal.Round(receipt.ReceivedQuantity * unitCost, 4, MidpointRounding.AwayFromZero);
        }

        var source = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.Id == transfer.SourceLocationId)
            .Select(location => new { location.VenueId })
            .FirstOrDefaultAsync(ct);
        var destination = await _db.InventoryLocations.AsNoTracking()
            .Where(location => location.Id == transfer.DestinationLocationId)
            .Select(location => new { location.VenueId })
            .FirstOrDefaultAsync(ct);
        if (source is null || destination is null)
            return Conflict(new { error = "Transfer locations no longer exist." });

        var sourceEntity = await _db.InventoryEntityMappings.AsNoTracking()
            .FirstOrDefaultAsync(mapping => mapping.VenueId == source.VenueId, ct);
        var destinationEntity = await _db.InventoryEntityMappings.AsNoTracking()
            .FirstOrDefaultAsync(mapping => mapping.VenueId == destination.VenueId, ct);
        if (sourceEntity is not null && destinationEntity is not null &&
            sourceEntity.EntityCode != destinationEntity.EntityCode &&
            transferValue > 0)
        {
            var dueMapping = await _db.InventoryInterentityAccountMappings.AsNoTracking()
                .FirstOrDefaultAsync(mapping =>
                    mapping.SourceEntityCode == sourceEntity.EntityCode &&
                    mapping.DestinationEntityCode == destinationEntity.EntityCode, ct);
            if (dueMapping is null)
                return Conflict(new { error = "Configure inter-entity due-to/due-from accounts before receiving this transfer." });
            var draft = await _postingService.CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    transfer.Id,
                    DateOnly.FromDateTime(DateTime.UtcNow),
                    destination.VenueId,
                    $"Inter-entity inventory transfer {transfer.Id}",
                    [
                        new JournalLineRequest(dueMapping.DueFromAccountId, transferValue, 0m, "Destination entity inventory due-from"),
                        new JournalLineRequest(dueMapping.DueToAccountId, 0m, transferValue, "Source entity inventory due-to")
                    ],
                    transfer.Id,
                    "inventory_transfer_interentity"),
                ct);
            if (!draft.Success || draft.Id is not Guid draftId)
                return Conflict(new { error = draft.Error ?? "Could not create transfer journal." });
            var posted = await _postingService.PostJournalAsync(draftId, ct);
            if (!posted.Success || posted.Id is not Guid journalId)
                return Conflict(new { error = posted.Error ?? "Could not post transfer journal." });
            transfer.DestinationJournalEntryId = journalId;
        }

        transfer.Status = "Received";
        transfer.ReceivedByUserId = receiverId;
        transfer.ReceivedAt = DateTimeOffset.UtcNow;
        var response = new { transfer.Id, transfer.Status, transferValue };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    [HttpPost("transfers/{transferId:guid}/reverse")]
    public async Task<IActionResult> ReverseTransfer(
        Guid transferId,
        [FromBody] ReverseInventoryDocumentDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (idempotencyKey is not Guid requestKey || requestKey == Guid.Empty)
            return BadRequest(new { error = "An idempotency key is required." });
        if (string.IsNullOrWhiteSpace(dto.Reason) || dto.Reason.Trim().Length > 500)
            return BadRequest(new { error = "A reversal reason of at most 500 characters is required." });
        var actorId = GetCurrentUserId();
        if (actorId is null)
            return Unauthorized();
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        const string actionType = "transfer.reverse";
        var action = await _idempotency.BeginAsync(
            requestKey,
            actionType,
            new { transferId, reason = dto.Reason.Trim(), actorId },
            ct);
        var replay = ReplayOrConflict(action);
        if (replay is not null)
            return replay;

        var transfer = await _db.InventoryTransfers
            .Include(candidate => candidate.Lines)
            .FirstOrDefaultAsync(candidate => candidate.Id == transferId && candidate.TenantId == tenantId, ct);
        if (transfer is null)
            return NotFound();
        if (transfer.Status != "Received")
            return Conflict(new { error = "Only received transfers can be reversed." });
        if (transfer.RequestedByUserId == actorId ||
            transfer.DispatchedByUserId == actorId ||
            transfer.ReceivedByUserId == actorId)
            return Conflict(new { error = "The requester, dispatcher, or receiver cannot reverse this transfer." });
        if (transfer.Lines.Count == 0 || transfer.Lines.Any(line =>
                line.DispatchedQuantity != line.RequestedQuantity ||
                line.ReceivedQuantity != line.DispatchedQuantity))
            return Conflict(new { error = "Only fully dispatched and received transfers can be reversed." });

        Guid? reversalJournalEntryId = null;
        if (transfer.DestinationJournalEntryId is Guid originalJournalId)
        {
            var journalReversal = await _postingService.ReverseJournalAsync(
                originalJournalId,
                requestKey,
                null,
                dto.Reason.Trim(),
                ct);
            if (!journalReversal.Success || journalReversal.Id is not Guid journalId)
                return Conflict(new { error = journalReversal.Error ?? "Could not reverse the transfer journal." });
            reversalJournalEntryId = journalId;
        }

        var reversalId = Guid.NewGuid();
        var reversalLines = transfer.Lines.Select(line => new
        {
            inventoryTransferLineId = line.Id,
            line.InventoryItemId,
            line.LotId,
            line.RequestedQuantity,
            line.DispatchedQuantity,
            line.ReceivedQuantity,
            line.UnitCost
        }).ToArray();
        _db.InventoryTransferReversals.Add(new InventoryTransferReversal
        {
            Id = reversalId,
            TenantId = tenantId,
            TransferId = transfer.Id,
            ActorUserId = actorId.Value,
            Reason = dto.Reason.Trim(),
            IdempotencyKey = requestKey,
            ReversalJournalEntryId = reversalJournalEntryId,
            LinesJson = JsonSerializer.Serialize(reversalLines),
            CreatedAt = DateTimeOffset.UtcNow
        });
        transfer.Status = "Reversed";
        await _db.SaveChangesAsync(ct);

        foreach (var line in transfer.Lines)
        {
            var priorCostTransactionIds = await _db.InventoryCostTransactions.AsNoTracking()
                .Where(entry => entry.SourceId == reversalId)
                .Select(entry => entry.Id)
                .ToListAsync(ct);
            var removed = await _inventory.AdjustAsync(
                line.InventoryItemId,
                StockMovementType.Adjusted,
                -line.ReceivedQuantity!.Value,
                $"Reversal of transfer {transfer.Id}: {dto.Reason.Trim()}",
                ct,
                transfer.DestinationLocationId,
                reversalId);
            if (!removed.Success)
                return Conflict(new { error = removed.Error });

            var removalTransactions = await _db.InventoryCostTransactions.AsNoTracking()
                .Where(entry => entry.SourceId == reversalId &&
                    entry.InventoryItemId == line.InventoryItemId &&
                    entry.QuantityDelta < 0 &&
                    !priorCostTransactionIds.Contains(entry.Id))
                .ToListAsync(ct);
            var removedQuantity = -removalTransactions.Sum(entry => entry.QuantityDelta);
            if (removedQuantity != line.ReceivedQuantity ||
                RemovedTransactionsCostIsUnusable(removalTransactions))
                return Conflict(new { error = "The destination stock has no usable cost layer for reversal." });

            foreach (var removedLayer in removalTransactions)
            {
                var restored = await _inventory.RestoreAtCostAsync(
                    line.InventoryItemId,
                    transfer.SourceLocationId,
                    -removedLayer.QuantityDelta,
                    removedLayer.UnitCost,
                    "inventory_transfer_reversal",
                    reversalId,
                    reversalJournalEntryId,
                    line.LotId,
                    $"Reversal of transfer {transfer.Id}: {dto.Reason.Trim()}",
                    ct);
                if (!restored.Success)
                    return Conflict(new { error = restored.Error });
            }
        }

        var response = new
        {
            reversalId,
            transferId = transfer.Id,
            status = transfer.Status,
            reversalJournalEntryId
        };
        await _idempotency.CompleteAsync(action, StatusCodes.Status200OK, response, ct);
        await transaction.CommitAsync(ct);
        return Ok(response);
    }

    private static bool RemovedTransactionsCostIsUnusable(
        IReadOnlyCollection<InventoryCostTransaction> transactions) =>
        transactions.Count == 0 || transactions.Any(entry => entry.ValueDelta >= 0);

    private async Task ValidateInventoryUnitAsync(InventoryItem item, string unitCode, CancellationToken ct)
    {
        var baseUnit = InventoryCostingMath.GetStandardUnit(item.BaseUnitCode);
        if (string.Equals(item.BaseUnitCode, unitCode, StringComparison.OrdinalIgnoreCase))
            return;

        var conversion = await _db.InventoryItemUnitConversions.AsNoTracking()
            .FirstOrDefaultAsync(candidate => candidate.InventoryItemId == item.Id
                && candidate.UnitCode.ToLower() == unitCode.Trim().ToLower(), ct);
        if (conversion is not null)
        {
            if (!string.Equals(conversion.Dimension, baseUnit.Dimension.ToString(), StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException($"Unit '{unitCode}' is incompatible with inventory item '{item.Name}'.");
            InventoryCostingMath.ValidateConversion(new MeasureUnit(
                conversion.UnitCode, baseUnit.Dimension, conversion.BaseUnitsPerUnit));
            return;
        }

        var standard = InventoryCostingMath.GetStandardUnit(unitCode);
        if (standard.Dimension != baseUnit.Dimension)
            throw new ArgumentException($"Unit '{unitCode}' is incompatible with inventory item '{item.Name}'.");
    }

    private async Task<bool> WouldCreatePrepCycleAsync(
        Guid prepItemId,
        IReadOnlyCollection<Guid> proposedChildIds,
        DateTimeOffset effectiveAt,
        CancellationToken ct)
    {
        var activeVersions = await _db.RecipeVersions.AsNoTracking()
            .Include(version => version.Ingredients)
            .Where(version => version.IsPublished
                && version.PrepItemId.HasValue
                && version.EffectiveFrom <= effectiveAt
                && (version.EffectiveTo == null || version.EffectiveTo > effectiveAt))
            .OrderByDescending(version => version.EffectiveFrom)
            .ToListAsync(ct);
        var graph = activeVersions
            .GroupBy(version => version.PrepItemId!.Value)
            .ToDictionary(
                group => group.Key,
                group => group.First().Ingredients
                    .Where(ingredient => ingredient.PrepItemId.HasValue)
                    .Select(ingredient => ingredient.PrepItemId!.Value)
                    .ToArray());
        graph[prepItemId] = proposedChildIds.ToArray();

        var visiting = new HashSet<Guid>();
        var visited = new HashSet<Guid>();
        bool HasCycle(Guid current)
        {
            if (visiting.Contains(current))
                return true;
            if (!visited.Add(current))
                return false;
            visiting.Add(current);
            if (graph.TryGetValue(current, out var children))
            {
                foreach (var child in children)
                {
                    if (HasCycle(child))
                        return true;
                }
            }
            visiting.Remove(current);
            return false;
        }

        return graph.Keys.Any(HasCycle);
    }
}
