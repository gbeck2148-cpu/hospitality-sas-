using HospitalitySaaS.Application.Automations;
using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Api.Authorization;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Observability;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class AutomationServiceTests
{
    [Theory]
    [InlineData("GET", true)]
    [InlineData("POST", false)]
    [InlineData("PUT", false)]
    [InlineData("PATCH", false)]
    [InlineData("DELETE", false)]
    public void AgentServicePrincipalsCannotUseMutatingHttpActions(string method, bool expected)
    {
        Assert.Equal(expected, ErpAgentAuthorizationPolicy.IsAllowed("Finance", "ClosePeriod", method));
    }

    [Fact]
    public void AutomationReasonsAndFeedbackMapToMigrationColumns()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseSnakeCaseNamingConvention()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, new TenantContext());
        var run = db.Model.FindEntityType(typeof(AutomationRun))!;
        var task = db.Model.FindEntityType(typeof(AutomationTask))!;
        var feedback = db.Model.FindEntityType(typeof(AutomationTaskFeedback))!;

        Assert.Equal("automation_runs", run.GetTableName());
        Assert.Equal("decision_reason", run.FindProperty(nameof(AutomationRun.DecisionReason))!
            .GetColumnName(StoreObjectIdentifier.Table("automation_runs", null)));
        Assert.Equal("automation_tasks", task.GetTableName());
        Assert.Equal("decision_reason", task.FindProperty(nameof(AutomationTask.DecisionReason))!
            .GetColumnName(StoreObjectIdentifier.Table("automation_tasks", null)));
        Assert.Equal("automation_task_feedback", feedback.GetTableName());
        Assert.Equal("category", feedback.FindProperty(nameof(AutomationTaskFeedback.Category))!
            .GetColumnName(StoreObjectIdentifier.Table("automation_task_feedback", null)));
    }

    [Fact]
    public void ProposalStatusUsesMigrationStatusValuesAndTenantFilters()
    {
        var tenantId = Guid.NewGuid();
        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, "test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseSnakeCaseNamingConvention()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var proposal = db.Model.FindEntityType(typeof(ErpProposal))!;
        var status = proposal.FindProperty(nameof(ErpProposal.Status))!;
        var converter = status.GetValueConverter()!;

        Assert.Equal("pending_approval", converter.ConvertToProvider(ErpProposalStatus.PendingApproval));
        Assert.Equal(ErpProposalStatus.Executed, converter.ConvertFromProvider("executed"));
        var tenantScopedTypes = new[]
        {
            typeof(AutomationAgentPrincipal),
            typeof(TenantAgentControl),
            typeof(TenantActionApprovalPolicy),
            typeof(AutomationAgentRunLog),
            typeof(ErpIssue),
            typeof(ErpProposal),
            typeof(ErpProposalApproval),
            typeof(ErpProposalExecutionLink)
        };
        foreach (var entityType in tenantScopedTypes)
        {
            Assert.NotEmpty(db.Model.FindEntityType(entityType)!.GetDeclaredQueryFilters());
            var setMethod = typeof(DbContext).GetMethod(nameof(DbContext.Set), Type.EmptyTypes)!
                .MakeGenericMethod(entityType);
            var query = (IQueryable)setMethod.Invoke(db, null)!;
            var sql = query.ToQueryString();
            Assert.Contains("tenant_id", sql, StringComparison.OrdinalIgnoreCase);
            Assert.Contains(tenantId.ToString(), sql, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public async Task CreateAgentRejectsEventTriggeredInventoryAdjustment()
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(Guid.NewGuid(), "test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var inventory = new InventoryService(db, tenantContext, new BusinessMetrics());
        var service = new AutomationService(db, tenantContext, inventory, new VenueScopeAccessService(db));
        var request = new AutomationAgentRequest(
            "Automatic stock adjustment",
            "Event",
            "Inventory.LowStock",
            null,
            "AdjustInventory",
            Guid.NewGuid(),
            Guid.NewGuid(),
            4,
            "Recount",
            "Review adjustment",
            "Review the quantity change.",
            null);

        var result = await service.CreateAgentAsync(
            Guid.NewGuid(), request, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal(
            "Inventory adjustments must be started manually and approved before they are applied.",
            result.Error);
    }

    [Fact]
    public async Task CreateAgentRejectsScheduledIntervalOutsideSupportedRange()
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(Guid.NewGuid(), "test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var inventory = new InventoryService(db, tenantContext, new BusinessMetrics());
        var service = new AutomationService(db, tenantContext, inventory, new VenueScopeAccessService(db));
        var request = new AutomationAgentRequest(
            "Frequent order review",
            "Scheduled",
            null,
            5,
            "MonitorOrders",
            null,
            null,
            null,
            null,
            "",
            "",
            null);

        var result = await service.CreateAgentAsync(
            Guid.NewGuid(), request, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("Scheduled checks must be between 15 minutes and 7 days apart.", result.Error);
    }

    [Fact]
    public async Task SubmitTaskFeedbackRejectsUnknownCategories()
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(Guid.NewGuid(), "test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var inventory = new InventoryService(db, tenantContext, new BusinessMetrics());
        var service = new AutomationService(db, tenantContext, inventory, new VenueScopeAccessService(db));

        var result = await service.SubmitTaskFeedbackAsync(
            Guid.NewGuid(),
            Guid.NewGuid(),
            new AutomationTaskFeedbackRequest("AutoChangeRules", null),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("Choose a supported feedback category.", result.Error);
    }

    [Fact]
    public async Task BulkApprovalRejectsMoreThanTwentyRequestsBeforeQueryingTenantData()
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(Guid.NewGuid(), "test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var inventory = new InventoryService(db, tenantContext, new BusinessMetrics());
        var service = new AutomationService(db, tenantContext, inventory, new VenueScopeAccessService(db));

        var result = await service.BulkApproveLowRiskTasksAsync(
            Enumerable.Range(0, 21).Select(_ => Guid.NewGuid()).ToArray(),
            Guid.NewGuid(),
            "Reviewed",
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("Choose between 1 and 20 unique approval requests.", result.Error);
    }

    [Fact]
    public void ConsequentialActionRegisterCoversAllMandatoryGates()
    {
        var actionTypes = AutomationService.ConsequentialActionTypes;

        Assert.Contains("SupplierPayment", actionTypes);
        Assert.Contains("SupplierPaymentRun", actionTypes);
        Assert.Contains("PayrollApproval", actionTypes);
        Assert.Contains("PayrollPayout", actionTypes);
        Assert.Contains("StockWriteOff", actionTypes);
        Assert.Contains("PeriodClose", actionTypes);
        Assert.Contains("PeriodReopen", actionTypes);
        Assert.Contains("SupplierBankChange", actionTypes);
        Assert.Contains("ManualJournal", actionTypes);
        Assert.Contains("BudgetApproval", actionTypes);
        Assert.Equal(10, actionTypes.Count);
    }
}
