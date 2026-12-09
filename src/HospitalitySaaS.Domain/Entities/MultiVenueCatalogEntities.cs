namespace HospitalitySaaS.Domain.Entities;

public sealed class GroupCatalogItem : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string? Sku { get; set; }
    public string Name { get; set; } = string.Empty;
    public string ItemType { get; set; } = "Inventory";
    public string DefaultPayload { get; set; } = "{}";
    public int PublishedRevision { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class VenueCatalogOverride : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid CatalogItemId { get; set; }
    public Guid VenueId { get; set; }
    public string OverridePayload { get; set; } = "{}";
    public int SourceRevision { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class VenueStockControl : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid VenueId { get; set; }
    public Guid? LocationId { get; set; }
    public decimal? ParLevel { get; set; }
    public decimal ReorderPoint { get; set; }
    public int LeadTimeDays { get; set; }
    public Guid? PreferredSupplierId { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class InterentityElimination : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? SourceEntityId { get; set; }
    public Guid? TargetEntityId { get; set; }
    public Guid? VenueId { get; set; }
    public string EliminationType { get; set; } = "Other";
    public string SourceDocumentType { get; set; } = string.Empty;
    public Guid SourceDocumentId { get; set; }
    public decimal Amount { get; set; }
    public string CurrencyCode { get; set; } = "USD";
    public DateOnly PeriodStart { get; set; }
    public DateOnly PeriodEnd { get; set; }
    public Guid? JournalEntryId { get; set; }
    public Guid? ReversalOfId { get; set; }
    public string Status { get; set; } = "Draft";
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class ReportExportAudit : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? ActorUserId { get; set; }
    public string ReportType { get; set; } = string.Empty;
    public string? ExportFormat { get; set; }
    public Guid? VenueId { get; set; }
    public Guid? LegalEntityId { get; set; }
    public string ScopeJson { get; set; } = "{}";
    public DateTimeOffset AccessedAt { get; set; }
}

public sealed class KpiDefinition
{
    public string KpiKey { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Formula { get; set; } = string.Empty;
    public string Unit { get; set; } = string.Empty;
    public string Definition { get; set; } = string.Empty;
    public DateTimeOffset UpdatedAt { get; set; }
}
