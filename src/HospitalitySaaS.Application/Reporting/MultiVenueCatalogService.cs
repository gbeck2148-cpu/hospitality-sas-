using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Reporting;

public sealed record CatalogItemDto(
    Guid Id, string? Sku, string Name, string ItemType, JsonElement DefaultPayload,
    int PublishedRevision, bool IsActive);

public sealed record VenueCatalogStateDto(
    Guid CatalogItemId, Guid VenueId, bool IsInherited, int SourceRevision,
    JsonElement EffectivePayload, IReadOnlyList<string> ConflictFields);

public sealed class MultiVenueCatalogService(AppDbContext db)
{
    public async Task<GroupCatalogItem> CreateOrUpdateAsync(
        Guid tenantId,
        Guid? id,
        string? sku,
        string name,
        string itemType,
        JsonElement defaultPayload,
        CancellationToken ct)
    {
        if (tenantId == Guid.Empty)
            throw new InvalidOperationException("Tenant is required.");
        if (string.IsNullOrWhiteSpace(name) ||
            itemType is not ("Inventory" or "Recipe" or "Menu" or "Supplier" or "PriceList"))
            throw new ArgumentException("Valid catalog name and item type are required.");

        GroupCatalogItem? item = null;
        if (id is Guid itemId)
            item = await db.GroupCatalogItems.FirstOrDefaultAsync(candidate => candidate.Id == itemId, ct);
        item ??= new GroupCatalogItem
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        item.Sku = string.IsNullOrWhiteSpace(sku) ? null : sku.Trim();
        item.Name = name.Trim();
        item.ItemType = itemType;
        item.DefaultPayload = defaultPayload.GetRawText();
        item.PublishedRevision++;
        item.IsActive = true;
        item.UpdatedAt = DateTimeOffset.UtcNow;
        if (item.Id == Guid.Empty)
            item.Id = Guid.NewGuid();
        if (db.Entry(item).State == EntityState.Detached)
            db.GroupCatalogItems.Add(item);
        await db.SaveChangesAsync(ct);
        return item;
    }

    public async Task<IReadOnlyList<VenueCatalogStateDto>> PublishAsync(
        Guid tenantId,
        Guid catalogItemId,
        CancellationToken ct)
    {
        var item = await db.GroupCatalogItems.FirstOrDefaultAsync(
            candidate => candidate.Id == catalogItemId && candidate.TenantId == tenantId, ct)
            ?? throw new KeyNotFoundException("Catalog item was not found.");

        var venues = await db.Venues.AsNoTracking()
            .Select(venue => venue.Id)
            .ToListAsync(ct);
        var overrides = await db.VenueCatalogOverrides
            .Where(candidate => candidate.CatalogItemId == catalogItemId)
            .ToListAsync(ct);
        var overrideByVenue = overrides.ToDictionary(candidate => candidate.VenueId);
        var defaultPayload = JsonDocument.Parse(item.DefaultPayload).RootElement;
        var states = new List<VenueCatalogStateDto>();

        foreach (var venueId in venues)
        {
            overrideByVenue.TryGetValue(venueId, out var overrideRow);
            if (overrideRow is null)
            {
                states.Add(new VenueCatalogStateDto(
                    catalogItemId, venueId, true, item.PublishedRevision,
                    defaultPayload.Clone(), []));
                continue;
            }

            var overridePayload = JsonDocument.Parse(overrideRow.OverridePayload).RootElement;
            var conflictFields = overridePayload.EnumerateObject()
                .Where(field => defaultPayload.TryGetProperty(field.Name, out _))
                .Select(field => field.Name)
                .Distinct(StringComparer.Ordinal)
                .ToArray();
            overrideRow.SourceRevision = item.PublishedRevision;
            overrideRow.UpdatedAt = DateTimeOffset.UtcNow;
            if (conflictFields.Length > 0)
                db.Set<CatalogPublicationConflict>().Add(new CatalogPublicationConflict
                {
                    Id = Guid.NewGuid(),
                    TenantId = tenantId,
                    CatalogItemId = catalogItemId,
                    VenueId = venueId,
                    Revision = item.PublishedRevision,
                    ConflictFields = conflictFields
                });
            states.Add(new VenueCatalogStateDto(
                catalogItemId, venueId, false, item.PublishedRevision,
                overridePayload.Clone(), conflictFields));
        }
        await db.SaveChangesAsync(ct);
        return states;
    }
}
