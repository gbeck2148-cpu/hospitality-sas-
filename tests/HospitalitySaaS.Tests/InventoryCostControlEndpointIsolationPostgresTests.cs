using System.Security.Claims;
using System.Text.Json;
using EFCore.NamingConventions;
using HospitalitySaaS.Api.Controllers;
using HospitalitySaaS.Api.Storefront;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Application.Ordering;
using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class InventoryCostControlEndpointIsolationPostgresTests
{
    [InventoryPostgresFact]
    public async Task UnitConversionChangeRecalculatesNestedRecipeHistoryOnce()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var menuItemId = Guid.NewGuid();
        var prepItemId = Guid.NewGuid();
        var prepVersionId = Guid.NewGuid();
        var menuVersionId = Guid.NewGuid();
        var subdomain = $"conversion-cost-{Guid.NewGuid():N}";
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
                    VALUES (@tenantId, 'Conversion cost history', @subdomain, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES (@venueId, @tenantId, 'Conversion venue', 'Restaurant');
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, base_unit_code,
                         current_quantity, reorder_threshold, unit_cost)
                    VALUES (@itemId, @tenantId, @venueId, 'Bulk ingredient', 'Each', 'Each', 10, 0, 2);
                    INSERT INTO inventory_item_unit_conversions
                        (tenant_id, inventory_item_id, unit_code, dimension, base_units_per_unit)
                    VALUES (@tenantId, @itemId, 'Case', 'Count', 6);
                    INSERT INTO menu_items (id, tenant_id, venue_id, name, price)
                    VALUES (@menuItemId, @tenantId, @venueId, 'Prep-based menu item', 12);
                    INSERT INTO prep_items (id, tenant_id, venue_id, name, output_unit_code)
                    VALUES (@prepItemId, @tenantId, @venueId, 'Prep batch', 'Each');
                    INSERT INTO recipe_versions
                        (id, tenant_id, prep_item_id, version_number, effective_from,
                         yield_quantity, portion_quantity, is_published)
                    VALUES (@prepVersionId, @tenantId, @prepItemId, 1, NOW() - INTERVAL '1 hour', 2, 1, TRUE);
                    INSERT INTO recipe_ingredients
                        (tenant_id, recipe_version_id, inventory_item_id, quantity, unit_code)
                    VALUES (@tenantId, @prepVersionId, @itemId, 1, 'Case');
                    INSERT INTO recipe_versions
                        (id, tenant_id, menu_item_id, version_number, effective_from,
                         yield_quantity, portion_quantity, is_published)
                    VALUES (@menuVersionId, @tenantId, @menuItemId, 1, NOW() - INTERVAL '1 hour', 1, 1, TRUE);
                    INSERT INTO recipe_ingredients
                        (tenant_id, recipe_version_id, prep_item_id, quantity, unit_code)
                    VALUES (@tenantId, @menuVersionId, @prepItemId, 1, 'Each');
                    """, seedConnection);
                seed.Parameters.AddWithValue("tenantId", tenantId);
                seed.Parameters.AddWithValue("subdomain", subdomain);
                seed.Parameters.AddWithValue("venueId", venueId);
                seed.Parameters.AddWithValue("itemId", itemId);
                seed.Parameters.AddWithValue("menuItemId", menuItemId);
                seed.Parameters.AddWithValue("prepItemId", prepItemId);
                seed.Parameters.AddWithValue("prepVersionId", prepVersionId);
                seed.Parameters.AddWithValue("menuVersionId", menuVersionId);
                await seed.ExecuteNonQueryAsync();
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantId, subdomain);
            var auditContext = new RequestAuditContext();
            var interceptor = new TenantSessionCommandInterceptor(tenantContext, auditContext);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(runtimeConnectionString)
                .UseSnakeCaseNamingConvention()
                .AddInterceptors(interceptor)
                .Options;

            await using var db = new AppDbContext(options, tenantContext, interceptor);
            var costing = new RecipeCostingService(db);
            var effectiveAt = DateTimeOffset.UtcNow;
            Assert.Equal(1, await costing.RecordActiveMenuCostHistoryAsync(effectiveAt, default));
            var controller = CreateController(db, tenantContext, auditContext);
            var conversion = new UpsertInventoryUnitConversionsDto(
                [new InventoryUnitConversionDto("Case", "Count", 3m)]);

            Assert.IsType<OkResult>(await controller.UpsertUnitConversions(itemId, conversion, default));
            var expectedVersionIds = new List<Guid> { prepVersionId, menuVersionId };
            var firstChange = await db.RecipeCostHistories.AsNoTracking()
                .Where(history => expectedVersionIds.Contains(history.RecipeVersionId))
                .ToListAsync();
            Assert.Equal(4, firstChange.Count);
            Assert.Contains(firstChange, history => history.RecipeVersionId == prepVersionId && history.CostPerPortion == 6m);
            Assert.Contains(firstChange, history => history.RecipeVersionId == prepVersionId && history.CostPerPortion == 3m);
            Assert.Contains(firstChange, history => history.RecipeVersionId == menuVersionId && history.CostPerPortion == 6m);
            Assert.Contains(firstChange, history => history.RecipeVersionId == menuVersionId && history.CostPerPortion == 3m);

            Assert.IsType<OkResult>(await controller.UpsertUnitConversions(itemId, conversion, default));
            Assert.Equal(4, await db.RecipeCostHistories.CountAsync(
                history => expectedVersionIds.Contains(history.RecipeVersionId)));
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
                "DELETE FROM tenants WHERE id = @tenantId",
                cleanupConnection,
                transaction);
            cleanup.Parameters.AddWithValue("tenantId", tenantId);
            await cleanup.ExecuteNonQueryAsync();
            await transaction.CommitAsync();
        }
    }

    [InventoryPostgresFact]
    public async Task CostControlEndpointsCannotReadOrMutateAnotherTenantsDocuments()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var venueA = Guid.NewGuid();
        var venueB = Guid.NewGuid();
        var itemA = Guid.NewGuid();
        var itemB = Guid.NewGuid();
        var locationA = Guid.NewGuid();
        var destinationA = Guid.NewGuid();
        var locationB = Guid.NewGuid();
        var destinationB = Guid.NewGuid();
        var menuItemB = Guid.NewGuid();
        var recipeVersionB = Guid.NewGuid();
        var lotB = Guid.NewGuid();
        var wasteB = Guid.NewGuid();
        var transferB = Guid.NewGuid();
        var transferLineB = Guid.NewGuid();
        var requisitionB = Guid.NewGuid();
        var requisitionLineB = Guid.NewGuid();
        var requesterB = Guid.NewGuid();
        var approverA = Guid.NewGuid();
        var reversalActorA = Guid.NewGuid();
        var inventoryAccountA = Guid.NewGuid();
        var cogsAccountA = Guid.NewGuid();
        var wasteA = Guid.NewGuid();
        var wasteJournalA = Guid.NewGuid();
        var subdomainA = $"endpoint-a-{Guid.NewGuid():N}";
        var subdomainB = $"endpoint-b-{Guid.NewGuid():N}";
        var actorId = Guid.NewGuid();
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var priorCostDate = today.AddDays(-1);
        var unpricedReceiptDate = today.AddDays(-2);
        var nextDay = today.AddDays(1);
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
                        (@tenantA, 'Endpoint tenant A', @subdomainA, 'USA', 'USD', 'UTC'),
                        (@tenantB, 'Endpoint tenant B', @subdomainB, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES
                        (@venueA, @tenantA, 'Endpoint venue A', 'Restaurant'),
                        (@venueB, @tenantB, 'Endpoint venue B', 'Restaurant');
                    INSERT INTO chart_of_accounts
                        (id, tenant_id, venue_id, code, name, account_type, normal_balance)
                    VALUES
                        (@inventoryAccountA, @tenantA, @venueA, 'REV-INVENTORY', 'Inventory asset', 'Asset', 'Debit'),
                        (@cogsAccountA, @tenantA, @venueA, 'REV-COGS', 'Cost of goods sold', 'Expense', 'Debit');
                    INSERT INTO accounting_periods (tenant_id, period_start, period_end, status)
                    VALUES
                        (@tenantA, '2000-01-01', @today, 'Open'),
                        (@tenantA, @nextDay, '2100-12-31', 'Open');
                    INSERT INTO inventory_locations (id, tenant_id, venue_id, name, code, is_default)
                    VALUES
                        (@locationA, @tenantA, @venueA, 'A store', 'A', TRUE),
                        (@destinationA, @tenantA, @venueA, 'A prep room', 'A-PREP', FALSE),
                        (@locationB, @tenantB, @venueB, 'B store', 'B', TRUE),
                        (@destinationB, @tenantB, @venueB, 'B prep room', 'B-PREP', FALSE);
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, base_unit_code,
                         current_quantity, reorder_threshold, unit_cost)
                    VALUES
                        (@itemA, @tenantA, @venueA, 'Tenant A item', 'Each', 'Each', 3, 0, 4),
                        (@itemB, @tenantB, @venueB, 'Tenant B secret ingredient', 'Each', 'Each', 9, 0, 7);
                    INSERT INTO inventory_standard_cost_history
                        (id, tenant_id, inventory_item_id, standard_cost, effective_from, change_type, created_at)
                    VALUES (gen_random_uuid(), @tenantA, @itemA, 4, @priorCostDate, 'Opening', NOW() - INTERVAL '1 day');
                    INSERT INTO inventory_balances (tenant_id, inventory_item_id, location_id, quantity)
                    VALUES
                        (@tenantA, @itemA, @locationA, 3),
                        (@tenantA, @itemA, @destinationA, 0),
                        (@tenantB, @itemB, @locationB, 9);
                    INSERT INTO inventory_cost_layers
                        (tenant_id, inventory_item_id, location_id, source_type,
                         original_quantity, remaining_quantity, unit_cost, landed_cost)
                    VALUES (@tenantA, @itemA, @locationA, 'opening_balance', 3, 3, 4, 0);
                    INSERT INTO inventory_cost_settings (tenant_id, valuation_method)
                    VALUES (@tenantA, 'WeightedAverage'), (@tenantB, 'FIFO');
                    INSERT INTO inventory_cost_layers
                        (tenant_id, inventory_item_id, location_id, source_type,
                         original_quantity, remaining_quantity, unit_cost, landed_cost)
                    VALUES (@tenantB, @itemB, @locationB, 'goods_receipt', 9, 9, 7, 0);
                    INSERT INTO inventory_cost_transactions
                        (tenant_id, inventory_item_id, location_id, source_type,
                         source_id, quantity_delta, value_delta, unit_cost, created_at)
                    VALUES
                        (@tenantB, @itemB, @locationB, 'goods_receipt', gen_random_uuid(), 2, 14, 7, NOW() - INTERVAL '2 days'),
                        (@tenantB, @itemB, @locationB, 'goods_receipt', gen_random_uuid(), 2, 18, 9, NOW() - INTERVAL '1 day');
                    INSERT INTO inventory_cost_transactions
                        (tenant_id, inventory_item_id, location_id, source_type,
                         source_id, quantity_delta, value_delta, unit_cost, created_at)
                    VALUES
                        (@tenantA, @itemA, @locationA, 'goods_receipt', gen_random_uuid(), 2, 12, 6, NOW()),
                        (@tenantA, @itemA, @locationA, 'goods_receipt', gen_random_uuid(), 1, 5, 5, NOW() - INTERVAL '2 days');
                    INSERT INTO menu_items (id, tenant_id, venue_id, name, price)
                    VALUES (@menuItemB, @tenantB, @venueB, 'Tenant B secret dish', 15);
                    INSERT INTO recipe_versions
                        (id, tenant_id, menu_item_id, version_number, effective_from,
                         yield_quantity, portion_quantity, is_published)
                    VALUES (@recipeVersionB, @tenantB, @menuItemB, 1, NOW() - INTERVAL '1 day', 1, 1, TRUE);
                    INSERT INTO inventory_lots
                        (id, tenant_id, inventory_item_id, location_id, lot_code, expires_at,
                         received_quantity, remaining_quantity, unit_cost)
                    VALUES (@lotB, @tenantB, @itemB, @locationB, 'B-LOT', CURRENT_DATE + 2, 9, 9, 7);
                    INSERT INTO inventory_waste_documents
                        (id, tenant_id, venue_id, location_id, status, reason_code)
                    VALUES (@wasteB, @tenantB, @venueB, @locationB, 'PendingApproval', 'expiry');
                    INSERT INTO inventory_waste_lines
                        (tenant_id, waste_document_id, inventory_item_id, quantity, unit_cost)
                    VALUES (@tenantB, @wasteB, @itemB, 1, 7);
                    INSERT INTO inventory_transfers
                        (id, tenant_id, source_location_id, destination_location_id, status)
                    VALUES (@transferB, @tenantB, @locationB, @destinationB, 'Requested');
                    INSERT INTO inventory_transfer_lines
                        (id, tenant_id, transfer_id, inventory_item_id, requested_quantity, unit_cost)
                    VALUES (@transferLineB, @tenantB, @transferB, @itemB, 1, 7);
                    INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
                    VALUES
                        (@actorA, @tenantA, @actorEmail, 'test-hash', 'Manager'),
                        (@approverA, @tenantA, @approverEmail, 'test-hash', 'Owner'),
                        (@reversalActorA, @tenantA, @reversalEmail, 'test-hash', 'Owner'),
                        (@requesterB, @tenantB, @requesterEmail, 'test-hash', 'Manager');
                    INSERT INTO procurement_requisitions
                        (id, tenant_id, venue_id, requested_by_user_id, currency_code,
                         estimated_total, title, status)
                    VALUES (@requisitionB, @tenantB, @venueB, @requesterB, 'USD', 35, 'Tenant B draft', 'Draft');
                    INSERT INTO procurement_requisition_lines
                        (id, tenant_id, requisition_id, inventory_item_id, description,
                         quantity, unit, estimated_unit_cost, estimated_line_total)
                    VALUES (@requisitionLineB, @tenantB, @requisitionB, @itemB,
                            'Tenant B ingredient', 5, 'Each', 7, 35);
                    """, seedConnection);
                seed.Parameters.AddWithValue("tenantA", tenantA);
                seed.Parameters.AddWithValue("tenantB", tenantB);
                seed.Parameters.AddWithValue("subdomainA", subdomainA);
                seed.Parameters.AddWithValue("subdomainB", subdomainB);
                seed.Parameters.AddWithValue("venueA", venueA);
                seed.Parameters.AddWithValue("venueB", venueB);
                seed.Parameters.AddWithValue("itemA", itemA);
                seed.Parameters.AddWithValue("itemB", itemB);
                seed.Parameters.AddWithValue("priorCostDate", priorCostDate);
                seed.Parameters.AddWithValue("locationA", locationA);
                seed.Parameters.AddWithValue("destinationA", destinationA);
                seed.Parameters.AddWithValue("locationB", locationB);
                seed.Parameters.AddWithValue("destinationB", destinationB);
                seed.Parameters.AddWithValue("menuItemB", menuItemB);
                seed.Parameters.AddWithValue("recipeVersionB", recipeVersionB);
                seed.Parameters.AddWithValue("lotB", lotB);
                seed.Parameters.AddWithValue("wasteB", wasteB);
                seed.Parameters.AddWithValue("transferB", transferB);
                seed.Parameters.AddWithValue("transferLineB", transferLineB);
                seed.Parameters.AddWithValue("requisitionB", requisitionB);
                seed.Parameters.AddWithValue("requisitionLineB", requisitionLineB);
                seed.Parameters.AddWithValue("requesterB", requesterB);
                seed.Parameters.AddWithValue("requesterEmail", $"{requesterB:N}@example.test");
                seed.Parameters.AddWithValue("actorA", actorId);
                seed.Parameters.AddWithValue("actorEmail", $"{actorId:N}@example.test");
                seed.Parameters.AddWithValue("approverA", approverA);
                seed.Parameters.AddWithValue("approverEmail", $"{approverA:N}@example.test");
                seed.Parameters.AddWithValue("reversalActorA", reversalActorA);
                seed.Parameters.AddWithValue("reversalEmail", $"{reversalActorA:N}@example.test");
                seed.Parameters.AddWithValue("inventoryAccountA", inventoryAccountA);
                seed.Parameters.AddWithValue("cogsAccountA", cogsAccountA);
                seed.Parameters.AddWithValue("today", today);
                seed.Parameters.AddWithValue("nextDay", nextDay);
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

            await using var db = new AppDbContext(options, tenantContext, interceptor);
            var controller = CreateController(db, tenantContext, auditContext, actorId);
            Assert.DoesNotContain(itemB.ToString(), Json(await controller.GetValuationReport(null, default)));
            var cogsJson = JsonDocument.Parse(Json(await controller.GetCogsReport(today, today, null, default)));
            Assert.DoesNotContain(itemB.ToString(), cogsJson.RootElement.ToString());
            var cogsCategory = cogsJson.RootElement.GetProperty("categories").EnumerateArray().Single();
            Assert.Equal(4m, cogsCategory.GetProperty("PurchasePriceVariance").GetDecimal());
            Assert.Equal(0, cogsCategory.GetProperty("PriceVarianceUnpricedReceipts").GetInt32());
            var unpricedCogsJson = JsonDocument.Parse(
                Json(await controller.GetCogsReport(unpricedReceiptDate, unpricedReceiptDate, null, default)));
            var unpricedCategory = unpricedCogsJson.RootElement.GetProperty("categories").EnumerateArray().Single();
            Assert.Equal(JsonValueKind.Null, unpricedCategory.GetProperty("PurchasePriceVariance").ValueKind);
            Assert.Equal(1, unpricedCategory.GetProperty("PriceVarianceUnpricedReceipts").GetInt32());
            Assert.DoesNotContain(menuItemB.ToString(), Json(await controller.GetMenuMarginReport(venueB, default)));
            Assert.IsType<NotFoundResult>(
                await controller.GetMenuPriceImpact(venueB, menuItemB, 20m, default));
            Assert.DoesNotContain(lotB.ToString(), Json(await controller.GetExpiryAlerts(365, null, default)));
            Assert.DoesNotContain(itemB.ToString(), Json(await controller.GetPriceMovementAlerts(0.1m, null, default)));
            Assert.DoesNotContain(recipeVersionB.ToString(),
                Json(await controller.GetRecipeVersions(menuItemB, null, default)));
            Assert.DoesNotContain(recipeVersionB.ToString(),
                Json(await controller.GetRecipeCostHistory(menuItemB, default)));
            Assert.IsType<NotFoundResult>(await controller.GetWaste(wasteB, default));
            Assert.DoesNotContain(wasteB.ToString(), Json(await controller.ListWaste(venueB, default)));
            Assert.DoesNotContain(transferB.ToString(), Json(await controller.ListTransfers(venueB, default)));
            Assert.DoesNotContain(
                transferB.ToString(),
                Json(await controller.GetTransferReport(today, today, null, default)));
            Assert.DoesNotContain(
                requisitionB.ToString(),
                Json(await controller.GetPurchasingReport(today, today, null, null, default)));

            var forbiddenWasteKey = Guid.NewGuid();
            Assert.IsType<NotFoundResult>(
                await controller.SubmitWaste(wasteB, forbiddenWasteKey, default));
            Assert.IsType<NotFoundResult>(
                await controller.ApproveWaste(wasteB, Guid.NewGuid(), Guid.NewGuid(), default));
            Assert.IsType<NotFoundResult>(
                await controller.RejectWaste(wasteB, Guid.NewGuid(), default));
            Assert.IsType<NotFoundResult>(
                await controller.ReverseWaste(
                    wasteB,
                    new ReverseInventoryDocumentDto("tenant isolation check"),
                    Guid.NewGuid(),
                    default));
            Assert.IsType<NotFoundResult>(
                await controller.DispatchTransfer(transferB, Guid.NewGuid(), default));
            Assert.IsType<NotFoundResult>(
                await controller.ReverseTransfer(
                    transferB,
                    new ReverseInventoryDocumentDto("tenant isolation check"),
                    Guid.NewGuid(),
                    default));
            Assert.IsType<NotFoundResult>(
                await controller.ReceiveTransfer(
                    transferB,
                    new ReceiveInventoryTransferDto(
                        [new InventoryTransferReceiptLineInput(transferLineB, 1m)]),
                    Guid.NewGuid(),
                    default));
            Assert.IsType<NotFoundResult>(
                await controller.ApplyMenuPriceImpact(menuItemB, new ApplyMenuPriceDto(20m), Guid.NewGuid(), default));
            Assert.IsType<NotFoundObjectResult>(
                await controller.CreateWaste(
                    new CreateInventoryWasteDto(
                        locationB,
                        "expiry",
                        null,
                        null,
                        [new InventoryWasteLineInput(itemB, lotB, 1m)]),
                    Guid.NewGuid(),
                    default));

            var transferRequest = new CreateInventoryTransferDto(
                locationA,
                destinationA,
                "idempotency endpoint test",
                [new InventoryTransferLineInput(itemA, 1m)]);
            Assert.IsType<BadRequestObjectResult>(
                await controller.CreateTransfer(
                    transferRequest with { Notes = "missing idempotency key" },
                    null,
                    default));
            var createTransferKey = Guid.NewGuid();
            Assert.IsType<CreatedAtActionResult>(
                await controller.CreateTransfer(transferRequest, createTransferKey, default));
            Assert.IsType<ContentResult>(
                await controller.CreateTransfer(transferRequest, createTransferKey, default));
            var createdTransferId = await db.InventoryTransfers
                .Where(transfer => transfer.Notes == "idempotency endpoint test")
                .Select(transfer => transfer.Id)
                .SingleAsync();
            Assert.Equal(1, await db.InventoryTransfers.CountAsync(
                transfer => transfer.Notes == "idempotency endpoint test"));

            var initialMovementCount = await db.StockMovements.CountAsync(movement => movement.InventoryItemId == itemA);
            var dispatchKey = Guid.NewGuid();
            Assert.IsType<OkObjectResult>(await controller.DispatchTransfer(createdTransferId, dispatchKey, default));
            Assert.IsType<ContentResult>(await controller.DispatchTransfer(createdTransferId, dispatchKey, default));
            Assert.Equal(initialMovementCount + 1,
                await db.StockMovements.CountAsync(movement => movement.InventoryItemId == itemA));

            var receiptLineId = await db.InventoryTransferLines
                .Where(line => line.TransferId == createdTransferId)
                .Select(line => line.Id)
                .SingleAsync();
            var receiptRequest = new ReceiveInventoryTransferDto(
                [new InventoryTransferReceiptLineInput(receiptLineId, 1m)]);
            var receiveKey = Guid.NewGuid();
            Assert.IsType<OkObjectResult>(
                await controller.ReceiveTransfer(createdTransferId, receiptRequest, receiveKey, default));
            Assert.IsType<ContentResult>(
                await controller.ReceiveTransfer(createdTransferId, receiptRequest, receiveKey, default));
            Assert.Equal(initialMovementCount + 2,
                await db.StockMovements.CountAsync(movement => movement.InventoryItemId == itemA));
            Assert.Equal(2m, await db.InventoryBalances
                .Where(balance => balance.InventoryItemId == itemA && balance.LocationId == locationA)
                .Select(balance => balance.Quantity)
                .SingleAsync());
            Assert.Equal(1m, await db.InventoryBalances
                .Where(balance => balance.InventoryItemId == itemA && balance.LocationId == destinationA)
                .Select(balance => balance.Quantity)
                .SingleAsync());
            Assert.Equal("Received", await db.InventoryTransfers
                .Where(transfer => transfer.Id == createdTransferId)
                .Select(transfer => transfer.Status)
                .SingleAsync());
            Assert.IsType<ConflictObjectResult>(
                await controller.ReverseTransfer(
                    createdTransferId,
                    new ReverseInventoryDocumentDto("return transfer"),
                    Guid.NewGuid(),
                    default));

            auditContext.SetActorUserId(reversalActorA);
            controller = CreateController(db, tenantContext, auditContext, reversalActorA);
            var transferReversalKey = Guid.NewGuid();
            var transferReversal = await controller.ReverseTransfer(
                createdTransferId,
                new ReverseInventoryDocumentDto("corrected transfer"),
                transferReversalKey,
                default);
            Assert.IsType<OkObjectResult>(transferReversal);
            Assert.IsType<ContentResult>(await controller.ReverseTransfer(
                createdTransferId,
                new ReverseInventoryDocumentDto("corrected transfer"),
                transferReversalKey,
                default));
            Assert.Equal(initialMovementCount + 4,
                await db.StockMovements.CountAsync(movement => movement.InventoryItemId == itemA));
            Assert.Equal(3m, await db.InventoryBalances
                .Where(balance => balance.InventoryItemId == itemA && balance.LocationId == locationA)
                .Select(balance => balance.Quantity)
                .SingleAsync());
            Assert.Equal(0m, await db.InventoryBalances
                .Where(balance => balance.InventoryItemId == itemA && balance.LocationId == destinationA)
                .Select(balance => balance.Quantity)
                .SingleAsync());
            Assert.Equal("Reversed", await db.InventoryTransfers
                .Where(transfer => transfer.Id == createdTransferId)
                .Select(transfer => transfer.Status)
                .SingleAsync());

            auditContext.SetActorUserId(actorId);
            controller = CreateController(db, tenantContext, auditContext, actorId);

            var wasteRequest = new CreateInventoryWasteDto(
                locationA,
                "test-waste",
                "idempotency endpoint test",
                null,
                [new InventoryWasteLineInput(itemA, null, 0.5m)]);
            Assert.IsType<BadRequestObjectResult>(
                await controller.CreateWaste(
                    wasteRequest with { ReasonCode = "missing-key" },
                    null,
                    default));
            var createWasteKey = Guid.NewGuid();
            Assert.IsType<CreatedAtActionResult>(
                await controller.CreateWaste(wasteRequest, createWasteKey, default));
            Assert.IsType<ContentResult>(
                await controller.CreateWaste(wasteRequest, createWasteKey, default));
            var createdWasteId = await db.InventoryWasteDocuments
                .Where(document => document.ReasonCode == "test-waste")
                .Select(document => document.Id)
                .SingleAsync();
            var submitWasteKey = Guid.NewGuid();
            Assert.IsType<OkObjectResult>(await controller.SubmitWaste(createdWasteId, submitWasteKey, default));
            Assert.IsType<ContentResult>(await controller.SubmitWaste(createdWasteId, submitWasteKey, default));
            var rejectWasteKey = Guid.NewGuid();
            Assert.IsType<OkObjectResult>(await controller.RejectWaste(createdWasteId, rejectWasteKey, default));
            Assert.IsType<ContentResult>(await controller.RejectWaste(createdWasteId, rejectWasteKey, default));
            Assert.Equal("Rejected", await db.InventoryWasteDocuments
                .Where(document => document.Id == createdWasteId)
                .Select(document => document.Status)
                .SingleAsync());

            await using (var journalConnection = new NpgsqlConnection(connectionString))
            {
                await journalConnection.OpenAsync();
                await using var journalSeed = new NpgsqlCommand("""
                    INSERT INTO journal_entries
                        (id, tenant_id, venue_id, journal_date, source_type, source_id,
                         description, status, currency_code, created_at)
                    VALUES
                        (@journalId, @tenantId, @venueId, @journalDate, 'manual', @wasteId,
                         'Original waste posting', 'Draft', 'USD', NOW());
                    INSERT INTO journal_lines
                        (tenant_id, journal_entry_id, account_id, debit, credit, memo)
                    VALUES
                        (@tenantId, @journalId, @cogsAccountId, 2, 0, 'Waste expense'),
                        (@tenantId, @journalId, @inventoryAccountId, 0, 2, 'Inventory write-off');
                    UPDATE journal_entries
                    SET status = 'Posted', posted_at = NOW()
                    WHERE id = @journalId AND tenant_id = @tenantId;
                    """, journalConnection);
                journalSeed.Parameters.AddWithValue("journalId", wasteJournalA);
                journalSeed.Parameters.AddWithValue("tenantId", tenantA);
                journalSeed.Parameters.AddWithValue("venueId", venueA);
                journalSeed.Parameters.AddWithValue("journalDate", today);
                journalSeed.Parameters.AddWithValue("wasteId", wasteA);
                journalSeed.Parameters.AddWithValue("cogsAccountId", cogsAccountA);
                journalSeed.Parameters.AddWithValue("inventoryAccountId", inventoryAccountA);
                await journalSeed.ExecuteNonQueryAsync();
            }

            var postedWasteDocument = new InventoryWasteDocument
            {
                Id = wasteA,
                TenantId = tenantA,
                VenueId = venueA,
                LocationId = locationA,
                Status = "Posted",
                ReasonCode = "expiry",
                CreatedByUserId = actorId,
                ApprovedByUserId = approverA,
                CreatedAt = DateTimeOffset.UtcNow,
                ApprovedAt = DateTimeOffset.UtcNow,
                JournalEntryId = wasteJournalA,
                Lines =
                [
                    new InventoryWasteLine
                    {
                        Id = Guid.NewGuid(),
                        TenantId = tenantA,
                        WasteDocumentId = wasteA,
                        InventoryItemId = itemA,
                        Quantity = 0.5m,
                        UnitCost = 4m
                    }
                ]
            };
            db.InventoryWasteDocuments.Add(postedWasteDocument);
            await db.SaveChangesAsync();
            var simulatedWriteoff = await new InventoryService(db, tenantContext, new BusinessMetrics())
                .AdjustAsync(
                    itemA,
                    StockMovementType.Wasted,
                    -0.5m,
                    "Seed posted waste for reversal",
                    default,
                    locationA,
                    wasteA);
            Assert.True(simulatedWriteoff.Success, simulatedWriteoff.Error);

            auditContext.SetActorUserId(reversalActorA);
            controller = CreateController(db, tenantContext, auditContext, reversalActorA);
            var wasteReversalKey = Guid.NewGuid();
            var wasteMovementCount = await db.StockMovements.CountAsync(
                movement => movement.InventoryItemId == itemA);
            var wasteReversal = await controller.ReverseWaste(
                wasteA,
                new ReverseInventoryDocumentDto("corrected waste record"),
                wasteReversalKey,
                default);
            Assert.IsType<OkObjectResult>(wasteReversal);
            Assert.IsType<ContentResult>(await controller.ReverseWaste(
                wasteA,
                new ReverseInventoryDocumentDto("corrected waste record"),
                wasteReversalKey,
                default));
            Assert.Equal(wasteMovementCount + 1,
                await db.StockMovements.CountAsync(movement => movement.InventoryItemId == itemA));
            Assert.Equal(3m, await db.InventoryItems
                .Where(item => item.Id == itemA)
                .Select(item => item.CurrentQuantity)
                .SingleAsync());
            Assert.Equal("Reversed", await db.InventoryWasteDocuments
                .Where(document => document.Id == wasteA)
                .Select(document => document.Status)
                .SingleAsync());
            var wasteReversalJournalId = await db.InventoryWasteReversals
                .Where(reversal => reversal.WasteDocumentId == wasteA)
                .Select(reversal => reversal.ReversalJournalEntryId)
                .SingleAsync();
            Assert.NotNull(wasteReversalJournalId);
            Assert.Equal(wasteJournalA, await db.JournalEntries
                .Where(entry => entry.Id == wasteReversalJournalId)
                .Select(entry => entry.ReversalOfId)
                .SingleAsync());
            Assert.Equal(await db.JournalLines
                    .Where(line => line.JournalEntryId == wasteReversalJournalId)
                    .SumAsync(line => line.Debit),
                await db.JournalLines
                    .Where(line => line.JournalEntryId == wasteReversalJournalId)
                    .SumAsync(line => line.Credit));
            Assert.Equal(8, await db.InventoryActionIdempotencyRequests.CountAsync());
            var wasteReversalId = await db.InventoryWasteReversals
                .Where(reversal => reversal.WasteDocumentId == wasteA)
                .Select(reversal => reversal.Id)
                .SingleAsync();
            var appendOnlyException = await Assert.ThrowsAsync<PostgresException>(
                () => db.Database.ExecuteSqlInterpolatedAsync(
                    $"UPDATE inventory_waste_reversals SET reason = 'tampered' WHERE id = {wasteReversalId}",
                    default));
            Assert.Equal(PostgresErrorCodes.InsufficientPrivilege, appendOnlyException.SqlState);

            await using var auditCheckConnection = new NpgsqlConnection(connectionString);
            await using var reversalAudit = new NpgsqlCommand("""
                SELECT COUNT(*)
                FROM audit_logs
                WHERE tenant_id = @tenantId
                  AND table_name = 'inventory_waste_reversals'
                  AND row_id = @reversalId
                  AND actor_user_id = @actorId
                  AND operation = 'INSERT';
                """, auditCheckConnection);
            reversalAudit.Parameters.AddWithValue("tenantId", tenantA);
            reversalAudit.Parameters.AddWithValue("reversalId", wasteReversalId);
            reversalAudit.Parameters.AddWithValue("actorId", reversalActorA);
            await auditCheckConnection.OpenAsync();
            Assert.Equal(1L, Convert.ToInt64(await reversalAudit.ExecuteScalarAsync()));

            await using var transferAudit = new NpgsqlCommand("""
                SELECT COUNT(*)
                FROM audit_logs
                WHERE tenant_id = @tenantId
                  AND table_name = 'inventory_transfers'
                  AND row_id = @transferId
                  AND actor_user_id = @actorId
                  AND operation IN ('INSERT', 'UPDATE');
                """, auditCheckConnection);
            transferAudit.Parameters.AddWithValue("tenantId", tenantA);
            transferAudit.Parameters.AddWithValue("transferId", createdTransferId);
            transferAudit.Parameters.AddWithValue("actorId", actorId);
            Assert.True(Convert.ToInt64(await transferAudit.ExecuteScalarAsync()) >= 3);

            await using var wasteAudit = new NpgsqlCommand("""
                SELECT operation, actor_user_id, old_data ->> 'status', new_data ->> 'status'
                FROM audit_logs
                WHERE tenant_id = @tenantId
                  AND table_name = 'inventory_waste_documents'
                  AND row_id = @wasteId
                ORDER BY occurred_at;
                """, auditCheckConnection);
            wasteAudit.Parameters.AddWithValue("tenantId", tenantA);
            wasteAudit.Parameters.AddWithValue("wasteId", createdWasteId);
            await using var wasteAuditReader = await wasteAudit.ExecuteReaderAsync();
            Assert.True(await wasteAuditReader.ReadAsync());
            Assert.Equal("INSERT", wasteAuditReader.GetString(0));
            Assert.Equal(actorId, wasteAuditReader.GetGuid(1));
            Assert.Equal("Draft", wasteAuditReader.GetString(3));
            Assert.True(await wasteAuditReader.ReadAsync());
            Assert.Equal("UPDATE", wasteAuditReader.GetString(0));
            Assert.Equal(actorId, wasteAuditReader.GetGuid(1));
            Assert.Equal("Draft", wasteAuditReader.GetString(2));
            Assert.Equal("PendingApproval", wasteAuditReader.GetString(3));
            Assert.True(await wasteAuditReader.ReadAsync());
            Assert.Equal("UPDATE", wasteAuditReader.GetString(0));
            Assert.Equal(actorId, wasteAuditReader.GetGuid(1));
            Assert.Equal("PendingApproval", wasteAuditReader.GetString(2));
            Assert.Equal("Rejected", wasteAuditReader.GetString(3));
            Assert.False(await wasteAuditReader.ReadAsync());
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

    private static InventoryCostControlController CreateController(
        AppDbContext db,
        TenantContext tenantContext,
        RequestAuditContext auditContext,
        Guid? actorId = null)
    {
        var metrics = new BusinessMetrics();
        var finance = new FinanceService(db, tenantContext);
        var idempotency = new InventoryActionIdempotencyService(db, tenantContext, auditContext);
        var inventory = new InventoryService(db, tenantContext, metrics, idempotency);
        var order = new OrderService(
            db,
            tenantContext,
            inventory,
            new TaxService(db, NullLogger<TaxService>.Instance),
            metrics,
            finance);
        var billing = new PlatformModuleBillingService(
            db,
            new MemoryCache(new MemoryCacheOptions()),
            NullLogger<PlatformModuleBillingService>.Instance);
        var channelSync = new StorefrontChannelSyncService(
            db,
            billing,
            new EphemeralDataProtectionProvider(),
            new EmptyHttpClientFactory(),
            new ConfigurationBuilder().Build(),
            tenantContext,
            order);
        var controller = new InventoryCostControlController(
            db,
            tenantContext,
            new RecipeCostingService(db),
            idempotency,
            inventory,
            finance,
            channelSync,
            new HospitalitySaaS.Application.Automations.AutomationService(
                db,
                tenantContext,
                inventory,
                new HospitalitySaaS.Application.Auth.VenueScopeAccessService(db)));
        controller.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext
            {
                User = new ClaimsPrincipal(new ClaimsIdentity(
                [
                    new Claim(ClaimTypes.NameIdentifier, (actorId ?? Guid.NewGuid()).ToString()),
                    new Claim(ClaimTypes.Role, "Manager")
                ], "test"))
            }
        };
        return controller;
    }

    private static string Json(IActionResult result) =>
        JsonSerializer.Serialize((result as ObjectResult)?.Value);

    private sealed class EmptyHttpClientFactory : IHttpClientFactory
    {
        public HttpClient CreateClient(string name) => new();
    }
}
