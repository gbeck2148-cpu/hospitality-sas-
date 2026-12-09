namespace HospitalitySaaS.Application.Finance;

public sealed record FinanceVariance(
    decimal Amount,
    decimal? Percent,
    string Assessment);

public sealed record ForecastObservation(DateOnly Period, decimal Value);

public sealed record ForecastPoint(
    DateOnly Period,
    decimal Estimate,
    decimal LowerBound,
    decimal UpperBound);

public sealed record MovingAverageForecast(
    string Method,
    string RangeMethod,
    DateOnly DataFrom,
    DateOnly DataTo,
    int WindowSize,
    IReadOnlyList<ForecastPoint> Points);

public sealed record ForecastAccuracy(
    decimal? MapePercent,
    int ScoredPeriods,
    int ExcludedZeroActualPeriods);

public static class FinancePlanningMath
{
    public static FinanceVariance CalculateVariance(
        decimal actual,
        decimal budget,
        string accountType,
        int currencyScale)
    {
        ValidateScale(currencyScale);
        var amount = decimal.Round(actual - budget, currencyScale, MidpointRounding.AwayFromZero);
        if (amount == 0)
            return new FinanceVariance(0, 0, "OnBudget");

        decimal? percent = budget == 0
            ? null
            : decimal.Round(amount / Math.Abs(budget) * 100, 2, MidpointRounding.AwayFromZero);
        var assessment = accountType switch
        {
            "Revenue" => amount > 0 ? "Favorable" : "Unfavorable",
            "Expense" => amount < 0 ? "Favorable" : "Unfavorable",
            _ => "Unclassified"
        };
        return new FinanceVariance(amount, percent, assessment);
    }

    public static MovingAverageForecast BuildMovingAverageForecast(
        IReadOnlyList<ForecastObservation> history,
        int windowSize,
        DateOnly firstForecastPeriod,
        int horizon,
        int currencyScale)
    {
        ArgumentNullException.ThrowIfNull(history);
        ValidateScale(currencyScale);
        if (windowSize < 2 || history.Count < windowSize)
            throw new ArgumentOutOfRangeException(nameof(windowSize), "At least two observations are required to estimate forecast bounds.");
        if (horizon < 1)
            throw new ArgumentOutOfRangeException(nameof(horizon), "Forecast horizon must be positive.");

        var window = history.OrderBy(item => item.Period).TakeLast(windowSize).ToArray();
        var mean = window.Average(item => item.Value);
        var variance = window.Sum(item => (item.Value - mean) * (item.Value - mean)) / (window.Length - 1);
        var margin = 1.96m * (decimal)Math.Sqrt((double)variance);
        var firstMonth = new DateOnly(firstForecastPeriod.Year, firstForecastPeriod.Month, 1);
        var points = Enumerable.Range(0, horizon)
            .Select(index =>
            {
                var estimate = Round(mean, currencyScale);
                var lower = Round(mean - margin, currencyScale);
                var upper = Round(mean + margin, currencyScale);
                return new ForecastPoint(firstMonth.AddMonths(index), estimate, lower, upper);
            })
            .ToArray();

        return new MovingAverageForecast(
            "MovingAverage",
            "95% normal approximation using sample standard deviation",
            window[0].Period,
            window[^1].Period,
            windowSize,
            points);
    }

    public static MovingAverageForecast BuildSeasonalTrendForecast(
        IReadOnlyList<ForecastObservation> history,
        DateOnly firstForecastPeriod,
        int horizon,
        int currencyScale)
    {
        ArgumentNullException.ThrowIfNull(history);
        ValidateScale(currencyScale);
        var ordered = history.OrderBy(item => item.Period).ToArray();
        if (ordered.Length < 24 || horizon < 1)
            throw new ArgumentOutOfRangeException(nameof(history), "Seasonal trend requires at least 24 observations and a positive horizon.");
        if (ordered.Zip(ordered.Skip(1)).Any(pair => pair.Second.Period != pair.First.Period.AddMonths(1)))
            throw new ArgumentException("Seasonal trend observations must be consecutive monthly periods.", nameof(history));

        var residuals = new List<decimal>();
        foreach (var observation in ordered.Skip(12))
            residuals.Add(observation.Value - ordered.First(item =>
                item.Period == observation.Period.AddMonths(-12)).Value);
        var margin = SampleMargin(residuals, currencyScale);
        var firstMonth = new DateOnly(firstForecastPeriod.Year, firstForecastPeriod.Month, 1);
        var points = Enumerable.Range(0, horizon).Select(index =>
        {
            var target = firstMonth.AddMonths(index);
            var seasonalValues = ordered.Where(item => item.Period.Month == target.Month)
                .OrderBy(item => item.Period).ToArray();
            var last = seasonalValues[^1];
            var previous = seasonalValues.Length > 1 ? seasonalValues[^2] : last;
            var yearSteps = Math.Max(1, target.Year - last.Period.Year);
            var estimate = last.Value + (last.Value - previous.Value) * yearSteps;
            var rounded = Round(estimate, currencyScale);
            return new ForecastPoint(
                target,
                rounded,
                Round(estimate - margin, currencyScale),
                Round(estimate + margin, currencyScale));
        }).ToArray();
        return new MovingAverageForecast(
            "SeasonalTrend",
            "95% normal approximation using year-over-year residual standard deviation",
            ordered[0].Period,
            ordered[^1].Period,
            12,
            points);
    }

    public static MovingAverageForecast BuildBookingPaceForecast(
        IReadOnlyList<ForecastObservation> history,
        DateOnly firstForecastPeriod,
        int horizon,
        int currencyScale)
    {
        ArgumentNullException.ThrowIfNull(history);
        ValidateScale(currencyScale);
        var ordered = history.OrderBy(item => item.Period).ToArray();
        if (ordered.Length < 3 || horizon < 1)
            throw new ArgumentOutOfRangeException(nameof(history), "Booking pace requires at least three observations and a positive horizon.");
        var window = ordered.TakeLast(Math.Min(6, ordered.Length)).ToArray();
        var centerX = (window.Length - 1) / 2m;
        var centerY = window.Average(item => item.Value);
        var denominator = window.Select((_, index) =>
            (index - centerX) * (index - centerX)).Sum();
        var slope = denominator == 0
            ? 0
            : window.Select((item, index) => (index - centerX) * (item.Value - centerY)).Sum() / denominator;
        var residuals = window.Select((item, index) => item.Value - (centerY + slope * (index - centerX))).ToArray();
        var margin = SampleMargin(residuals, currencyScale);
        var firstMonth = new DateOnly(firstForecastPeriod.Year, firstForecastPeriod.Month, 1);
        var points = Enumerable.Range(0, horizon).Select(index =>
        {
            var estimate = centerY + slope * (window.Length - 1 - centerX + index + 1);
            var rounded = Round(estimate, currencyScale);
            return new ForecastPoint(
                firstMonth.AddMonths(index),
                rounded,
                Round(estimate - margin, currencyScale),
                Round(estimate + margin, currencyScale));
        }).ToArray();
        return new MovingAverageForecast(
            "BookingPace",
            "Linear trend through up to six monthly confirmed-booking observations with 95% residual range",
            window[0].Period,
            window[^1].Period,
            window.Length,
            points);
    }

    public static ForecastAccuracy CalculateMape(
        IReadOnlyList<decimal> actuals,
        IReadOnlyList<decimal> forecasts)
    {
        ArgumentNullException.ThrowIfNull(actuals);
        ArgumentNullException.ThrowIfNull(forecasts);
        if (actuals.Count != forecasts.Count)
            throw new ArgumentException("Actuals and forecasts must contain the same number of periods.");

        var scored = actuals.Zip(forecasts)
            .Where(item => item.First != 0)
            .Select(item => Math.Abs(item.First - item.Second) / Math.Abs(item.First) * 100)
            .ToArray();
        return new ForecastAccuracy(
            scored.Length == 0
                ? null
                : decimal.Round(scored.Average(), 2, MidpointRounding.AwayFromZero),
            scored.Length,
            actuals.Count - scored.Length);
    }

    public static IReadOnlyList<ForecastPoint> CombineActualsAndForecast(
        IReadOnlyList<ForecastObservation> actuals,
        IReadOnlyList<ForecastPoint> forecast)
    {
        ArgumentNullException.ThrowIfNull(actuals);
        ArgumentNullException.ThrowIfNull(forecast);
        var actualByPeriod = actuals.ToDictionary(item => item.Period, item => item.Value);
        return forecast.Select(point => actualByPeriod.TryGetValue(point.Period, out var actual)
                ? new ForecastPoint(point.Period, actual, actual, actual)
                : point)
            .ToArray();
    }

    private static decimal Round(decimal amount, int currencyScale) =>
        decimal.Round(amount, currencyScale, MidpointRounding.AwayFromZero);

    private static decimal SampleMargin(IReadOnlyList<decimal> residuals, int currencyScale)
    {
        if (residuals.Count < 2)
            return 0;
        var mean = residuals.Average();
        var variance = residuals.Sum(item => (item - mean) * (item - mean)) / (residuals.Count - 1);
        return Round(1.96m * (decimal)Math.Sqrt((double)variance), currencyScale);
    }

    private static void ValidateScale(int currencyScale)
    {
        if (currencyScale is < 0 or > 6)
            throw new ArgumentOutOfRangeException(nameof(currencyScale), "Currency precision must be between zero and six decimal places.");
    }
}
