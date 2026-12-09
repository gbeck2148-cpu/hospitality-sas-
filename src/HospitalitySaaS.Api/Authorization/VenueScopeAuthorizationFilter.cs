using System.Linq.Expressions;
using System.Reflection;
using System.Security.Claims;
using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Authorization;

public sealed class VenueScopeAuthorizationFilter(
    AppDbContext db,
    VenueScopeAccessService scopeAccess) : IAsyncActionFilter
{
    private static readonly HashSet<string> ResourceIdNames =
    [
        "id", "staffmemberid", "inventoryitemid", "locationid", "inventorylocationid",
        "storeroomid", "inventorycountid", "wastedocumentid", "prepitemid", "orderid",
        "reservationid", "hotelreservationid", "roomid", "roomtypeid", "shiftid",
        "shiftassignmentid", "transferid", "requisitionid", "purchaseorderid",
        "menuitemid", "diningtableid", "diningsectionid"
    ];

    public async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
    {
        var principal = context.HttpContext.User;
        if (principal.Identity?.IsAuthenticated != true)
        {
            await next();
            return;
        }

        if (!Guid.TryParse(principal.FindFirstValue(ClaimTypes.NameIdentifier), out var userId))
        {
            context.Result = new ForbidResult();
            return;
        }

        if (context.RouteData.Values["controller"]?.ToString() == "Venues" &&
            context.RouteData.Values["action"]?.ToString() == "ListTimeZones")
        {
            await next();
            return;
        }

        var tenantId = db.CurrentTenantId;
        var role = principal.FindFirstValue(ClaimTypes.Role);
        var access = await scopeAccess.ResolveAsync(
            tenantId,
            userId,
            string.Equals(role, nameof(UserRole.Owner), StringComparison.Ordinal),
            context.HttpContext.RequestAborted);
        if (!access.IsRestricted)
        {
            await next();
            return;
        }

        var venueIds = new HashSet<Guid>();
        foreach (var query in context.HttpContext.Request.Query)
        {
            foreach (var value in query.Value)
            {
                if (!Guid.TryParse(value, out var id))
                    continue;
                var name = query.Key.ToLowerInvariant();
                if (name.EndsWith("venueid", StringComparison.Ordinal))
                {
                    venueIds.Add(id);
                }
                else if (name.EndsWith("departmentid", StringComparison.Ordinal))
                {
                    await AddDepartmentVenueAsync(id, venueIds, context.HttpContext.RequestAborted);
                }
                else if (name.EndsWith("legalentityid", StringComparison.Ordinal))
                {
                    await AddEntityVenuesAsync(id, venueIds, context.HttpContext.RequestAborted);
                }
                else if (name.EndsWith("locationid", StringComparison.Ordinal) ||
                         name.EndsWith("storeroomid", StringComparison.Ordinal))
                {
                    await AddLocationVenueAsync(id, venueIds, context.HttpContext.RequestAborted);
                }
            }
        }

        foreach (var argument in context.ActionArguments)
        {
            if (argument.Value is null)
                continue;
            await CollectArgumentScopeAsync(
                argument.Key,
                argument.Value,
                venueIds,
                context.HttpContext.RequestAborted);
            if (IsResourceIdName(argument.Key) && TryGuid(argument.Value, out var resourceId) &&
                !IsScopeIdName(argument.Key))
            {
                await AddResourceVenuesAsync(
                    resourceId,
                    argument.Key,
                    context.RouteData.Values["controller"]?.ToString(),
                    venueIds,
                    context.HttpContext.RequestAborted);
            }
        }

        if (venueIds.Count == 0 || venueIds.Any(id => !access.Allows(id)))
        {
            context.Result = new ForbidResult();
            return;
        }

        var executed = await next();
        if (executed.Exception is not null || !IsReadMethod(context.HttpContext.Request.Method))
            return;

        var responseValue = executed.Result switch
        {
            ObjectResult objectResult => objectResult.Value,
            JsonResult jsonResult => jsonResult.Value,
            _ => null
        };
        if (responseValue is not null &&
            !await ResponseIsWithinScopeAsync(
                responseValue,
                context.Controller.GetType().Name,
                access,
                new HashSet<object>(ReferenceEqualityComparer.Instance),
                context.HttpContext.RequestAborted))
        {
            executed.Result = new ForbidResult();
        }
    }

    private async Task CollectArgumentScopeAsync(
        string name,
        object value,
        HashSet<Guid> venueIds,
        CancellationToken cancellationToken)
    {
        var normalizedName = name.ToLowerInvariant();
        if (TryGuid(value, out var id))
        {
            if (normalizedName.EndsWith("venueid", StringComparison.Ordinal))
                venueIds.Add(id);
            else if (normalizedName.EndsWith("departmentid", StringComparison.Ordinal))
                await AddDepartmentVenueAsync(id, venueIds, cancellationToken);
            else if (normalizedName.EndsWith("legalentityid", StringComparison.Ordinal))
                await AddEntityVenuesAsync(id, venueIds, cancellationToken);
            else if (normalizedName.EndsWith("locationid", StringComparison.Ordinal) ||
                     normalizedName.EndsWith("storeroomid", StringComparison.Ordinal))
                await AddLocationVenueAsync(id, venueIds, cancellationToken);
            return;
        }

        if (value is string || value.GetType().IsPrimitive || value is DateOnly or DateTime or DateTimeOffset or Guid)
            return;
        if (value is System.Collections.IEnumerable collection)
        {
            foreach (var item in collection)
                if (item is not null)
                    await CollectObjectScopeAsync(item, venueIds, cancellationToken);
            return;
        }

        await CollectObjectScopeAsync(value, venueIds, cancellationToken);
    }

    private async Task CollectObjectScopeAsync(object value, HashSet<Guid> venueIds, CancellationToken cancellationToken)
    {
        foreach (var property in value.GetType().GetProperties(BindingFlags.Instance | BindingFlags.Public))
        {
            if (!property.CanRead || property.GetIndexParameters().Length > 0)
                continue;
            var propertyValue = property.GetValue(value);
            if (propertyValue is null || !TryGuid(propertyValue, out var id))
                continue;
            var normalizedName = property.Name.ToLowerInvariant();
            if (normalizedName.EndsWith("venueid", StringComparison.Ordinal))
                venueIds.Add(id);
            else if (normalizedName.EndsWith("departmentid", StringComparison.Ordinal))
                await AddDepartmentVenueAsync(id, venueIds, cancellationToken);
            else if (normalizedName.EndsWith("legalentityid", StringComparison.Ordinal))
                await AddEntityVenuesAsync(id, venueIds, cancellationToken);
            else if (normalizedName.EndsWith("locationid", StringComparison.Ordinal) ||
                     normalizedName.EndsWith("storeroomid", StringComparison.Ordinal))
                await AddLocationVenueAsync(id, venueIds, cancellationToken);
        }
    }

    private async Task AddDepartmentVenueAsync(Guid departmentId, HashSet<Guid> venueIds, CancellationToken cancellationToken)
    {
        var venueId = await db.Departments.AsNoTracking()
            .Where(department => department.Id == departmentId)
            .Select(department => department.VenueId)
            .FirstOrDefaultAsync(cancellationToken);
        if (venueId is Guid value)
            venueIds.Add(value);
    }

    private async Task AddEntityVenuesAsync(Guid legalEntityId, HashSet<Guid> venueIds, CancellationToken cancellationToken)
    {
        var ids = await db.Venues.AsNoTracking()
            .Where(venue => venue.LegalEntityId == legalEntityId)
            .Select(venue => venue.Id)
            .ToListAsync(cancellationToken);
        venueIds.UnionWith(ids);
    }

    private async Task AddLocationVenueAsync(Guid locationId, HashSet<Guid> venueIds, CancellationToken cancellationToken)
    {
        var venueId = await db.InventoryLocations.AsNoTracking()
            .Where(location => location.Id == locationId)
            .Select(location => (Guid?)location.VenueId)
            .FirstOrDefaultAsync(cancellationToken);
        if (venueId is Guid value)
            venueIds.Add(value);
    }

    private async Task AddResourceVenuesAsync(
        Guid id,
        string argumentName,
        string? controllerName,
        HashSet<Guid> venueIds,
        CancellationToken cancellationToken)
    {
        var venueIdsFound = new HashSet<Guid>();
        if (await db.Venues.AsNoTracking().AnyAsync(venue => venue.Id == id, cancellationToken))
            venueIdsFound.Add(id);

        var typeNames = ResolveEntityTypeNames(argumentName, controllerName);
        foreach (var entityType in db.Model.GetEntityTypes().Where(type => typeNames.Contains(type.ClrType.Name)))
        {
            var clrType = entityType.ClrType;
            var idProperty = clrType.GetProperty("Id");
            var venueProperty = clrType.GetProperty("VenueId");
            var setProperty = typeof(AppDbContext).GetProperties()
                .FirstOrDefault(property =>
                    property.PropertyType.IsGenericType &&
                    property.PropertyType.GetGenericTypeDefinition() == typeof(DbSet<>) &&
                    property.PropertyType.GenericTypeArguments[0] == clrType);
            if (!typeof(IMustHaveTenant).IsAssignableFrom(clrType) ||
                idProperty?.PropertyType != typeof(Guid) ||
                venueProperty is null ||
                venueProperty.PropertyType != typeof(Guid) && venueProperty.PropertyType != typeof(Guid?) ||
                setProperty?.GetValue(db) is not IQueryable source)
                continue;

            var parameter = Expression.Parameter(clrType, "row");
            var idExpression = Expression.Property(parameter, idProperty);
            Expression venueExpression = Expression.Property(parameter, venueProperty);
            if (venueExpression.Type == typeof(Guid))
                venueExpression = Expression.Convert(venueExpression, typeof(Guid?));
            var predicate = Expression.Lambda(
                Expression.Equal(idExpression, Expression.Constant(id)),
                parameter);
            var selector = Expression.Lambda(venueExpression, parameter);
            var filteredExpression = Expression.Call(
                typeof(Queryable),
                nameof(Queryable.Where),
                [clrType],
                source.Expression,
                Expression.Quote(predicate));
            var selectedExpression = Expression.Call(
                typeof(Queryable),
                nameof(Queryable.Select),
                [clrType, typeof(Guid?)],
                filteredExpression,
                Expression.Quote(selector));
            var query = source.Provider.CreateQuery<Guid?>(selectedExpression);
            var matches = await query.Where(value => value != null).Select(value => value!.Value)
                .ToListAsync(cancellationToken);
            venueIdsFound.UnionWith(matches);
        }

        var transfer = await db.InventoryTransfers.AsNoTracking()
            .Where(candidate => candidate.Id == id)
            .Select(candidate => new { candidate.SourceLocationId, candidate.DestinationLocationId })
            .FirstOrDefaultAsync(cancellationToken);
        if (transfer is not null)
        {
            await AddLocationVenueAsync(transfer.SourceLocationId, venueIdsFound, cancellationToken);
            await AddLocationVenueAsync(transfer.DestinationLocationId, venueIdsFound, cancellationToken);
        }

        venueIds.UnionWith(venueIdsFound);
    }

    private static HashSet<string> ResolveEntityTypeNames(string argumentName, string? controllerName)
    {
        var key = argumentName.ToLowerInvariant();
        if (key != "id")
            return key switch
            {
                "staffmemberid" => ["StaffMember"],
                "inventoryitemid" => ["InventoryItem"],
                "locationid" or "inventorylocationid" or "storeroomid" => ["InventoryLocation"],
                "inventorycountid" => ["InventoryCount"],
                "wastedocumentid" => ["InventoryWasteDocument"],
                "prepitemid" => ["PrepItem"],
                "orderid" => ["Order"],
                "reservationid" => ["Reservation", "HotelReservation"],
                "hotelreservationid" => ["HotelReservation"],
                "roomid" => ["HotelRoom"],
                "roomtypeid" => ["RoomType"],
                "shiftid" => ["OperationalShift"],
                "shiftassignmentid" => ["ShiftAssignment"],
                "requisitionid" => ["ProcurementRequisition"],
                "purchaseorderid" => ["PurchaseOrder"],
                "menuitemid" => ["MenuItem"],
                "diningtableid" => ["DiningTable"],
                "diningsectionid" => ["DiningSection"],
                _ => []
            };

        return controllerName switch
        {
            "Venues" or "VenuesController" => ["Venue"],
            "StaffMembers" or "StaffMembersController" => ["StaffMember"],
            "Inventory" or "InventoryController" => ["InventoryItem"],
            "InventoryCounts" or "InventoryCountsController" => ["InventoryCount"],
            "InventoryCostControl" or "InventoryCostControlController" =>
                ["InventoryLocation", "InventoryCount", "InventoryWasteDocument", "InventoryTransfer", "PrepItem"],
            "Orders" or "OrdersController" => ["Order"],
            "Reservations" or "ReservationsController" => ["Reservation"],
            "HotelPms" or "HotelPmsController" => ["HotelReservation", "HotelRoom", "RoomType"],
            "OperationalShifts" or "OperationalShiftsController" => ["OperationalShift"],
            "ShiftAssignments" or "ShiftAssignmentsController" => ["ShiftAssignment"],
            "Suppliers" or "SuppliersController" => ["ProcurementRequisition", "PurchaseOrder"],
            _ => []
        };
    }

    private async Task<bool> ResponseIsWithinScopeAsync(
        object value,
        string controllerName,
        VenueScopeAccess access,
        HashSet<object> visited,
        CancellationToken cancellationToken)
    {
        if (value is string || value.GetType().IsPrimitive || value is DateOnly or DateTime or DateTimeOffset or Guid)
            return true;
        if (!value.GetType().IsValueType && !visited.Add(value))
            return true;
        if (value is System.Collections.IEnumerable collection)
        {
            foreach (var item in collection)
                if (item is not null && !await ResponseIsWithinScopeAsync(
                        item, controllerName, access, visited, cancellationToken))
                    return false;
            return true;
        }

        foreach (var property in value.GetType().GetProperties(BindingFlags.Instance | BindingFlags.Public))
        {
            if (!property.CanRead || property.GetIndexParameters().Length > 0)
                continue;
            var propertyValue = property.GetValue(value);
            if (propertyValue is null)
                continue;
            var propertyName = property.Name.ToLowerInvariant();
            if (TryGuid(propertyValue, out var id))
            {
                if (propertyName == "venueid" && !access.Allows(id))
                    return false;
                if (controllerName == "VenuesController" && propertyName == "id" && !access.Allows(id))
                    return false;
                if (propertyName is "sourcelocationid" or "destinationlocationid" or "locationid" or "storeroomid")
                {
                    var locationVenueIds = new HashSet<Guid>();
                    await AddLocationVenueAsync(id, locationVenueIds, cancellationToken);
                    if (locationVenueIds.Any(locationVenueId => !access.Allows(locationVenueId)))
                        return false;
                }
            }
            else if (!propertyValue.GetType().IsPrimitive &&
                     propertyValue is not string &&
                     !await ResponseIsWithinScopeAsync(
                         propertyValue, controllerName, access, visited, cancellationToken))
            {
                return false;
            }
        }

        return true;
    }

    private static bool IsResourceIdName(string name) =>
        ResourceIdNames.Contains(name.Replace("_", string.Empty, StringComparison.Ordinal).ToLowerInvariant());

    private static bool IsScopeIdName(string name) =>
        name.EndsWith("VenueId", StringComparison.OrdinalIgnoreCase) ||
        name.EndsWith("DepartmentId", StringComparison.OrdinalIgnoreCase) ||
        name.EndsWith("LegalEntityId", StringComparison.OrdinalIgnoreCase) ||
        name.EndsWith("LocationId", StringComparison.OrdinalIgnoreCase) ||
        name.EndsWith("StoreRoomId", StringComparison.OrdinalIgnoreCase);

    private static bool TryGuid(object value, out Guid id)
    {
        if (value is Guid guid)
        {
            id = guid;
            return true;
        }
        id = default;
        return false;
    }

    private static bool IsReadMethod(string method) =>
        HttpMethods.IsGet(method) || HttpMethods.IsHead(method);
}
