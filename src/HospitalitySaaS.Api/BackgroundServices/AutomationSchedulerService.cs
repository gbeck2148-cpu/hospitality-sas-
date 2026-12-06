using System.Data;
using HospitalitySaaS.Application.Automations;
using HospitalitySaaS.Infrastructure.Outbox;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.BackgroundServices;

public sealed class AutomationSchedulerService : BackgroundService
{
    private const int BatchSize = 50;
    private static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(30);
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<AutomationSchedulerService> _logger;

    public AutomationSchedulerService(
        IServiceScopeFactory scopeFactory,
        ILogger<AutomationSchedulerService> logger)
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
                await ProcessDueAgentsAsync(stoppingToken);
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                _logger.LogError(ex, "Automation scheduling cycle failed.");
            }

            await Task.Delay(PollInterval, stoppingToken);
        }
    }

    private async Task ProcessDueAgentsAsync(CancellationToken ct)
    {
        var dueAgents = await LoadDueAgentsAsync(ct);
        foreach (var scheduled in dueAgents)
        {
            try
            {
                using var scope = _scopeFactory.CreateScope();
                var service = scope.ServiceProvider.GetRequiredService<AutomationService>();
                await service.ProcessScheduledAsync(
                    scheduled.Id, scheduled.TenantId, scheduled.ScheduledFor, ct);
                await AdvanceScheduleAsync(scheduled, ct);
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                _logger.LogError(ex,
                    "Scheduled automation {AutomationId} for tenant {TenantId} failed.",
                    scheduled.Id, scheduled.TenantId);
            }
        }
    }

    private async Task<IReadOnlyList<ScheduledAutomation>> LoadDueAgentsAsync(CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OutboxDbContext>();
        var connection = db.Database.GetDbConnection();
        var closeAfter = connection.State != ConnectionState.Open;
        if (closeAfter)
            await connection.OpenAsync(ct);

        try
        {
            await using var command = connection.CreateCommand();
            command.CommandText = """
                SELECT id, tenant_id, next_run_at
                FROM automation_agents
                WHERE is_enabled = TRUE
                  AND trigger_type = 'Scheduled'
                  AND next_run_at <= now()
                ORDER BY next_run_at
                LIMIT @batch_size
                """;
            var limit = command.CreateParameter();
            limit.ParameterName = "batch_size";
            limit.Value = BatchSize;
            command.Parameters.Add(limit);

            var result = new List<ScheduledAutomation>();
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
                result.Add(new ScheduledAutomation(
                    reader.GetGuid(0),
                    reader.GetGuid(1),
                    reader.GetFieldValue<DateTimeOffset>(2)));
            return result;
        }
        finally
        {
            if (closeAfter)
                await connection.CloseAsync();
        }
    }

    private async Task AdvanceScheduleAsync(ScheduledAutomation scheduled, CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OutboxDbContext>();
        await db.Database.ExecuteSqlInterpolatedAsync($"""
            UPDATE automation_agents
            SET next_run_at = next_run_at + make_interval(mins => schedule_interval_minutes)
            WHERE id = {scheduled.Id}
              AND tenant_id = {scheduled.TenantId}
              AND next_run_at = {scheduled.ScheduledFor}
            """, ct);
    }

    private sealed record ScheduledAutomation(Guid Id, Guid TenantId, DateTimeOffset ScheduledFor);
}
