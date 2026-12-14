using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class StandardChartOfAccountsTests
{
    [Fact]
    public void MissingReturnsOnlyTenantAccountsThatAreNotAlreadyPresent()
    {
        var existingCodes = new[] { "1010", "1510", "6010", "CUSTOM" };

        var missing = StandardChartOfAccounts.Missing(existingCodes);

        Assert.Equal(StandardChartOfAccounts.Definitions.Count - 3, missing.Count);
        Assert.DoesNotContain(missing, account => existingCodes.Contains(account.Code));
        Assert.Contains(missing, account => account.Code == "1020");
    }

    [Fact]
    public void TemplateUsesContraAssetAndDrawingsNormalBalances()
    {
        var accumulatedDepreciation = Assert.Single(
            StandardChartOfAccounts.Definitions, account => account.Code == "1510");
        var drawings = Assert.Single(
            StandardChartOfAccounts.Definitions, account => account.Code == "3020");

        Assert.Equal(("Asset", "Credit"), (accumulatedDepreciation.AccountType, accumulatedDepreciation.NormalBalance));
        Assert.Equal(("Equity", "Debit"), (drawings.AccountType, drawings.NormalBalance));
    }
}
