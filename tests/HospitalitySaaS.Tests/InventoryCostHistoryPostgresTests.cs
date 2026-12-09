using EFCore.NamingConventions;
using HospitalitySaaS.Api.Controllers;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class InventoryCostHistoryPostgresTests
{
    [InventoryPostgresFact]
    public async Task ManualIngredientCostChangeRecordsHistoryForNestedRecipesOnce()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var menuItemId = Guid.NewGuid();
        var prepItemId = Guid.NewGuid();
        var prepVersionId = Guid.NewGuid();
        var menuVersionId = Guid.NewGuid();
        var subdomain = $"recipe-cost-{Guid.NewGuid():N}";

        try
        {
            await using (var connection = new NpgsqlConnection(connectionString))
            {
                await connection.OpenAsync();
                await using var command = new NpgsqlCommand("""
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES (@tenantId, 'Recipe cost history test', @subdomain, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES (@venueId, @tenantId, 'Recipe cost venue', 'Restaurant');
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, base_unit_code,
                         current_quantity, reorder_threshold, unit_cost)
                    VALUES
                        (@itemId, @tenantId, @venueId, 'Recipe ingredient', 'Each', 'Each', 10, 0, 2);
                    INSERT INTO menu_items (id, tenant_id, venue_id, name, price)
                    VALUES (@menuItemId, @tenantId, @venueId, 'Nested recipe', 12);
                    INSERT INTO prep_items (id, tenant_id, venue_id, name, output_unit_code)
                    VALUES (@prepItemId, @tenantId, @venueId, 'Prep batch', 'Each');
                    INSERT INTO recipe_versions
                        (id, tenant_id, prep_item_id, version_number, effective_from,
                         yield_quantity, portion_quantity, is_published)
                    VALUES
                        (@prepVersionId, @tenantId, @prepItemId, 1, NOW() - INTERVAL '1 hour', 2, 1, TRUE);
                    INSERT INTO recipe_ingredients
                        (tenant_id, recipe_version_id, inventory_item_id, quantity, unit_code)
                    VALUES (@tenantId, @prepVersionId, @itemId, 2, 'Each');
                    INSERT INTO recipe_versions
                        (id, tenant_id, menu_item_id, version_number, effective_from,
                         yield_quantity, portion_quantity, is_published)
                    VALUES
                        (@menuVersionId, @tenantId, @menuItemId, 1, NOW() - INTERVAL '1 hour', 1, 1, TRUE);
                    INSERT INTO recipe_ingredients
                        (tenant_id, recipe_version_id, prep_item_id, quantity, unit_code)
                    VALUES (@tenantId, @menuVersionId, @prepItemId, 1, 'Each');
                    """, connection);
                command.Parameters.AddWithValue("tenantId", tenantId);
                command.Parameters.AddWithValue("subdomain", subdomain);
                command.Parameters.AddWithValue("venueId", venueId);
                command.Parameters.AddWithValue("itemId", itemId);
                command.Parameters.AddWithValue("menuItemId", menuItemId);
                command.Parameters.AddWithValue("prepItemId", prepItemId);
                command.Parameters.AddWithValue("prepVersionId", prepVersionId);
                command.Parameters.AddWithValue("menuVersionId", menuVersionId);
                await command.ExecuteNonQueryAsync();
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantId, subdomain);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(connectionString)
                .UseSnakeCaseNamingConvention()
                .Options;
            var auditContext = new RequestAuditContext();
            var interceptor = new TenantSessionCommandInterceptor(tenantContext, auditContext);

            await using (var db = new AppDbContext(options, tenantContext, interceptor))
            {
                var inventory = new InventoryService(db, tenantContext, new BusinessMetrics());
                var controller = new InventoryController(
                    db,
                    tenantContext,
                    inventory,
                    new RecipeCostingService(db));
                var update = new UpdateInventoryItemDto(null, null, null, 3m, null);

                var firstUpdate = await controller.Update(itemId, update, CancellationToken.None);
                Assert.IsType<Microsoft.AspNetCore.Mvc.OkResult>(firstUpdate);

                var expectedVersions = new List<Guid> { prepVersionId, menuVersionId };
                var firstHistory = await db.RecipeCostHistories.AsNoTracking()
                    .Where(history => expectedVersions.Contains(history.RecipeVersionId))
                    .ToListAsync();
                Assert.Equal(2, firstHistory.Count);
                Assert.All(firstHistory, history => Assert.Equal(3m, history.CostPerPortion));

                await controller.Update(itemId, update, CancellationToken.None);
                var repeatedHistoryCount = await db.RecipeCostHistories.CountAsync(
                    history => expectedVersions.Contains(history.RecipeVersionId));
                Assert.Equal(2, repeatedHistoryCount);
            }
        }
        finally
        {
            await using var cleanup = new NpgsqlConnection(connectionString);
            await cleanup.OpenAsync();
            await using var transaction = await cleanup.BeginTransactionAsync();
            await using var disableAppendOnlyTriggers = new NpgsqlCommand(
                "SET LOCAL session_replication_role = replica",
                cleanup,
                transaction);
            await disableAppendOnlyTriggers.ExecuteNonQueryAsync();
            await using var command = new NpgsqlCommand(
                "DELETE FROM tenants WHERE id = @tenantId",
                cleanup,
                transaction);
            command.Parameters.AddWithValue("tenantId", tenantId);
            await command.ExecuteNonQueryAsync();
            await transaction.CommitAsync();
        }
    }
}
