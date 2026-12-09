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
                        var health = tenantScope.ServiceProvider.GetRequiredService<LedgerHealthService>();
                        var report = await health.RunAsync(null, ct);
                        if (report.Status == "Failed")
                            _logger.LogError(
                                "Ledger health run {RunId} failed for tenant {TenantId}: {FailureReason}",
                                report.Id, tenantId, report.FailureReason);
                    }
                    catch (OperationCanceledException) when (ct.IsCancellationRequested)
                    {
                        throw;
                    }
                    catch (Exception exception)
                    {
                        _logger.LogError(exception, "Ledger health failed for tenant {TenantId}.", tenantId);
                        try
                        {
                            await tenantScope.ServiceProvider
                                .GetRequiredService<LedgerHealthService>()
                                .RecordFailedRunAsync(exception.Message, ct);
                        }
                        catch (Exception persistenceException)
                        {
                            _logger.LogError(
                                persistenceException,
                                "Could not persist the failed ledger-health run for tenant {TenantId}.",
                                tenantId);
                        }
                    }
                }

                if (tenantIds.Count < 1000)
                    return;
                lastTenantId = tenantIds[^1];
            }
        }
    }
}
