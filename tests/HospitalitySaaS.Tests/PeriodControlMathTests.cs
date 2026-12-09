using HospitalitySaaS.Application.Finance;
using Xunit;

namespace HospitalitySaaS.Tests;

public class PeriodControlMathTests
{
    [Fact]
    public void CloseChecklistBlocksUntilEveryOutstandingAreaIsClear()
    {
        var clear = new PeriodCloseChecklist(Guid.NewGuid(), "Open", 0, 0, 0, 0, 0, 0, 0);
        var blocked = clear with { PendingPostingCount = 1 };

        Assert.True(clear.CanClose);
        Assert.False(blocked.CanClose);
    }

    [Fact]
    public void ReversalDefaultsToEarliestOpenPeriodAfterOriginalDate()
    {
        var date = new DateOnly(2025, 1, 15);
        var periods = new[]
        {
            (new DateOnly(2025, 1, 1), "Open"),
            (new DateOnly(2025, 2, 1), "Closed"),
            (new DateOnly(2025, 3, 1), "Open")
        };

        Assert.Equal(
            new DateOnly(2025, 3, 1),
            PeriodControlMath.NextOpenPeriodStart(periods, date));
    }

    [Fact]
    public void ReversalHasNoDefaultWhenThereIsNoLaterOpenPeriod()
    {
        var periods = new[] { (new DateOnly(2025, 1, 1), "Open") };

        Assert.Null(PeriodControlMath.NextOpenPeriodStart(periods, new DateOnly(2025, 1, 1)));
    }
}
