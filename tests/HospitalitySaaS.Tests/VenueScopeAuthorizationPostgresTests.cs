using System.Security.Claims;
using EFCore.NamingConventions;
using HospitalitySaaS.Api.Authorization;
using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.Routing;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class VenueScopeAuthorizationPostgresTests
{
    [Fact]
    public async Task VenueAndEntityAssignmentsRestrictApiAccessAndLegacyUsersRemainUnrestricted()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING");
        Assert.False(string.IsNullOrWhiteSpace(connectionString),
            "INVENTORY_TEST_CONNECTION_STRING must reference a migrated PostgreSQL test database.");

        var tenantId = Guid.NewGuid();
        var otherTenantId = Guid.NewGuid();
        var entityId = Guid.NewGuid();
        var otherEntityId = Guid.NewGuid();
        var venueOneId = Guid.NewGuid();
        var venueTwoId = Guid.NewGuid();
        var venueThreeId = Guid.NewGuid();
        var otherTenantVenueId = Guid.NewGuid();
        var departmentId = Guid.NewGuid();
        var venueManagerId = Guid.NewGuid();
        var entityFinanceId = Guid.NewGuid();
        var departmentManagerId = Guid.NewGuid();
        var legacyManagerId = Guid.NewGuid();
        var legacyRoleManagerId = Guid.NewGuid();
        var subdomain = $"scope-{tenantId:N}";
        var otherSubdomain = $"scope-{otherTenantId:N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES
                (@tenantId, 'Multi venue test', @subdomain, 'USA', 'USD', 'UTC'),
                (@otherTenantId, 'Other tenant test', @otherSubdomain, 'USA', 'USD', 'UTC');
            INSERT INTO legal_entities (id, tenant_id, code, name, functional_currency_code)
            VALUES
                (@entityId, @tenantId, 'LE-1', 'Entity one', 'USD'),
                (@otherEntityId, @tenantId, 'LE-2', 'Entity two', 'USD');
            INSERT INTO venues (id, tenant_id, legal_entity_id, name, venue_type)
            VALUES
                (@venueOneId, @tenantId, @entityId, 'Venue one', 'Restaurant'),
                (@venueTwoId, @tenantId, @entityId, 'Venue two', 'Restaurant'),
                (@venueThreeId, @tenantId, @otherEntityId, 'Venue three', 'Restaurant'),
                (@otherTenantVenueId, @otherTenantId, NULL, 'Other tenant venue', 'Restaurant');
            INSERT INTO departments (id, tenant_id, venue_id, code, name)
            VALUES (@departmentId, @tenantId, @venueOneId, 'KITCHEN', 'Kitchen');
            INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
            VALUES
                (@venueManagerId, @tenantId, @venueManagerEmail, 'test-hash', 'Manager'),
                (@entityFinanceId, @tenantId, @entityFinanceEmail, 'test-hash', 'Manager'),
                (@departmentManagerId, @tenantId, @departmentManagerEmail, 'test-hash', 'Manager'),
                (@legacyManagerId, @tenantId, @legacyManagerEmail, 'test-hash', 'Manager'),
                (@legacyRoleManagerId, @tenantId, @legacyRoleManagerEmail, 'test-hash', 'Manager');
            INSERT INTO tenant_scoped_role_assignments (
                tenant_id, user_account_id, job_role, scope_type, venue_id
            ) VALUES (@tenantId, @venueManagerId, 'InventoryPurchasing', 'Venue', @venueOneId);
            INSERT INTO tenant_scoped_role_assignments (
                tenant_id, user_account_id, job_role, scope_type, legal_entity_id
            ) VALUES (@tenantId, @entityFinanceId, 'Finance', 'LegalEntity', @entityId);
            INSERT INTO tenant_scoped_role_assignments (
                tenant_id, user_account_id, job_role, scope_type, department_id
            ) VALUES (@tenantId, @departmentManagerId, 'KitchenManager', 'Department', @departmentId);
            INSERT INTO tenant_scoped_role_assignments (
                tenant_id, user_account_id, job_role, scope_type, is_legacy
            ) VALUES
                (@tenantId, @venueManagerId, 'Manager', 'Tenant', TRUE),
                (@tenantId, @legacyRoleManagerId, 'Manager', 'Tenant', TRUE);
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantId", tenantId);
            seed.Parameters.AddWithValue("otherTenantId", otherTenantId);
            seed.Parameters.AddWithValue("subdomain", subdomain);
            seed.Parameters.AddWithValue("otherSubdomain", otherSubdomain);
            seed.Parameters.AddWithValue("entityId", entityId);
            seed.Parameters.AddWithValue("otherEntityId", otherEntityId);
            seed.Parameters.AddWithValue("venueOneId", venueOneId);
            seed.Parameters.AddWithValue("venueTwoId", venueTwoId);
            seed.Parameters.AddWithValue("venueThreeId", venueThreeId);
            seed.Parameters.AddWithValue("otherTenantVenueId", otherTenantVenueId);
            seed.Parameters.AddWithValue("departmentId", departmentId);
            seed.Parameters.AddWithValue("venueManagerId", venueManagerId);
            seed.Parameters.AddWithValue("entityFinanceId", entityFinanceId);
            seed.Parameters.AddWithValue("departmentManagerId", departmentManagerId);
            seed.Parameters.AddWithValue("legacyManagerId", legacyManagerId);
            seed.Parameters.AddWithValue("legacyRoleManagerId", legacyRoleManagerId);
            seed.Parameters.AddWithValue("venueManagerEmail", $"venue-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("entityFinanceEmail", $"finance-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("departmentManagerEmail", $"department-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("legacyManagerEmail", $"legacy-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("legacyRoleManagerEmail", $"legacy-role-{tenantId:N}@example.test");
            await seed.ExecuteNonQueryAsync();
        }

        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();
        await using (var tenantSetting = new NpgsqlCommand(
                         "SELECT set_config('app.current_tenant_id', @tenantId, TRUE)", connection, transaction))
        {
            tenantSetting.Parameters.AddWithValue("tenantId", tenantId.ToString());
            await tenantSetting.ExecuteNonQueryAsync();
        }

        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, subdomain);
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .Options;
        await using var db = new AppDbContext(options, tenantContext);
        await db.Database.UseTransactionAsync(transaction);
        var scopes = new VenueScopeAccessService(db);

        var venueAccess = await scopes.ResolveAsync(tenantId, venueManagerId, false, CancellationToken.None);
        Assert.True(venueAccess.IsRestricted);
        Assert.True(venueAccess.Allows(venueOneId));
        Assert.False(venueAccess.Allows(venueTwoId));
        Assert.False(venueAccess.Allows(venueThreeId));
        Assert.False(venueAccess.Allows(otherTenantVenueId));

        var entityAccess = await scopes.ResolveAsync(tenantId, entityFinanceId, false, CancellationToken.None);
        Assert.True(entityAccess.Allows(venueOneId));
        Assert.True(entityAccess.Allows(venueTwoId));
        Assert.False(entityAccess.Allows(venueThreeId));

        var departmentAccess = await scopes.ResolveAsync(tenantId, departmentManagerId, false, CancellationToken.None);
        Assert.True(departmentAccess.Allows(venueOneId));
        Assert.False(departmentAccess.Allows(venueTwoId));

        var legacyAccess = await scopes.ResolveAsync(tenantId, legacyManagerId, false, CancellationToken.None);
        Assert.False(legacyAccess.IsRestricted);
        var legacyRoleAccess = await scopes.ResolveAsync(
            tenantId, legacyRoleManagerId, false, CancellationToken.None);
        Assert.False(legacyRoleAccess.IsRestricted);

        var filter = new VenueScopeAuthorizationFilter(db, scopes);
        var allowedRequest = CreateFilterContext(venueManagerId, venueOneId);
        ActionExecutedContext? allowedExecution = null;
        await filter.OnActionExecutionAsync(
            allowedRequest,
            () =>
            {
                allowedExecution = CreateExecutedContext(allowedRequest, new { VenueId = venueOneId });
                return Task.FromResult(allowedExecution);
            });
        Assert.IsType<OkObjectResult>(allowedExecution?.Result);

        var crossVenueRequest = CreateFilterContext(venueManagerId, venueTwoId);
        var crossVenueNextCalled = false;
        await filter.OnActionExecutionAsync(
            crossVenueRequest,
            () =>
            {
                crossVenueNextCalled = true;
                return Task.FromResult(CreateExecutedContext(crossVenueRequest, new { VenueId = venueTwoId }));
            });
        Assert.IsType<ForbidResult>(crossVenueRequest.Result);
        Assert.False(crossVenueNextCalled);

        var leakingResponseRequest = CreateFilterContext(venueManagerId, venueOneId);
        ActionExecutedContext? leakingExecution = null;
        await filter.OnActionExecutionAsync(
            leakingResponseRequest,
            () =>
            {
                leakingExecution = CreateExecutedContext(leakingResponseRequest, new { VenueId = venueTwoId });
                return Task.FromResult(leakingExecution);
            });
        Assert.IsType<ForbidResult>(leakingExecution?.Result);

        var assignment = await db.TenantScopedRoleAssignments.FirstAsync(candidate =>
            candidate.UserAccountId == venueManagerId && candidate.ScopeType == "Venue");
        assignment.IsActive = false;
        await db.SaveChangesAsync();
        Assert.True(await db.AuditLogs.AsNoTracking().AnyAsync(log =>
            log.TenantId == tenantId &&
            log.TableName == "tenant_scoped_role_assignments" &&
            log.RowId == assignment.Id &&
            log.Operation == "UPDATE" &&
            log.OldData != null &&
            log.NewData != null));

        await transaction.RollbackAsync();
    }

    private static ActionExecutingContext CreateFilterContext(Guid userId, Guid requestedVenueId)
    {
        var httpContext = new DefaultHttpContext();
        httpContext.Request.Method = HttpMethods.Get;
        httpContext.Request.QueryString = new QueryString($"?venueId={requestedVenueId}");
        httpContext.User = new ClaimsPrincipal(new ClaimsIdentity(
        [
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, nameof(UserRole.Manager))
        ], "test"));
        var routeData = new RouteData();
        routeData.Values["controller"] = "Inventory";
        routeData.Values["action"] = "List";
        var actionContext = new ActionContext(httpContext, routeData, new ActionDescriptor());
        var controller = new TestController();
        var filters = new List<IFilterMetadata>();
        return new ActionExecutingContext(
            actionContext,
            filters,
            new Dictionary<string, object?>(),
            controller);
    }

    private static ActionExecutedContext CreateExecutedContext(ActionExecutingContext context, object value)
    {
        var executed = new ActionExecutedContext(context, context.Filters, context.Controller)
        {
            Result = new OkObjectResult(value)
        };
        return executed;
    }

    private sealed class TestController : ControllerBase
    {
    }
}
