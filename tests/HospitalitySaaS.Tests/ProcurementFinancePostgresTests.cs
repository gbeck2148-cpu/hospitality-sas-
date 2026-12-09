using EFCore.NamingConventions;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Application.Payments;
using HospitalitySaaS.Application.Suppliers;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FinancePostgresFactAttribute : FactAttribute
{
    public FinancePostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("FINANCE_TEST_CONNECTION_STRING")))
            Skip = "Set FINANCE_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 169.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class ProcurementFinancePostgresTests
{
    [FinancePostgresFact]
    public async Task PurchaseOrderReceiptCanBeMatchedToOnePostedApInvoice()
    {
        var connectionString = Environment.GetEnvironmentVariable("FINANCE_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var supplierId = Guid.NewGuid();
        var inventoryItemId = Guid.NewGuid();
        var inventoryLocationId = Guid.NewGuid();
        var inventoryAccountId = Guid.NewGuid();
        var grniAccountId = Guid.NewGuid();
        var priceVarianceAccountId = Guid.NewGuid();
        var payableAccountId = Guid.NewGuid();
        var cashAccountId = Guid.NewGuid();
        var withholdingAccountId = Guid.NewGuid();
        var receivableAccountId = Guid.NewGuid();
        var revenueAccountId = Guid.NewGuid();
        var arCashAccountId = Guid.NewGuid();
        var expenseAccountId = Guid.NewGuid();
        var customerId = Guid.NewGuid();
        var actorId = Guid.NewGuid();
        var approverId = Guid.NewGuid();
        var releaserId = Guid.NewGuid();
        var retryActorId = Guid.NewGuid();
        var reconcilerId = Guid.NewGuid();
        var subdomain = $"finance-{Guid.NewGuid():N}";
        var today = DateOnly.FromDateTime(DateTime.UtcNow);

        try
        {
            await using (var connection = new NpgsqlConnection(connectionString))
            {
                await connection.OpenAsync();
                await using var transaction = await connection.BeginTransactionAsync();
                var seedSql = """
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES (@tenantId, 'Procurement finance test', @subdomain, 'USA', 'USD', 'UTC');
                    INSERT INTO venues (id, tenant_id, name, venue_type)
                    VALUES (@venueId, @tenantId, 'Test venue', 'Restaurant');
                    INSERT INTO inventory_locations (id, tenant_id, venue_id, name, code, is_default)
                    VALUES (@inventoryLocationId, @tenantId, @venueId, 'Main store', 'MAIN', TRUE);
                    INSERT INTO suppliers (id, tenant_id, name, withholding_tax_rate)
                    VALUES (@supplierId, @tenantId, 'Test supplier', 10);
                    INSERT INTO inventory_items
                        (id, tenant_id, venue_id, name, unit, current_quantity, reorder_threshold)
                    VALUES (@itemId, @tenantId, @venueId, 'Test stock', 'Each', 3, 0);
                    INSERT INTO inventory_balances
                        (tenant_id, inventory_item_id, location_id, quantity)
                    VALUES (@tenantId, @itemId, @inventoryLocationId, 3);
                    INSERT INTO chart_of_accounts
                        (id, tenant_id, code, name, account_type, normal_balance)
                    VALUES
                        (@inventoryAccountId, @tenantId, 'TEST-INVENTORY', 'Inventory asset', 'Asset', 'Debit'),
                        (@grniAccountId, @tenantId, 'TEST-GRNI', 'Goods received not invoiced', 'Liability', 'Credit'),
                        (@priceVarianceAccountId, @tenantId, 'TEST-PRICE-VAR', 'Purchase price variance', 'Expense', 'Debit'),
                        (@payableAccountId, @tenantId, 'TEST-AP', 'Accounts payable', 'Liability', 'Credit'),
                        (@cashAccountId, @tenantId, 'TEST-CASH', 'Operating bank', 'Asset', 'Debit'),
                        (@withholdingAccountId, @tenantId, 'TEST-WHT', 'Withholding tax payable', 'Liability', 'Credit'),
                        (@receivableAccountId, @tenantId, 'TEST-AR', 'Accounts receivable', 'Asset', 'Debit'),
                        (@revenueAccountId, @tenantId, 'TEST-REVENUE', 'Test revenue', 'Revenue', 'Credit'),
                        (@arCashAccountId, @tenantId, 'TEST-AR-CASH', 'Customer receipts bank', 'Asset', 'Debit'),
                        (@expenseAccountId, @tenantId, 'TEST-EXPENSE', 'Test expense', 'Expense', 'Debit');
                    INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
                    VALUES
                        (@actorId, @tenantId, 'creator-' || @subdomain || '@example.test', 'test-hash', 'Manager'),
                        (@approverId, @tenantId, 'approver-' || @subdomain || '@example.test', 'test-hash', 'Owner'),
                        (@releaserId, @tenantId, 'releaser-' || @subdomain || '@example.test', 'test-hash', 'Manager'),
                        (@retryActorId, @tenantId, 'retry-' || @subdomain || '@example.test', 'test-hash', 'Manager'),
                        (@reconcilerId, @tenantId, 'reconciler-' || @subdomain || '@example.test', 'test-hash', 'Manager');
                    INSERT INTO procurement_account_mappings
                        (tenant_id, venue_id, inventory_asset_account_id, grni_account_id, price_variance_account_id,
                         withholding_liability_account_id,
                         quantity_over_tolerance_percent, quantity_under_tolerance_percent, price_tolerance_percent)
                    VALUES (@tenantId, @venueId, @inventoryAccountId, @grniAccountId, @priceVarianceAccountId,
                            @withholdingAccountId, 10, 10, 5);
                    INSERT INTO customers (id, tenant_id, first_name, last_name)
                    VALUES (@customerId, @tenantId, 'Finance', 'Customer');
                    INSERT INTO accounting_periods
                        (tenant_id, venue_id, period_start, period_end, status)
                    VALUES (@tenantId, NULL, '2000-01-01', '2100-12-31', 'Open');
                    """;
                await using var command = new NpgsqlCommand(seedSql, connection, transaction);
                command.Parameters.AddWithValue("tenantId", tenantId);
                command.Parameters.AddWithValue("subdomain", subdomain);
                command.Parameters.AddWithValue("venueId", venueId);
                command.Parameters.AddWithValue("supplierId", supplierId);
                command.Parameters.AddWithValue("itemId", inventoryItemId);
                command.Parameters.AddWithValue("inventoryLocationId", inventoryLocationId);
                command.Parameters.AddWithValue("inventoryAccountId", inventoryAccountId);
                command.Parameters.AddWithValue("grniAccountId", grniAccountId);
                command.Parameters.AddWithValue("priceVarianceAccountId", priceVarianceAccountId);
                command.Parameters.AddWithValue("payableAccountId", payableAccountId);
                command.Parameters.AddWithValue("cashAccountId", cashAccountId);
                command.Parameters.AddWithValue("withholdingAccountId", withholdingAccountId);
                command.Parameters.AddWithValue("receivableAccountId", receivableAccountId);
                command.Parameters.AddWithValue("revenueAccountId", revenueAccountId);
                command.Parameters.AddWithValue("arCashAccountId", arCashAccountId);
                command.Parameters.AddWithValue("expenseAccountId", expenseAccountId);
                command.Parameters.AddWithValue("customerId", customerId);
                command.Parameters.AddWithValue("actorId", actorId);
                command.Parameters.AddWithValue("approverId", approverId);
                command.Parameters.AddWithValue("releaserId", releaserId);
                command.Parameters.AddWithValue("retryActorId", retryActorId);
                command.Parameters.AddWithValue("reconcilerId", reconcilerId);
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
                var financeService = new FinanceService(db, tenantContext);
                var goodsReceiptService = new GoodsReceiptService(db, tenantContext, financeService);
                var supplierService = new SupplierService(db, tenantContext, goodsReceiptService);

                async Task<Guid> CreateSubmittedOrderAsync(decimal quantity, decimal unitCost, string memo)
                {
                    var created = await supplierService.CreatePurchaseOrderAsync(
                        new CreatePurchaseOrderRequest(
                            venueId,
                            supplierId,
                            DateTimeOffset.UtcNow.AddDays(1),
                            memo,
                            [new PurchaseOrderLineRequest(inventoryItemId, quantity, unitCost)]),
                        CancellationToken.None);
                    Assert.True(created.Success, created.Error);
                    var submittedOrder = await supplierService.SubmitPurchaseOrderAsync(
                        created.Id!.Value,
                        CancellationToken.None);
                    Assert.True(submittedOrder.Success, submittedOrder.Error);
                    return created.Id.Value;
                }

                var order = await supplierService.CreatePurchaseOrderAsync(
                    new CreatePurchaseOrderRequest(
                        venueId,
                        supplierId,
                        DateTimeOffset.UtcNow.AddDays(1),
                        "PostgreSQL end-to-end test",
                        [new PurchaseOrderLineRequest(inventoryItemId, 4m, 12.5m)]),
                    CancellationToken.None);
                Assert.True(order.Success, order.Error);

                var submitted = await supplierService.SubmitPurchaseOrderAsync(
                    order.Id!.Value, CancellationToken.None);
                Assert.True(submitted.Success, submitted.Error);
                var submitRetry = await supplierService.SubmitPurchaseOrderAsync(
                    order.Id.Value, CancellationToken.None);
                Assert.True(submitRetry.Success, submitRetry.Error);
                Assert.True(submitRetry.AlreadyApplied);
                Assert.Equal(1, await db.PurchaseOrderCommitments.CountAsync(item =>
                    item.PurchaseOrderId == order.Id && item.MovementType == "Commit"));
                db.ChangeTracker.Clear();

                var invoiceRequest = new CreateApInvoiceRequest(
                    Guid.NewGuid(),
                    supplierId,
                    venueId,
                    "TEST-INV-001",
                    "USD",
                    today,
                    50m,
                    0m,
                    payableAccountId,
                    inventoryAccountId,
                    null,
                    today.AddDays(30),
                    "Matched purchase order",
                    order.Id,
                    null,
                    actorId);

                var prematureInvoice = await financeService.CreateApInvoiceAsync(
                    invoiceRequest,
                    CancellationToken.None);
                Assert.False(prematureInvoice.Success);
                Assert.Contains("fully received", prematureInvoice.Error);

                var received = await supplierService.ReceivePurchaseOrderAsync(
                    order.Id!.Value,
                    CancellationToken.None);
                Assert.True(received.Success, received.Error);
                var receiveRetry = await supplierService.ReceivePurchaseOrderAsync(
                    order.Id.Value,
                    CancellationToken.None);
                Assert.True(receiveRetry.Success, receiveRetry.Error);
                Assert.True(receiveRetry.AlreadyApplied);
                Assert.Equal(1, await db.PurchaseOrderCommitments.CountAsync(item =>
                    item.PurchaseOrderId == order.Id && item.MovementType == "Receive"));
                Assert.Equal(1, await db.PurchaseOrderReceipts.CountAsync(item =>
                    item.PurchaseOrderId == order.Id));
                var receipt = await db.PurchaseOrderReceipts.AsNoTracking()
                    .SingleAsync(item => item.PurchaseOrderId == order.Id);
                Assert.NotNull(receipt.JournalEntryId);
                Assert.Equal("purchase_order_receipt", await db.JournalEntries
                    .Where(entry => entry.Id == receipt.JournalEntryId)
                    .Select(entry => entry.SourceType)
                    .SingleAsync());
                Assert.Equal(receipt.Id, await db.JournalEntries
                    .Where(entry => entry.Id == receipt.JournalEntryId)
                    .Select(entry => entry.SourceId)
                    .SingleAsync());
                Assert.Equal(50m, await db.JournalLines
                    .Where(line => line.JournalEntryId == receipt.JournalEntryId && line.AccountId == inventoryAccountId)
                    .SumAsync(line => line.Debit));
                Assert.Equal(50m, await db.JournalLines
                    .Where(line => line.JournalEntryId == receipt.JournalEntryId && line.AccountId == grniAccountId)
                    .SumAsync(line => line.Credit));
                await AssertReceiptHiddenFromOtherTenantAsync(connectionString, receipt.Id);

                var invoice = await financeService.CreateApInvoiceAsync(
                    invoiceRequest,
                    CancellationToken.None);
                Assert.True(invoice.Success, invoice.Error);

                var retry = await financeService.CreateApInvoiceAsync(
                    invoiceRequest,
                    CancellationToken.None);
                Assert.True(retry.Success, retry.Error);
                Assert.True(retry.AlreadyApplied);

                var duplicate = await financeService.CreateApInvoiceAsync(
                    invoiceRequest with
                    {
                        IdempotencyKey = Guid.NewGuid(),
                        InvoiceNumber = "TEST-INV-002"
                    },
                    CancellationToken.None);
                Assert.False(duplicate.Success);
                Assert.Contains("already has a linked AP invoice", duplicate.Error);

                var stock = await db.InventoryItems.AsNoTracking()
                    .SingleAsync(item => item.Id == inventoryItemId);
                Assert.Equal(7m, stock.CurrentQuantity);
                Assert.Equal(12.5m, stock.UnitCost);
                Assert.Equal(1, await db.StockMovements.CountAsync(item =>
                    item.InventoryItemId == inventoryItemId &&
                    item.MovementType == HospitalitySaaS.Domain.Entities.StockMovementType.Received));

                var apInvoice = await db.ApInvoices.AsNoTracking()
                    .SingleAsync(item => item.Id == invoice.Id);
                Assert.Equal(order.Id, apInvoice.PurchaseOrderId);
                Assert.Equal(50m, apInvoice.Subtotal);
                Assert.Equal("Posted", await db.JournalEntries
                    .Where(entry => entry.Id == apInvoice.JournalEntryId)
                    .Select(entry => entry.Status)
                    .SingleAsync());
                Assert.Equal(50m, await db.JournalLines
                    .Where(line => line.JournalEntryId == apInvoice.JournalEntryId && line.AccountId == grniAccountId)
                    .SumAsync(line => line.Debit));
                Assert.Equal(50m, await db.JournalLines
                    .Where(line => line.JournalEntryId == apInvoice.JournalEntryId && line.AccountId == payableAccountId)
                    .SumAsync(line => line.Credit));

                var partialOrderId = await CreateSubmittedOrderAsync(10m, 2m, "Partial receipt test");
                var partialLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == partialOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var firstPartialKey = Guid.NewGuid();
                var firstPartial = await goodsReceiptService.ReceiveAsync(
                    partialOrderId,
                    new ReceivePurchaseOrderRequest(
                        firstPartialKey,
                        today,
                        [new ReceivePurchaseOrderLineRequest(partialLineId, 4m, 4m)]),
                    CancellationToken.None);
                Assert.True(firstPartial.Success, firstPartial.Error);
                var firstPartialRetry = await goodsReceiptService.ReceiveAsync(
                    partialOrderId,
                    new ReceivePurchaseOrderRequest(
                        firstPartialKey,
                        today,
                        [new ReceivePurchaseOrderLineRequest(partialLineId, 4m, 4m)]),
                    CancellationToken.None);
                Assert.True(firstPartialRetry.Success, firstPartialRetry.Error);
                Assert.True(firstPartialRetry.AlreadyApplied);
                Assert.Equal(PurchaseOrderStatus.Submitted, await db.PurchaseOrders
                    .Where(item => item.Id == partialOrderId)
                    .Select(item => item.Status)
                    .SingleAsync());
                var finalPartial = await goodsReceiptService.ReceiveAsync(
                    partialOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(partialLineId, 6m, 6m)]),
                    CancellationToken.None);
                Assert.True(finalPartial.Success, finalPartial.Error);
                Assert.Equal(PurchaseOrderStatus.Received, await db.PurchaseOrders
                    .Where(item => item.Id == partialOrderId)
                    .Select(item => item.Status)
                    .SingleAsync());
                Assert.Equal(2, await db.PurchaseOrderReceipts.CountAsync(item =>
                    item.PurchaseOrderId == partialOrderId && item.Status == "Posted"));

                var overOrderId = await CreateSubmittedOrderAsync(10m, 1m, "Over-receipt tolerance test");
                var overLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == overOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var withinOverTolerance = await goodsReceiptService.ReceiveAsync(
                    overOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(overLineId, 11m, 11m)]),
                    CancellationToken.None);
                Assert.True(withinOverTolerance.Success, withinOverTolerance.Error);
                Assert.Equal(PurchaseOrderStatus.Received, await db.PurchaseOrders
                    .Where(item => item.Id == overOrderId)
                    .Select(item => item.Status)
                    .SingleAsync());

                var beyondOverOrderId = await CreateSubmittedOrderAsync(10m, 1m, "Over-receipt rejection test");
                var beyondOverLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == beyondOverOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var beyondOverTolerance = await goodsReceiptService.ReceiveAsync(
                    beyondOverOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(beyondOverLineId, 11.01m, 11.01m)]),
                    CancellationToken.None);
                Assert.False(beyondOverTolerance.Success);
                Assert.Contains("over-receipt tolerance", beyondOverTolerance.Error);
                Assert.False(await db.PurchaseOrderReceipts.AnyAsync(item =>
                    item.PurchaseOrderId == beyondOverOrderId));

                var underOrderId = await CreateSubmittedOrderAsync(10m, 1m, "Under-receipt tolerance test");
                var underLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == underOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var withinUnderTolerance = await goodsReceiptService.ReceiveAsync(
                    underOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(underLineId, 9m, 9m)],
                        CloseWithShortage: true),
                    CancellationToken.None);
                Assert.True(withinUnderTolerance.Success, withinUnderTolerance.Error);
                Assert.Equal(PurchaseOrderStatus.Received, await db.PurchaseOrders
                    .Where(item => item.Id == underOrderId)
                    .Select(item => item.Status)
                    .SingleAsync());

                var beyondUnderOrderId = await CreateSubmittedOrderAsync(10m, 1m, "Under-receipt rejection test");
                var beyondUnderLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == beyondUnderOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var beyondUnderTolerance = await goodsReceiptService.ReceiveAsync(
                    beyondUnderOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(beyondUnderLineId, 8m, 8m)],
                        CloseWithShortage: true),
                    CancellationToken.None);
                Assert.False(beyondUnderTolerance.Success);
                Assert.Contains("under-receipt tolerance", beyondUnderTolerance.Error);
                var shortButOpen = await goodsReceiptService.ReceiveAsync(
                    beyondUnderOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(beyondUnderLineId, 8m, 8m)]),
                    CancellationToken.None);
                Assert.True(shortButOpen.Success, shortButOpen.Error);
                Assert.Equal(PurchaseOrderStatus.Submitted, await db.PurchaseOrders
                    .Where(item => item.Id == beyondUnderOrderId)
                    .Select(item => item.Status)
                    .SingleAsync());
                var completeShortOrder = await goodsReceiptService.ReceiveAsync(
                    beyondUnderOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(beyondUnderLineId, 2m, 2m)]),
                    CancellationToken.None);
                Assert.True(completeShortOrder.Success, completeShortOrder.Error);

                var qualityOrderId = await CreateSubmittedOrderAsync(4m, 1m, "Quality rejection test");
                var qualityLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == qualityOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var partialRejection = await goodsReceiptService.ReceiveAsync(
                    qualityOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(qualityLineId, 4m, 3m, "One unit damaged")]),
                    CancellationToken.None);
                Assert.True(partialRejection.Success, partialRejection.Error);
                var completionAfterRejection = await goodsReceiptService.ReceiveAsync(
                    qualityOrderId,
                    new ReceivePurchaseOrderRequest(
                        Guid.NewGuid(),
                        today,
                        [new ReceivePurchaseOrderLineRequest(qualityLineId, 1m, 1m)]),
                    CancellationToken.None);
                Assert.True(completionAfterRejection.Success, completionAfterRejection.Error);
                Assert.Equal(1m, await db.PurchaseOrderReceiptLines
                    .Where(line => line.ReceiptId == partialRejection.Id)
                    .SumAsync(line => line.QuantityRejected));
                Assert.Equal("One unit damaged", await db.PurchaseOrderReceiptLines
                    .Where(line => line.ReceiptId == partialRejection.Id)
                    .Select(line => line.RejectionNotes)
                    .SingleAsync());

                var varianceOrderId = await CreateSubmittedOrderAsync(2m, 10m, "Price variance test");
                var variancePoLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == varianceOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var varianceReceipt = await supplierService.ReceivePurchaseOrderAsync(
                    varianceOrderId,
                    CancellationToken.None);
                Assert.True(varianceReceipt.Success, varianceReceipt.Error);
                var varianceReceiptLineId = await db.PurchaseOrderReceiptLines
                    .Where(line => line.ReceiptId == varianceReceipt.Id)
                    .Select(line => line.Id)
                    .SingleAsync();
                var varianceInvoice = await financeService.CreateApInvoiceAsync(
                    new CreateApInvoiceRequest(
                        Guid.NewGuid(),
                        supplierId,
                        venueId,
                        "TEST-VAR-001",
                        "USD",
                        today,
                        24m,
                        0m,
                        payableAccountId,
                        inventoryAccountId,
                        null,
                        today.AddDays(30),
                        "Invoice beyond price tolerance",
                        varianceOrderId,
                        [new CreateApInvoiceLineRequest(variancePoLineId, varianceReceiptLineId, 2m, 12m)],
                        actorId),
                    CancellationToken.None);
                Assert.True(varianceInvoice.Success, varianceInvoice.Error);
                Assert.Equal("Draft", await db.ApInvoices
                    .Where(item => item.Id == varianceInvoice.Id)
                    .Select(item => item.Status)
                    .SingleAsync());
                var priceException = await db.ApInvoiceMatchExceptions
                    .SingleAsync(item => item.InvoiceId == varianceInvoice.Id);
                Assert.Equal("PriceVariance", priceException.ExceptionType);
                var creatorApproval = await financeService.ResolveApInvoiceMatchExceptionAsync(
                    priceException.Id,
                    actorId,
                    "Try creator approval",
                    CancellationToken.None);
                Assert.False(creatorApproval.Success);
                Assert.Contains("creator cannot approve", creatorApproval.Error);
                var exceptionResolution = await financeService.ResolveApInvoiceMatchExceptionAsync(
                    priceException.Id,
                    approverId,
                    "Approved after supplier documentation review",
                    CancellationToken.None);
                Assert.True(exceptionResolution.Success, exceptionResolution.Error);
                var varianceJournalId = await db.ApInvoices
                    .Where(item => item.Id == varianceInvoice.Id)
                    .Select(item => item.JournalEntryId)
                    .SingleAsync();
                Assert.NotNull(varianceJournalId);
                Assert.Equal("ap_invoice", await db.JournalEntries
                    .Where(entry => entry.Id == varianceJournalId)
                    .Select(entry => entry.SourceType)
                    .SingleAsync());
                Assert.Equal(varianceInvoice.Id, await db.JournalEntries
                    .Where(entry => entry.Id == varianceJournalId)
                    .Select(entry => entry.SourceId)
                    .SingleAsync());
                Assert.Equal(24m, await db.JournalLines
                    .Where(line => line.JournalEntryId == varianceJournalId && line.AccountId == payableAccountId)
                    .SumAsync(line => line.Credit));
                Assert.Equal(20m, await db.JournalLines
                    .Where(line => line.JournalEntryId == varianceJournalId && line.AccountId == grniAccountId)
                    .SumAsync(line => line.Debit));
                Assert.Equal(4m, await db.JournalLines
                    .Where(line => line.JournalEntryId == varianceJournalId && line.AccountId == priceVarianceAccountId)
                    .SumAsync(line => line.Debit));
                Assert.Equal(await db.JournalLines
                        .Where(line => line.JournalEntryId == varianceJournalId)
                        .SumAsync(line => line.Debit),
                    await db.JournalLines
                        .Where(line => line.JournalEntryId == varianceJournalId)
                        .SumAsync(line => line.Credit));

                var duplicateOrderId = await CreateSubmittedOrderAsync(2m, 10m, "Duplicate invoice test");
                var duplicatePoLineId = await db.PurchaseOrderLines
                    .Where(line => line.PurchaseOrderId == duplicateOrderId)
                    .Select(line => line.Id)
                    .SingleAsync();
                var duplicateReceipt = await supplierService.ReceivePurchaseOrderAsync(
                    duplicateOrderId,
                    CancellationToken.None);
                Assert.True(duplicateReceipt.Success, duplicateReceipt.Error);
                var duplicateReceiptLineId = await db.PurchaseOrderReceiptLines
                    .Where(line => line.ReceiptId == duplicateReceipt.Id)
                    .Select(line => line.Id)
                    .SingleAsync();
                var duplicateSupplierInvoice = await financeService.CreateApInvoiceAsync(
                    new CreateApInvoiceRequest(
                        Guid.NewGuid(),
                        supplierId,
                        venueId,
                        "TEST-VAR-001",
                        "USD",
                        today,
                        24m,
                        0m,
                        payableAccountId,
                        inventoryAccountId,
                        null,
                        today.AddDays(30),
                        "Duplicate supplier invoice",
                        duplicateOrderId,
                        [new CreateApInvoiceLineRequest(duplicatePoLineId, duplicateReceiptLineId, 2m, 12m)],
                        actorId),
                    CancellationToken.None);
                Assert.False(duplicateSupplierInvoice.Success);
                Assert.Contains("Duplicate supplier invoice", duplicateSupplierInvoice.Error);

                var bankAccount = await financeService.CreateBankAccountAsync(
                    new CreateBankAccountRequest(
                        null,
                        cashAccountId,
                        "Test operating bank",
                        null,
                        "USD",
                        100m),
                    CancellationToken.None);
                Assert.True(bankAccount.Success, bankAccount.Error);

                var gatewayConfig = new TenantPaymentGatewayConfig
                {
                    Id = Guid.NewGuid(),
                    TenantId = tenantId,
                    Provider = PaymentGatewayProvider.Eganow,
                    ConfigurationPurpose = "third_party",
                    IsThirdPartyPaymentActive = true,
                    CreatedAt = DateTimeOffset.UtcNow,
                    UpdatedAt = DateTimeOffset.UtcNow
                };
                db.TenantPaymentGatewayConfigs.Add(gatewayConfig);
                await db.SaveChangesAsync();

                var beneficiaryService = new SupplierBeneficiaryService(
                    db,
                    tenantContext,
                    DataProtectionProvider.Create("HospitalitySaaS.P2P.Tests"));
                var beneficiaryChange = await beneficiaryService.SubmitChangeAsync(
                    supplierId,
                    new SubmitSupplierBeneficiaryChangeRequest(
                        "Create", null, "Test payout", "Eganow", "partner-001",
                        "mobile_money", "Test Supplier", "0240000000", "USD"),
                    actorId,
                    Guid.NewGuid(),
                    CancellationToken.None);
                Assert.True(beneficiaryChange.Success, beneficiaryChange.Error);
                var approvedBeneficiary = await beneficiaryService.DecideChangeAsync(
                    beneficiaryChange.Id!.Value,
                    approverId,
                    "Approved",
                    null,
                    CancellationToken.None);
                Assert.True(approvedBeneficiary.Success, approvedBeneficiary.Error);
                var beneficiaryId = await db.SupplierPaymentBeneficiaries
                    .Where(item => item.ApprovedChangeRequestId == beneficiaryChange.Id)
                    .Select(item => item.Id)
                    .SingleAsync();

                var confirmedGateway = new FakeSupplierPayoutGateway(
                    gatewayConfig.Id,
                    "Eganow",
                    ["confirmed"]);
                var paymentRunService = new SupplierPaymentRunService(
                    db, tenantContext, financeService, confirmedGateway);
                var paymentRunRequest = new CreateSupplierPaymentRunRequest(
                    Guid.NewGuid(),
                    bankAccount.Id!.Value,
                    venueId,
                    "USD",
                    today,
                    [new CreateSupplierPaymentRunItemRequest(
                        supplierId, beneficiaryId, 50m, apInvoice.Id)]);
                var paymentRun = await paymentRunService.CreateAsync(
                    paymentRunRequest, actorId, CancellationToken.None);
                Assert.True(paymentRun.Success, paymentRun.Error);
                var duplicateRun = await paymentRunService.CreateAsync(
                    paymentRunRequest, actorId, CancellationToken.None);
                Assert.True(duplicateRun.Success, duplicateRun.Error);
                Assert.True(duplicateRun.AlreadyApplied);
                Assert.Equal(paymentRun.Id, duplicateRun.Id);
                var approvedRun = await paymentRunService.ApproveAsync(
                    paymentRun.Id!.Value, approverId, CancellationToken.None);
                Assert.True(approvedRun.Success, approvedRun.Error);
                var paymentRunCreatorApproval = await paymentRunService.ApproveAsync(
                    paymentRun.Id.Value, actorId, CancellationToken.None);
                Assert.False(paymentRunCreatorApproval.Success);
                Assert.Contains("creator cannot approve", paymentRunCreatorApproval.Error);
                var releasedRun = await paymentRunService.ReleaseAsync(
                    paymentRun.Id.Value, releaserId, CancellationToken.None);
                Assert.True(releasedRun.Success, releasedRun.Error);
                Assert.Equal(1, confirmedGateway.SubmissionCount);

                var paymentJournalId = await db.ApPayments.AsNoTracking()
                    .Where(item => item.InvoiceId == apInvoice.Id)
                    .Select(item => item.JournalEntryId)
                    .SingleAsync();
                var bankLine = await db.JournalLines.AsNoTracking()
                    .SingleAsync(line => line.JournalEntryId == paymentJournalId &&
                                         line.AccountId == cashAccountId);
                Assert.Equal(0m, bankLine.Debit);
                Assert.Equal(45m, bankLine.Credit);
                Assert.Equal(5m, await db.JournalLines
                    .Where(line => line.JournalEntryId == paymentJournalId && line.AccountId == withholdingAccountId)
                    .SumAsync(line => line.Credit));
                var paymentRunItem = await db.SupplierPaymentRunItems.AsNoTracking()
                    .SingleAsync(item => item.PaymentRunId == paymentRun.Id);
                Assert.Equal("Confirmed", paymentRunItem.Status);
                Assert.Equal(paymentJournalId, paymentRunItem.JournalEntryId);
                Assert.Equal(5m, paymentRunItem.WithholdingAmount);
                Assert.Equal(45m, paymentRunItem.NetAmount);
                await AssertPaymentRunHiddenFromOtherTenantAsync(connectionString, paymentRun.Id.Value);

                var retryGateway = new FakeSupplierPayoutGateway(
                    gatewayConfig.Id,
                    "Eganow",
                    ["failed", "confirmed"]);
                var retryPaymentRunService = new SupplierPaymentRunService(
                    db, tenantContext, financeService, retryGateway);
                var retryRun = await retryPaymentRunService.CreateAsync(
                    new CreateSupplierPaymentRunRequest(
                        Guid.NewGuid(),
                        bankAccount.Id.Value,
                        venueId,
                        "USD",
                        today,
                        [new CreateSupplierPaymentRunItemRequest(
                            supplierId, beneficiaryId, 10m, varianceInvoice.Id)]),
                    actorId,
                    CancellationToken.None);
                Assert.True(retryRun.Success, retryRun.Error);
                Assert.True((await retryPaymentRunService.ApproveAsync(
                    retryRun.Id!.Value, approverId, CancellationToken.None)).Success);
                Assert.True((await retryPaymentRunService.ReleaseAsync(
                    retryRun.Id.Value, releaserId, CancellationToken.None)).Success);
                var failedItemId = await db.SupplierPaymentRunItems
                    .Where(item => item.PaymentRunId == retryRun.Id)
                    .Select(item => item.Id)
                    .SingleAsync();
                Assert.Equal("Failed", await db.SupplierPaymentRunItems
                    .Where(item => item.Id == failedItemId)
                    .Select(item => item.Status)
                    .SingleAsync());
                var paymentRunRetry = await retryPaymentRunService.RetryFailedItemAsync(
                    retryRun.Id.Value, failedItemId, retryActorId, CancellationToken.None);
                Assert.True(paymentRunRetry.Success, paymentRunRetry.Error);
                Assert.Equal(2, retryGateway.SubmissionCount);
                Assert.Equal(2, await db.SupplierPaymentAttempts.CountAsync(
                    item => item.PaymentRunItemId == failedItemId));
                Assert.Equal(1, await db.ApPayments.CountAsync(item => item.InvoiceId == varianceInvoice.Id));
                Assert.Equal(14m, await db.ApInvoices.Where(item => item.Id == varianceInvoice.Id)
                    .Select(item => item.Balance).SingleAsync());
                var retryItem = await db.SupplierPaymentRunItems.AsNoTracking()
                    .SingleAsync(item => item.Id == failedItemId);
                Assert.Equal(1m, retryItem.WithholdingAmount);
                Assert.Equal(9m, retryItem.NetAmount);

                var apSubledger = new ApSubledgerService(db, tenantContext);
                var apBalances = await apSubledger.GetControlBalancesAsync(today, CancellationToken.None);
                Assert.NotEmpty(apBalances);
                Assert.All(apBalances, line => Assert.Equal(0m, line.Variance));
                var supplierStatement = await apSubledger.GetSupplierStatementAsync(
                    supplierId, null, today, CancellationToken.None);
                Assert.Contains(supplierStatement, item => item.SourceType == "ap_invoice");
                var apReconciliation = await apSubledger.CreateReconciliationAsync(
                    today, actorId, CancellationToken.None);
                Assert.True(apReconciliation.Success, apReconciliation.Error);
                var apSignoff = await apSubledger.SignOffAsync(
                    apReconciliation.Id!.Value,
                    reconcilerId,
                    "AP subledger agrees with the GL control account.",
                    CancellationToken.None);
                Assert.True(apSignoff.Success, apSignoff.Error);
                Assert.Equal("SignedOff", await db.ApControlReconciliations
                    .Where(item => item.Id == apReconciliation.Id)
                    .Select(item => item.Status)
                    .SingleAsync());

                var reconciliation = await financeService.CreateBankReconciliationAsync(
                    new CreateBankReconciliationRequest(
                        bankAccount.Id.Value,
                        today,
                        today,
                        100m,
                        46m),
                    CancellationToken.None);
                Assert.True(reconciliation.Success, reconciliation.Error);

                var imported = await financeService.ImportBankTransactionAsync(
                    reconciliation.Id!.Value,
                    new ImportBankTransactionRequest(
                        Guid.NewGuid(),
                        today,
                        "Supplier invoice payment",
                        -45m,
                        "TEST-PAYMENT-001"),
                    CancellationToken.None);
                Assert.True(imported.Success, imported.Error);

                var matched = await financeService.MatchBankTransactionAsync(
                    imported.Id!.Value,
                    bankLine.Id,
                    CancellationToken.None);
                Assert.True(matched.Success, matched.Error);
                var supplierPaymentReconciled = await paymentRunService.ReconcileItemAsync(
                    paymentRun.Id.Value,
                    paymentRunItem.Id,
                    imported.Id.Value,
                    reconcilerId,
                    CancellationToken.None);
                Assert.True(supplierPaymentReconciled.Success, supplierPaymentReconciled.Error);

                var retryPaymentJournalId = await db.SupplierPaymentRunItems
                    .Where(item => item.Id == failedItemId)
                    .Select(item => item.JournalEntryId)
                    .SingleAsync();
                var retryBankLine = await db.JournalLines.AsNoTracking()
                    .SingleAsync(line => line.JournalEntryId == retryPaymentJournalId &&
                                         line.AccountId == cashAccountId);
                var retryImported = await financeService.ImportBankTransactionAsync(
                    reconciliation.Id.Value,
                    new ImportBankTransactionRequest(
                        Guid.NewGuid(),
                        today,
                        "Partial supplier invoice payment",
                        -9m,
                        "TEST-PARTIAL-PAYMENT"),
                    CancellationToken.None);
                Assert.True(retryImported.Success, retryImported.Error);
                Assert.True((await financeService.MatchBankTransactionAsync(
                    retryImported.Id!.Value,
                    retryBankLine.Id,
                    CancellationToken.None)).Success);
                Assert.True((await retryPaymentRunService.ReconcileItemAsync(
                    retryRun.Id.Value,
                    failedItemId,
                    retryImported.Id.Value,
                    reconcilerId,
                    CancellationToken.None)).Success);

                var completedReconciliation = await financeService.CompleteBankReconciliationAsync(
                    reconciliation.Id.Value,
                    actorId,
                    CancellationToken.None);
                Assert.True(completedReconciliation.Success, completedReconciliation.Error);
                Assert.True(completedReconciliation.AlreadyApplied is false);
                Assert.NotNull(paymentJournalId);
                var reverseSettledBankMovement = await financeService.ReverseJournalAsync(
                    paymentJournalId.Value,
                    Guid.NewGuid(),
                    today,
                    "Attempt to reverse a reconciled bank movement",
                    CancellationToken.None);
                Assert.False(reverseSettledBankMovement.Success);
                Assert.Contains("completed bank reconciliation", reverseSettledBankMovement.Error);
                Assert.True(await db.ApInvoices.AsNoTracking()
                    .Where(item => item.Id == apInvoice.Id)
                    .Select(item => item.Status == "Paid" && item.Balance == 0)
                    .SingleAsync());
                Assert.DoesNotContain(
                    "TEST-CN-001",
                    await db.ApInvoices.AsNoTracking()
                        .Where(item => item.SupplierId == supplierId)
                        .Select(item => item.InvoiceNumber)
                        .ToArrayAsync());

                var creditNote = await financeService.CreateApAdjustmentAsync(
                    new CreateApAdjustmentRequest(
                        Guid.NewGuid(),
                        apInvoice.Id,
                        "TEST-CN-001",
                        "CreditNote",
                        today,
                        5m,
                        0m,
                        "Supplier credit for returned goods",
                        actorId),
                    CancellationToken.None);
                Assert.True(creditNote.Success, creditNote.Error);
                Assert.Equal("CreditNote", await db.ApInvoices
                    .Where(item => item.Id == creditNote.Id)
                    .Select(item => item.DocumentType)
                    .SingleAsync());
                var creditNotePayment = await financeService.PayApInvoiceAsync(
                    creditNote.Id!.Value,
                    new SettleInvoiceRequest(
                        Guid.NewGuid(),
                        bankAccount.Id.Value,
                        5m,
                        5m,
                        today,
                        "Bank transfer",
                        "TEST-CREDIT-NOTE-PAYMENT"),
                    CancellationToken.None);
                Assert.False(creditNotePayment.Success);
                Assert.Contains("credit notes cannot be paid", creditNotePayment.Error);

                var debitNote = await financeService.CreateApAdjustmentAsync(
                    new CreateApAdjustmentRequest(
                        Guid.NewGuid(),
                        apInvoice.Id,
                        "TEST-DN-001",
                        "DebitNote",
                        today,
                        3m,
                        0m,
                        "Supplier debit for additional goods",
                        actorId),
                    CancellationToken.None);
                Assert.True(debitNote.Success, debitNote.Error);
                Assert.Equal("DebitNote", await db.ApInvoices
                    .Where(item => item.Id == debitNote.Id)
                    .Select(item => item.DocumentType)
                    .SingleAsync());
                var debitNoteJournalId = await db.ApInvoices
                    .Where(item => item.Id == debitNote.Id)
                    .Select(item => item.JournalEntryId)
                    .SingleAsync();
                Assert.Equal("ap_debit_note", await db.JournalEntries
                    .Where(entry => entry.Id == debitNoteJournalId)
                    .Select(entry => entry.SourceType)
                    .SingleAsync());
                Assert.Equal(await db.JournalLines
                        .Where(line => line.JournalEntryId == debitNoteJournalId)
                        .SumAsync(line => line.Debit),
                    await db.JournalLines
                        .Where(line => line.JournalEntryId == debitNoteJournalId)
                        .SumAsync(line => line.Credit));

                var postReconciliationInvoice = await financeService.CreateApInvoiceAsync(
                    new CreateApInvoiceRequest(
                        Guid.NewGuid(),
                        supplierId,
                        venueId,
                        "TEST-INV-003",
                        "USD",
                        today,
                        10m,
                        0m,
                        payableAccountId,
                        expenseAccountId,
                        null,
                        today.AddDays(30),
                        "Post-reconciliation payment"),
                    CancellationToken.None);
                Assert.True(postReconciliationInvoice.Success, postReconciliationInvoice.Error);

                var settlementToClosedStatement = await financeService.PayApInvoiceAsync(
                    postReconciliationInvoice.Id!.Value,
                    new SettleInvoiceRequest(
                        Guid.NewGuid(),
                        bankAccount.Id.Value,
                        10m,
                        10m,
                        today,
                        "Bank transfer",
                        "TEST-PAYMENT-002"),
                    CancellationToken.None);
                Assert.False(settlementToClosedStatement.Success);
                Assert.Contains("completed bank reconciliation", settlementToClosedStatement.Error);

                var bankJournalDraft = await financeService.CreateJournalDraftAsync(
                    new CreateJournalDraftRequest(
                        Guid.NewGuid(),
                        today,
                        null,
                        "Attempt to alter reconciled bank balance",
                        [
                            new JournalLineRequest(payableAccountId, 5m, 0m, "Test debit"),
                            new JournalLineRequest(cashAccountId, 0m, 5m, "Test bank credit")
                        ]),
                    CancellationToken.None);
                Assert.True(bankJournalDraft.Success, bankJournalDraft.Error);
                var bankJournalPost = await financeService.PostJournalAsync(
                    bankJournalDraft.Id!.Value,
                    CancellationToken.None);
                Assert.False(bankJournalPost.Success);
                Assert.Contains("completed bank reconciliation", bankJournalPost.Error);
                Assert.Equal("Draft", await db.JournalEntries.AsNoTracking()
                    .Where(entry => entry.Id == bankJournalDraft.Id)
                    .Select(entry => entry.Status)
                    .SingleAsync());

                var arBankAccount = await financeService.CreateBankAccountAsync(
                    new CreateBankAccountRequest(
                        null,
                        arCashAccountId,
                        "Test customer receipts bank",
                        null,
                        "USD",
                        0m),
                    CancellationToken.None);
                Assert.True(arBankAccount.Success, arBankAccount.Error);

                var arInvoice = await financeService.CreateArInvoiceAsync(
                    new CreateArInvoiceRequest(
                        Guid.NewGuid(),
                        customerId,
                        venueId,
                        "TEST-AR-001",
                        "USD",
                        today,
                        40m,
                        0m,
                        receivableAccountId,
                        revenueAccountId,
                        null,
                        today.AddDays(30),
                        "Test customer invoice"),
                    CancellationToken.None);
                Assert.True(arInvoice.Success, arInvoice.Error);

                var arReceipt = await financeService.ReceiveArPaymentAsync(
                    arInvoice.Id!.Value,
                    new SettleInvoiceRequest(
                        Guid.NewGuid(),
                        arBankAccount.Id!.Value,
                        40m,
                        40m,
                        today,
                        "Bank transfer",
                        "TEST-RECEIPT-001"),
                    CancellationToken.None);
                Assert.True(arReceipt.Success, arReceipt.Error);
                Assert.True(await db.ArInvoices.AsNoTracking()
                    .Where(item => item.Id == arInvoice.Id)
                    .Select(item => item.Status == "Paid" && item.Balance == 0)
                    .SingleAsync());

                var draft = await financeService.CreateJournalDraftAsync(
                    new CreateJournalDraftRequest(
                        Guid.NewGuid(),
                        today,
                        venueId,
                        "Test manual journal",
                        [
                            new JournalLineRequest(expenseAccountId, 5m, 0m, "Test debit"),
                            new JournalLineRequest(inventoryAccountId, 0m, 5m, "Test credit")
                        ]),
                    CancellationToken.None);
                Assert.True(draft.Success, draft.Error);
                var postedDraft = await financeService.PostJournalAsync(draft.Id!.Value, CancellationToken.None);
                Assert.True(postedDraft.Success, postedDraft.Error);
                var reversal = await financeService.ReverseJournalAsync(
                    draft.Id.Value,
                    Guid.NewGuid(),
                    today,
                    "Test reversal",
                    CancellationToken.None);
                Assert.True(reversal.Success, reversal.Error);
                var trialBalance = await financeService.GetTrialBalanceAsync(
                    today,
                    today,
                    null,
                    CancellationToken.None);
                Assert.Equal(trialBalance.Sum(line => line.Debit), trialBalance.Sum(line => line.Credit));

                var nextPeriod = await financeService.CreatePeriodAsync(
                    new CreateAccountingPeriodRequest(
                        new DateOnly(2101, 1, 1),
                        new DateOnly(2101, 12, 31),
                        null),
                    CancellationToken.None);
                Assert.True(nextPeriod.Success, nextPeriod.Error);
                await using (var reconciliationConnection = new NpgsqlConnection(connectionString))
                {
                    await reconciliationConnection.OpenAsync();
                    await using var reconciliationCommand = new NpgsqlCommand("""
                        INSERT INTO control_account_reconciliations
                            (id, tenant_id, reconciliation_type, venue_id, as_of_date, currency_code,
                             status, created_by_user_id, created_at)
                        SELECT gen_random_uuid(), @tenantId, required_type, NULL, @periodEnd,
                               'USD', 'SignedOff', @actorId, NOW()
                        FROM unnest(ARRAY['AR','Inventory','PayrollLiability','Deposits','ProviderSettlement']::text[]) AS required_type
                        ON CONFLICT DO NOTHING;
                        """, reconciliationConnection);
                    reconciliationCommand.Parameters.AddWithValue("tenantId", tenantId);
                    reconciliationCommand.Parameters.AddWithValue("periodEnd", new DateOnly(2101, 12, 31));
                    reconciliationCommand.Parameters.AddWithValue("actorId", actorId);
                    await reconciliationCommand.ExecuteNonQueryAsync();
                }
                var closePeriod = await financeService.ClosePeriodAsync(
                    nextPeriod.Id!.Value, actorId, CancellationToken.None);
                Assert.True(closePeriod.Success, closePeriod.Error);
                Assert.True((await financeService.LockPeriodAsync(
                    nextPeriod.Id.Value, actorId, CancellationToken.None)).Success);
                Assert.True((await financeService.ReopenPeriodAsync(
                    nextPeriod.Id.Value, actorId, "Test period reopen", CancellationToken.None)).Success);
            }
        }
        finally
        {
            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var cleanupTransaction = await cleanupConnection.BeginTransactionAsync();
            var cleanupCommands = new[]
            {
                "LOCK TABLE supplier_payment_attempt_events, supplier_payment_attempts, supplier_payment_run_items, supplier_payment_runs, ap_control_reconciliation_events, ap_control_reconciliation_lines, ap_control_reconciliations, ap_subledger_movements, ar_receipts, ap_payments, bank_transactions, bank_reconciliations, ar_invoices, ap_invoice_match_exceptions, ap_invoice_lines, purchase_order_receipt_lines, purchase_order_receipts, procurement_account_mappings, stock_movements, ap_invoices, journal_entries, journal_lines, suppliers, purchase_orders, purchase_order_lines, purchase_order_amendments, purchase_order_commitments, supplier_payment_beneficiaries, supplier_beneficiary_change_requests, procurement_approval_requests, procurement_approval_decisions IN ACCESS EXCLUSIVE MODE",
                "ALTER TABLE supplier_payment_runs DISABLE TRIGGER USER",
                "ALTER TABLE supplier_payment_run_items DISABLE TRIGGER USER",
                "ALTER TABLE supplier_payment_attempt_events DISABLE TRIGGER USER",
                "ALTER TABLE ap_control_reconciliation_events DISABLE TRIGGER USER",
                "ALTER TABLE ap_control_reconciliation_lines DISABLE TRIGGER USER",
                "ALTER TABLE ap_control_reconciliations DISABLE TRIGGER USER",
                "ALTER TABLE accounting_period_events DISABLE TRIGGER USER",
                "ALTER TABLE ledger_health_findings DISABLE TRIGGER USER",
                "ALTER TABLE ledger_health_runs DISABLE TRIGGER USER",
                "ALTER TABLE ap_subledger_movements DISABLE TRIGGER USER",
                "ALTER TABLE ar_receipts DISABLE TRIGGER USER",
                "ALTER TABLE ap_payments DISABLE TRIGGER USER",
                "ALTER TABLE bank_transactions DISABLE TRIGGER USER",
                "ALTER TABLE bank_reconciliations DISABLE TRIGGER USER",
                "ALTER TABLE ar_invoices DISABLE TRIGGER USER",
                "ALTER TABLE ap_invoice_match_exceptions DISABLE TRIGGER USER",
                "ALTER TABLE ap_invoice_lines DISABLE TRIGGER USER",
                "ALTER TABLE purchase_order_receipt_lines DISABLE TRIGGER USER",
                "ALTER TABLE purchase_order_receipts DISABLE TRIGGER USER",
                "ALTER TABLE inventory_cost_transactions DISABLE TRIGGER USER",
                "ALTER TABLE stock_movements DISABLE TRIGGER USER",
                "ALTER TABLE ap_invoices DISABLE TRIGGER USER",
                "ALTER TABLE journal_entries DISABLE TRIGGER USER",
                "ALTER TABLE journal_lines DISABLE TRIGGER USER",
                "ALTER TABLE suppliers DISABLE TRIGGER USER",
                "ALTER TABLE purchase_orders DISABLE TRIGGER USER",
                "ALTER TABLE purchase_order_lines DISABLE TRIGGER USER",
                "ALTER TABLE purchase_order_amendments DISABLE TRIGGER USER",
                "ALTER TABLE purchase_order_commitments DISABLE TRIGGER USER",
                "ALTER TABLE supplier_payment_beneficiaries DISABLE TRIGGER USER",
                "ALTER TABLE supplier_beneficiary_change_requests DISABLE TRIGGER USER",
                "ALTER TABLE procurement_approval_requests DISABLE TRIGGER USER",
                "ALTER TABLE procurement_approval_decisions DISABLE TRIGGER USER",
                "ALTER TABLE accounting_source_journal_links DISABLE TRIGGER USER",
                "ALTER TABLE inventory_valuation_opening_balances DISABLE TRIGGER USER",
                "ALTER TABLE inventory_standard_cost_history DISABLE TRIGGER USER",
                "DELETE FROM supplier_payment_attempt_events WHERE tenant_id = @tenantId",
                "DELETE FROM supplier_payment_attempts WHERE tenant_id = @tenantId",
                "DELETE FROM supplier_payment_run_items WHERE tenant_id = @tenantId",
                "DELETE FROM supplier_payment_runs WHERE tenant_id = @tenantId",
                "DELETE FROM ap_control_reconciliation_events WHERE tenant_id = @tenantId",
                "DELETE FROM ap_control_reconciliation_lines WHERE tenant_id = @tenantId",
                "DELETE FROM ap_control_reconciliations WHERE tenant_id = @tenantId",
                "DELETE FROM ledger_health_findings WHERE tenant_id = @tenantId",
                "DELETE FROM ledger_health_runs WHERE tenant_id = @tenantId",
                "DELETE FROM accounting_period_events WHERE tenant_id = @tenantId",
                "DELETE FROM ap_subledger_movements WHERE tenant_id = @tenantId",
                "DELETE FROM accounting_source_journal_links WHERE tenant_id = @tenantId",
                "DELETE FROM inventory_standard_cost_history WHERE tenant_id = @tenantId",
                "DELETE FROM inventory_valuation_opening_balances WHERE tenant_id = @tenantId",
                "DELETE FROM ar_receipts WHERE tenant_id = @tenantId",
                "DELETE FROM ap_payments WHERE tenant_id = @tenantId",
                "DELETE FROM bank_transactions WHERE tenant_id = @tenantId",
                "DELETE FROM bank_reconciliations WHERE tenant_id = @tenantId",
                "DELETE FROM ar_invoices WHERE tenant_id = @tenantId",
                "DELETE FROM ap_invoice_match_exceptions WHERE tenant_id = @tenantId",
                "DELETE FROM ap_invoice_lines WHERE tenant_id = @tenantId",
                "DELETE FROM purchase_order_receipt_lines WHERE tenant_id = @tenantId",
                "DELETE FROM purchase_order_receipts WHERE tenant_id = @tenantId",
                "DELETE FROM inventory_cost_transactions WHERE tenant_id = @tenantId",
                "DELETE FROM stock_movements WHERE tenant_id = @tenantId",
                "DELETE FROM procurement_account_mappings WHERE tenant_id = @tenantId",
                "DELETE FROM tenant_payment_gateway_configs WHERE tenant_id = @tenantId",
                "DELETE FROM ap_invoices WHERE tenant_id = @tenantId",
                "DELETE FROM accounting_posting_requests WHERE tenant_id = @tenantId",
                "DELETE FROM journal_entries WHERE tenant_id = @tenantId",
                "DELETE FROM procurement_approval_decisions WHERE tenant_id = @tenantId",
                "DELETE FROM procurement_approval_requests WHERE tenant_id = @tenantId",
                "DELETE FROM supplier_beneficiary_change_requests WHERE tenant_id = @tenantId",
                "DELETE FROM supplier_payment_beneficiaries WHERE tenant_id = @tenantId",
                "DELETE FROM tenants WHERE id = @tenantId",
            };
            foreach (var sql in cleanupCommands)
            {
                await using var cleanupCommand = new NpgsqlCommand(sql, cleanupConnection, cleanupTransaction);
                if (sql.StartsWith("DELETE", StringComparison.Ordinal))
                    cleanupCommand.Parameters.AddWithValue("tenantId", tenantId);
                await cleanupCommand.ExecuteNonQueryAsync();
            }
            await cleanupTransaction.CommitAsync();
            await using var reenableConnection = new NpgsqlConnection(connectionString);
            await reenableConnection.OpenAsync();
            await using var reenableTransaction = await reenableConnection.BeginTransactionAsync();
            foreach (var tableName in new[]
                     {
                         "supplier_payment_runs", "supplier_payment_run_items", "supplier_payment_attempt_events",
                         "ap_control_reconciliation_events", "ap_subledger_movements", "ar_receipts", "ap_payments",
                         "ap_control_reconciliation_lines",
                         "ap_control_reconciliations", "ap_subledger_movements", "ar_receipts", "ap_payments",
                         "accounting_period_events",
                         "ledger_health_findings",
                         "ledger_health_runs", "ap_subledger_movements", "ar_receipts", "ap_payments",
                         "bank_transactions", "bank_reconciliations", "ar_invoices", "ap_invoice_match_exceptions",
                         "ap_invoice_lines", "purchase_order_receipt_lines", "purchase_order_receipts",
                         "inventory_cost_transactions",
                         "stock_movements", "ap_invoices", "journal_entries", "journal_lines", "suppliers",
                         "purchase_orders", "purchase_order_lines", "purchase_order_amendments",
                         "purchase_order_commitments", "supplier_payment_beneficiaries",
                         "supplier_beneficiary_change_requests", "procurement_approval_requests",
                         "procurement_approval_decisions", "accounting_source_journal_links",
                         "inventory_valuation_opening_balances", "inventory_standard_cost_history"
                     })
            {
                await using var reenableCommand = new NpgsqlCommand(
                    $"ALTER TABLE {tableName} ENABLE TRIGGER USER",
                    reenableConnection,
                    reenableTransaction);
                await reenableCommand.ExecuteNonQueryAsync();
            }
            await reenableTransaction.CommitAsync();
        }
    }

    private static async Task AssertReceiptHiddenFromOtherTenantAsync(string connectionString, Guid receiptId)
    {
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();
        await using (var setTenant = new NpgsqlCommand(
                         "SELECT set_config('app.tenant_id', @tenantId, true)",
                         connection,
                         transaction))
        {
            setTenant.Parameters.AddWithValue("tenantId", Guid.NewGuid().ToString());
            await setTenant.ExecuteScalarAsync();
        }
        await using var query = new NpgsqlCommand(
            "SELECT count(*) FROM purchase_order_receipts WHERE id = @receiptId",
            connection,
            transaction);
        query.Parameters.AddWithValue("receiptId", receiptId);
        Assert.Equal(0L, (long)(await query.ExecuteScalarAsync())!);
        await transaction.RollbackAsync();
    }

    private static async Task AssertPaymentRunHiddenFromOtherTenantAsync(
        string connectionString,
        Guid paymentRunId)
    {
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();
        await using (var setTenant = new NpgsqlCommand(
                         "SELECT set_config('app.tenant_id', @tenantId, true)",
                         connection,
                         transaction))
        {
            setTenant.Parameters.AddWithValue("tenantId", Guid.NewGuid().ToString());
            await setTenant.ExecuteScalarAsync();
        }
        await using var query = new NpgsqlCommand(
            "SELECT count(*) FROM supplier_payment_runs WHERE id = @paymentRunId",
            connection,
            transaction);
        query.Parameters.AddWithValue("paymentRunId", paymentRunId);
        Assert.Equal(0L, (long)(await query.ExecuteScalarAsync())!);
        await transaction.RollbackAsync();
    }

    private sealed class FakeSupplierPayoutGateway(
        Guid configurationId,
        string provider,
        IEnumerable<string> statuses) : ISupplierPayoutGateway
    {
        private readonly Queue<string> _statuses = new(statuses);

        public int SubmissionCount { get; private set; }

        public Task<SupplierPayoutConfiguration?> ResolveAsync(Guid tenantId, CancellationToken ct) =>
            Task.FromResult<SupplierPayoutConfiguration?>(
                new SupplierPayoutConfiguration(configurationId, provider));

        public Task<SupplierPayoutGatewayResult> SubmitAsync(
            Guid tenantId,
            Guid gatewayConfigId,
            Guid beneficiaryId,
            Guid attemptId,
            decimal amount,
            string currencyCode,
            string narration,
            CancellationToken ct)
        {
            SubmissionCount++;
            var status = _statuses.Count > 0 ? _statuses.Dequeue() : "confirmed";
            return Task.FromResult(new SupplierPayoutGatewayResult(
                status,
                $"test-{attemptId:N}",
                status == "failed" ? "Simulated payout failure." : null));
        }

        public Task<SupplierPayoutStatusResult?> CheckAsync(
            Guid tenantId,
            Guid gatewayConfigId,
            string transactionId,
            CancellationToken ct) =>
            Task.FromResult<SupplierPayoutStatusResult?>(
                new SupplierPayoutStatusResult("confirmed", null));
    }
}
