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
            Skip = "Set ACCOUNTING_POSTING_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 179.";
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
        var periodId = Guid.NewGuid();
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
            seed.Parameters.AddWithValue("periodId", periodId);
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

            var typedSourceId = Guid.NewGuid();
            var typedKey = Guid.NewGuid();
            var typedDraftRequest = new CreateJournalDraftRequest(
                typedKey,
                DateOnly.FromDateTime(DateTime.UtcNow.Date),
                null,
                "Typed journal outbox regression test",
                [
                    new JournalLineRequest(debitAccountId, 17m, 0m, null),
                    new JournalLineRequest(creditAccountId, 0m, 17m, null)
                ],
                typedSourceId,
                "supplier_invoice");
            var typedDraft = await finance.CreateJournalDraftAsync(typedDraftRequest, CancellationToken.None);
            var repeatedTypedDraft = await finance.CreateJournalDraftAsync(
                typedDraftRequest, CancellationToken.None);
            Assert.True(typedDraft.Success, typedDraft.Error);
            Assert.True(repeatedTypedDraft.Success, repeatedTypedDraft.Error);
            Assert.Equal(typedDraft.Id, repeatedTypedDraft.Id);
            var typedRequest = await db.AccountingPostingRequests.SingleAsync(
                row => row.IdempotencyKey == typedKey);
            Assert.Equal("Journal", typedRequest.RequestKind);
            Assert.Equal("Pending", typedRequest.Status);

            var period = await db.AccountingPeriods.SingleAsync(item => item.Id == periodId);
            period.Status = "Closed";
            await db.SaveChangesAsync();
            var blockedPost = await finance.PostJournalAsync(typedDraft.Id!.Value, CancellationToken.None);
            Assert.False(blockedPost.Success);
            Assert.Equal("Failed", typedRequest.Status);
            Assert.Contains("open accounting period", typedRequest.LastError);

            period.Status = "Open";
            typedRequest.NextAttemptAt = DateTimeOffset.UtcNow.AddMinutes(-1);
            await db.SaveChangesAsync();
            Assert.Equal(1, await finance.RecoverPendingEventsAsync(CancellationToken.None));
            Assert.Equal("Posted", typedRequest.Status);
            Assert.NotNull(typedRequest.JournalEntryId);
            Assert.Equal(1, await db.JournalEntries.CountAsync(
                entry => entry.IdempotencyKey == typedKey));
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

    [AccountingPostingPostgresFact]
    public async Task LedgerHealthPersistsSupportedFindingsAndDetectsMissingPostings()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACCOUNTING_POSTING_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var debitAccountId = Guid.NewGuid();
        var creditAccountId = Guid.NewGuid();
        var subdomain = $"health-{tenantId:N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES (@tenantId, 'Ledger health test tenant', @subdomain, 'USA', 'USD', 'UTC');
            INSERT INTO chart_of_accounts (id, tenant_id, code, name, account_type, normal_balance)
            VALUES
                (@debitAccountId, @tenantId, 'HEALTH-EXP', 'Health test expense', 'Expense', 'Debit'),
                (@creditAccountId, @tenantId, 'HEALTH-LIAB', 'Health test liability', 'Liability', 'Credit');
            INSERT INTO accounting_periods (id, tenant_id, period_start, period_end, status)
            VALUES (@periodId, @tenantId, DATE '2020-01-01', DATE '2099-12-31', 'Open');
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantId", tenantId);
            seed.Parameters.AddWithValue("debitAccountId", debitAccountId);
            seed.Parameters.AddWithValue("creditAccountId", creditAccountId);
            seed.Parameters.AddWithValue("subdomain", subdomain);
            seed.Parameters.AddWithValue("periodId", Guid.NewGuid());
            await seed.ExecuteNonQueryAsync();
        }
        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();

        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, subdomain);
        var interceptor = new TenantSessionCommandInterceptor(tenantContext, new RequestAuditContext());
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(interceptor)
            .Options;

        await using (var db = new AppDbContext(options, tenantContext, interceptor))
        {
            await db.Database.UseTransactionAsync(transaction);
            var finance = new FinanceService(db, tenantContext);
            var health = new LedgerHealthService(db, tenantContext);
            var cleanRun = await health.RunAsync(null, CancellationToken.None);
            Assert.Equal("Healthy", cleanRun.Status);
            Assert.Empty(cleanRun.Findings);
            Assert.NotNull(await db.LedgerHealthRuns.SingleOrDefaultAsync(run => run.Id == cleanRun.Id));

            async Task PostSourceJournalAsync(string sourceType, Guid sourceId)
            {
                var draft = await finance.CreateJournalDraftAsync(
                    new CreateJournalDraftRequest(
                        Guid.NewGuid(),
                        DateOnly.FromDateTime(DateTime.UtcNow),
                        null,
                        "Ledger-health regression test",
                        [
                            new JournalLineRequest(debitAccountId, 10m, 0m, null),
                            new JournalLineRequest(creditAccountId, 0m, 10m, null)
                        ],
                        sourceId,
                        sourceType),
                    CancellationToken.None);
                Assert.True(draft.Success, draft.Error);
                var posted = await finance.PostJournalAsync(draft.Id!.Value, CancellationToken.None);
                Assert.True(posted.Success, posted.Error);
            }

            await PostSourceJournalAsync("unregistered_source", Guid.NewGuid());
            await PostSourceJournalAsync("order_payment", Guid.NewGuid());
            var payrollRunId = Guid.NewGuid();
            var payrollDate = new DateOnly(2050, 1, 1);
            db.PayrollRuns.Add(new HospitalitySaaS.Domain.Entities.PayrollRun
            {
                Id = payrollRunId,
                TenantId = tenantId,
                PeriodStart = payrollDate,
                PeriodEnd = payrollDate.AddDays(13),
                CurrencyCode = "USD",
                BaseCurrencyCode = "USD",
                Status = HospitalitySaaS.Domain.Entities.PayrollRunStatus.Finalized,
                CreatedAt = DateTimeOffset.UtcNow,
                FinalizedAt = DateTimeOffset.UtcNow,
                AccrualFxRate = 1m,
                Version = 1
            });
            await db.SaveChangesAsync();

            var findingsRun = await health.RunAsync(null, CancellationToken.None);
            Assert.True(findingsRun.Status == "Findings", findingsRun.FailureReason);
            Assert.Contains(findingsRun.Findings, finding => finding.Category == "UnverifiableSource");
            Assert.Contains(findingsRun.Findings, finding => finding.Category == "OrphanSource");
            Assert.Contains(findingsRun.Findings, finding =>
                finding.Category == "MissingPosting" && finding.SourceId == payrollRunId);
            Assert.Equal(findingsRun.FindingCount, await db.LedgerHealthFindings
                .CountAsync(finding => finding.RunId == findingsRun.Id));

            var failedRun = await health.RecordFailedRunAsync("Simulated background failure.", CancellationToken.None);
            Assert.Equal("Failed", failedRun.Status);
            Assert.Equal("Simulated background failure.", failedRun.FailureReason);
            Assert.Equal("Failed", (await health.GetLatestAsync(CancellationToken.None))?.Status);
        }

        await transaction.RollbackAsync();
    }
}
