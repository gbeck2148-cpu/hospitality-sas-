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
