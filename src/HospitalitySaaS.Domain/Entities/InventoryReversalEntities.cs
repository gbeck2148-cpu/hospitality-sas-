namespace HospitalitySaaS.Domain.Entities;

public sealed class InventoryTransferReversal : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid TransferId { get; set; }
    public Guid ActorUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
    public Guid IdempotencyKey { get; set; }
    public Guid? ReversalJournalEntryId { get; set; }
    public string LinesJson { get; set; } = "[]";
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class InventoryWasteReversal : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid WasteDocumentId { get; set; }
    public Guid ActorUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
    public Guid IdempotencyKey { get; set; }
    public Guid? ReversalJournalEntryId { get; set; }
    public string LinesJson { get; set; } = "[]";
    public DateTimeOffset CreatedAt { get; set; }
}
