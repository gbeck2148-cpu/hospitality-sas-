using EFCore.NamingConventions;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class ProcurementFoundationPostgresFactAttribute : FactAttribute
{
    public ProcurementFoundationPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("PROCUREMENT_TEST_CONNECTION_STRING")))
            Skip = "Set PROCUREMENT_TEST_CONNECTION_STRING to a disposable PostgreSQL database migrated through 167.";
    }
}

public sealed class ProcurementMigrationPostgresFactAttribute : FactAttribute
{
    public ProcurementMigrationPostgresFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING")))
            Skip = "Set PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING to a disposable database at migration 166 with migrator privileges.";
    }
}

[Collection(PostgresIntegrationCollection.Name)]
public sealed class ProcurementFoundationPostgresTests
{
    [ProcurementMigrationPostgresFact]
    public async Task AuthoritativeSubledgerMigrationIsSafeToApplyTwice()
    {
        var connectionString = Environment.GetEnvironmentVariable("PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();

        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !File.Exists(Path.Combine(directory.FullName, "db", "migrations", "174_authoritative_subledger_balances.sql")))
            directory = directory.Parent;
        Assert.NotNull(directory);

        foreach (var migrationName in new[]
                 {
                     "167_procurement_foundation.sql",
                     "168_procurement_receiving_matching.sql",
                     "169_ap_payment_runs.sql",
                     "170_accounting_posting_foundation.sql",
                     "171_control_account_reconciliations.sql",
                     "172_period_control_ledger_health.sql",
                     "173_statements_and_backfill.sql",
                     "174_authoritative_subledger_balances.sql",
                     "175_ar_invoice_first_journal_link.sql",
                     "176_bank_match_immutable_transition.sql"
                 })
        {
            var migration = await File.ReadAllTextAsync(
                Path.Combine(directory!.FullName, "db", "migrations", migrationName));
            await using var command = new NpgsqlCommand(migration, connection, transaction);
            await command.ExecuteNonQueryAsync();
        }

        var authoritativeMigration = await File.ReadAllTextAsync(
            Path.Combine(directory.FullName, "db", "migrations", "174_authoritative_subledger_balances.sql"));
        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var command = new NpgsqlCommand(authoritativeMigration, connection, transaction);
            await command.ExecuteNonQueryAsync();
        }

        await transaction.RollbackAsync();
    }

    [ProcurementMigrationPostgresFact]
    public async Task ReceivingMatchingMigrationIsSafeToApplyTwice()
    {
        var connectionString = Environment.GetEnvironmentVariable("PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();

        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !File.Exists(Path.Combine(directory.FullName, "db", "migrations", "168_procurement_receiving_matching.sql")))
            directory = directory.Parent;
        Assert.NotNull(directory);

        var foundation = await File.ReadAllTextAsync(
            Path.Combine(directory!.FullName, "db", "migrations", "167_procurement_foundation.sql"));
        var receiving = await File.ReadAllTextAsync(
            Path.Combine(directory.FullName, "db", "migrations", "168_procurement_receiving_matching.sql"));
        await using (var foundationCommand = new NpgsqlCommand(foundation, connection, transaction))
            await foundationCommand.ExecuteNonQueryAsync();
        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var receivingCommand = new NpgsqlCommand(receiving, connection, transaction);
            await receivingCommand.ExecuteNonQueryAsync();
        }

        await transaction.RollbackAsync();
    }

    [ProcurementMigrationPostgresFact]
    public async Task ApPaymentRunMigrationIsSafeToApplyTwiceAfterExistingProcurementSchema()
    {
        var connectionString = Environment.GetEnvironmentVariable("PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();

        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !File.Exists(Path.Combine(directory.FullName, "db", "migrations", "169_ap_payment_runs.sql")))
            directory = directory.Parent;
        Assert.NotNull(directory);

        foreach (var migrationName in new[]
                 {
                     "167_procurement_foundation.sql",
                     "168_procurement_receiving_matching.sql"
                 })
        {
            var migration = await File.ReadAllTextAsync(
                Path.Combine(directory!.FullName, "db", "migrations", migrationName));
            await using var command = new NpgsqlCommand(migration, connection, transaction);
            await command.ExecuteNonQueryAsync();
        }

        var paymentRunMigration = await File.ReadAllTextAsync(
            Path.Combine(directory!.FullName, "db", "migrations", "169_ap_payment_runs.sql"));
        await using (var paymentRunCommand = new NpgsqlCommand(paymentRunMigration, connection, transaction))
            await paymentRunCommand.ExecuteNonQueryAsync();

        var accountingPostingMigration = await File.ReadAllTextAsync(
            Path.Combine(directory.FullName, "db", "migrations", "170_accounting_posting_foundation.sql"));
        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var command = new NpgsqlCommand(accountingPostingMigration, connection, transaction);
            await command.ExecuteNonQueryAsync();
        }

        await transaction.RollbackAsync();
    }

    [ProcurementMigrationPostgresFact]
    public async Task FoundationMigrationIsSafeToReapply()
    {
        var connectionString = Environment.GetEnvironmentVariable("PROCUREMENT_MIGRATION_TEST_CONNECTION_STRING")!;
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();

        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !File.Exists(Path.Combine(directory.FullName, "db", "migrations", "167_procurement_foundation.sql")))
            directory = directory.Parent;
        Assert.NotNull(directory);
        var migration = await File.ReadAllTextAsync(
            Path.Combine(directory!.FullName, "db", "migrations", "167_procurement_foundation.sql"));

        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var command = new NpgsqlCommand(migration, connection, transaction);
            await command.ExecuteNonQueryAsync();
        }

        await transaction.RollbackAsync();
    }

    [ProcurementFoundationPostgresFact]
    public async Task RequisitionsAreTenantIsolatedAndRejectCrossTenantLines()
    {
        var connectionString = Environment.GetEnvironmentVariable("PROCUREMENT_TEST_CONNECTION_STRING")!;
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var venueA = Guid.NewGuid();
        var venueB = Guid.NewGuid();
        var userA = Guid.NewGuid();
        var userB = Guid.NewGuid();
        var requisitionId = Guid.NewGuid();
        var subdomainA = $"proc-a-{Guid.NewGuid():N}";
        var subdomainB = $"proc-b-{Guid.NewGuid():N}";

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using (var seed = new NpgsqlCommand("""
            INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
            VALUES
                (@tenantA, 'Procurement tenant A', @subdomainA, 'USA', 'USD', 'UTC'),
                (@tenantB, 'Procurement tenant B', @subdomainB, 'USA', 'USD', 'UTC');
            INSERT INTO venues (id, tenant_id, name, venue_type)
            VALUES
                (@venueA, @tenantA, 'Venue A', 'Restaurant'),
                (@venueB, @tenantB, 'Venue B', 'Restaurant');
            INSERT INTO user_accounts (id, tenant_id, email, password_hash, role)
            VALUES
                (@userA, @tenantA, @emailA, 'test-hash', 'Manager'),
                (@userB, @tenantB, @emailB, 'test-hash', 'Manager');
            """, connection, transaction))
        {
            seed.Parameters.AddWithValue("tenantA", tenantA);
            seed.Parameters.AddWithValue("tenantB", tenantB);
            seed.Parameters.AddWithValue("venueA", venueA);
            seed.Parameters.AddWithValue("venueB", venueB);
            seed.Parameters.AddWithValue("userA", userA);
            seed.Parameters.AddWithValue("userB", userB);
            seed.Parameters.AddWithValue("subdomainA", subdomainA);
            seed.Parameters.AddWithValue("subdomainB", subdomainB);
            seed.Parameters.AddWithValue("emailA", $"user-a-{tenantA:N}@example.test");
            seed.Parameters.AddWithValue("emailB", $"user-b-{tenantB:N}@example.test");
            await seed.ExecuteNonQueryAsync();
        }
        await using (var role = new NpgsqlCommand("SET LOCAL ROLE app_user", connection, transaction))
            await role.ExecuteNonQueryAsync();

        var contextA = new TenantContext();
        contextA.Set(tenantA, subdomainA);
        var auditContext = new RequestAuditContext();
        var interceptorA = new TenantSessionCommandInterceptor(contextA, auditContext);
        var optionsA = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(interceptorA)
            .Options;
        await using (var dbA = new AppDbContext(optionsA, contextA, interceptorA))
        {
            await dbA.Database.UseTransactionAsync(transaction);
            dbA.ProcurementRequisitions.Add(new ProcurementRequisition
            {
                Id = requisitionId,
                TenantId = tenantA,
                VenueId = venueA,
                RequestedByUserId = userA,
                CurrencyCode = "USD",
                Title = "Tenant A request",
                CreatedAt = DateTimeOffset.UtcNow,
                UpdatedAt = DateTimeOffset.UtcNow
            });
            await dbA.SaveChangesAsync();
        }

        var contextB = new TenantContext();
        contextB.Set(tenantB, subdomainB);
        var interceptorB = new TenantSessionCommandInterceptor(contextB, auditContext);
        var optionsB = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(connection)
            .UseSnakeCaseNamingConvention()
            .AddInterceptors(interceptorB)
            .Options;
        await using (var dbB = new AppDbContext(optionsB, contextB, interceptorB))
        {
            await dbB.Database.UseTransactionAsync(transaction);
            Assert.False(await dbB.ProcurementRequisitions
                .IgnoreQueryFilters()
                .AnyAsync(item => item.Id == requisitionId));

            dbB.ProcurementRequisitionLines.Add(new ProcurementRequisitionLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantB,
                RequisitionId = requisitionId,
                Description = "Cross-tenant reference",
                Quantity = 1,
                EstimatedUnitCost = 1,
                EstimatedLineTotal = 1,
                CreatedAt = DateTimeOffset.UtcNow
            });
            await Assert.ThrowsAsync<DbUpdateException>(() => dbB.SaveChangesAsync());
        }

        await transaction.RollbackAsync();
    }
}
