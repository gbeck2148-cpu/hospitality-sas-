using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FinancePlanningMathTests
{
    [Theory]
    [InlineData("Revenue", 120, 100, "Favorable")]
    [InlineData("Revenue", 80, 100, "Unfavorable")]
    [InlineData("Expense", 80, 100, "Favorable")]
    [InlineData("Expense", 120, 100, "Unfavorable")]
    public void VarianceUsesRevenueAndExpenseFavorableConventions(
        string accountType,
        decimal actual,
        decimal budget,
        string expectedAssessment)
    {
        var variance = FinancePlanningMath.CalculateVariance(actual, budget, accountType, 2);

        Assert.Equal(actual - budget, variance.Amount);
        Assert.Equal(expectedAssessment, variance.Assessment);
    }

    [Fact]
    public void VarianceLeavesPercentUndefinedForZeroBudget()
    {
        var variance = FinancePlanningMath.CalculateVariance(25, 0, "Expense", 2);

        Assert.Equal(25, variance.Amount);
        Assert.Null(variance.Percent);
    }

    [Fact]
    public void MovingAverageReportsWindowAndSymmetricConfidenceRange()
    {
        var forecast = FinancePlanningMath.BuildMovingAverageForecast(
            [
                new ForecastObservation(new DateOnly(2025, 1, 1), 10),
                new ForecastObservation(new DateOnly(2025, 2, 1), 20),
                new ForecastObservation(new DateOnly(2025, 3, 1), 30)
            ],
            windowSize: 2,
            firstForecastPeriod: new DateOnly(2025, 4, 1),
            horizon: 2,
            currencyScale: 2);

        Assert.Equal("MovingAverage", forecast.Method);
        Assert.Equal(new DateOnly(2025, 2, 1), forecast.DataFrom);
        Assert.Equal(new DateOnly(2025, 3, 1), forecast.DataTo);
        Assert.Equal(25, forecast.Points[0].Estimate);
        Assert.Equal(forecast.Points[0].Estimate - 13.86m, forecast.Points[0].LowerBound);
        Assert.Equal(forecast.Points[0].Estimate + 13.86m, forecast.Points[0].UpperBound);
        Assert.Equal(new DateOnly(2025, 5, 1), forecast.Points[1].Period);
    }

    [Fact]
    public void MapeExcludesZeroActualPeriodsAndReportsCoverage()
    {
        var accuracy = FinancePlanningMath.CalculateMape(
            [100, 0, 50],
            [90, 100, 60]);

        Assert.Equal(15, accuracy.MapePercent);
        Assert.Equal(2, accuracy.ScoredPeriods);
        Assert.Equal(1, accuracy.ExcludedZeroActualPeriods);
    }

    [Fact]
    public void BookingPaceReportsTheWindowActuallyUsed()
    {
        var history = Enumerable.Range(1, 8)
            .Select(month => new ForecastObservation(new DateOnly(2025, month, 1), month))
            .ToArray();

        var forecast = FinancePlanningMath.BuildBookingPaceForecast(
            history,
            new DateOnly(2025, 9, 1),
            horizon: 1,
            currencyScale: 2);

        Assert.Equal(new DateOnly(2025, 3, 1), forecast.DataFrom);
        Assert.Equal(new DateOnly(2025, 8, 1), forecast.DataTo);
        Assert.Equal(6, forecast.WindowSize);
        Assert.Equal(9, forecast.Points[0].Estimate);
    }

    [Fact]
    public void ReforecastRetainsActualsAndUsesForecastForRemainingPeriods()
    {
        var combined = FinancePlanningMath.CombineActualsAndForecast(
            [new ForecastObservation(new DateOnly(2025, 1, 1), 12)],
            [
                new ForecastPoint(new DateOnly(2025, 1, 1), 10, 8, 12),
                new ForecastPoint(new DateOnly(2025, 2, 1), 15, 11, 19)
            ]);

        Assert.Equal(new ForecastPoint(new DateOnly(2025, 1, 1), 12, 12, 12), combined[0]);
        Assert.Equal(new ForecastPoint(new DateOnly(2025, 2, 1), 15, 11, 19), combined[1]);
    }
}
