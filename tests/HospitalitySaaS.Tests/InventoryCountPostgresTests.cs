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
    public async Task FullCostControlScenarioReconcilesInventoryAndCogsToLedger()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var locationId = Guid.NewGuid();
        var inventoryAccountId = Guid.NewGuid();
        var cogsAccountId = Guid.NewGuid();
        var offsetAccountId = Guid.NewGuid();
        var feeAccountId = Guid.NewGuid();
        var refundAccountId = Guid.NewGuid();
        var collectionAssetId = Guid.NewGuid();
        var payoutAssetId = Guid.NewGuid();
        var openingJournalId = Guid.NewGuid();
        var receiptJournalId = Guid.NewGuid();
        var cogsJournalId = Guid.NewGuid();
        var subdomain = $"full-reconcile-{Guid.NewGuid():N}";

        await using var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES (@tenantId, 'Full cost reconciliation', @subdomain, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES (@venueId, @tenantId, 'Reconciliation venue', 'Restaurant');
            INSERT INTO inventory_locations
                (id, tenant_id, venue_id, name, code, is_default)
            VALUES (@locationId, @tenantId, @venueId, 'Main store', 'MAIN', TRUE);
            INSERT INTO accounting_periods
                (tenant_id, venue_id, period_start, period_end, status)
            VALUES (@tenantId, @venueId, '2000-01-01', '2100-12-31', 'Open');
            INSERT INTO inventory_items
                (id, tenant_id, venue_id, name, unit, base_unit_code,
                 current_quantity, reorder_threshold, unit_cost)
            VALUES (@itemId, @tenantId, @venueId, 'Reconciled item', 'Each', 'Each', 12, 0, 6);
            INSERT INTO inventory_balances
                (tenant_id, inventory_item_id, location_id, quantity)
            VALUES (@tenantId, @itemId, @locationId, 12);
            INSERT INTO inventory_cost_settings (tenant_id, valuation_method)
            VALUES (@tenantId, 'WeightedAverage');
            INSERT INTO inventory_categories (tenant_id, venue_id, name)
            VALUES (@tenantId, @venueId, 'Test food')
            RETURNING id;
            """, connection);
        seed.Parameters.AddWithValue("tenantId", tenantId);
        seed.Parameters.AddWithValue("subdomain", subdomain);
        seed.Parameters.AddWithValue("venueId", venueId);
        seed.Parameters.AddWithValue("itemId", itemId);
        seed.Parameters.AddWithValue("locationId", locationId);
        var categoryId = await seed.ExecuteScalarAsync();
        if (categoryId is not Guid resolvedCategoryId)
            throw new InvalidOperationException("Could not seed reconciliation category.");

        await using var setup = new NpgsqlCommand("""
            UPDATE inventory_items SET inventory_category_id = @categoryId
            WHERE tenant_id = @tenantId AND id = @itemId;
            INSERT INTO inventory_cost_layers
                (tenant_id, inventory_item_id, location_id, lot_id, source_type,
                 original_quantity, remaining_quantity, unit_cost, landed_cost)
            VALUES (@tenantId, @itemId, @locationId, NULL, 'opening_balance', 10, 4, 5.6000, 0),
                   (@tenantId, @itemId, @locationId, NULL, 'goods_receipt', 10, 11, 6, 0);
            INSERT INTO inventory_cost_transactions
                (tenant_id, inventory_item_id, location_id, source_type, source_id,
                 quantity_delta, value_delta, unit_cost, created_at)
            VALUES
                (@tenantId, @itemId, @locationId, 'goods_receipt', gen_random_uuid(), 10, 60, 6, NOW()),
                (@tenantId, @itemId, @locationId, 'pos_sale', gen_random_uuid(), -4, -20, 5, NOW()),
                (@tenantId, @itemId, @locationId, 'waste_writeoff', gen_random_uuid(), -2, -12, 6, NOW()),
                (@tenantId, @itemId, @locationId, 'stock_adjustment', gen_random_uuid(), -2, -12, 6, NOW());
            INSERT INTO chart_of_accounts
                (id, tenant_id, venue_id, code, name, account_type, normal_balance)
            VALUES
                (@inventoryAccountId, @tenantId, NULL, 'FULL-INVENTORY', 'Inventory control', 'Asset', 'Debit'),
                (@cogsAccountId, @tenantId, NULL, 'FULL-COGS', 'Cost of goods sold', 'Expense', 'Debit'),
                (@offsetAccountId, @tenantId, NULL, 'FULL-OFFSET', 'Inventory offset', 'Liability', 'Credit'),
                (@feeAccountId, @tenantId, NULL, 'FULL-FEE', 'Provider fee', 'Expense', 'Debit'),
                (@refundAccountId, @tenantId, NULL, 'FULL-REFUND', 'Refund expense', 'Expense', 'Debit'),
                (@collectionAssetId, @tenantId, NULL, 'FULL-COLLECTION', 'Collection asset', 'Asset', 'Debit'),
                (@payoutAssetId, @tenantId, NULL, 'FULL-PAYOUT', 'Payout asset', 'Asset', 'Debit');
            INSERT INTO tenant_payment_account_mappings
                (tenant_id, collection_asset_account_id, collection_counter_account_id,
                 payout_asset_account_id, payout_counter_account_id, refund_account_id,
                 provider_fee_expense_account_id, inventory_asset_account_id, cost_of_goods_sold_account_id)
            VALUES (@tenantId, @collectionAssetId, @offsetAccountId,
                    @payoutAssetId, @offsetAccountId, @refundAccountId,
                    @feeAccountId, @inventoryAccountId, @cogsAccountId);
            INSERT INTO journal_entries
                (id, tenant_id, venue_id, journal_date, source_type, description, status, posted_at)
            VALUES
                (@openingJournalId, @tenantId, @venueId, CURRENT_DATE - 2, 'opening_inventory', 'Opening stock', 'Draft', NULL),
                (@receiptJournalId, @tenantId, @venueId, CURRENT_DATE - 1, 'goods_receipt', 'Goods receipt', 'Draft', NULL),
                (@cogsJournalId, @tenantId, @venueId, CURRENT_DATE, 'inventory_activity', 'POS waste transfer count', 'Draft', NULL);
            INSERT INTO journal_lines
                (tenant_id, journal_entry_id, account_id, debit, credit)
            VALUES
                (@tenantId, @openingJournalId, @inventoryAccountId, 56, 0),
                (@tenantId, @openingJournalId, @offsetAccountId, 0, 56),
                (@tenantId, @receiptJournalId, @inventoryAccountId, 60, 0),
                (@tenantId, @receiptJournalId, @offsetAccountId, 0, 60),
                (@tenantId, @cogsJournalId, @cogsAccountId, 44, 0),
                (@tenantId, @cogsJournalId, @inventoryAccountId, 0, 44);
            UPDATE journal_entries
            SET status = 'Posted', posted_at = NOW()
            WHERE id IN (@openingJournalId, @receiptJournalId, @cogsJournalId)
              AND tenant_id = @tenantId;
            """, connection);
        setup.Parameters.AddWithValue("tenantId", tenantId);
        setup.Parameters.AddWithValue("venueId", venueId);
        setup.Parameters.AddWithValue("itemId", itemId);
        setup.Parameters.AddWithValue("locationId", locationId);
        setup.Parameters.AddWithValue("categoryId", resolvedCategoryId);
        setup.Parameters.AddWithValue("inventoryAccountId", inventoryAccountId);
        setup.Parameters.AddWithValue("cogsAccountId", cogsAccountId);
        setup.Parameters.AddWithValue("offsetAccountId", offsetAccountId);
        setup.Parameters.AddWithValue("feeAccountId", feeAccountId);
        setup.Parameters.AddWithValue("refundAccountId", refundAccountId);
        setup.Parameters.AddWithValue("collectionAssetId", collectionAssetId);
        setup.Parameters.AddWithValue("payoutAssetId", payoutAssetId);
        setup.Parameters.AddWithValue("openingJournalId", openingJournalId);
        setup.Parameters.AddWithValue("receiptJournalId", receiptJournalId);
        setup.Parameters.AddWithValue("cogsJournalId", cogsJournalId);
        await setup.ExecuteNonQueryAsync();

        await using var reconciliation = new NpgsqlCommand("""
            WITH activity AS (
                SELECT
                    COALESCE(SUM(CASE WHEN source_type = 'goods_receipt' THEN value_delta ELSE 0 END), 0) purchases,
                    COALESCE(SUM(CASE WHEN source_type = 'pos_sale' THEN -value_delta ELSE 0 END), 0) pos_cogs,
                    COALESCE(SUM(CASE WHEN source_type = 'waste_writeoff' THEN -value_delta ELSE 0 END), 0) waste_cogs,
                    COALESCE(SUM(CASE WHEN source_type = 'stock_adjustment' THEN -value_delta ELSE 0 END), 0) count_cogs
                FROM inventory_cost_transactions
                WHERE tenant_id = @tenantId
                  AND inventory_item_id = @itemId
                  AND created_at::date = CURRENT_DATE
            ),
            balances AS (
                SELECT COALESCE(SUM(balance.quantity * item.unit_cost), 0) closing_stock
                FROM inventory_balances balance
                JOIN inventory_items item ON item.id = balance.inventory_item_id
                WHERE balance.tenant_id = @tenantId
                  AND balance.location_id = @locationId
            )
            SELECT
                56 + activity.purchases - balances.closing_stock AS formula_cogs,
                activity.pos_cogs + activity.waste_cogs + activity.count_cogs AS theoretical_and_variance_cogs,
                COALESCE((
                    SELECT SUM(line.debit - line.credit)
                    FROM journal_lines line
                    JOIN journal_entries entry ON entry.id = line.journal_entry_id
                    WHERE entry.tenant_id = @tenantId
                      AND entry.status = 'Posted'
                      AND entry.venue_id = @venueId
                      AND line.account_id = @cogsAccountId
                      AND entry.journal_date <= CURRENT_DATE
                ), 0) ledger_cogs
            FROM activity CROSS JOIN balances;
            """, connection);
        reconciliation.Parameters.AddWithValue("tenantId", tenantId);
        reconciliation.Parameters.AddWithValue("itemId", itemId);
        reconciliation.Parameters.AddWithValue("locationId", locationId);
        reconciliation.Parameters.AddWithValue("venueId", venueId);
        reconciliation.Parameters.AddWithValue("cogsAccountId", cogsAccountId);
        await using var reader = await reconciliation.ExecuteReaderAsync();
        Assert.True(await reader.ReadAsync());
        var formulaCogs = reader.GetDecimal(0);
        var theoreticalCogs = reader.GetDecimal(1);
        var ledgerCogs = reader.GetDecimal(2);
        Assert.Equal(44m, formulaCogs);
        Assert.Equal(44m, theoreticalCogs);
        Assert.Equal(44m, ledgerCogs);
        Assert.Equal(formulaCogs, ledgerCogs);
        await reader.DisposeAsync();

        await using var transaction = await connection.BeginTransactionAsync();
        await using (var disable = new NpgsqlCommand(
            "SET LOCAL session_replication_role = replica", connection, transaction))
            await disable.ExecuteNonQueryAsync();
        await using (var cleanup = new NpgsqlCommand(
            "DELETE FROM tenants WHERE id = @tenantId", connection, transaction))
        {
            cleanup.Parameters.AddWithValue("tenantId", tenantId);
            await cleanup.ExecuteNonQueryAsync();
        }
        await transaction.CommitAsync();
    }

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
