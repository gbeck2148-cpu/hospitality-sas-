using EFCore.NamingConventions;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FinanceReadinessPostgresFactAttribute : FactAttribute
{
    public FinanceReadinessPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(
                "FINANCE_READINESS_TEST_CONNECTION_STRING")))
            Skip = "Set FINANCE_READINESS_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 194.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class FinanceDataReadinessPostgresTests
{
    [FinanceReadinessPostgresFact]
    public async Task ReadinessHistoryIsTenantAndVenueScoped()
    {
        var connectionString = Environment.GetEnvironmentVariable(
            "FINANCE_READINESS_TEST_CONNECTION_STRING")!;
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var venueA = Guid.NewGuid();
        var venueB = Guid.NewGuid();
        var periodA = Guid.NewGuid();
        var periodB = Guid.NewGuid();
        var userA = Guid.NewGuid();
        var userB = Guid.NewGuid();
        var subdomainA = $"readiness-a-{tenantA:N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES
                (@tenantA, 'Readiness tenant A', @subdomainA, 'USA', 'USD', 'UTC'),
                (@tenantB, 'Readiness tenant B', @subdomainB, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES
                (@venueA, @tenantA, 'Readiness venue A', 'Restaurant'),
                (@venueB, @tenantB, 'Readiness venue B', 'Restaurant');
            INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
            VALUES
                (@userA, @tenantA, @emailA, 'test-hash', 'Manager'),
                (@userB, @tenantB, @emailB, 'test-hash', 'Manager');
            INSERT INTO accounting_periods (id, tenant_id, venue_id, period_start, period_end, status)
            VALUES
                (@periodA, @tenantA, @venueA, DATE '2025-01-01', DATE '2025-01-31', 'Closed'),
                (@periodB, @tenantB, @venueB, DATE '2025-01-01', DATE '2025-01-31', 'Closed');
            INSERT INTO finance_data_readiness_assessments
                (id, tenant_id, period_id, venue_id, status, evaluated_at,
                 evaluated_by_user_id, evidence_fingerprint)
            VALUES
                (@assessmentA, @tenantA, @periodA, @venueA, 'Trusted', NOW(), @userA, 'fingerprint-a'),
                (@assessmentB, @tenantB, @periodB, @venueB, 'Trusted', NOW(), @userB, 'fingerprint-b');
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantA", tenantA);
            seed.Parameters.AddWithValue("tenantB", tenantB);
            seed.Parameters.AddWithValue("venueA", venueA);
            seed.Parameters.AddWithValue("venueB", venueB);
            seed.Parameters.AddWithValue("periodA", periodA);
            seed.Parameters.AddWithValue("periodB", periodB);
            seed.Parameters.AddWithValue("userA", userA);
            seed.Parameters.AddWithValue("userB", userB);
            seed.Parameters.AddWithValue("subdomainA", subdomainA);
            seed.Parameters.AddWithValue("subdomainB", $"readiness-b-{tenantB:N}");
            seed.Parameters.AddWithValue("emailA", $"readiness-a-{tenantA:N}@example.test");
            seed.Parameters.AddWithValue("emailB", $"readiness-b-{tenantB:N}@example.test");
            seed.Parameters.AddWithValue("assessmentA", Guid.NewGuid());
            seed.Parameters.AddWithValue("assessmentB", Guid.NewGuid());
            await seed.ExecuteNonQueryAsync();
        }

        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();

        var tenantContext = new TenantContext();
        tenantContext.Set(tenantA, subdomainA);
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
            var service = new FinanceDataReadinessService(
                db,
                tenantContext,
                new LedgerHealthService(db, tenantContext),
                new ControlSubledgerBalanceService(db, tenantContext),
                new ApSubledgerService(db, tenantContext));

            var scopedHistory = await service.GetHistoryAsync(periodA, venueA, CancellationToken.None);
            var wrongVenueHistory = await service.GetHistoryAsync(periodA, null, CancellationToken.None);
            var foreignTenantHistory = await service.GetHistoryAsync(periodB, venueB, CancellationToken.None);
            var staleLatest = await service.GetLatestAsync(periodA, venueA, CancellationToken.None);

            Assert.Single(scopedHistory);
            Assert.True(scopedHistory[0].IsStale);
            Assert.Equal("Provisional", scopedHistory[0].Status);
            Assert.Empty(wrongVenueHistory);
            Assert.Empty(foreignTenantHistory);
            Assert.NotNull(staleLatest);
            Assert.True(staleLatest.IsStale);
            Assert.Equal("Provisional", staleLatest.Status);
        }

        await transaction.RollbackAsync();
    }
}
