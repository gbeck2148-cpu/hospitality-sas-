namespace HospitalitySaaS.Application.Finance;

public sealed record AccountingPostingAllocationResult(
    IReadOnlyList<JournalLineRequest> Lines,
    string? Error);

public static class AccountingPostingRuleMath
{
    public static string? Validate(IReadOnlyList<AccountingPostingRuleLineRequest> lines)
    {
        if (lines.Count is < 2 or > 500)
            return "A posting rule requires between 2 and 500 allocation lines.";
        if (lines.Any(line =>
                line.AccountId == Guid.Empty ||
                line.LineOrder < 0 ||
                line.AllocationPercent <= 0 ||
                line.AllocationPercent > 100 ||
                decimal.Round(line.AllocationPercent, 6) != line.AllocationPercent ||
                line.Side is not ("Debit" or "Credit")))
            return "Rule lines require a valid account, side, positive allocation, and unique non-negative order.";
        if (lines.GroupBy(line => (line.Side, line.LineOrder)).Any(group => group.Count() > 1))
            return "Rule line order must be unique within each debit or credit side.";
        foreach (var side in new[] { "Debit", "Credit" })
        {
            if (lines.Where(line => line.Side == side).Sum(line => line.AllocationPercent) != 100m)
                return $"The {side.ToLowerInvariant()} allocations must total exactly 100 percent.";
        }
        return null;
    }

    public static AccountingPostingAllocationResult Allocate(
        decimal amount,
        int minorUnits,
        IReadOnlyList<AccountingPostingRuleLineRequest> ruleLines)
    {
        var validationError = Validate(ruleLines);
        if (validationError is not null)
            return new AccountingPostingAllocationResult([], validationError);
        if (minorUnits is < 0 or > 4 ||
            amount <= 0 ||
            decimal.Round(amount, minorUnits, MidpointRounding.AwayFromZero) != amount)
            return new AccountingPostingAllocationResult([], "Amount or currency precision is invalid.");

        var result = new List<JournalLineRequest>(ruleLines.Count);
        foreach (var side in new[] { "Debit", "Credit" })
        {
            var allocations = ruleLines.Where(line => line.Side == side)
                .OrderBy(line => line.LineOrder)
                .ToArray();
            var remaining = amount;
            for (var index = 0; index < allocations.Length; index++)
            {
                var line = allocations[index];
                var allocated = index == allocations.Length - 1
                    ? remaining
                    : decimal.Round(amount * line.AllocationPercent / 100m, minorUnits, MidpointRounding.AwayFromZero);
                if (allocated <= 0 || allocated > remaining)
                    return new AccountingPostingAllocationResult(
                        [],
                        "Posting rule allocation rounds to zero or exceeds the event amount.");
                remaining -= allocated;
                result.Add(new JournalLineRequest(
                    line.AccountId,
                    side == "Debit" ? allocated : 0,
                    side == "Credit" ? allocated : 0,
                    null));
            }
            if (remaining != 0)
                return new AccountingPostingAllocationResult(
                    [],
                    "Posting rule allocations do not balance at the currency's minor-unit precision.");
        }
        return new AccountingPostingAllocationResult(result, null);
    }
}
