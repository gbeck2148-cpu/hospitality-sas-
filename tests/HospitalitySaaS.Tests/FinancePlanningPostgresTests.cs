using EFCore.NamingConventions;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FinancePlanningPostgresFactAttribute : FactAttribute
{
    public FinancePlanningPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(
                "FINANCE_PLANNING_TEST_CONNECTION_STRING")))
            Skip = "Set FINANCE_PLANNING_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 199.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class FinancePlanningPostgresTests
{
    [FinancePlanningPostgresFact]
    public async Task VenueStatementsIncludeLineAllocatedTenantWideJournals()
    {
        var connectionString = Environment.GetEnvironmentVariable(
            "FINANCE_PLANNING_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var otherVenueId = Guid.NewGuid();
        var journalId = Guid.NewGuid();
        var departmentId = Guid.NewGuid();
        var expenseAccountId = Guid.NewGuid();
        var revenueAccountId = Guid.NewGuid();
        var cashAccountId = Guid.NewGuid();
        var subdomain = $"line-scope-{tenantId:N}";
        var reportDate = new DateOnly(2025, 6, 30);

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES (@tenantId, 'Line scope test tenant', @subdomain, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES
                (@venueId, @tenantId, 'Attributed venue', 'Restaurant'),
                (@otherVenueId, @tenantId, 'Unrelated venue', 'Restaurant');
            INSERT INTO departments (id, tenant_id, venue_id, code, name)
            VALUES (@departmentId, @tenantId, @venueId, 'OPS', 'Operations');
            INSERT INTO accounting_periods (tenant_id, period_start, period_end, status)
            VALUES (@tenantId, '2025-06-01', '2025-06-30', 'Open');
            INSERT INTO chart_of_accounts
                (id, tenant_id, code, name, account_type, normal_balance)
            VALUES
                (@expenseAccountId, @tenantId, 'EXP-LINE', 'Line expense', 'Expense', 'Debit'),
                (@revenueAccountId, @tenantId, 'REV-LINE', 'Line revenue', 'Revenue', 'Credit'),
                (@cashAccountId, @tenantId, 'CASH-LINE', 'Line cash', 'Asset', 'Debit');
            INSERT INTO journal_entries
                (id, tenant_id, journal_date, source_type, description, status, posted_at)
            VALUES (@journalId, @tenantId, @reportDate, 'manual', 'Venue allocation test', 'Draft', NULL);
            INSERT INTO journal_lines
                (id, tenant_id, journal_entry_id, account_id, debit, credit, venue_id, department_id, memo)
            VALUES
                (gen_random_uuid(), @tenantId, @journalId, @expenseAccountId, 40, 0, @venueId, @departmentId, 'Expense'),
                (gen_random_uuid(), @tenantId, @journalId, @revenueAccountId, 0, 100, @venueId, NULL, 'Revenue'),
                (gen_random_uuid(), @tenantId, @journalId, @cashAccountId, 60, 0, @venueId, NULL, 'Cash');
            UPDATE journal_entries SET status = 'Posted', posted_at = NOW()
            WHERE id = @journalId AND tenant_id = @tenantId;
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantId", tenantId);
            seed.Parameters.AddWithValue("venueId", venueId);
            seed.Parameters.AddWithValue("otherVenueId", otherVenueId);
            seed.Parameters.AddWithValue("journalId", journalId);
            seed.Parameters.AddWithValue("departmentId", departmentId);
            seed.Parameters.AddWithValue("expenseAccountId", expenseAccountId);
            seed.Parameters.AddWithValue("revenueAccountId", revenueAccountId);
            seed.Parameters.AddWithValue("cashAccountId", cashAccountId);
            seed.Parameters.AddWithValue("subdomain", subdomain);
            seed.Parameters.AddWithValue("reportDate", reportDate);
            await seed.ExecuteNonQueryAsync();
        }

        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();

        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, subdomain);
        var auditContext = new RequestAuditContext();
        var interceptor = new TenantSessionCommandInterceptor(tenantContext, auditContext);
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(interceptor)
            .Options;

        await using (var db = new AppDbContext(options, tenantContext, interceptor))
        {
            await db.Database.UseTransactionAsync(transaction);
            var service = new FinanceStatementService(db);
            var attributed = await service.GetIncomeStatementAsync(
                reportDate, reportDate, venueId, null, null, CancellationToken.None);
            var unrelated = await service.GetIncomeStatementAsync(
                reportDate, reportDate, otherVenueId, null, null, CancellationToken.None);
            var consolidated = await service.GetIncomeStatementAsync(
                reportDate, reportDate, null, null, null, CancellationToken.None);
            var allocatedLine = await db.JournalLines.AsNoTracking()
                .Where(line => line.AccountId == expenseAccountId)
                .Select(line => new { line.VenueId, line.DepartmentId })
                .SingleAsync();

            Assert.Equal(venueId, allocatedLine.VenueId);
            Assert.Equal(departmentId, allocatedLine.DepartmentId);
            Assert.Equal(100m, attributed.Revenue);
            Assert.Equal(40m, attributed.Expenses);
            Assert.Equal(60m, attributed.NetIncome);
            Assert.Equal(0m, unrelated.Revenue);
            Assert.Equal(0m, unrelated.Expenses);
            Assert.Equal(consolidated.Revenue, attributed.Revenue);
            Assert.Equal(consolidated.Expenses, attributed.Expenses);
        }

        await transaction.RollbackAsync();
    }

    [FinancePlanningPostgresFact]
    public async Task BudgetApprovalLocksVersionAndScopesVenueAccess()
    {
        var connectionString = Environment.GetEnvironmentVariable(
            "FINANCE_PLANNING_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var foreignTenantId = Guid.NewGuid();
        var venueId = Guid.NewGuid();
        var otherVenueId = Guid.NewGuid();
        var foreignVenueId = Guid.NewGuid();
        var creatorId = Guid.NewGuid();
        var approverId = Guid.NewGuid();
        var foreignUserId = Guid.NewGuid();
        var accountId = Guid.NewGuid();
        var foreignBudgetId = Guid.NewGuid();
        var subdomain = $"planning-{tenantId:N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES
                (@tenantId, 'Planning test tenant', @subdomain, 'USA', 'USD', 'UTC'),
                (@foreignTenantId, 'Foreign planning tenant', @foreignSubdomain, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES
                (@venueId, @tenantId, 'Planning venue', 'Restaurant'),
                (@otherVenueId, @tenantId, 'Other venue', 'Restaurant'),
                (@foreignVenueId, @foreignTenantId, 'Foreign venue', 'Restaurant');
            INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
            VALUES
                (@creatorId, @tenantId, @creatorEmail, 'test-hash', 'Owner'),
                (@approverId, @tenantId, @approverEmail, 'test-hash', 'Owner'),
                (@foreignUserId, @foreignTenantId, @foreignEmail, 'test-hash', 'Owner');
            INSERT INTO chart_of_accounts
                (id, tenant_id, venue_id, code, name, account_type, normal_balance)
            VALUES (@accountId, @tenantId, @venueId, 'EXP-PLAN', 'Planning expense', 'Expense', 'Debit');
            INSERT INTO finance_budget_versions
                (id, tenant_id, venue_id, fiscal_year, version_number, name, drivers_json, created_by_user_id)
            VALUES (@foreignBudgetId, @foreignTenantId, @foreignVenueId, 2025, 1, 'Foreign budget', '{}'::jsonb, @foreignUserId);
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantId", tenantId);
            seed.Parameters.AddWithValue("foreignTenantId", foreignTenantId);
            seed.Parameters.AddWithValue("venueId", venueId);
            seed.Parameters.AddWithValue("otherVenueId", otherVenueId);
            seed.Parameters.AddWithValue("foreignVenueId", foreignVenueId);
            seed.Parameters.AddWithValue("creatorId", creatorId);
            seed.Parameters.AddWithValue("approverId", approverId);
            seed.Parameters.AddWithValue("foreignUserId", foreignUserId);
            seed.Parameters.AddWithValue("accountId", accountId);
            seed.Parameters.AddWithValue("foreignBudgetId", foreignBudgetId);
            seed.Parameters.AddWithValue("subdomain", subdomain);
            seed.Parameters.AddWithValue("foreignSubdomain", $"planning-foreign-{foreignTenantId:N}");
            seed.Parameters.AddWithValue("creatorEmail", $"creator-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("approverEmail", $"approver-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("foreignEmail", $"owner-{foreignTenantId:N}@example.test");
            await seed.ExecuteNonQueryAsync();
        }

        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();

        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, subdomain);
        var auditContext = new RequestAuditContext();
        var interceptor = new TenantSessionCommandInterceptor(tenantContext, auditContext);
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(interceptor)
            .Options;

        await using (var db = new AppDbContext(options, tenantContext, interceptor))
        {
            await db.Database.UseTransactionAsync(transaction);
            var readiness = new FinanceDataReadinessService(
                db,
                tenantContext,
                new LedgerHealthService(db, tenantContext),
                new ControlSubledgerBalanceService(db, tenantContext),
                new ApSubledgerService(db, tenantContext));
            var service = new FinancePlanningService(
                db, tenantContext, readiness, new FinanceStatementService(db));

            var created = await service.CreateBudgetAsync(
                new CreateFinanceBudgetRequest(venueId, 2025, "FY25 plan", null, "{}"),
                creatorId,
                CancellationToken.None);
            Assert.True(created.Success, created.Error);
            var budgetId = created.Value!.Id;

            var line = await service.SaveBudgetLineAsync(
                budgetId,
                new FinanceBudgetLineRequest(
                    new DateOnly(2025, 1, 1), accountId, null, 1200m, "Manual", null, null),
                creatorId,
                CancellationToken.None);
            Assert.True(line.Success, line.Error);

            var submitted = await service.SubmitBudgetAsync(
                budgetId, creatorId, "Ready for review", CancellationToken.None);
            Assert.True(submitted.Success, submitted.Error);
            var selfApproval = await service.DecideBudgetAsync(
                budgetId, creatorId, true, "Self approval attempt", CancellationToken.None);
            Assert.False(selfApproval.Success);
            Assert.Contains("requester", selfApproval.Error, StringComparison.OrdinalIgnoreCase);

            var approved = await service.DecideBudgetAsync(
                budgetId, approverId, true, "Reviewed and approved", CancellationToken.None);
            Assert.True(approved.Success, approved.Error);

            var scenario = await service.CreateScenarioAsync(
                new CreateFinanceScenarioRequest(
                    budgetId, "Wage sensitivity", 0m, 0m, 10m, 0m,
                    [accountId], []),
                approverId,
                CancellationToken.None);
            Assert.True(scenario.Success, scenario.Error);
            Assert.Equal(1320m, scenario.Value!.ScenarioTotal);
            Assert.Equal(120m, scenario.Value.Change);

            var locked = await service.LockBudgetAsync(budgetId, approverId, CancellationToken.None);
            Assert.True(locked.Success, locked.Error);

            var copied = await service.CreateBudgetAsync(
                new CreateFinanceBudgetRequest(venueId, 2025, "FY25 revision", budgetId, "{}"),
                creatorId,
                CancellationToken.None);
            Assert.True(copied.Success, copied.Error);
            var copiedBudget = copied.Value!;
            Assert.Equal(1, await db.FinanceBudgetLines.AsNoTracking()
                .CountAsync(item => item.BudgetVersionId == copiedBudget.Id));

            var csv = "periodStart,accountId,departmentId,amount,driverType,driverInputsJson,commentary\r\n" +
                $"2025-01-01,{accountId:D},,1300,Manual,{{}},Imported";
            var imported = await service.ImportBudgetCsvAsync(
                copiedBudget.Id, csv, creatorId, CancellationToken.None);
            Assert.True(imported.Success, imported.Error);
            Assert.Equal(1, imported.Value);
            var exported = await service.ExportBudgetCsvAsync(copiedBudget.Id, CancellationToken.None);
            Assert.True(exported.Success, exported.Error);
            var exportedCsv = exported.Value!;
            Assert.Contains("2025-01-01", exportedCsv);
            Assert.Contains("1300", exportedCsv);

            var lockedLine = await service.SaveBudgetLineAsync(
                budgetId,
                new FinanceBudgetLineRequest(
                    new DateOnly(2025, 1, 1), accountId, null, 1500m, "Manual", null, null),
                creatorId,
                CancellationToken.None);
            Assert.False(lockedLine.Success);
            Assert.Contains("Draft", lockedLine.Error, StringComparison.OrdinalIgnoreCase);

            Assert.Empty(await service.ListBudgetsAsync(2025, otherVenueId, CancellationToken.None));
            var foreignBudget = await service.GetBudgetVarianceAsync(foreignBudgetId, CancellationToken.None);
            Assert.False(foreignBudget.Success);
            Assert.True(foreignBudget.NotFound);
        }

        await transaction.RollbackAsync();
    }
}
