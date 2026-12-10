using EFCore.NamingConventions;
using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Application.Tourism;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Payments;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class TourismPackageAccessPostgresTests
{
    [InventoryPostgresFact]
    public async Task TourismPackageEntitlementEnablesTourismUnlessExplicitlyDisabled()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantId = Guid.NewGuid();
        var planId = Guid.NewGuid();
        var subdomain = $"tourism-package-{Guid.NewGuid():N}";

        try
        {
            await using (var connection = new NpgsqlConnection(connectionString))
            {
                await connection.OpenAsync();
                await using var seed = new NpgsqlCommand("""
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES (@tenantId, 'Tourism package test', @subdomain, 'GHA', 'GHS', 'UTC');
                    INSERT INTO platform_subscription_plans
                        (id, plan_key, display_name, monthly_price, currency)
                    VALUES (@planId, @planKey, 'Tourism test package', 1, 'GHS');
                    INSERT INTO tenant_subscriptions
                        (id, tenant_id, plan_id, status, amount, currency, current_period_start, current_period_end, last_payment_at)
                    VALUES (@subscriptionId, @tenantId, @planId, 'active', 1, 'GHS', NOW() - INTERVAL '1 day', NOW() + INTERVAL '1 day', NOW());
                    INSERT INTO platform_plan_module_entitlements (plan_id, module_id, entitlement_source)
                    SELECT @planId, id, 'bundle_default'
                    FROM platform_modules
                    WHERE module_key = 'tourism_erp';
                    """, connection);
                seed.Parameters.AddWithValue("tenantId", tenantId);
                seed.Parameters.AddWithValue("subdomain", subdomain);
                seed.Parameters.AddWithValue("planId", planId);
                seed.Parameters.AddWithValue("planKey", $"tourism-test-{tenantId:N}");
                seed.Parameters.AddWithValue("subscriptionId", Guid.NewGuid());
                await seed.ExecuteNonQueryAsync();

                await using var packageQuery = new NpgsqlCommand("""
                    SELECT bundle_module.included_by_default
                    FROM platform_bundles bundle
                    JOIN platform_bundle_modules bundle_module ON bundle_module.bundle_id = bundle.id
                    JOIN platform_modules module ON module.id = bundle_module.module_id
                    WHERE bundle.bundle_key = 'tourism'
                      AND module.module_key = 'tourism_erp';
                    """, connection);
                Assert.True((bool?)await packageQuery.ExecuteScalarAsync());
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantId, subdomain);
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(connectionString)
                .UseSnakeCaseNamingConvention()
                .Options;

            await using var db = new AppDbContext(options, tenantContext);
            using var cache = new MemoryCache(new MemoryCacheOptions());
            var billing = new PlatformModuleBillingService(
                db,
                cache,
                NullLogger<PlatformModuleBillingService>.Instance);
            var access = new TourismAccessService(db, billing);

            Assert.True(await access.IsEnabledAsync(tenantId, CancellationToken.None));

            await using (var flagConnection = new NpgsqlConnection(connectionString))
            {
                await flagConnection.OpenAsync();
                await using var disableFlag = new NpgsqlCommand("""
                    INSERT INTO tenant_feature_flags (tenant_id, feature_key, enabled)
                    VALUES (@tenantId, 'tourism_erp', FALSE);
                    """, flagConnection);
                disableFlag.Parameters.AddWithValue("tenantId", tenantId);
                await disableFlag.ExecuteNonQueryAsync();
            }

            Assert.False(await access.IsEnabledAsync(tenantId, CancellationToken.None));
        }
        finally
        {
            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var cleanup = new NpgsqlCommand("""
                DELETE FROM tenants WHERE id = @tenantId;
                DELETE FROM platform_plan_module_entitlements WHERE plan_id = @planId;
                DELETE FROM platform_subscription_plans WHERE id = @planId;
                """, cleanupConnection);
            cleanup.Parameters.AddWithValue("tenantId", tenantId);
            cleanup.Parameters.AddWithValue("planId", planId);
            await cleanup.ExecuteNonQueryAsync();
        }
    }

    [InventoryPostgresFact]
    public async Task TourismCheckoutResolvesCollectionGatewaysFromEachTenantConfiguration()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING")!;
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();

        try
        {
            await using (var connection = new NpgsqlConnection(connectionString))
            {
                await connection.OpenAsync();
                await using var seed = new NpgsqlCommand("""
                    INSERT INTO tenants (id, name, subdomain, country_code, currency_code, timezone)
                    VALUES
                        (@tenantA, 'Gateway tenant A', @subdomainA, 'GHA', 'GHS', 'UTC'),
                        (@tenantB, 'Gateway tenant B', @subdomainB, 'GHA', 'GHS', 'UTC');
                    INSERT INTO tenant_payment_gateway_configs
                        (id, tenant_id, provider, configuration_purpose, service_label, api_username, api_password, x_auth, is_active)
                    VALUES
                        (@configA, @tenantA, 'Paystack', 'collection', '', NULL, 'test-only', NULL, TRUE),
                        (@configB, @tenantB, 'Hubtel', 'collection', '', 'test-only', 'test-only', 'test-only', TRUE);
                    """, connection);
                seed.Parameters.AddWithValue("tenantA", tenantA);
                seed.Parameters.AddWithValue("tenantB", tenantB);
                seed.Parameters.AddWithValue("subdomainA", $"gateway-a-{tenantA:N}");
                seed.Parameters.AddWithValue("subdomainB", $"gateway-b-{tenantB:N}");
                seed.Parameters.AddWithValue("configA", Guid.NewGuid());
                seed.Parameters.AddWithValue("configB", Guid.NewGuid());
                await seed.ExecuteNonQueryAsync();
            }

            var tenantContext = new TenantContext();
            tenantContext.Set(tenantA, $"gateway-a-{tenantA:N}");
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseNpgsql(connectionString)
                .UseSnakeCaseNamingConvention()
                .Options;

            await using var db = new AppDbContext(options, tenantContext);
            var gatewayFactory = new PaymentGatewayFactory(
                db,
                new TestHttpClientFactory(),
                NullLoggerFactory.Instance);

            Assert.IsType<PaystackPaymentGateway>(
                await gatewayFactory.GetGatewayAsync(tenantA, CancellationToken.None));
            Assert.IsType<HubtelPaymentGateway>(
                await gatewayFactory.GetGatewayAsync(tenantB, CancellationToken.None));
            Assert.IsType<UnconfiguredPaymentGateway>(
                await gatewayFactory.GetGatewayAsync(Guid.NewGuid(), CancellationToken.None));
        }
        finally
        {
            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var cleanup = new NpgsqlCommand(
                "DELETE FROM tenants WHERE id IN (@tenantA, @tenantB);",
                cleanupConnection);
            cleanup.Parameters.AddWithValue("tenantA", tenantA);
            cleanup.Parameters.AddWithValue("tenantB", tenantB);
            await cleanup.ExecuteNonQueryAsync();
        }
    }

    private sealed class TestHttpClientFactory : IHttpClientFactory
    {
        public HttpClient CreateClient(string name) => new();
    }
}
