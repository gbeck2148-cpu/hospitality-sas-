namespace HospitalitySaaS.Domain.Entities;

public class InventoryCostSetting : IMustHaveTenant
{
    public Guid TenantId { get; set; }
    public string ValuationMethod { get; set; } = "WeightedAverage";
    public DateTimeOffset UpdatedAt { get; set; }
}

public class InventoryActionIdempotencyRequest : IMustHaveTenant
{
    public Guid TenantId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string ActionType { get; set; } = string.Empty;
    public string RequestHash { get; set; } = string.Empty;
    public int ResponseStatusCode { get; set; }
    public string ResponseJson { get; set; } = string.Empty;
    public Guid? ActorUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryLocation : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VenueId { get; set; }
    public Guid? DepartmentId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string Code { get; set; } = string.Empty;
    public bool IsDefault { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryItemUnitConversion : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public string UnitCode { get; set; } = string.Empty;
    public string Dimension { get; set; } = string.Empty;
    public decimal BaseUnitsPerUnit { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryItemUnitConversionHistory : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public string UnitCode { get; set; } = string.Empty;
    public string Dimension { get; set; } = string.Empty;
    public decimal BaseUnitsPerUnit { get; set; }
    public DateTimeOffset EffectiveAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class RecipeCostHistory : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid RecipeVersionId { get; set; }
    public decimal CostPerPortion { get; set; }
    public string InputFingerprint { get; set; } = string.Empty;
    public DateTimeOffset EffectiveAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryBalance : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid LocationId { get; set; }
    public decimal Quantity { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class InventoryLot : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid LocationId { get; set; }
    public string LotCode { get; set; } = string.Empty;
    public DateTimeOffset ReceivedAt { get; set; }
    public DateOnly? ExpiresAt { get; set; }
    public decimal ReceivedQuantity { get; set; }
    public decimal RemainingQuantity { get; set; }
    public decimal UnitCost { get; set; }
    public decimal LandedCost { get; set; }
    public Guid? SupplierId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryCostLayer : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid LocationId { get; set; }
    public Guid? LotId { get; set; }
    public string SourceType { get; set; } = string.Empty;
    public Guid? SourceId { get; set; }
    public DateTimeOffset ReceivedAt { get; set; }
    public decimal OriginalQuantity { get; set; }
    public decimal RemainingQuantity { get; set; }
    public decimal UnitCost { get; set; }
    public decimal LandedCost { get; set; }
}

public class PrepItem : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VenueId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string OutputUnitCode { get; set; } = string.Empty;
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
}

public class RecipeVersion : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? MenuItemId { get; set; }
    public Guid? PrepItemId { get; set; }
    public int VersionNumber { get; set; }
    public DateTimeOffset EffectiveFrom { get; set; }
    public DateTimeOffset? EffectiveTo { get; set; }
    public decimal YieldQuantity { get; set; }
    public decimal PortionQuantity { get; set; } = 1;
    public string[] Allergens { get; set; } = [];
    public bool IsPublished { get; set; }
    public Guid? CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public ICollection<RecipeIngredient> Ingredients { get; set; } = new List<RecipeIngredient>();
}

public class RecipeIngredient : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid RecipeVersionId { get; set; }
    public Guid? InventoryItemId { get; set; }
    public Guid? PrepItemId { get; set; }
    public decimal Quantity { get; set; }
    public string UnitCode { get; set; } = string.Empty;
    public decimal YieldFactor { get; set; } = 1;
    public decimal TrimFactor { get; set; } = 1;
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryCostTransaction : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid LocationId { get; set; }
    public Guid? StockMovementId { get; set; }
    public string SourceType { get; set; } = string.Empty;
    public Guid? SourceId { get; set; }
    public decimal QuantityDelta { get; set; }
    public decimal ValueDelta { get; set; }
    public decimal UnitCost { get; set; }
    public Guid? JournalEntryId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryTransfer : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SourceLocationId { get; set; }
    public Guid DestinationLocationId { get; set; }
    public string Status { get; set; } = "Requested";
    public Guid? RequestedByUserId { get; set; }
    public Guid? DispatchedByUserId { get; set; }
    public Guid? ReceivedByUserId { get; set; }
    public DateTimeOffset RequestedAt { get; set; }
    public DateTimeOffset? DispatchedAt { get; set; }
    public DateTimeOffset? ReceivedAt { get; set; }
    public string? Notes { get; set; }
    public Guid? SourceJournalEntryId { get; set; }
    public Guid? DestinationJournalEntryId { get; set; }
    public ICollection<InventoryTransferLine> Lines { get; set; } = new List<InventoryTransferLine>();
}

public class InventoryTransferLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid TransferId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid? LotId { get; set; }
    public decimal RequestedQuantity { get; set; }
    public decimal? DispatchedQuantity { get; set; }
    public decimal? ReceivedQuantity { get; set; }
    public decimal? UnitCost { get; set; }
    public string? VarianceReason { get; set; }
}

public class InventoryWasteDocument : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VenueId { get; set; }
    public Guid LocationId { get; set; }
    public string Status { get; set; } = "Draft";
    public string ReasonCode { get; set; } = string.Empty;
    public string? Notes { get; set; }
    public string? PhotoUrl { get; set; }
    public Guid? CreatedByUserId { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? ApprovedAt { get; set; }
    public Guid? JournalEntryId { get; set; }
    public ICollection<InventoryWasteLine> Lines { get; set; } = new List<InventoryWasteLine>();
}

public class InventoryWasteLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid WasteDocumentId { get; set; }
    public Guid InventoryItemId { get; set; }
    public Guid? LotId { get; set; }
    public decimal Quantity { get; set; }
    public decimal? UnitCost { get; set; }
}

public class InventoryInterentityAccountMapping : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string SourceEntityCode { get; set; } = string.Empty;
    public string DestinationEntityCode { get; set; } = string.Empty;
    public Guid DueFromAccountId { get; set; }
    public Guid DueToAccountId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryEntityMapping : IMustHaveTenant
{
    public Guid TenantId { get; set; }
    public Guid VenueId { get; set; }
    public string EntityCode { get; set; } = string.Empty;
}
