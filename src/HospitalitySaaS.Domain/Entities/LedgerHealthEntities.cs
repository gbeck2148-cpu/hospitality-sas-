namespace HospitalitySaaS.Domain.Entities;

public class AccountingPeriodEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PeriodId { get; set; }
    public Guid ActorUserId { get; set; }
    public string OldStatus { get; set; } = string.Empty;
    public string NewStatus { get; set; } = string.Empty;
    public string? Reason { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class LedgerHealthRun : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public DateTimeOffset RunAt { get; set; }
    public string Status { get; set; } = "Running";
    public int FindingCount { get; set; }
    public Guid? CreatedByUserId { get; set; }
    public string? FailureReason { get; set; }
    public Guid? PeriodId { get; set; }
    public Guid? VenueId { get; set; }
}

public class LedgerHealthFinding : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid RunId { get; set; }
    public string Category { get; set; } = string.Empty;
    public string? SourceType { get; set; }
    public Guid? SourceId { get; set; }
    public string Details { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinancialAuditPlan : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Scope { get; set; } = string.Empty;
    public DateOnly PeriodStart { get; set; }
    public DateOnly PeriodEnd { get; set; }
    public DateOnly? DueDate { get; set; }
    public string Status { get; set; } = "Draft";
    public Guid CreatedByUserId { get; set; }
    public Guid? SignOffByUserId { get; set; }
    public DateTimeOffset? SignOffAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinancialAuditFinding : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? PlanId { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string Severity { get; set; } = "Medium";
    public string Status { get; set; } = "Open";
    public Guid? ManagementOwnerUserId { get; set; }
    public DateOnly? DueDate { get; set; }
    public string? ManagementResponse { get; set; }
    public Guid CreatedByUserId { get; set; }
    public Guid? SignOffByUserId { get; set; }
    public DateTimeOffset? SignOffAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinancialAuditEvidence : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? PlanId { get; set; }
    public Guid? FindingId { get; set; }
    public string Title { get; set; } = string.Empty;
    public string? Description { get; set; }
    public string Reference { get; set; } = string.Empty;
    public Guid UploadedByUserId { get; set; }
    public DateTimeOffset UploadedAt { get; set; }
}
