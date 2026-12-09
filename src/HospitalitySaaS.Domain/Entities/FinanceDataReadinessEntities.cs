namespace HospitalitySaaS.Domain.Entities;

public class FinanceDataReadinessAssessment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PeriodId { get; set; }
    public Guid? VenueId { get; set; }
    public string Status { get; set; } = "Provisional";
    public DateTimeOffset EvaluatedAt { get; set; }
    public Guid EvaluatedByUserId { get; set; }
    public string EvidenceFingerprint { get; set; } = string.Empty;
}

public class FinanceDataReadinessEvidence : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AssessmentId { get; set; }
    public string CheckKey { get; set; } = string.Empty;
    public string Result { get; set; } = "Fail";
    public string Reason { get; set; } = string.Empty;
    public string EvidenceJson { get; set; } = "{}";
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinanceDataReadinessOverride : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AssessmentId { get; set; }
    public string ActionType { get; set; } = string.Empty;
    public string SourceDocumentType { get; set; } = string.Empty;
    public Guid SourceDocumentId { get; set; }
    public Guid ActorUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public class BankReconciliationSignoff : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BankReconciliationId { get; set; }
    public Guid SignedOffByUserId { get; set; }
    public string? Note { get; set; }
    public DateTimeOffset SignedOffAt { get; set; }
}
