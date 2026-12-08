namespace HospitalitySaaS.Application.Suppliers;

public sealed record ProcurementApprovalRuleCandidate(
    Guid? VenueId,
    string? DepartmentCode,
    string CurrencyCode,
    decimal MinimumAmount,
    decimal? MaximumAmount,
    int Priority,
    int ApprovalStep,
    string ApproverRole);

public sealed record ProcurementDelegationCandidate(
    Guid DelegatorUserId,
    Guid DelegateUserId,
    DateTimeOffset ValidFrom,
    DateTimeOffset? ValidTo);

public static class ProcurementApprovalResolver
{
    public static IReadOnlyList<ProcurementApprovalRuleCandidate> ResolveRules(
        IEnumerable<ProcurementApprovalRuleCandidate> candidates,
        Guid? venueId,
        string? departmentCode,
        string currencyCode,
        decimal amount)
    {
        ArgumentNullException.ThrowIfNull(candidates);
        if (string.IsNullOrWhiteSpace(currencyCode))
            throw new ArgumentException("Currency code is required.", nameof(currencyCode));
        if (amount < 0)
            throw new ArgumentOutOfRangeException(nameof(amount), "Approval amount cannot be negative.");

        var normalizedCurrency = currencyCode.Trim().ToUpperInvariant();
        var normalizedDepartment = Normalize(departmentCode);
        var matches = candidates
            .Where(rule =>
                string.Equals(rule.CurrencyCode, normalizedCurrency, StringComparison.OrdinalIgnoreCase) &&
                amount >= rule.MinimumAmount &&
                (rule.MaximumAmount is null || amount < rule.MaximumAmount) &&
                (rule.VenueId is null || rule.VenueId == venueId) &&
                (Normalize(rule.DepartmentCode) is null ||
                 string.Equals(Normalize(rule.DepartmentCode), normalizedDepartment, StringComparison.OrdinalIgnoreCase)))
            .ToArray();
        if (matches.Length == 0)
            return [];

        var winningPriority = matches.Max(rule => rule.Priority);
        var priorityMatches = matches.Where(rule => rule.Priority == winningPriority).ToArray();
        var winningSpecificity = priorityMatches.Max(Specificity);
        var selected = priorityMatches
            .Where(rule => Specificity(rule) == winningSpecificity)
            .OrderBy(rule => rule.ApprovalStep)
            .ToArray();
        if (selected.Any(rule => rule.ApprovalStep <= 0 || string.IsNullOrWhiteSpace(rule.ApproverRole)) ||
            selected.Select(rule => rule.ApprovalStep).Distinct().Count() != selected.Length)
            throw new InvalidOperationException("The selected procurement approval rules have invalid or duplicate steps.");

        return selected;
    }

    public static Guid ResolveApprover(
        Guid approverUserId,
        IEnumerable<ProcurementDelegationCandidate> delegations,
        DateTimeOffset at)
    {
        ArgumentNullException.ThrowIfNull(delegations);
        if (approverUserId == Guid.Empty)
            throw new ArgumentException("Approver user ID is required.", nameof(approverUserId));

        var activeDelegates = delegations
            .Where(delegation =>
                delegation.DelegatorUserId == approverUserId &&
                delegation.ValidFrom <= at &&
                (delegation.ValidTo is null || at < delegation.ValidTo) &&
                delegation.DelegateUserId != approverUserId)
            .Select(delegation => delegation.DelegateUserId)
            .Distinct()
            .ToArray();
        if (activeDelegates.Length > 1)
            throw new InvalidOperationException("More than one active delegate is configured for this approver.");

        return activeDelegates.Length == 1 ? activeDelegates[0] : approverUserId;
    }

    private static int Specificity(ProcurementApprovalRuleCandidate rule) =>
        (rule.VenueId is null ? 0 : 1) + (Normalize(rule.DepartmentCode) is null ? 0 : 1);

    private static string? Normalize(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
