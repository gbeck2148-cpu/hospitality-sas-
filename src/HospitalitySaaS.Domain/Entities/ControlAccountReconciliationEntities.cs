namespace HospitalitySaaS.Domain.Entities;

public class ControlAccountReconciliation : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string ReconciliationType { get; set; } = string.Empty;
    public Guid? VenueId { get; set; }
    public DateOnly AsOfDate { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Status { get; set; } = "Open";
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ControlAccountReconciliationLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ReconciliationId { get; set; }
    public Guid AccountId { get; set; }
    public string? SourceReference { get; set; }
    public decimal SubledgerBalance { get; set; }
    public decimal GeneralLedgerBalance { get; set; }
    public decimal Variance { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ControlAccountReconciliationEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ReconciliationId { get; set; }
    public Guid ActorUserId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string? Note { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
