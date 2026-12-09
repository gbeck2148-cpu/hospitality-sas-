using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Auth;

public sealed record VenueScopeAccess(bool IsRestricted, IReadOnlySet<Guid> VenueIds)
{
    public bool Allows(Guid venueId) => !IsRestricted || VenueIds.Contains(venueId);
}

public sealed class VenueScopeAccessService(AppDbContext db)
{
    public async Task<VenueScopeAccess> ResolveAsync(
        Guid tenantId,
        Guid? userId,
        bool isOwner,
        CancellationToken cancellationToken)
    {
        if (isOwner || userId is null || tenantId == Guid.Empty)
            return Unrestricted();

        var hasAssignments = await db.TenantScopedRoleAssignments
            .IgnoreQueryFilters()
            .AnyAsync(assignment =>
                assignment.TenantId == tenantId &&
                assignment.UserAccountId == userId.Value,
                cancellationToken);
        if (!hasAssignments)
            return Unrestricted();

        var allAssignments = await db.TenantScopedRoleAssignments
            .Where(assignment => assignment.UserAccountId == userId.Value)
            .ToListAsync(cancellationToken);
        var configuredAssignments = allAssignments.Where(assignment => !assignment.IsLegacy).ToArray();
        if (configuredAssignments.Length == 0)
            return Unrestricted();

        var assignments = configuredAssignments.Where(assignment => assignment.IsActive).ToArray();
        if (assignments.Any(assignment => assignment.ScopeType == "Tenant"))
            return Unrestricted();

        var venueIds = new HashSet<Guid>(
            assignments
                .Where(assignment => assignment.ScopeType == "Venue" && assignment.VenueId != null)
                .Select(assignment => assignment.VenueId!.Value));
        var legalEntityIds = assignments
            .Where(assignment => assignment.ScopeType == "LegalEntity" && assignment.LegalEntityId != null)
            .Select(assignment => assignment.LegalEntityId!.Value)
            .ToList();
        var departmentIds = assignments
            .Where(assignment => assignment.ScopeType == "Department" && assignment.DepartmentId != null)
            .Select(assignment => assignment.DepartmentId!.Value)
            .ToList();

        if (legalEntityIds.Count > 0)
        {
            var entityVenueIds = await db.Venues.AsNoTracking()
                .Where(venue => venue.LegalEntityId != null && legalEntityIds.Contains(venue.LegalEntityId.Value))
                .Select(venue => venue.Id)
                .ToListAsync(cancellationToken);
            venueIds.UnionWith(entityVenueIds);
        }

        if (departmentIds.Count > 0)
        {
            var departmentVenueIds = await db.Departments.AsNoTracking()
                .Where(department => department.VenueId != null && departmentIds.Contains(department.Id))
                .Select(department => department.VenueId!.Value)
                .ToListAsync(cancellationToken);
            venueIds.UnionWith(departmentVenueIds);
        }

        return new VenueScopeAccess(true, venueIds);
    }

    public async Task<bool> HasScopedConfigurationAsync(Guid tenantId, Guid userId, CancellationToken cancellationToken) =>
        await db.TenantScopedRoleAssignments
            .IgnoreQueryFilters()
            .AnyAsync(assignment =>
                assignment.TenantId == tenantId &&
                assignment.UserAccountId == userId,
                cancellationToken);

    private static VenueScopeAccess Unrestricted() => new(false, new HashSet<Guid>());
}
