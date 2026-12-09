using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record FinancialAuditPlanRequest(
    string Title,
    string Scope,
    DateOnly PeriodStart,
    DateOnly PeriodEnd,
    DateOnly? DueDate,
    string Status);

public sealed record FinancialAuditFindingRequest(
    Guid? PlanId,
    string Title,
    string Description,
    string Severity,
    string Status,
    Guid? ManagementOwnerUserId,
    DateOnly? DueDate,
    string? ManagementResponse);

public sealed record FinancialAuditEvidenceRequest(
    Guid? PlanId,
    Guid? FindingId,
    string Title,
    string? Description,
    string Reference);

public sealed class FinancialAuditService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenant;

    public FinancialAuditService(AppDbContext db, ITenantContext tenant)
    {
        _db = db;
        _tenant = tenant;
    }

    public Task<List<FinancialAuditPlan>> PlansAsync(CancellationToken ct) =>
        _db.FinancialAuditPlans.AsNoTracking().OrderByDescending(plan => plan.CreatedAt).ToListAsync(ct);

    public Task<List<FinancialAuditFinding>> FindingsAsync(CancellationToken ct) =>
        _db.FinancialAuditFindings.AsNoTracking().OrderBy(finding => finding.DueDate).ThenByDescending(finding => finding.CreatedAt).ToListAsync(ct);

    public Task<List<FinancialAuditEvidence>> EvidenceAsync(CancellationToken ct) =>
        _db.FinancialAuditEvidence.AsNoTracking().OrderByDescending(item => item.UploadedAt).ToListAsync(ct);

    public async Task<FinanceOperationResult> CreatePlanAsync(FinancialAuditPlanRequest request, Guid actorId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.Title) || request.PeriodEnd < request.PeriodStart)
            return new FinanceOperationResult(false, "A title and valid audit period are required.");
        if (request.Status is not ("Draft" or "InProgress"))
            return new FinanceOperationResult(false, "Initial plan status must be Draft or InProgress.");
        if (_tenant.TenantId is not Guid tenantId)
            return new FinanceOperationResult(false, "No tenant resolved.");
        if (request.PeriodStart == default || request.PeriodEnd == default)
            return new FinanceOperationResult(false, "Audit period start and end are required.");
        var plan = new FinancialAuditPlan
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            Title = request.Title.Trim(),
            Scope = request.Scope.Trim(),
            PeriodStart = request.PeriodStart,
            PeriodEnd = request.PeriodEnd,
            DueDate = request.DueDate,
            Status = request.Status,
            CreatedByUserId = actorId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FinancialAuditPlans.Add(plan);
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, plan.Id);
    }

    public async Task<FinanceOperationResult> UpdatePlanAsync(Guid id, FinancialAuditPlanRequest request, CancellationToken ct)
    {
        var plan = await _db.FinancialAuditPlans.FirstOrDefaultAsync(item => item.Id == id, ct);
        if (plan is null) return new FinanceOperationResult(false, "Audit plan not found.", NotFound: true);
        if (plan.SignOffAt is not null) return new FinanceOperationResult(false, "A signed-off audit plan cannot be changed.");
        if (string.IsNullOrWhiteSpace(request.Title) ||
            request.Status is not ("Draft" or "InProgress" or "Completed"))
            return new FinanceOperationResult(false, "A title and valid unsigned audit plan status are required.");
        if (request.PeriodStart == default || request.PeriodEnd == default)
            return new FinanceOperationResult(false, "Audit period start and end are required.");
        if (request.PeriodEnd < request.PeriodStart) return new FinanceOperationResult(false, "Audit period end must not precede its start.");
        plan.Title = request.Title.Trim();
        plan.Scope = (request.Scope ?? string.Empty).Trim();
        plan.PeriodStart = request.PeriodStart;
        plan.PeriodEnd = request.PeriodEnd;
        plan.DueDate = request.DueDate;
        plan.Status = request.Status;
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, plan.Id);
    }

    public async Task<FinanceOperationResult> SignOffPlanAsync(Guid id, Guid actorId, CancellationToken ct)
    {
        var plan = await _db.FinancialAuditPlans.FirstOrDefaultAsync(item => item.Id == id, ct);
        if (plan is null) return new FinanceOperationResult(false, "Audit plan not found.", NotFound: true);
        if (plan.CreatedByUserId == actorId)
            return new FinanceOperationResult(false, "A different auditor must sign off this audit plan.");
        if (plan.Status != "Completed")
            return new FinanceOperationResult(false, "Complete the audit plan before sign-off.");
        var hasOpenFindings = await _db.FinancialAuditFindings.AnyAsync(
            finding => finding.PlanId == id && finding.Status != "Closed", ct);
        if (hasOpenFindings)
            return new FinanceOperationResult(false, "Close all linked findings before signing off this audit plan.");
        plan.Status = "SignedOff";
        plan.SignOffByUserId = actorId;
        plan.SignOffAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, plan.Id);
    }

    public async Task<FinanceOperationResult> CreateFindingAsync(FinancialAuditFindingRequest request, Guid actorId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.Title) || string.IsNullOrWhiteSpace(request.Description))
            return new FinanceOperationResult(false, "Finding title and description are required.");
        if (request.Severity is not ("Low" or "Medium" or "High" or "Critical"))
            return new FinanceOperationResult(false, "Invalid finding severity.");
        if (request.Status is not ("Open" or "ManagementResponse"))
            return new FinanceOperationResult(false, "New findings must start as Open or ManagementResponse.");
        if (_tenant.TenantId is not Guid tenantId)
            return new FinanceOperationResult(false, "No tenant resolved.");
        if (request.PlanId is Guid planId &&
            !await _db.FinancialAuditPlans.AnyAsync(plan => plan.Id == planId, ct))
            return new FinanceOperationResult(false, "The selected audit plan was not found.");
        if (request.ManagementOwnerUserId is Guid ownerId &&
            !await _db.UserAccounts.AnyAsync(user => user.Id == ownerId && user.IsActive, ct))
            return new FinanceOperationResult(false, "The selected management owner is not an active tenant user.");
        var finding = new FinancialAuditFinding
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            PlanId = request.PlanId,
            Title = request.Title.Trim(),
            Description = request.Description.Trim(),
            Severity = request.Severity,
            Status = request.Status,
            ManagementOwnerUserId = request.ManagementOwnerUserId,
            DueDate = request.DueDate,
            ManagementResponse = request.ManagementResponse?.Trim(),
            CreatedByUserId = actorId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FinancialAuditFindings.Add(finding);
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, finding.Id);
    }

    public async Task<FinanceOperationResult> UpdateFindingAsync(Guid id, FinancialAuditFindingRequest request, CancellationToken ct)
    {
        var finding = await _db.FinancialAuditFindings.FirstOrDefaultAsync(item => item.Id == id, ct);
        if (finding is null) return new FinanceOperationResult(false, "Finding not found.", NotFound: true);
        if (finding.SignOffAt is not null) return new FinanceOperationResult(false, "A signed-off finding cannot be changed.");
        if (string.IsNullOrWhiteSpace(request.Title) || string.IsNullOrWhiteSpace(request.Description))
            return new FinanceOperationResult(false, "Finding title and description are required.");
        if (request.Severity is not ("Low" or "Medium" or "High" or "Critical"))
            return new FinanceOperationResult(false, "Invalid finding severity.");
        if (request.Status is not ("Open" or "ManagementResponse" or "Resolved"))
            return new FinanceOperationResult(false, "Finding status can be Open, ManagementResponse, or Resolved before sign-off.");
        if (request.Status == "Resolved" && string.IsNullOrWhiteSpace(request.ManagementResponse))
            return new FinanceOperationResult(false, "A management response is required before resolution.");
        if (request.PlanId is Guid planId &&
            !await _db.FinancialAuditPlans.AnyAsync(plan => plan.Id == planId, ct))
            return new FinanceOperationResult(false, "The selected audit plan was not found.");
        if (request.ManagementOwnerUserId is Guid ownerId &&
            !await _db.UserAccounts.AnyAsync(user => user.Id == ownerId && user.IsActive, ct))
            return new FinanceOperationResult(false, "The selected management owner is not an active tenant user.");
        finding.PlanId = request.PlanId;
        finding.Title = request.Title.Trim();
        finding.Description = request.Description.Trim();
        finding.Severity = request.Severity;
        finding.Status = request.Status;
        finding.ManagementOwnerUserId = request.ManagementOwnerUserId;
        finding.DueDate = request.DueDate;
        finding.ManagementResponse = request.ManagementResponse?.Trim();
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, finding.Id);
    }

    public async Task<FinanceOperationResult> SignOffFindingAsync(Guid id, Guid actorId, CancellationToken ct)
    {
        var finding = await _db.FinancialAuditFindings.FirstOrDefaultAsync(item => item.Id == id, ct);
        if (finding is null) return new FinanceOperationResult(false, "Finding not found.", NotFound: true);
        if (finding.CreatedByUserId == actorId)
            return new FinanceOperationResult(false, "A different auditor must sign off this finding.");
        if (finding.Status != "Resolved")
            return new FinanceOperationResult(false, "Resolve the finding with a documented management response before sign-off.");
        finding.SignOffByUserId = actorId;
        finding.SignOffAt = DateTimeOffset.UtcNow;
        if (finding.Status == "Resolved") finding.Status = "Closed";
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, finding.Id);
    }

    public async Task<FinanceOperationResult> CreateEvidenceAsync(FinancialAuditEvidenceRequest request, Guid actorId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.Title) || string.IsNullOrWhiteSpace(request.Reference))
            return new FinanceOperationResult(false, "Evidence title and reference are required.");
        if (_tenant.TenantId is not Guid tenantId)
            return new FinanceOperationResult(false, "No tenant resolved.");
        if (request.PlanId is Guid evidencePlanId &&
            !await _db.FinancialAuditPlans.AnyAsync(plan => plan.Id == evidencePlanId, ct))
            return new FinanceOperationResult(false, "The selected audit plan was not found.");
        if (request.FindingId is Guid evidenceFindingId &&
            !await _db.FinancialAuditFindings.AnyAsync(finding => finding.Id == evidenceFindingId, ct))
            return new FinanceOperationResult(false, "The selected audit finding was not found.");
        if (request.PlanId is Guid planId && request.FindingId is Guid findingId &&
            !await _db.FinancialAuditFindings.AnyAsync(
                finding => finding.Id == findingId && finding.PlanId == planId, ct))
            return new FinanceOperationResult(false, "The selected finding is not part of the selected audit plan.");
        var evidence = new FinancialAuditEvidence
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            PlanId = request.PlanId,
            FindingId = request.FindingId,
            Title = request.Title.Trim(),
            Description = request.Description?.Trim(),
            Reference = request.Reference.Trim(),
            UploadedByUserId = actorId,
            UploadedAt = DateTimeOffset.UtcNow
        };
        _db.FinancialAuditEvidence.Add(evidence);
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, evidence.Id);
    }
}
