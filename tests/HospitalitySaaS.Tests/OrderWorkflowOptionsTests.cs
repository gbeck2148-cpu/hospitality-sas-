using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Application.Ordering;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class OrderWorkflowOptionsTests
{
    [Fact]
    public void Workflow_options_match_supported_order_transitions_and_line_mutability()
    {
        var options = OrderService.GetWorkflowOptions("GHS");

        Assert.Equal(new[] { "Completed" }, options.AllowedTransitions["OutForDelivery"]);
        Assert.Equal(new[] { "Placed", "Confirmed", "Preparing" }, options.LineMutableStatuses);
        Assert.Contains("Delivery", options.FulfillmentTypes);
        Assert.Contains("Online", options.Channels);
        Assert.Equal("GHS", options.CurrencyCode);
    }

    [Fact]
    public async Task Payment_details_reject_unsupported_methods_before_database_access()
    {
        var tenantContext = new TenantContext();
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var service = new OrderService(
            db,
            tenantContext,
            new InventoryService(db, tenantContext, new BusinessMetrics()),
            new TaxService(db, NullLogger<TaxService>.Instance),
            new BusinessMetrics(),
            new UnusedPostingService());

        var result = await service.SetPaymentDetailsAsync(
            Guid.NewGuid(), null, "crypto", CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("Payment method must be cash, mobile_money, card, or bank_transfer.", result.Error);
    }

    private sealed class UnusedPostingService : IPostingService
    {
        public Task<FinanceOperationResult> PostEventAsync(AccountingPostingEventRequest request, CancellationToken ct) =>
            throw new NotImplementedException();

        public Task<FinanceOperationResult> CreateJournalDraftAsync(CreateJournalDraftRequest request, CancellationToken ct) =>
            throw new NotImplementedException();

        public Task<FinanceOperationResult> PostJournalAsync(Guid journalId, CancellationToken ct) =>
            throw new NotImplementedException();

        public Task<int> RecoverPendingEventsAsync(CancellationToken ct) =>
            throw new NotImplementedException();

        public Task<FinanceOperationResult> ReverseJournalAsync(
            Guid journalId,
            Guid idempotencyKey,
            DateOnly? reversalDate,
            string reason,
            CancellationToken ct) => throw new NotImplementedException();
    }
}
