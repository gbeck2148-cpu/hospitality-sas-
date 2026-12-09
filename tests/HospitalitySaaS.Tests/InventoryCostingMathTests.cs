using HospitalitySaaS.Domain.Entities;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class InventoryCostingMathTests
{
    [Fact]
    public void ConvertRoundsMidpointsAwayFromZero()
    {
        var halfGram = new MeasureUnit("half-g", UnitDimension.Mass, 0.5m);

        Assert.Equal(0.0001m, InventoryCostingMath.Convert(
            0.0001m,
            halfGram,
            InventoryCostingMath.GetStandardUnit("G"),
            decimalPlaces: 4));
    }

    [Fact]
    public void ConvertRejectsIncompatibleDimensionsAndImplausibleFactors()
    {
        Assert.Throws<ArgumentException>(() => InventoryCostingMath.Convert(
            1m,
            InventoryCostingMath.GetStandardUnit("Kg"),
            InventoryCostingMath.GetStandardUnit("L")));

        Assert.Throws<ArgumentOutOfRangeException>(() => InventoryCostingMath.ValidateConversion(
            new MeasureUnit("case", UnitDimension.Count, 0m)));
    }

    [Fact]
    public void UnitCostAccountsForYieldAndTrim()
    {
        Assert.Equal(2.5m, InventoryCostingMath.UnitCostPerUsableUnit(1m, 0.8m, 0.5m));
        Assert.Throws<ArgumentOutOfRangeException>(() => InventoryCostingMath.UnitCostPerUsableUnit(1m, 1.1m, 1m));
        Assert.Throws<ArgumentOutOfRangeException>(() => InventoryCostingMath.UnitCostPerUsableUnit(1m, 0m, 1m));
        Assert.Throws<ArgumentOutOfRangeException>(() => InventoryCostingMath.UnitCostPerUsableUnit(1m, 1m, -0.1m));
    }

    [Fact]
    public void RecipeCostRollsUpNestedPrepAndPortionYield()
    {
        var prepId = Guid.NewGuid();
        var dishId = Guid.NewGuid();
        var recipes = new[]
        {
            new CostedRecipe(prepId, 4m, new[]
            {
                new RecipeCostIngredient(200m, 0.01m, null)
            }),
            new CostedRecipe(dishId, 2m, new[]
            {
                new RecipeCostIngredient(1m, null, prepId),
                new RecipeCostIngredient(3m, 2m, null)
            })
        };

        var cost = InventoryCostingMath.RollUpRecipeCost(dishId, recipes, portionQuantity: 1m);

        Assert.Equal(6.5m, cost.BatchCost);
        Assert.Equal(3.25m, cost.CostPerOutputUnit);
        Assert.Equal(3.25m, cost.PortionCost);
    }

    [Fact]
    public void RecipeCostAppliesNestedYieldAndRoundAtEachCostingBoundary()
    {
        var prepId = Guid.NewGuid();
        var dishId = Guid.NewGuid();
        var recipes = new[]
        {
            new CostedRecipe(prepId, 8m, new[]
            {
                new RecipeCostIngredient(3m, 0.33335m, null)
            }),
            new CostedRecipe(dishId, 2m, new[]
            {
                new RecipeCostIngredient(3m, null, prepId)
            })
        };

        var cost = InventoryCostingMath.RollUpRecipeCost(dishId, recipes, portionQuantity: 0.5m);

        Assert.Equal(0.3750m, cost.BatchCost);
        Assert.Equal(0.1875m, cost.CostPerOutputUnit);
        Assert.Equal(0.0938m, cost.PortionCost);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void RecipeCostRejectsNonpositiveYield(decimal yield)
    {
        var recipeId = Guid.NewGuid();
        var recipes = new[] { new CostedRecipe(recipeId, yield, Array.Empty<RecipeCostIngredient>()) };

        Assert.Throws<ArgumentException>(() =>
            InventoryCostingMath.RollUpRecipeCost(recipeId, recipes, portionQuantity: 1m));
    }

    [Fact]
    public void ConversionSupportsChainedBaseUnitFactorsAndSmallQuantityRounding()
    {
        var caseOfTwelve = new MeasureUnit("case", UnitDimension.Count, 12m);
        var halfCase = new MeasureUnit("half-case", UnitDimension.Count, 6m);
        var dozenEach = InventoryCostingMath.Convert(
            1m,
            caseOfTwelve,
            InventoryCostingMath.GetStandardUnit("Each"));
        var halfCases = InventoryCostingMath.Convert(
            dozenEach,
            InventoryCostingMath.GetStandardUnit("Each"),
            halfCase);

        Assert.Equal(12m, dozenEach);
        Assert.Equal(2m, halfCases);
        Assert.Equal(0.0001m, InventoryCostingMath.Convert(
            0.00005m,
            InventoryCostingMath.GetStandardUnit("G"),
            InventoryCostingMath.GetStandardUnit("G")));
    }

    [Fact]
    public void RecipeCostRejectsCircularSubRecipes()
    {
        var firstId = Guid.NewGuid();
        var secondId = Guid.NewGuid();
        var recipes = new[]
        {
            new CostedRecipe(firstId, 1m, new[] { new RecipeCostIngredient(1m, null, secondId) }),
            new CostedRecipe(secondId, 1m, new[] { new RecipeCostIngredient(1m, null, firstId) })
        };

        Assert.Throws<ArgumentException>(() => InventoryCostingMath.RollUpRecipeCost(firstId, recipes, 1m));
    }
}
