using EFCore.NamingConventions;
using HospitalitySaaS.Application.Automations;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class AutomationApprovalPostgresFactAttribute : FactAttribute
{
    public AutomationApprovalPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("AUTOMATION_TEST_CONNECTION_STRING")))
            Skip = "Set AUTOMATION_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 197.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class AutomationApprovalPostgresTests
{
    [AutomationApprovalPostgresFact]
    public async Task ApprovedProposalCannotBeExecutedByItsPreparerOrByAgentPrincipal()
    {
        var connectionString = Environment.GetEnvironmentVariable("AUTOMATION_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var preparerId = Guid.NewGuid();
        var approverId = Guid.NewGuid();
        var agentId = Guid.NewGuid();
        var principalId = Guid.NewGuid();
        var subdomain = $"automation-{Guid.NewGuid():N}";

        await using (var connection = new NpgsqlConnection(connectionString))
        {
            await connection.OpenAsync();
            await using var transaction = await connection.BeginTransactionAsync();
            await using var command = connection.CreateCommand();
            command.Transaction = transaction;
            command.CommandText = """
                INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                VALUES (@tenantId, 'Automation test', @subdomain, 'USA', 'USD', 'UTC');
                INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
                VALUES
                    (@preparerId, @tenantId, @preparerEmail, 'test-hash', 'Manager'),
                    (@approverId, @tenantId, @approverEmail, 'test-hash', 'Owner');
                INSERT INTO automation_agents
                    (id, tenant_id, created_by_user_id, name, trigger_type, action_type,
                     task_title, task_description, is_enabled, created_at, updated_at)
                VALUES
                    (@agentId, @tenantId, @preparerId, 'Test detector', 'Manual', 'MonitorOrders',
                     'Review', 'Review issue', TRUE, now(), now());
                INSERT INTO automation_agent_principals
                    (id, tenant_id, automation_agent_id, agent_type, created_by_user_id)
                VALUES
                    (@principalId, @tenantId, @agentId, 'MonitorOrders', @preparerId);
                """;
            command.Parameters.AddWithValue("tenantId", tenantId);
            command.Parameters.AddWithValue("subdomain", subdomain);
            command.Parameters.AddWithValue("preparerId", preparerId);
            command.Parameters.AddWithValue("approverId", approverId);
            command.Parameters.AddWithValue("agentId", agentId);
            command.Parameters.AddWithValue("principalId", principalId);
            command.Parameters.AddWithValue("preparerEmail", $"preparer-{Guid.NewGuid():N}@example.test");
            command.Parameters.AddWithValue("approverEmail", $"approver-{Guid.NewGuid():N}@example.test");
            await command.ExecuteNonQueryAsync();

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantId, subdomain);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseSnakeCaseNamingConvention()
                .UseNpgsql(connection)
                .Options;
            await using var db = new AppDbContext(options, tenantContext);
            await db.Database.UseTransactionAsync(transaction);
            var inventory = new InventoryService(db, tenantContext, new HospitalitySaaS.Infrastructure.Observability.BusinessMetrics());
            var service = new AutomationService(db, tenantContext, inventory, new HospitalitySaaS.Application.Auth.VenueScopeAccessService(db));

            var proposal = await service.CreateProposalAsync(
                preparerId,
                new CreateErpProposalRequest(
                    Guid.NewGuid(), "PeriodClose", "AccountingPeriod", Guid.NewGuid(), null,
                    "{\"status\":\"Closed\"}", "{\"checklist\":\"complete\"}",
                    "Close checklist passed.", 1m,
                    "{\"ledger\":\"period closed\"}", "High", 60),
                CancellationToken.None);
            Assert.True(proposal.Success);

            var approved = await service.ApproveProposalAsync(
                proposal.Id!.Value, approverId, "Authorized approval.", CancellationToken.None);
            Assert.True(approved.Success);

            var executorGate = await service.ExecuteApprovedProposalAsync(
                proposal.Id!.Value,
                preparerId,
                new ExecuteErpProposalRequest(
                    "AccountingPeriod", Guid.NewGuid(), null, null,
                    "{\"status\":\"Closed\"}"),
                CancellationToken.None);
            Assert.False(executorGate.Success);
            Assert.Contains("preparer", executorGate.Error, StringComparison.OrdinalIgnoreCase);

            var agentGate = await service.ExecuteApprovedProposalAsync(
                proposal.Id!.Value,
                principalId,
                new ExecuteErpProposalRequest(
                    "AccountingPeriod", Guid.NewGuid(), null, null,
                    "{\"status\":\"Closed\"}"),
                CancellationToken.None);
            Assert.False(agentGate.Success);
            Assert.Contains("human", agentGate.Error, StringComparison.OrdinalIgnoreCase);

            await transaction.RollbackAsync();
        }
    }
}
