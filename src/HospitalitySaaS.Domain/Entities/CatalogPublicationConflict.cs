namespace HospitalitySaaS.Domain.Entities;

public sealed class CatalogPublicationConflict : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid CatalogItemId { get; set; }
    public Guid VenueId { get; set; }
    public int Revision { get; set; }
    public string[] ConflictFields { get; set; } = [];
    public DateTimeOffset? ResolvedAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
