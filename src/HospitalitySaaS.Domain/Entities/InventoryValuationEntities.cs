namespace HospitalitySaaS.Domain.Entities;

public class InventoryValuationOpeningBalance : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public DateTimeOffset EffectiveAt { get; set; }
    public decimal Quantity { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class InventoryStandardCostHistory : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid InventoryItemId { get; set; }
    public decimal StandardCost { get; set; }
    public DateOnly EffectiveFrom { get; set; }
    public string ChangeType { get; set; } = "Change";
    public DateTimeOffset CreatedAt { get; set; }
}
