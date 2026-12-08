using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public class FinanceReportingAndBackfillMathTests
{
    [Fact]
    public void TrialBalanceNormalSidesSupportBalancedBalanceSheetEquation()
    {
        var assets = FinanceStatementMath.NaturalAmount("Debit", 500m, 100m);
        var liabilities = FinanceStatementMath.NaturalAmount("Credit", 25m, 175m);
        var equity = FinanceStatementMath.NaturalAmount("Credit", 50m, 300m);

        Assert.Equal(0m, FinanceStatementMath.BalanceDifference(assets, liabilities, equity));
    }

    [Fact]
    public void IndirectCashFlowCanBeCheckedAgainstLedgerCashMovement()
    {
        Assert.Equal(0m, FinanceStatementMath.CashFlowDifference(125.125m, 125.125m));
        Assert.Equal(-1.25m, FinanceStatementMath.CashFlowDifference(123.875m, 125.125m));
    }

    [Fact]
    public void BackfillRequiresNonZeroBalancedJournalLines()
    {
        var balanced = new[]
        {
            new JournalLineRequest(Guid.NewGuid(), 25m, 0m, null),
            new JournalLineRequest(Guid.NewGuid(), 0m, 25m, null)
        };
        var unbalanced = new[]
        {
            new JournalLineRequest(Guid.NewGuid(), 25m, 0m, null),
            new JournalLineRequest(Guid.NewGuid(), 0m, 20m, null)
        };

        Assert.True(AccountingBackfillMath.IsBalanced(balanced));
        Assert.False(AccountingBackfillMath.IsBalanced(unbalanced));
    }
}
