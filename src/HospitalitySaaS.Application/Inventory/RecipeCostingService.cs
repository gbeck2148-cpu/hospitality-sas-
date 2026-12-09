using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Inventory;

public sealed record RecipeCostIngredientLine(
    Guid? InventoryItemId,
    string Name,
    decimal Quantity,
    string UnitCode,
    decimal? LineCost);

public sealed record RecipeCostQuote(
    Guid? RecipeVersionId,
    int VersionNumber,
    decimal? CostPerPortion,
    int MissingCostIngredientCount,
    string InputFingerprint,
    IReadOnlyList<RecipeCostIngredientLine> Ingredients);

public sealed class RecipeCostingService
{
    private readonly AppDbContext _db;

    public RecipeCostingService(AppDbContext db) => _db = db;

    public async Task<RecipeCostQuote?> CalculateMenuItemCostAsync(
        Guid menuItemId,
        DateTimeOffset effectiveAt,
        CancellationToken ct)
    {
        var menuItem = await _db.MenuItems.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == menuItemId, ct);
        if (menuItem is null)
            return null;

        var versions = await _db.RecipeVersions.AsNoTracking()
            .Include(version => version.Ingredients)
            .Where(version => version.IsPublished
                && version.EffectiveFrom <= effectiveAt
                && (version.EffectiveTo == null || version.EffectiveTo > effectiveAt))
            .OrderByDescending(version => version.EffectiveFrom)
            .ToListAsync(ct);

        var menuVersions = versions.Where(version => version.MenuItemId.HasValue)
            .GroupBy(version => version.MenuItemId!.Value)
            .ToDictionary(group => group.Key, group => group.First());
        var prepVersions = versions.Where(version => version.PrepItemId.HasValue)
            .GroupBy(version => version.PrepItemId!.Value)
            .ToDictionary(group => group.Key, group => group.First());

        if (!menuVersions.TryGetValue(menuItemId, out var rootVersion))
            return await CalculateLegacyMenuItemCostAsync(menuItem, ct);

        var allIngredients = versions.SelectMany(version => version.Ingredients).ToList();
        var inventoryIds = allIngredients
            .Where(ingredient => ingredient.InventoryItemId.HasValue)
            .Select(ingredient => ingredient.InventoryItemId!.Value)
            .Distinct()
            .ToArray();
        var prepIds = allIngredients
            .Where(ingredient => ingredient.PrepItemId.HasValue)
            .Select(ingredient => ingredient.PrepItemId!.Value)
            .Distinct()
            .ToArray();
        var inventoryItems = await _db.InventoryItems.AsNoTracking()
            .Where(item => inventoryIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        var prepItems = await _db.PrepItems.AsNoTracking()
            .Where(item => prepIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        var conversions = await _db.InventoryItemUnitConversions.AsNoTracking()
            .Where(conversion => inventoryIds.Contains(conversion.InventoryItemId))
            .ToListAsync(ct);
        var conversionMap = conversions.ToDictionary(
            conversion => (conversion.InventoryItemId, conversion.UnitCode),
            conversion => conversion,
            new UnitConversionKeyComparer());

        var builtRecipes = new Dictionary<Guid, CostedRecipe>();
        var building = new HashSet<Guid>();
        var missingCostCount = 0;
        var fingerprintParts = new List<string>();
        var displayLines = new List<RecipeCostIngredientLine>();

        CostedRecipe BuildVersion(RecipeVersion version, bool isRoot)
        {
            if (builtRecipes.TryGetValue(version.Id, out var built))
                return built;
            if (!building.Add(version.Id))
                throw new ArgumentException("Recipe graph contains a circular sub-recipe reference.");
            if (version.YieldQuantity <= 0 || version.PortionQuantity <= 0)
                throw new ArgumentException($"Recipe version {version.Id} must have positive yield and portion quantities.");

            var costLines = new List<RecipeCostIngredient>();
            foreach (var ingredient in version.Ingredients)
            {
                if (ingredient.InventoryItemId is Guid inventoryItemId)
                {
                    if (!inventoryItems.TryGetValue(inventoryItemId, out var item))
                        throw new ArgumentException($"Inventory ingredient {inventoryItemId} was not found.");
                    var conversionFactor = GetInventoryUnitFactor(item, ingredient.UnitCode, conversionMap);
                    var usableFactor = item.YieldFactor * item.TrimFactor * ingredient.YieldFactor * ingredient.TrimFactor;
                    if (usableFactor <= 0 || usableFactor > 1)
                        throw new ArgumentException($"Ingredient '{item.Name}' has an invalid yield or trim factor.");
                    var perRecipeUnitCost = item.UnitCost is decimal unitCost
                        ? unitCost * conversionFactor / usableFactor
                        : 0m;
                    if (item.UnitCost is null)
                        missingCostCount++;

                    costLines.Add(new RecipeCostIngredient(ingredient.Quantity, perRecipeUnitCost, null));
                    if (isRoot)
                    {
                        displayLines.Add(new RecipeCostIngredientLine(
                            item.Id,
                            item.Name,
                            ingredient.Quantity * version.PortionQuantity / version.YieldQuantity,
                            ingredient.UnitCode,
                            item.UnitCost is null
                                ? null
                                : decimal.Round(
                                    ingredient.Quantity * version.PortionQuantity / version.YieldQuantity * perRecipeUnitCost,
                                    4,
                                    MidpointRounding.AwayFromZero)));
                    }
                    fingerprintParts.Add(
                        $"{version.Id:N}:{ingredient.Id:N}:{item.Id:N}:{item.UnitCost?.ToString("G29", System.Globalization.CultureInfo.InvariantCulture) ?? "missing"}:{conversionFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{usableFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}");
                }
                else if (ingredient.PrepItemId is Guid prepItemId)
                {
                    if (!prepItems.TryGetValue(prepItemId, out var prepItem)
                        || !prepVersions.TryGetValue(prepItemId, out var childVersion))
                        throw new ArgumentException($"Prep item {prepItemId} has no active recipe version.");
                    var child = BuildVersion(childVersion, false);
                    var conversionFactor = GetStandardUnitFactor(ingredient.UnitCode, prepItem.OutputUnitCode);
                    var quantityInOutputUnits = ingredient.Quantity * conversionFactor;
                    costLines.Add(new RecipeCostIngredient(quantityInOutputUnits, null, child.Id));
                    if (isRoot)
                    {
                        var childBatchCost = InventoryCostingMath.RollUpRecipeCost(
                            child.Id,
                            builtRecipes.Values.ToArray(),
                            childVersion.YieldQuantity).PortionCost;
                        var scaledQuantity = quantityInOutputUnits * version.PortionQuantity / version.YieldQuantity;
                        displayLines.Add(new RecipeCostIngredientLine(
                            null,
                            prepItem.Name,
                            scaledQuantity,
                            prepItem.OutputUnitCode,
                            decimal.Round(
                                scaledQuantity * childBatchCost / childVersion.YieldQuantity,
                                4,
                                MidpointRounding.AwayFromZero)));
                    }
                    fingerprintParts.Add($"{version.Id:N}:{ingredient.Id:N}:{child.Id:N}:{conversionFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}");
                }
                else
                {
                    throw new ArgumentException($"Recipe version {version.Id} contains an invalid ingredient.");
                }
            }

            building.Remove(version.Id);
            built = new CostedRecipe(version.Id, version.YieldQuantity, costLines);
            builtRecipes.Add(version.Id, built);
            return built;
        }

        BuildVersion(rootVersion, true);
        var result = InventoryCostingMath.RollUpRecipeCost(
            rootVersion.Id,
            builtRecipes.Values.ToArray(),
            rootVersion.PortionQuantity);
        fingerprintParts.Add($"{rootVersion.Id:N}:{rootVersion.YieldQuantity:G29}:{rootVersion.PortionQuantity:G29}");
        var fingerprint = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('|', fingerprintParts.OrderBy(value => value, StringComparer.Ordinal)))));

        return new RecipeCostQuote(
            rootVersion.Id,
            rootVersion.VersionNumber,
            missingCostCount == 0 ? result.PortionCost : null,
            missingCostCount,
            fingerprint,
            displayLines);
    }

    public async Task<bool> RecordCostHistoryAsync(
        RecipeCostQuote quote,
        DateTimeOffset effectiveAt,
        CancellationToken ct)
    {
        if (quote.RecipeVersionId is not Guid versionId || quote.CostPerPortion is not decimal cost)
            return false;
        if (await _db.RecipeCostHistories.AnyAsync(history =>
                history.RecipeVersionId == versionId && history.InputFingerprint == quote.InputFingerprint, ct))
            return false;

        var versionTenantId = await _db.RecipeVersions.AsNoTracking()
            .Where(version => version.Id == versionId)
            .Select(version => (Guid?)version.TenantId)
            .FirstOrDefaultAsync(ct);
        if (versionTenantId is null)
            return false;

        _db.RecipeCostHistories.Add(new RecipeCostHistory
        {
            Id = Guid.NewGuid(),
            TenantId = versionTenantId.Value,
            RecipeVersionId = versionId,
            CostPerPortion = cost,
            InputFingerprint = quote.InputFingerprint,
            EffectiveAt = effectiveAt,
            CreatedAt = DateTimeOffset.UtcNow
        });
        await _db.SaveChangesAsync(ct);
        return true;
    }

    public async Task<int> RecordActiveMenuCostHistoryAsync(DateTimeOffset effectiveAt, CancellationToken ct)
    {
        var menuItemIds = await _db.RecipeVersions.AsNoTracking()
            .Where(version => version.IsPublished
                && version.MenuItemId.HasValue
                && version.EffectiveFrom <= effectiveAt
                && (version.EffectiveTo == null || version.EffectiveTo > effectiveAt))
            .Select(version => version.MenuItemId!.Value)
            .Distinct()
            .ToListAsync(ct);
        var recordedCount = 0;
        foreach (var menuItemId in menuItemIds)
        {
            var quote = await CalculateMenuItemCostAsync(menuItemId, effectiveAt, ct);
            if (quote is not null && await RecordCostHistoryAsync(quote, effectiveAt, ct))
                recordedCount++;
        }
        return recordedCount;
    }

    private async Task<RecipeCostQuote> CalculateLegacyMenuItemCostAsync(
        MenuItem menuItem,
        CancellationToken ct)
    {
        var ingredients = await _db.MenuItemIngredients.AsNoTracking()
            .Where(ingredient => ingredient.MenuItemId == menuItem.Id)
            .Join(_db.InventoryItems.AsNoTracking(),
                ingredient => ingredient.InventoryItemId,
                item => item.Id,
                (ingredient, item) => new { ingredient, item })
            .ToListAsync(ct);
        var missingCosts = ingredients.Count(row => row.item.UnitCost is null);
        var fingerprintContent = string.Join('|', ingredients
            .OrderBy(row => row.ingredient.Id)
            .Select(row => $"{row.ingredient.Id:N}:{row.ingredient.QuantityRequired:G29}:{row.item.UnitCost?.ToString("G29", System.Globalization.CultureInfo.InvariantCulture) ?? "missing"}"));
        return new RecipeCostQuote(
            null,
            0,
            missingCosts == 0
                ? ingredients.Sum(row => row.ingredient.QuantityRequired * row.item.UnitCost!.Value)
                : null,
            missingCosts,
            Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(fingerprintContent))),
            ingredients.Select(row => new RecipeCostIngredientLine(
                row.item.Id,
                row.item.Name,
                row.ingredient.QuantityRequired,
                row.item.BaseUnitCode,
                row.item.UnitCost is decimal cost ? row.ingredient.QuantityRequired * cost : null))
                .ToArray());
    }

    private static decimal GetInventoryUnitFactor(
        InventoryItem item,
        string unitCode,
        IReadOnlyDictionary<(Guid InventoryItemId, string UnitCode), InventoryItemUnitConversion> conversions)
    {
        if (string.Equals(item.BaseUnitCode, unitCode, StringComparison.OrdinalIgnoreCase))
            return 1m;

        if (conversions.TryGetValue((item.Id, unitCode), out var conversion))
        {
            var baseUnit = InventoryCostingMath.GetStandardUnit(item.BaseUnitCode);
            if (!string.Equals(conversion.Dimension, baseUnit.Dimension.ToString(), StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException($"Unit '{unitCode}' is incompatible with inventory item '{item.Name}'.");
            InventoryCostingMath.ValidateConversion(new MeasureUnit(
                conversion.UnitCode, baseUnit.Dimension, conversion.BaseUnitsPerUnit));
            return conversion.BaseUnitsPerUnit;
        }

        return GetStandardUnitFactor(unitCode, item.BaseUnitCode);
    }

    private static decimal GetStandardUnitFactor(string fromUnitCode, string toUnitCode)
    {
        var from = InventoryCostingMath.GetStandardUnit(fromUnitCode);
        var to = InventoryCostingMath.GetStandardUnit(toUnitCode);
        if (from.Dimension != to.Dimension)
            throw new ArgumentException($"Cannot convert {from.Dimension} to {to.Dimension} without an explicit density.");
        return from.BaseUnitsPerUnit / to.BaseUnitsPerUnit;
    }

    private sealed class UnitConversionKeyComparer : IEqualityComparer<(Guid InventoryItemId, string UnitCode)>
    {
        public bool Equals((Guid InventoryItemId, string UnitCode) x, (Guid InventoryItemId, string UnitCode) y) =>
            x.InventoryItemId == y.InventoryItemId &&
            string.Equals(x.UnitCode, y.UnitCode, StringComparison.OrdinalIgnoreCase);

        public int GetHashCode((Guid InventoryItemId, string UnitCode) obj) =>
            HashCode.Combine(obj.InventoryItemId, StringComparer.OrdinalIgnoreCase.GetHashCode(obj.UnitCode));
    }
}
