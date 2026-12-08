using HospitalitySaaS.Application.Suppliers;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class ProcurementApprovalResolverTests
{
    [Fact]
    public void ResolveRulesSelectsHighestPriorityAndMostSpecificMatchingScope()
    {
        var venueId = Guid.NewGuid();
        var rules = new[]
        {
            Rule(null, null, priority: 1, step: 1, role: "Owner"),
            Rule(venueId, null, priority: 2, step: 1, role: "Manager"),
            Rule(venueId, "Kitchen", priority: 2, step: 1, role: "Finance"),
            Rule(venueId, "Kitchen", priority: 3, step: 1, role: "Controller")
        };

        var selected = ProcurementApprovalResolver.ResolveRules(
            rules, venueId, " Kitchen ", "GHS", 500m);

        Assert.Collection(selected, rule => Assert.Equal("Controller", rule.ApproverRole));
    }

    [Fact]
    public void ResolveRulesHonorsCurrencyAndExclusiveUpperThreshold()
    {
        var rules = new[]
        {
            Rule(null, null, priority: 1, step: 1, role: "Low", minimum: 0, maximum: 100),
            Rule(null, null, priority: 1, step: 1, role: "High", minimum: 100, maximum: null)
        };

        var selected = ProcurementApprovalResolver.ResolveRules(rules, null, null, " ghs ", 100m);

        Assert.Collection(selected, rule => Assert.Equal("High", rule.ApproverRole));
        Assert.Empty(ProcurementApprovalResolver.ResolveRules(rules, null, null, "USD", 100m));
    }

    [Fact]
    public void ResolveRulesKeepsDistinctStepsAtWinningScopeAsApprovalChain()
    {
        var venueId = Guid.NewGuid();
        var selected = ProcurementApprovalResolver.ResolveRules(
            [
                Rule(venueId, null, priority: 5, step: 1, role: "Manager"),
                Rule(venueId, null, priority: 5, step: 2, role: "Owner"),
                Rule(null, null, priority: 5, step: 1, role: "Global")
            ],
            venueId,
            null,
            "GHS",
            20m);

        Assert.Equal(["Manager", "Owner"], selected.Select(rule => rule.ApproverRole));
    }

    [Fact]
    public void ResolveApproverUsesDelegateOnlyDuringConfiguredWindow()
    {
        var approver = Guid.NewGuid();
        var delegateUser = Guid.NewGuid();
        var start = DateTimeOffset.Parse("2025-05-01T10:00:00Z");
        var end = start.AddHours(1);
        var delegation = new ProcurementDelegationCandidate(approver, delegateUser, start, end);

        Assert.Equal(delegateUser, ProcurementApprovalResolver.ResolveApprover(approver, [delegation], start));
        Assert.Equal(approver, ProcurementApprovalResolver.ResolveApprover(approver, [delegation], end));
    }

    private static ProcurementApprovalRuleCandidate Rule(
        Guid? venueId,
        string? department,
        int priority,
        int step,
        string role,
        decimal minimum = 0,
        decimal? maximum = null) =>
        new(venueId, department, "GHS", minimum, maximum, priority, step, role);
}
