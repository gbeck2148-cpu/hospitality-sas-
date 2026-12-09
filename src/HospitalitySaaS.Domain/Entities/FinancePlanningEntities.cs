namespace HospitalitySaaS.Domain.Entities;

public class FinanceBudgetVersion : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public Guid? BasedOnVersionId { get; set; }
    public int FiscalYear { get; set; }
    public int VersionNumber { get; set; }
    public string Name { get; set; } = string.Empty;
    public string Status { get; set; } = "Draft";
    public string DriversJson { get; set; } = "{}";
    public DateOnly? BaselineFrom { get; set; }
    public DateOnly? BaselineTo { get; set; }
    public string DataTrustJson { get; set; } = "[]";
    public string? ProvisionalAcknowledgement { get; set; }
    public Guid CreatedByUserId { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public Guid? LockedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
    public DateTimeOffset? SubmittedAt { get; set; }
    public DateTimeOffset? ApprovedAt { get; set; }
    public DateTimeOffset? LockedAt { get; set; }
}

public class FinanceBudgetLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BudgetVersionId { get; set; }
    public DateOnly PeriodStart { get; set; }
    public Guid AccountId { get; set; }
    public Guid? DepartmentId { get; set; }
    public decimal Amount { get; set; }
    public string DriverType { get; set; } = "Manual";
    public string DriverInputsJson { get; set; } = "{}";
    public string? Commentary { get; set; }
}

public class FinanceBudgetEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BudgetVersionId { get; set; }
    public Guid ActorUserId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string? Comment { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinanceBudgetApproval : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BudgetVersionId { get; set; }
    public Guid ApproverUserId { get; set; }
    public string Decision { get; set; } = string.Empty;
    public string Comment { get; set; } = string.Empty;
    public DateTimeOffset DecidedAt { get; set; }
}

public class FinanceForecast : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public Guid? AccountId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string Measure { get; set; } = "Revenue";
    public string Method { get; set; } = "MovingAverage";
    public int WindowSize { get; set; }
    public int Horizon { get; set; }
    public DateOnly DataFrom { get; set; }
    public DateOnly DataTo { get; set; }
    public string DataTrustJson { get; set; } = "[]";
    public string MethodDetailsJson { get; set; } = "{}";
    public string AccuracyJson { get; set; } = "{}";
    public string? ProvisionalAcknowledgement { get; set; }
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FinanceForecastPoint : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ForecastId { get; set; }
    public DateOnly PeriodStart { get; set; }
    public decimal Estimate { get; set; }
    public decimal LowerBound { get; set; }
    public decimal UpperBound { get; set; }
    public decimal? BacktestActual { get; set; }
    public decimal? BacktestEstimate { get; set; }
}

public class FinancePlanningScenario : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public Guid BaseBudgetVersionId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string AssumptionsJson { get; set; } = "{}";
    public string ReportJson { get; set; } = "{}";
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
