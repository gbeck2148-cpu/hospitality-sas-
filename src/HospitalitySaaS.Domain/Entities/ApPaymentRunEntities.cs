namespace HospitalitySaaS.Domain.Entities;

public class ApSubledgerMovement : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AccountId { get; set; }
    public Guid JournalEntryId { get; set; }
    public string SourceType { get; set; } = string.Empty;
    public Guid SourceId { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal SignedDocumentAmount { get; set; }
    public decimal SignedBaseAmount { get; set; }
    public DateOnly PostingDate { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class SupplierPaymentRun : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BankAccountId { get; set; }
    public Guid? VenueId { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public DateOnly PaymentDate { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public string Status { get; set; } = "Draft";
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public DateTimeOffset? ApprovedAt { get; set; }
    public Guid? ReleasedByUserId { get; set; }
    public DateTimeOffset? ReleasedAt { get; set; }
}

public class SupplierPaymentRunItem : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PaymentRunId { get; set; }
    public Guid SupplierId { get; set; }
    public Guid? InvoiceId { get; set; }
    public Guid BeneficiaryId { get; set; }
    public bool IsAdvance { get; set; }
    public decimal InvoiceAmount { get; set; }
    public decimal WithholdingAmount { get; set; }
    public decimal NetAmount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Status { get; set; } = "Pending";
    public string? Error { get; set; }
    public Guid? JournalEntryId { get; set; }
    public Guid? AdvanceId { get; set; }
    public Guid? BankTransactionId { get; set; }
    public Guid? ReconciledByUserId { get; set; }
    public DateTimeOffset? ReconciledAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class SupplierPaymentAttempt : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PaymentRunItemId { get; set; }
    public int AttemptNumber { get; set; }
    public Guid GatewayConfigId { get; set; }
    public string Provider { get; set; } = string.Empty;
    public string TransactionId { get; set; } = string.Empty;
    public string? ProviderReference { get; set; }
    public decimal Amount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Status { get; set; } = "pending";
    public string? Error { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class SupplierPaymentAttemptEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AttemptId { get; set; }
    public Guid ActorUserId { get; set; }
    public string Status { get; set; } = string.Empty;
    public string? Detail { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class SupplierAdvance : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierId { get; set; }
    public Guid PaymentRunItemId { get; set; }
    public Guid AccountId { get; set; }
    public Guid JournalEntryId { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal OriginalAmount { get; set; }
    public decimal Balance { get; set; }
    public decimal OriginalBaseAmount { get; set; }
    public decimal BaseBalance { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class SupplierAdvanceApplication : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AdvanceId { get; set; }
    public Guid InvoiceId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public decimal Amount { get; set; }
    public decimal BaseAmount { get; set; }
    public Guid JournalEntryId { get; set; }
    public Guid AppliedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ApControlReconciliation : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public DateOnly AsOfDate { get; set; }
    public string Status { get; set; } = "Open";
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public Guid? SignedOffByUserId { get; set; }
    public DateTimeOffset? SignedOffAt { get; set; }
    public string? SignoffNote { get; set; }
}

public class ApControlReconciliationLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ReconciliationId { get; set; }
    public Guid AccountId { get; set; }
    public decimal SubledgerBalance { get; set; }
    public decimal GeneralLedgerBalance { get; set; }
    public decimal Variance { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ApControlReconciliationEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ReconciliationId { get; set; }
    public Guid ActorUserId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string? Note { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
