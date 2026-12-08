using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.BackgroundServices;

public sealed class AccountingPostingRecoveryService : BackgroundService
{
    private static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(15);
    private const int TenantBatchSize = 50;

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<AccountingPostingRecoveryService> _logger;

    public AccountingPostingRecoveryService(
        IServiceScopeFactory scopeFactory,
        ILogger<AccountingPostingRecoveryService> logger)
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
                await ProcessBatchAsync(stoppingToken);
            }
            catch (Exception exception)
            {
                _logger.LogError(exception, "Accounting posting recovery batch failed.");
            }

            await Task.Delay(PollInterval, stoppingToken);
        }
    }

    private async Task ProcessBatchAsync(CancellationToken ct)
    {
        List<Guid> tenantIds;
        using (var workerScope = _scopeFactory.CreateScope())
        {
            var workerDb = workerScope.ServiceProvider.GetRequiredService<OutboxDbContext>();
            tenantIds = await workerDb.Database.SqlQuery<Guid>($"""
                SELECT DISTINCT tenant_id AS "Value"
                FROM accounting_posting_requests
                WHERE status IN ('Pending', 'Failed')
                  AND next_attempt_at <= NOW()
                ORDER BY tenant_id
                LIMIT {TenantBatchSize}
                """).ToListAsync(ct);
        }

        foreach (var tenantId in tenantIds)
        {
            using var tenantScope = _scopeFactory.CreateScope();
            tenantScope.ServiceProvider.GetRequiredService<ITenantContext>()
                .Set(tenantId, "accounting-posting-recovery");
            var financeService = tenantScope.ServiceProvider.GetRequiredService<FinanceService>();
            var recovered = await financeService.RecoverPendingEventsAsync(ct);
            if (recovered > 0)
                _logger.LogInformation(
                    "Recovered {JournalCount} accounting posting request(s) for tenant {TenantId}.",
                    recovered,
                    tenantId);
        }
    }
}
