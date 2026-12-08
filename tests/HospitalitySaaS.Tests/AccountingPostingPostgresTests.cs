using EFCore.NamingConventions;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class AccountingPostingPostgresFactAttribute : FactAttribute
{
    public AccountingPostingPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("ACCOUNTING_POSTING_TEST_CONNECTION_STRING")))
            Skip = "Set ACCOUNTING_POSTING_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 170.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class AccountingPostingPostgresTests
{
    [AccountingPostingPostgresFact]
    public async Task PostingIsIdempotentRecoverableAndTenantScoped()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACCOUNTING_POSTING_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var actorId = Guid.NewGuid();
        var debitAccountId = Guid.NewGuid();
        var creditAccountId = Guid.NewGuid();
        var subdomain = $"posting-{tenantId:N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES (@tenantId, 'Posting test tenant', @subdomain, 'USA', 'USD', 'UTC');
            INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
            VALUES (@actorId, @tenantId, @email, 'test-hash', 'Manager');
            INSERT INTO chart_of_accounts (id, tenant_id, code, name, account_type, normal_balance)
            VALUES
                (@debitAccountId, @tenantId, 'TEST-EXP', 'Test expense', 'Expense', 'Debit'),
                (@creditAccountId, @tenantId, 'TEST-LIAB', 'Test liability', 'Liability', 'Credit');
            INSERT INTO accounting_periods (id, tenant_id, period_start, period_end, status)
            VALUES (@periodId, @tenantId, DATE '2020-01-01', DATE '2099-12-31', 'Open');
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantId", tenantId);
            seed.Parameters.AddWithValue("actorId", actorId);
            seed.Parameters.AddWithValue("debitAccountId", debitAccountId);
            seed.Parameters.AddWithValue("creditAccountId", creditAccountId);
            seed.Parameters.AddWithValue("subdomain", subdomain);
            seed.Parameters.AddWithValue("email", $"posting-{tenantId:N}@example.test");
            seed.Parameters.AddWithValue("periodId", Guid.NewGuid());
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
            var rules = new AccountingPostingRuleService(db, tenantContext);
            var finance = new FinanceService(db, tenantContext);
            var ruleLines = new[]
            {
                new AccountingPostingRuleLineRequest(debitAccountId, "Debit", 100m, 0),
                new AccountingPostingRuleLineRequest(creditAccountId, "Credit", 100m, 0)
            };

            var firstSourceId = Guid.NewGuid();
            var firstKey = Guid.NewGuid();
            Assert.True((await rules.CreateAsync(
                new SaveAccountingPostingRuleRequest("invoice.approved", null, null, null, ruleLines),
                actorId,
                CancellationToken.None)).Success);
            var firstRequest = new AccountingPostingEventRequest(
                firstKey, "invoice.approved", "supplier_invoice", firstSourceId,
                DateOnly.FromDateTime(DateTime.UtcNow.Date), null, "USD", 125m);
            var first = await finance.PostEventAsync(firstRequest, CancellationToken.None);
            var duplicate = await finance.PostEventAsync(firstRequest, CancellationToken.None);

            Assert.True(first.Success, first.Error);
            Assert.True(duplicate.Success, duplicate.Error);
            Assert.True(duplicate.AlreadyApplied);
            Assert.Equal(1, await db.JournalEntries.CountAsync(entry => entry.IdempotencyKey == firstKey));
            Assert.Equal(1, await db.AccountingSourceJournalLinks.CountAsync(link => link.SourceId == firstSourceId));

            var recoverableSourceId = Guid.NewGuid();
            var recoverableKey = Guid.NewGuid();
            var recoverableRequest = new AccountingPostingEventRequest(
                recoverableKey, "stock.received", "goods_receipt", recoverableSourceId,
                DateOnly.FromDateTime(DateTime.UtcNow.Date), null, "USD", 42m);
            var failed = await finance.PostEventAsync(recoverableRequest, CancellationToken.None);
            Assert.False(failed.Success);

            var storedRequest = await db.AccountingPostingRequests
                .SingleAsync(row => row.IdempotencyKey == recoverableKey);
            Assert.Equal("Failed", storedRequest.Status);
            storedRequest.NextAttemptAt = DateTimeOffset.UtcNow.AddMinutes(-1);
            await db.SaveChangesAsync();

            Assert.True((await rules.CreateAsync(
                new SaveAccountingPostingRuleRequest("stock.received", null, null, null, ruleLines),
                actorId,
                CancellationToken.None)).Success);
            Assert.Equal(1, await finance.RecoverPendingEventsAsync(CancellationToken.None));
            Assert.Equal("Posted", (await db.AccountingPostingRequests
                .SingleAsync(row => row.IdempotencyKey == recoverableKey)).Status);
        }

        var foreignTenantContext = new TenantContext();
        foreignTenantContext.Set(Guid.NewGuid(), "foreign-accounting-tenant");
        var foreignInterceptor = new TenantSessionCommandInterceptor(foreignTenantContext, auditContext);
        var foreignOptions = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(foreignInterceptor)
            .Options;
        await using (var foreignDb = new AppDbContext(foreignOptions, foreignTenantContext, foreignInterceptor))
        {
            await foreignDb.Database.UseTransactionAsync(transaction);
            Assert.Empty(await foreignDb.AccountingPostingRequests.ToListAsync());
            Assert.Empty(await foreignDb.AccountingPostingRules.ToListAsync());
        }

        await transaction.RollbackAsync();
    }
}
