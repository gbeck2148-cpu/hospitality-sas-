using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class MultiVenueMigrationPostgresTests
{
    [Fact]
    public async Task ScopedRoleAndAuditMigrationsAreIdempotentAndEnableTenantIsolation()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING");
        Assert.False(string.IsNullOrWhiteSpace(connectionString),
            "INVENTORY_TEST_CONNECTION_STRING must reference a migrated PostgreSQL test database.");

        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !File.Exists(Path.Combine(directory.FullName, "db", "migrations", "189_scoped_role_legacy_marker.sql")))
            directory = directory.Parent;
        Assert.NotNull(directory);

        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();

        var legacyMarker = await File.ReadAllTextAsync(
            Path.Combine(directory!.FullName, "db", "migrations", "189_scoped_role_legacy_marker.sql"));
        var auditTriggers = await File.ReadAllTextAsync(
            Path.Combine(directory.FullName, "db", "migrations", "191_multi_venue_audit_triggers.sql"));
        var multiVenueSchema = await File.ReadAllTextAsync(
            Path.Combine(directory.FullName, "db", "migrations", "196_multi_venue_catalog_approvals_reporting.sql"));
        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var markerCommand = new NpgsqlCommand(legacyMarker, connection, transaction);
            await markerCommand.ExecuteNonQueryAsync();
            await using var auditCommand = new NpgsqlCommand(auditTriggers, connection, transaction);
            await auditCommand.ExecuteNonQueryAsync();
            await using var schemaCommand = new NpgsqlCommand(multiVenueSchema, connection, transaction);
            await schemaCommand.ExecuteNonQueryAsync();
        }

        await using (var verify = new NpgsqlCommand("""
            SELECT
                EXISTS (
                    SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'public'
                      AND table_name = 'tenant_scoped_role_assignments'
                      AND column_name = 'is_legacy'
                ),
                (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.tenant_scoped_role_assignments'::regclass),
                (SELECT COUNT(*) = 11 FROM pg_trigger
                 WHERE NOT tgisinternal AND tgname = 'trg_audit_multi_venue'),
                (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.group_catalog_items'::regclass),
                (SELECT COUNT(*) = 8 FROM kpi_definitions)
            """, connection, transaction))
        await using (var reader = await verify.ExecuteReaderAsync())
        {
            Assert.True(await reader.ReadAsync());
            Assert.True(reader.GetBoolean(0));
            Assert.True(reader.GetBoolean(1));
            Assert.True(reader.GetBoolean(2));
            Assert.True(reader.GetBoolean(3));
            Assert.True(reader.GetBoolean(4));
        }

        await transaction.RollbackAsync();
    }
}
