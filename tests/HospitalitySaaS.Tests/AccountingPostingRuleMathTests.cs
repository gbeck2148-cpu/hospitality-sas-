using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class AccountingPostingRuleMathTests
{
    [Fact]
    public void ValidateRequiresBalancedDebitAndCreditAllocations()
    {
        var lines = new[]
        {
            new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Debit", 60m, 0),
            new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Debit", 40m, 1),
            new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Credit", 100m, 0)
        };

        Assert.Null(AccountingPostingRuleMath.Validate(lines));
        Assert.Contains("credit", AccountingPostingRuleMath.Validate(lines[..2])!, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void AllocateRoundsEachSideAndPreservesTheBalancedTotal()
    {
        var debitAccount1 = Guid.NewGuid();
        var debitAccount2 = Guid.NewGuid();
        var creditAccount = Guid.NewGuid();
        var result = AccountingPostingRuleMath.Allocate(
            10.01m,
            2,
            [
                new AccountingPostingRuleLineRequest(debitAccount1, "Debit", 60m, 0),
                new AccountingPostingRuleLineRequest(debitAccount2, "Debit", 40m, 1),
                new AccountingPostingRuleLineRequest(creditAccount, "Credit", 100m, 0)
            ]);

        Assert.Null(result.Error);
        Assert.Equal(10.01m, result.Lines.Sum(line => line.Debit));
        Assert.Equal(10.01m, result.Lines.Sum(line => line.Credit));
        Assert.Contains(result.Lines, line => line.AccountId == debitAccount1 && line.Debit == 6.01m);
        Assert.Contains(result.Lines, line => line.AccountId == debitAccount2 && line.Debit == 4m);
    }

    [Fact]
    public void AllocateRejectsSubMinorUnitSplitsInsteadOfPostingAnUnbalancedJournal()
    {
        var result = AccountingPostingRuleMath.Allocate(
            0.01m,
            2,
            [
                new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Debit", 50m, 0),
                new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Debit", 50m, 1),
                new AccountingPostingRuleLineRequest(Guid.NewGuid(), "Credit", 100m, 0)
            ]);

        Assert.NotNull(result.Error);
        Assert.Empty(result.Lines);
    }
}
