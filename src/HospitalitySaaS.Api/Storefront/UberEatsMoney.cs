namespace HospitalitySaaS.Api.Storefront;

internal static class UberEatsMoney
{
    private static readonly HashSet<string> ZeroDecimalCurrencies = new(StringComparer.OrdinalIgnoreCase)
    {
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG",
        "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF"
    };

    private static readonly HashSet<string> ThreeDecimalCurrencies = new(StringComparer.OrdinalIgnoreCase)
    {
        "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND"
    };

    public static decimal ToMinorUnits(decimal amount, string? currencyCode) =>
        decimal.Round(amount * Factor(currencyCode), 0, MidpointRounding.AwayFromZero);

    public static decimal FromMinorUnits(decimal amount, string? currencyCode) =>
        amount / Factor(currencyCode);

    private static decimal Factor(string? currencyCode)
    {
        if (currencyCode is null) return 100m;
        if (ZeroDecimalCurrencies.Contains(currencyCode)) return 1m;
        if (ThreeDecimalCurrencies.Contains(currencyCode)) return 1000m;
        return 100m;
    }
}
