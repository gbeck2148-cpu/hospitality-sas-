using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.BackgroundServices;

public sealed class LedgerHealthBackgroundService : BackgroundService
{
    private static readonly TimeSpan PollInterval = TimeSpan.FromHours(24);
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<LedgerHealthBackgroundService> _logger;

    public LedgerHealthBackgroundService(
        IServiceScopeFactory scopeFactory,
        ILogger<LedgerHealthBackgroundService> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await RunTenantBatchAsync(stoppingToken);
            }
            catch (Exception exception)
            {
                _logger.LogError(exception, "Ledger health batch failed.");
            }
            await Task.Delay(PollInterval, stoppingToken);
        }
    }

    private async Task RunTenantBatchAsync(CancellationToken ct)
    {
        using (var workerScope = _scopeFactory.CreateScope())
        {
            var workerDb = workerScope.ServiceProvider.GetRequiredService<OutboxDbContext>();
            var lastTenantId = Guid.Empty;
            while (true)
            {
                var tenantIds = await workerDb.Database.SqlQuery<Guid>($"""
                    SELECT id AS "Value"
                    FROM tenants
                    WHERE id > {lastTenantId}
                    ORDER BY id
                    LIMIT 1000
                    """).ToListAsync(ct);
                foreach (var tenantId in tenantIds)
                {
                    using var tenantScope = _scopeFactory.CreateScope();
                    tenantScope.ServiceProvider.GetRequiredService<ITenantContext>()
                        .Set(tenantId, "ledger-health");
                    try
                    {
                        await tenantScope.ServiceProvider
                            .GetRequiredService<LedgerHealthService>()
                            .RunAsync(null, ct);
                    }
                    catch (Exception exception)
                    {
                        _logger.LogError(exception, "Ledger health failed for tenant {TenantId}.", tenantId);
                    }
                }

                if (tenantIds.Count < 1000)
                    return;
                lastTenantId = tenantIds[^1];
            }
        }
    }
}
