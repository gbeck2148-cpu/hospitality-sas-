using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public class ControlReconciliationMathTests
{
    [Theory]
    [InlineData("Debit", 140, 35, 105)]
    [InlineData("Credit", 35, 140, 105)]
    public void NaturalBalanceUsesAccountNormalSide(
        string normalBalance,
        decimal debit,
        decimal credit,
        decimal expected)
    {
        Assert.Equal(expected, ControlReconciliationMath.NaturalBalance(normalBalance, debit, credit));
    }

    [Fact]
    public void VarianceIsLedgerBalanceLessSubledgerBalance()
    {
        var ledger = ControlReconciliationMath.NaturalBalance("Credit", 25, 100);
        Assert.Equal(15m, ledger - 60m);
    }
}
