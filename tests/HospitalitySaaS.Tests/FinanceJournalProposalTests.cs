using HospitalitySaaS.Api.Controllers;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FinanceJournalProposalTests
{
    [Fact]
    public void ProposalMustMatchTheExactJournalTarget()
    {
        var journalId = Guid.NewGuid();

        Assert.True(
            FinanceController.ProposalTargetsJournal(
                "JournalEntry",
                journalId,
                journalId));
        Assert.False(
            FinanceController.ProposalTargetsJournal(
                "JournalEntry",
                Guid.NewGuid(),
                journalId));
        Assert.False(
            FinanceController.ProposalTargetsJournal(
                "Invoice",
                journalId,
                journalId));
        Assert.False(
            FinanceController.ProposalTargetsJournal(
                "JournalEntry",
                null,
                journalId));
    }

    [Fact]
    public void PeriodProposalMustMatchTheExactAccountingPeriod()
    {
        var periodId = Guid.NewGuid();

        Assert.True(
            FinanceController.ProposalTargetsAccountingPeriod(
                "AccountingPeriod",
                periodId,
                periodId));
        Assert.False(
            FinanceController.ProposalTargetsAccountingPeriod(
                "AccountingPeriod",
                Guid.NewGuid(),
                periodId));
        Assert.False(
            FinanceController.ProposalTargetsAccountingPeriod(
                "JournalEntry",
                periodId,
                periodId));
    }
}
