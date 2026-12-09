using EFCore.NamingConventions;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class InventoryPostgresFactAttribute : FactAttribute
{
    public InventoryPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")))
            Skip = "Set INVENTORY_TEST_CONNECTION_STRING to a disposable PostgreSQL database.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class InventoryCountPostgresTests
{
    [InventoryPostgresFact]
    public async Task ValuationBalancesReconcileToInventoryControlAccount()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var locationId = Guid.NewGuid();
        var accountId = Guid.NewGuid();
        var offsetAccountId = Guid.NewGuid();
        var journalId = Guid.NewGuid();

        await using var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES (@tenantId, 'Valuation reconciliation', @subdomain, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES (@venueId, @tenantId, 'Reconciliation venue', 'Restaurant');
            INSERT INTO inventory_locations
                (id, tenant_id, venue_id, name, code, is_default)
            VALUES (@locationId, @tenantId, @venueId, 'Main', 'MAIN', TRUE);
            INSERT INTO accounting_periods
                (tenant_id, venue_id, period_start, period_end, status)
            VALUES (@tenantId, @venueId, '2000-01-01', '2100-12-31', 'Open');
            INSERT INTO inventory_items
                (id, tenant_id, venue_id, name, unit, base_unit_code, current_quantity, reorder_threshold)
            VALUES (@itemId, @tenantId, @venueId, 'Recon item', 'Each', 'Each', 10, 0);
            INSERT INTO inventory_balances
                (tenant_id, inventory_item_id, location_id, quantity)
            VALUES (@tenantId, @itemId, @locationId, 10);
            INSERT INTO inventory_cost_layers
                (tenant_id, inventory_item_id, location_id, source_type, original_quantity,
                 remaining_quantity, unit_cost, landed_cost)
            VALUES (@tenantId, @itemId, @locationId, 'opening_balance', 10, 10, 5.2500, 0);
            INSERT INTO chart_of_accounts
                (id, tenant_id, code, name, account_type, normal_balance)
            VALUES
                (@accountId, @tenantId, 'TEST-INVENTORY-177', 'Inventory control', 'Asset', 'Debit'),
                (@offsetAccountId, @tenantId, 'TEST-OFFSET-177', 'Opening inventory offset', 'Equity', 'Credit');
            INSERT INTO journal_entries
                (id, tenant_id, venue_id, journal_date, source_type, description, status)
            VALUES (@journalId, @tenantId, @venueId, CURRENT_DATE, 'reconciliation_test',
                    'Inventory control test', 'Draft');
            INSERT INTO journal_lines
                (tenant_id, journal_entry_id, account_id, debit, credit)
            VALUES
                (@tenantId, @journalId, @accountId, 52.5000, 0),
                (@tenantId, @journalId, @offsetAccountId, 0, 52.5000);
            UPDATE journal_entries SET status = 'Posted', posted_at = NOW()
            WHERE id = @journalId;
            """, connection);
        seed.Parameters.AddWithValue("tenantId", tenantId);
        seed.Parameters.AddWithValue("subdomain", $"valuation-{Guid.NewGuid():N}");
        seed.Parameters.AddWithValue("venueId", venueId);
        seed.Parameters.AddWithValue("itemId", itemId);
        seed.Parameters.AddWithValue("locationId", locationId);
        seed.Parameters.AddWithValue("accountId", accountId);
        seed.Parameters.AddWithValue("offsetAccountId", offsetAccountId);
        seed.Parameters.AddWithValue("journalId", journalId);
        await seed.ExecuteNonQueryAsync();

        await using var reconcile = new NpgsqlCommand("""
            SELECT
                COALESCE(SUM(layer.remaining_quantity *
                              (layer.unit_cost + layer.landed_cost / layer.original_quantity)), 0)
                =
                COALESCE((
                    SELECT SUM(line.debit - line.credit)
                    FROM journal_lines line
                    JOIN journal_entries entry ON entry.id = line.journal_entry_id
                    WHERE entry.tenant_id = @tenantId
                      AND line.account_id = @accountId
                      AND entry.status = 'Posted'
                ), 0)
            FROM inventory_cost_layers layer
            WHERE layer.tenant_id = @tenantId
              AND layer.inventory_item_id = @itemId;
            """, connection);
        reconcile.Parameters.AddWithValue("tenantId", tenantId);
        reconcile.Parameters.AddWithValue("itemId", itemId);
        reconcile.Parameters.AddWithValue("accountId", accountId);
        Assert.True(await reconcile.ExecuteScalarAsync() is true);
    }

    [InventoryPostgresFact]
    public async Task CountRequiresEveryLineAndCompletedCountCannotBeChanged()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var firstItemId = Guid.NewGuid();
        var secondItemId = Guid.NewGuid();
        var locationId = Guid.NewGuid();
        var subdomain = $"count-{Guid.NewGuid():N}";

        try
        {
            await using (var connection = new NpgsqlConnection(connectionString))
            {
                await connection.OpenAsync();
                await using var transaction = await connection.BeginTransactionAsync();
                const string seedSql = """
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES (@tenantId, 'Inventory count test', @subdomain, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES (@venueId, @tenantId, 'Count test venue', 'Restaurant');
                    INSERT INTO inventory_locations
                        (id, tenant_id, venue_id, name, code, is_default)
                    VALUES (@locationId, @tenantId, @venueId, 'Main', 'MAIN', TRUE);
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, current_quantity, reorder_threshold)
                    VALUES
                        (@firstItemId, @tenantId, @venueId, 'Count item one', 'Each', 6, 0),
                        (@secondItemId, @tenantId, @venueId, 'Count item two', 'Each', 8, 0);
                    INSERT INTO inventory_balances
                        (tenant_id, inventory_item_id, location_id, quantity)
                    VALUES
                        (@tenantId, @firstItemId, @locationId, 6),
                        (@tenantId, @secondItemId, @locationId, 8);
                    INSERT INTO inventory_cost_layers
                        (tenant_id, inventory_item_id, location_id, source_type,
                         original_quantity, remaining_quantity, unit_cost)
                    VALUES
                        (@tenantId, @firstItemId, @locationId, 'opening_balance', 6, 6, 1),
                        (@tenantId, @secondItemId, @locationId, 'opening_balance', 8, 8, 1);
                    """;
                await using var command = new NpgsqlCommand(seedSql, connection, transaction);
                command.Parameters.AddWithValue("tenantId", tenantId);
                command.Parameters.AddWithValue("subdomain", subdomain);
                command.Parameters.AddWithValue("venueId", venueId);
                command.Parameters.AddWithValue("locationId", locationId);
                command.Parameters.AddWithValue("firstItemId", firstItemId);
                command.Parameters.AddWithValue("secondItemId", secondItemId);
                await command.ExecuteNonQueryAsync();
                await transaction.CommitAsync();
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantId, subdomain);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(connectionString)
                .UseSnakeCaseNamingConvention()
                .Options;

            await using (var db = new AppDbContext(options, tenantContext))
            {
                var service = new InventoryService(db, tenantContext, new BusinessMetrics());
                var countId = await service.StartCountAsync(venueId, "PostgreSQL count test", CancellationToken.None);
                Assert.NotNull(countId);

                var firstLine = await service.RecordCountLineAsync(
                    countId.Value, firstItemId, 4m, CancellationToken.None);
                Assert.True(firstLine.Success, firstLine.Error);

                var incomplete = await service.CompleteCountAsync(countId.Value, CancellationToken.None);
                Assert.False(incomplete.Success);
                Assert.Equal("Every inventory count line must be recorded before completion.", incomplete.Error);
                Assert.Equal(6m, await db.InventoryItems.Where(item => item.Id == firstItemId)
                    .Select(item => item.CurrentQuantity).SingleAsync());
                Assert.Equal(0, await db.StockMovements.CountAsync(item =>
                    item.InventoryItemId == firstItemId &&
                    item.MovementType == HospitalitySaaS.Domain.Entities.StockMovementType.Adjusted));

                var secondLine = await service.RecordCountLineAsync(
                    countId.Value, secondItemId, 9m, CancellationToken.None);
                Assert.True(secondLine.Success, secondLine.Error);

                var completed = await service.CompleteCountAsync(countId.Value, CancellationToken.None);
                Assert.True(completed.Success, completed.Error);
                Assert.Equal(2, completed.AdjustedLineCount);
                Assert.Equal(4m, await db.InventoryItems.Where(item => item.Id == firstItemId)
                    .Select(item => item.CurrentQuantity).SingleAsync());
                Assert.Equal(9m, await db.InventoryItems.Where(item => item.Id == secondItemId)
                    .Select(item => item.CurrentQuantity).SingleAsync());
                Assert.Equal(2, await db.StockMovements.CountAsync(item =>
                    (item.InventoryItemId == firstItemId || item.InventoryItemId == secondItemId) &&
                    item.MovementType == HospitalitySaaS.Domain.Entities.StockMovementType.Adjusted));

                var repeatedCompletion = await service.CompleteCountAsync(countId.Value, CancellationToken.None);
                Assert.False(repeatedCompletion.Success);
                Assert.Equal(2, await db.StockMovements.CountAsync(item =>
                    (item.InventoryItemId == firstItemId || item.InventoryItemId == secondItemId) &&
                    item.MovementType == HospitalitySaaS.Domain.Entities.StockMovementType.Adjusted));

                var editAfterCompletion = await service.RecordCountLineAsync(
                    countId.Value, firstItemId, 5m, CancellationToken.None);
                Assert.False(editAfterCompletion.Success);
                Assert.Contains("already", editAfterCompletion.Error);
            }
        }
        finally
        {
            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var cleanupCommand = new NpgsqlCommand(
                "DELETE FROM tenants WHERE id = @tenantId",
                cleanupConnection);
            cleanupCommand.Parameters.AddWithValue("tenantId", tenantId);
            await cleanupCommand.ExecuteNonQueryAsync();
        }
    }
}
