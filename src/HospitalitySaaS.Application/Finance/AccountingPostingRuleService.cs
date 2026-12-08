using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record AccountingPostingRuleView(
    Guid Id,
    string EventType,
    Guid? VenueId,
    string? DepartmentCode,
    string? TaxCode,
    bool IsActive,
    IReadOnlyList<AccountingPostingRuleLineRequest> Lines);

public sealed class AccountingPostingRuleService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public AccountingPostingRuleService(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<IReadOnlyList<AccountingPostingRuleView>> ListAsync(CancellationToken ct)
    {
        var rules = await _db.AccountingPostingRules.AsNoTracking()
            .OrderBy(rule => rule.EventType)
            .ThenBy(rule => rule.VenueId)
            .ThenBy(rule => rule.DepartmentCode)
            .ThenBy(rule => rule.TaxCode)
            .ToListAsync(ct);
        var lines = new List<AccountingPostingRuleLine>();
        foreach (var rule in rules)
        {
            var ruleLines = await _db.AccountingPostingRuleLines.AsNoTracking()
                .Where(line => line.RuleId == rule.Id)
                .OrderBy(line => line.LineOrder)
                .ToListAsync(ct);
            lines.AddRange(ruleLines);
        }

        return rules.Select(rule => new AccountingPostingRuleView(
            rule.Id,
            rule.EventType,
            rule.VenueId,
            rule.DepartmentCode,
            rule.TaxCode,
            rule.IsActive,
            lines.Where(line => line.RuleId == rule.Id)
                .Select(line => new AccountingPostingRuleLineRequest(
                    line.AccountId, line.Side, line.AllocationPercent, line.LineOrder))
                .ToArray())).ToArray();
    }

    public async Task<FinanceOperationResult> CreateAsync(
        SaveAccountingPostingRuleRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new FinanceOperationResult(false, "No tenant resolved for this request.");
        if (string.IsNullOrWhiteSpace(request.EventType))
            return new FinanceOperationResult(false, "Event type is required.");
        var eventType = request.EventType.Trim().ToLowerInvariant();
        if (eventType.Length is < 1 or > 100)
            return new FinanceOperationResult(false, "Event type must be between 1 and 100 characters.");
        if (request.Lines is null)
            return new FinanceOperationResult(false, "Posting rule lines are required.");
        var lineValidationError = AccountingPostingRuleMath.Validate(request.Lines);
        if (lineValidationError is not null)
            return new FinanceOperationResult(false, lineValidationError);

        var departmentCode = NormalizeOptionalCode(request.DepartmentCode);
        var taxCode = NormalizeOptionalCode(request.TaxCode);
        var duplicate = await _db.AccountingPostingRules.AnyAsync(rule =>
            rule.EventType == eventType &&
            rule.VenueId == request.VenueId &&
            rule.DepartmentCode == departmentCode &&
            rule.TaxCode == taxCode, ct);
        if (duplicate)
            return new FinanceOperationResult(false, "A posting rule already exists for this event and selector scope.");

        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return new FinanceOperationResult(false, "Venue not found in this tenant.");
        var accountIds = request.Lines.Select(line => line.AccountId).Distinct().ToList();
        var accounts = new List<ChartOfAccount>(accountIds.Count);
        foreach (var accountId in accountIds)
        {
            var account = await _db.ChartOfAccounts.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == accountId && item.IsActive, ct);
            if (account is null)
                return new FinanceOperationResult(false, "Every rule account must be active and valid for the rule's tenant and venue scope.");
            accounts.Add(account);
        }
        if (accounts.Any(account => account.VenueId is not null && account.VenueId != request.VenueId))
            return new FinanceOperationResult(false, "Every rule account must be active and valid for the rule's tenant and venue scope.");

        var now = DateTimeOffset.UtcNow;
        var rule = new AccountingPostingRule
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            EventType = eventType,
            VenueId = request.VenueId,
            DepartmentCode = departmentCode,
            TaxCode = taxCode,
            IsActive = true,
            CreatedByUserId = actorUserId,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.AccountingPostingRules.Add(rule);
        await _db.SaveChangesAsync(ct);
        _db.AccountingPostingRuleLines.AddRange(request.Lines.Select(line =>
            new AccountingPostingRuleLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                RuleId = rule.Id,
                AccountId = line.AccountId,
                Side = line.Side,
                AllocationPercent = line.AllocationPercent,
                LineOrder = line.LineOrder
            }));
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, rule.Id);
    }

    public async Task<FinanceOperationResult> SetActiveAsync(
        Guid ruleId,
        bool isActive,
        CancellationToken ct)
    {
        var rule = await _db.AccountingPostingRules
            .FirstOrDefaultAsync(item => item.Id == ruleId, ct);
        if (rule is null)
            return new FinanceOperationResult(false, "Posting rule not found.", NotFound: true);
        if (rule.IsActive == isActive)
            return new FinanceOperationResult(true, null, rule.Id, AlreadyApplied: true);
        rule.IsActive = isActive;
        rule.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, rule.Id);
    }

    private static string? NormalizeOptionalCode(string? code) =>
        string.IsNullOrWhiteSpace(code) ? null : code.Trim().ToUpperInvariant();
}
