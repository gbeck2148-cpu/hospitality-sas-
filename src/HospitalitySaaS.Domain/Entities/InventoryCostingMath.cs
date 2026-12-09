namespace HospitalitySaaS.Domain.Entities;

public enum UnitDimension
{
    Count,
    Mass,
    Volume
}

public sealed record MeasureUnit(string Code, UnitDimension Dimension, decimal BaseUnitsPerUnit);

public sealed record RecipeCostIngredient(
    decimal Quantity,
    decimal? UnitCost,
    Guid? SubRecipeId);

public sealed record CostedRecipe(
    Guid Id,
    decimal YieldQuantity,
    IReadOnlyList<RecipeCostIngredient> Ingredients);

public sealed record RecipeCostResult(decimal BatchCost, decimal CostPerOutputUnit, decimal PortionCost);

public static class InventoryCostingMath
{
    private const decimal MaximumConversionFactor = 1_000_000_000m;
    private const decimal MinimumConversionFactor = 0.00000001m;

    private static readonly IReadOnlyDictionary<string, MeasureUnit> StandardUnits =
        new Dictionary<string, MeasureUnit>(StringComparer.OrdinalIgnoreCase)
        {
            ["Each"] = new("Each", UnitDimension.Count, 1m),
            ["G"] = new("G", UnitDimension.Mass, 1m),
            ["Kg"] = new("Kg", UnitDimension.Mass, 1000m),
            ["Oz"] = new("Oz", UnitDimension.Mass, 28.349523125m),
            ["Lb"] = new("Lb", UnitDimension.Mass, 453.59237m),
            ["Ml"] = new("Ml", UnitDimension.Volume, 1m),
            ["L"] = new("L", UnitDimension.Volume, 1000m)
        };

    public static MeasureUnit GetStandardUnit(string code) =>
        StandardUnits.TryGetValue(code, out var unit)
            ? unit
            : throw new ArgumentException($"Unsupported unit '{code}'.", nameof(code));

    public static void ValidateConversion(MeasureUnit unit)
    {
        ArgumentNullException.ThrowIfNull(unit);
        if (string.IsNullOrWhiteSpace(unit.Code))
            throw new ArgumentException("Unit code is required.", nameof(unit));
        if (unit.BaseUnitsPerUnit < MinimumConversionFactor ||
            unit.BaseUnitsPerUnit > MaximumConversionFactor)
            throw new ArgumentOutOfRangeException(nameof(unit), "Conversion factor is outside the supported range.");
    }

    public static decimal Convert(
        decimal quantity,
        MeasureUnit from,
        MeasureUnit to,
        int decimalPlaces = 4)
    {
        ValidateConversion(from);
        ValidateConversion(to);
        if (from.Dimension != to.Dimension)
            throw new ArgumentException($"Cannot convert {from.Dimension} to {to.Dimension} without an explicit density.");
        if (decimalPlaces is < 0 or > 12)
            throw new ArgumentOutOfRangeException(nameof(decimalPlaces));

        return decimal.Round(
            quantity * from.BaseUnitsPerUnit / to.BaseUnitsPerUnit,
            decimalPlaces,
            MidpointRounding.AwayFromZero);
    }

    public static decimal UnitCostPerUsableUnit(
        decimal purchaseUnitCost,
        decimal yieldFactor,
        decimal trimFactor)
    {
        if (purchaseUnitCost < 0)
            throw new ArgumentOutOfRangeException(nameof(purchaseUnitCost));
        ValidateYieldFactor(yieldFactor, nameof(yieldFactor));
        ValidateYieldFactor(trimFactor, nameof(trimFactor));
        return purchaseUnitCost / (yieldFactor * trimFactor);
    }

    public static RecipeCostResult RollUpRecipeCost(
        Guid recipeId,
        IReadOnlyCollection<CostedRecipe> recipes,
        decimal portionQuantity,
        int decimalPlaces = 4)
    {
        ArgumentNullException.ThrowIfNull(recipes);
        if (portionQuantity <= 0)
            throw new ArgumentOutOfRangeException(nameof(portionQuantity));
        if (decimalPlaces is < 0 or > 12)
            throw new ArgumentOutOfRangeException(nameof(decimalPlaces));

        var byId = recipes.ToDictionary(recipe => recipe.Id);
        var cache = new Dictionary<Guid, decimal>();
        var visiting = new HashSet<Guid>();

        decimal BatchCost(Guid id)
        {
            if (cache.TryGetValue(id, out var cached))
                return cached;
            if (!byId.TryGetValue(id, out var recipe))
                throw new ArgumentException($"Sub-recipe '{id}' was not found.", nameof(recipes));
            if (!visiting.Add(id))
                throw new ArgumentException("Recipe graph contains a circular sub-recipe reference.", nameof(recipes));
            if (recipe.YieldQuantity <= 0)
                throw new ArgumentException($"Recipe '{id}' must have a positive yield.", nameof(recipes));

            decimal total = 0;
            foreach (var ingredient in recipe.Ingredients)
            {
                if (ingredient.Quantity <= 0)
                    throw new ArgumentException($"Recipe '{id}' contains a nonpositive ingredient quantity.", nameof(recipes));

                if (ingredient.SubRecipeId is Guid subRecipeId)
                {
                    if (ingredient.UnitCost is not null)
                        throw new ArgumentException("A sub-recipe ingredient cannot also have a unit cost.", nameof(recipes));
                    total += ingredient.Quantity * BatchCost(subRecipeId) / byId[subRecipeId].YieldQuantity;
                }
                else
                {
                    if (ingredient.UnitCost is not decimal unitCost || unitCost < 0)
                        throw new ArgumentException("An inventory ingredient requires a nonnegative unit cost.", nameof(recipes));
                    total += ingredient.Quantity * unitCost;
                }
            }

            visiting.Remove(id);
            cache[id] = decimal.Round(total, decimalPlaces, MidpointRounding.AwayFromZero);
            return cache[id];
        }

        var batchCost = BatchCost(recipeId);
        var yield = byId[recipeId].YieldQuantity;
        var costPerOutputUnit = decimal.Round(batchCost / yield, decimalPlaces, MidpointRounding.AwayFromZero);
        var portionCost = decimal.Round(costPerOutputUnit * portionQuantity, decimalPlaces, MidpointRounding.AwayFromZero);
        return new RecipeCostResult(batchCost, costPerOutputUnit, portionCost);
    }

    private static void ValidateYieldFactor(decimal factor, string parameterName)
    {
        if (factor <= 0 || factor > 1)
            throw new ArgumentOutOfRangeException(parameterName, "Yield and trim factors must be greater than zero and at most one.");
    }
}
