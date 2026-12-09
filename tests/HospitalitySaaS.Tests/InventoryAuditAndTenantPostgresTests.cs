using EFCore.NamingConventions;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class InventoryAuditAndTenantPostgresTests
{
    [InventoryPostgresFact]
    public async Task CostControlIsTenantIsolatedAndIdempotencyAndAuditAreAppendOnly()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var itemA = Guid.NewGuid();
        var itemB = Guid.NewGuid();
        var venueA = Guid.NewGuid();
        var venueB = Guid.NewGuid();
        var actorId = Guid.NewGuid();
        var idempotencyKey = Guid.NewGuid();
        var subdomainA = $"cost-a-{Guid.NewGuid():N}";
        var subdomainB = $"cost-b-{Guid.NewGuid():N}";
        var runtimeConnectionString = new NpgsqlConnectionStringBuilder(connectionString)
        {
            Username = "app_user",
            Password = Environment.GetEnvironmentVariable("INVENTORY_TEST_APP_USER_PASSWORD") ?? ""
        }.ConnectionString;

        try
        {
            await using (var seedConnection = new NpgsqlConnection(connectionString))
            {
                await seedConnection.OpenAsync();
                await using var seed = new NpgsqlCommand("""
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES
                        (@tenantA, 'Cost tenant A', @subdomainA, 'USA', 'USD', 'UTC'),
                        (@tenantB, 'Cost tenant B', @subdomainB, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES
                        (@venueA, @tenantA, 'Venue A', 'Restaurant'),
                        (@venueB, @tenantB, 'Venue B', 'Restaurant');
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, base_unit_code,
                         current_quantity, reorder_threshold, unit_cost)
                    VALUES
                        (@itemA, @tenantA, @venueA, 'Tenant A ingredient', 'Each', 'Each', 2, 0, 5),
                        (@itemB, @tenantB, @venueB, 'Tenant B ingredient', 'Each', 'Each', 2, 0, 8);
                    INSERT INTO inventory_cost_settings (tenant_id, valuation_method)
                    VALUES (@tenantA, 'WeightedAverage');
                    """, seedConnection);
                seed.Parameters.AddWithValue("tenantA", tenantA);
                seed.Parameters.AddWithValue("tenantB", tenantB);
                seed.Parameters.AddWithValue("subdomainA", subdomainA);
                seed.Parameters.AddWithValue("subdomainB", subdomainB);
                seed.Parameters.AddWithValue("venueA", venueA);
                seed.Parameters.AddWithValue("venueB", venueB);
                seed.Parameters.AddWithValue("itemA", itemA);
                seed.Parameters.AddWithValue("itemB", itemB);
                await seed.ExecuteNonQueryAsync();
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantA, subdomainA);
            var auditContext = new RequestAuditContext();
            auditContext.SetActorUserId(actorId);
            var interceptor = new TenantSessionCommandInterceptor(tenantContext, auditContext);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(runtimeConnectionString)
                .UseSnakeCaseNamingConvention()
                .AddInterceptors(interceptor)
                .Options;

            await using (var db = new AppDbContext(options, tenantContext, interceptor))
            {
                Assert.Equal(new[] { itemA }, await db.InventoryItems.AsNoTracking()
                    .Select(item => item.Id)
                    .ToArrayAsync());
                Assert.Null(await db.InventoryItems.AsNoTracking()
                    .FirstOrDefaultAsync(item => item.Id == itemB));

                await using (var transaction = await db.Database.BeginTransactionAsync())
                {
                    var service = new InventoryActionIdempotencyService(db, tenantContext, auditContext);
                    var first = await service.BeginAsync(
                        idempotencyKey,
                        "test.cost-control",
                        new { itemA, cost = 6m },
                        CancellationToken.None);
                    Assert.Null(first.Error);
                    Assert.Null(first.Replay);
                    await service.CompleteAsync(first, 200, new { itemA, cost = 6m }, CancellationToken.None);
                    await transaction.CommitAsync();
                }

                await using (var transaction = await db.Database.BeginTransactionAsync())
                {
                    var service = new InventoryActionIdempotencyService(db, tenantContext, auditContext);
                    var replay = await service.BeginAsync(
                        idempotencyKey,
                        "test.cost-control",
                        new { itemA, cost = 6m },
                        CancellationToken.None);
                    Assert.Null(replay.Error);
                    Assert.Equal(200, replay.Replay?.StatusCode);
                    Assert.Contains(itemA.ToString(), replay.Replay!.ResponseJson, StringComparison.OrdinalIgnoreCase);

                    var reusedKey = await service.BeginAsync(
                        idempotencyKey,
                        "test.cost-control",
                        new { itemA, cost = 9m },
                        CancellationToken.None);
                    Assert.NotNull(reusedKey.Error);
                    await transaction.RollbackAsync();
                }

                Assert.Equal(1, await db.InventoryActionIdempotencyRequests.CountAsync());
                var storedActorId = await db.InventoryActionIdempotencyRequests
                    .Select(request => request.ActorUserId)
                    .SingleAsync();
                Assert.Equal(actorId, storedActorId);

                var item = await db.InventoryItems.SingleAsync(candidate => candidate.Id == itemA);
                item.UnitCost = 6m;
                var settings = await db.InventoryCostSettings.SingleAsync();
                settings.ValuationMethod = "FIFO";
                await db.SaveChangesAsync();

                var updateFailure = await Assert.ThrowsAsync<PostgresException>(() =>
                    db.Database.ExecuteSqlInterpolatedAsync(
                        $"UPDATE inventory_action_idempotency SET response_json = '{{}}'::jsonb WHERE tenant_id = {tenantA} AND idempotency_key = {idempotencyKey}"));
                Assert.True(
                    updateFailure.SqlState is PostgresErrorCodes.InsufficientPrivilege or PostgresErrorCodes.RaiseException,
                    updateFailure.ToString());
            }

            await using var verifyConnection = new NpgsqlConnection(connectionString);
            await verifyConnection.OpenAsync();
            await using (var auditQuery = new NpgsqlCommand("""
                SELECT actor_user_id, old_data ->> 'unit_cost', new_data ->> 'unit_cost'
                FROM audit_logs
                WHERE tenant_id = @tenantId
                  AND table_name = 'inventory_items'
                  AND row_id = @itemId
                  AND operation = 'UPDATE'
                ORDER BY occurred_at DESC
                LIMIT 1;
                """, verifyConnection))
            {
                auditQuery.Parameters.AddWithValue("tenantId", tenantA);
                auditQuery.Parameters.AddWithValue("itemId", itemA);
                await using var reader = await auditQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(actorId, reader.GetGuid(0));
                Assert.Equal("5.0000", reader.GetString(1));
                Assert.Equal("6.0000", reader.GetString(2));
            }

            await using (var settingsAuditQuery = new NpgsqlCommand("""
                SELECT actor_user_id, old_data ->> 'valuation_method', new_data ->> 'valuation_method'
                FROM audit_logs
                WHERE tenant_id = @tenantId
                  AND table_name = 'inventory_cost_settings'
                  AND row_id = @tenantId
                  AND operation = 'UPDATE'
                ORDER BY occurred_at DESC
                LIMIT 1;
                """, verifyConnection))
            {
                settingsAuditQuery.Parameters.AddWithValue("tenantId", tenantA);
                await using var reader = await settingsAuditQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(actorId, reader.GetGuid(0));
                Assert.Equal("WeightedAverage", reader.GetString(1));
                Assert.Equal("FIFO", reader.GetString(2));
            }

            await using (var rlsTransaction = await verifyConnection.BeginTransactionAsync())
            {
                await using var assumeRuntimeRole = new NpgsqlCommand("SET LOCAL ROLE app_user;", verifyConnection, rlsTransaction);
                await assumeRuntimeRole.ExecuteNonQueryAsync();
                await using var setTenant = new NpgsqlCommand(
                    $"SET LOCAL app.current_tenant_id = '{tenantA:D}';",
                    verifyConnection,
                    rlsTransaction);
                await setTenant.ExecuteNonQueryAsync();
                await using var crossTenantInsert = new NpgsqlCommand("""
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, current_quantity, reorder_threshold)
                    VALUES (@id, @tenantId, @venueId, 'Cross-tenant reference', 'Each', 0, 0);
                    """, verifyConnection, rlsTransaction);
                crossTenantInsert.Parameters.AddWithValue("id", Guid.NewGuid());
                crossTenantInsert.Parameters.AddWithValue("tenantId", tenantB);
                crossTenantInsert.Parameters.AddWithValue("venueId", venueB);
                var insertFailure = await Assert.ThrowsAsync<PostgresException>(
                    () => crossTenantInsert.ExecuteNonQueryAsync());
                Assert.True(
                    insertFailure.SqlState is PostgresErrorCodes.InsufficientPrivilege or PostgresErrorCodes.RaiseException,
                    insertFailure.ToString());
                await rlsTransaction.RollbackAsync();
            }
        }
        finally
        {
            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var transaction = await cleanupConnection.BeginTransactionAsync();
            await using var disableTriggers = new NpgsqlCommand(
                "SET LOCAL session_replication_role = replica",
                cleanupConnection,
                transaction);
            await disableTriggers.ExecuteNonQueryAsync();
            await using var cleanup = new NpgsqlCommand(
                "DELETE FROM tenants WHERE id IN (@tenantA, @tenantB)",
                cleanupConnection,
                transaction);
            cleanup.Parameters.AddWithValue("tenantA", tenantA);
            cleanup.Parameters.AddWithValue("tenantB", tenantB);
            await cleanup.ExecuteNonQueryAsync();
            await transaction.CommitAsync();
        }
    }
}
