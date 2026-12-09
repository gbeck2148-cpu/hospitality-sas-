namespace HospitalitySaaS.Domain.Entities;

public class ProcurementRequisition : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VenueId { get; set; }
    public Guid RequestedByUserId { get; set; }
    public string? DepartmentCode { get; set; }
    public string? CostCenterCode { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal EstimatedTotal { get; set; }
    public string Title { get; set; } = string.Empty;
    public string? Notes { get; set; }
    public string Status { get; set; } = "Draft";
    public DateTimeOffset? SubmittedAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
    public ICollection<ProcurementRequisitionLine> Lines { get; set; } = new List<ProcurementRequisitionLine>();
}

public class ProcurementRequisitionLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid RequisitionId { get; set; }
    public Guid? InventoryItemId { get; set; }
    public Guid? PreferredSupplierId { get; set; }
    public string Description { get; set; } = string.Empty;
    public decimal Quantity { get; set; }
    public string? Unit { get; set; }
    public decimal EstimatedUnitCost { get; set; }
    public decimal EstimatedLineTotal { get; set; }
    public string? BudgetCode { get; set; }
    public string? CostCenterCode { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public ProcurementRequisition? Requisition { get; set; }
}

public class ProcurementApprovalRule : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public string? DepartmentCode { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal MinimumAmount { get; set; }
    public decimal? MaximumAmount { get; set; }
    public int Priority { get; set; }
    public int ApprovalStep { get; set; }
    public string ApproverRole { get; set; } = string.Empty;
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class ProcurementApprovalDelegation : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DelegatorUserId { get; set; }
    public Guid DelegateUserId { get; set; }
    public DateTimeOffset ValidFrom { get; set; }
    public DateTimeOffset? ValidTo { get; set; }
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ProcurementApprovalRequest : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string DocumentType { get; set; } = string.Empty;
    public Guid DocumentId { get; set; }
    public int ApprovalStep { get; set; }
    public string ApproverRole { get; set; } = string.Empty;
    public Guid? ApproverUserId { get; set; }
    public Guid RequestedByUserId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset RequestedAt { get; set; }
}

public class ProcurementApprovalDecision : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ApprovalRequestId { get; set; }
    public string Decision { get; set; } = string.Empty;
    public Guid DecidedByUserId { get; set; }
    public string? Reason { get; set; }
    public DateTimeOffset DecidedAt { get; set; }
}

public class PurchaseOrderAmendment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PurchaseOrderId { get; set; }
    public int Version { get; set; }
    public Guid ChangedByUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
    public string Snapshot { get; set; } = "{}";
    public DateTimeOffset CreatedAt { get; set; }
}

public class PurchaseOrderCommitment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PurchaseOrderId { get; set; }
    public string MovementType { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string SourceType { get; set; } = string.Empty;
    public Guid SourceId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public Guid? CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class SupplierPaymentBeneficiary : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierId { get; set; }
    public string Label { get; set; } = string.Empty;
    public string Provider { get; set; } = string.Empty;
    public string PartnerCode { get; set; } = string.Empty;
    public string AccountType { get; set; } = string.Empty;
    public string AccountName { get; set; } = string.Empty;
    public string AccountNumberProtected { get; set; } = string.Empty;
    public string AccountNumberMasked { get; set; } = string.Empty;
    public string CurrencyCode { get; set; } = string.Empty;
    public bool IsActive { get; set; } = true;
    public Guid ApprovedChangeRequestId { get; set; }
    public Guid ApprovedByUserId { get; set; }
    public DateTimeOffset ApprovedAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class SupplierBeneficiaryChangeRequest : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierId { get; set; }
    public Guid BeneficiaryId { get; set; }
    public string RequestedAction { get; set; } = string.Empty;
    public string Label { get; set; } = string.Empty;
    public string Provider { get; set; } = string.Empty;
    public string PartnerCode { get; set; } = string.Empty;
    public string AccountType { get; set; } = string.Empty;
    public string AccountName { get; set; } = string.Empty;
    public string AccountNumberProtected { get; set; } = string.Empty;
    public string AccountNumberMasked { get; set; } = string.Empty;
    public string CurrencyCode { get; set; } = string.Empty;
    public bool IsActive { get; set; }
    public string RequestSnapshotProtected { get; set; } = string.Empty;
    public Guid IdempotencyKey { get; set; }
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
