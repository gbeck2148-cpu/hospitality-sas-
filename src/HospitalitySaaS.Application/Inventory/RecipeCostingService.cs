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
    IReadOnlyList<RecipeCostIngredientLine> Ingredients,
    IReadOnlyList<RecipeVersionCost> VersionCosts);

public sealed record RecipeVersionCost(
    Guid RecipeVersionId,
    decimal CostPerPortion,
    string InputFingerprint);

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

        return await CalculateRecipeVersionCostAsync(rootVersion, versions, ct);
    }

    public async Task<RecipeCostQuote?> CalculatePrepItemCostAsync(
        Guid prepItemId,
        DateTimeOffset effectiveAt,
        CancellationToken ct)
    {
        if (!await _db.PrepItems.AsNoTracking().AnyAsync(item => item.Id == prepItemId, ct))
            return null;

        var versions = await LoadActiveRecipeVersionsAsync(effectiveAt, ct);
        var rootVersion = versions
            .Where(version => version.PrepItemId == prepItemId)
            .OrderByDescending(version => version.EffectiveFrom)
            .FirstOrDefault();
        return rootVersion is null
            ? null
            : await CalculateRecipeVersionCostAsync(rootVersion, versions, ct);
    }

    private async Task<List<RecipeVersion>> LoadActiveRecipeVersionsAsync(
        DateTimeOffset effectiveAt,
        CancellationToken ct) =>
        await _db.RecipeVersions.AsNoTracking()
            .Include(version => version.Ingredients)
            .Where(version => version.IsPublished
                && version.EffectiveFrom <= effectiveAt
                && (version.EffectiveTo == null || version.EffectiveTo > effectiveAt))
            .OrderByDescending(version => version.EffectiveFrom)
            .ToListAsync(ct);

    private async Task<RecipeCostQuote> CalculateRecipeVersionCostAsync(
        RecipeVersion rootVersion,
        IReadOnlyCollection<RecipeVersion> versions,
        CancellationToken ct)
    {
        var prepVersions = versions.Where(version => version.PrepItemId.HasValue)
            .GroupBy(version => version.PrepItemId!.Value)
            .ToDictionary(group => group.Key, group => group.First());
        var allIngredients = versions.SelectMany(version => version.Ingredients).ToList();
        var inventoryIds = allIngredients
            .Where(ingredient => ingredient.InventoryItemId.HasValue)
            .Select(ingredient => ingredient.InventoryItemId!.Value)
            .Distinct()
            .ToList();
        var prepIds = allIngredients
            .Where(ingredient => ingredient.PrepItemId.HasValue)
            .Select(ingredient => ingredient.PrepItemId!.Value)
            .Distinct()
            .ToList();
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
        var fingerprintsByVersion = new Dictionary<Guid, string>();
        var missingCostCount = 0;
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
            var versionFingerprintParts = new List<string>
            {
                $"{version.Id:N}:{version.YieldQuantity.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{version.PortionQuantity.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}"
            };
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
                    versionFingerprintParts.Add(
                        $"{ingredient.Id:N}:{item.Id:N}:{ingredient.Quantity.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{item.UnitCost?.ToString("G29", System.Globalization.CultureInfo.InvariantCulture) ?? "missing"}:{conversionFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{usableFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}");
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
                    versionFingerprintParts.Add(
                        $"{ingredient.Id:N}:{child.Id:N}:{ingredient.Quantity.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{conversionFactor.ToString("G29", System.Globalization.CultureInfo.InvariantCulture)}:{fingerprintsByVersion[child.Id]}");
                }
                else
                {
                    throw new ArgumentException($"Recipe version {version.Id} contains an invalid ingredient.");
                }
            }

            building.Remove(version.Id);
            built = new CostedRecipe(version.Id, version.YieldQuantity, costLines);
            builtRecipes.Add(version.Id, built);
            fingerprintsByVersion.Add(
                version.Id,
                Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('|', versionFingerprintParts)))));
            return built;
        }

        BuildVersion(rootVersion, true);
        var result = InventoryCostingMath.RollUpRecipeCost(
            rootVersion.Id,
            builtRecipes.Values.ToArray(),
            rootVersion.PortionQuantity);
        var versionCosts = missingCostCount == 0
            ? builtRecipes.Values
                .OrderBy(recipe => recipe.Id)
                .Select(recipe =>
                {
                    var version = versions.Single(candidate => candidate.Id == recipe.Id);
                    var cost = InventoryCostingMath.RollUpRecipeCost(
                        recipe.Id,
                        builtRecipes.Values.ToArray(),
                        version.PortionQuantity);
                    return new RecipeVersionCost(
                        recipe.Id,
                        cost.PortionCost,
                        fingerprintsByVersion[recipe.Id]);
                })
                .ToArray()
            : Array.Empty<RecipeVersionCost>();

        return new RecipeCostQuote(
            rootVersion.Id,
            rootVersion.VersionNumber,
            missingCostCount == 0 ? result.PortionCost : null,
            missingCostCount,
            fingerprintsByVersion[rootVersion.Id],
            displayLines,
            versionCosts);
    }

    public async Task<bool> RecordCostHistoryAsync(
        RecipeCostQuote quote,
        DateTimeOffset effectiveAt,
        CancellationToken ct)
    {
        if (quote.RecipeVersionId is null || quote.CostPerPortion is null || quote.VersionCosts.Count == 0)
            return false;

        var versionIds = quote.VersionCosts.Select(cost => cost.RecipeVersionId).Distinct().ToList();
        var versions = await _db.RecipeVersions.AsNoTracking()
            .Where(version => versionIds.Contains(version.Id))
            .Select(version => new { version.Id, version.TenantId })
            .ToDictionaryAsync(version => version.Id, ct);
        if (versions.Count != versionIds.Count ||
            versions.Values.Select(version => version.TenantId).Distinct().Count() != 1)
            return false;

        var tenantId = versions.Values.First().TenantId;
        var insertedCount = 0;
        foreach (var versionCost in quote.VersionCosts)
        {
            insertedCount += await _db.Database.ExecuteSqlInterpolatedAsync($"""
                INSERT INTO recipe_cost_history (
                    id, tenant_id, recipe_version_id, cost_per_portion,
                    input_fingerprint, effective_at, created_at)
                VALUES (
                    {Guid.NewGuid()}, {tenantId}, {versionCost.RecipeVersionId},
                    {versionCost.CostPerPortion}, {versionCost.InputFingerprint},
                    {effectiveAt}, {DateTimeOffset.UtcNow})
                ON CONFLICT (tenant_id, recipe_version_id, input_fingerprint) DO NOTHING
                """, ct);
        }

        return insertedCount > 0;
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

        var prepItemIds = await _db.RecipeVersions.AsNoTracking()
            .Where(version => version.IsPublished
                && version.PrepItemId.HasValue
                && version.EffectiveFrom <= effectiveAt
                && (version.EffectiveTo == null || version.EffectiveTo > effectiveAt))
            .Select(version => version.PrepItemId!.Value)
            .Distinct()
            .ToListAsync(ct);
        foreach (var prepItemId in prepItemIds)
        {
            var quote = await CalculatePrepItemCostAsync(prepItemId, effectiveAt, ct);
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
                .ToArray(),
            Array.Empty<RecipeVersionCost>());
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
