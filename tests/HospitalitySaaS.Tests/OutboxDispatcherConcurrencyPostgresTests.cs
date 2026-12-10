using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Outbox;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using System.Collections.Concurrent;
using Xunit;

namespace HospitalitySaaS.Tests;

[Collection(PostgresIntegrationCollection.Name)]
public sealed class OutboxDispatcherConcurrencyPostgresTests
{
    [Fact]
    public async Task MultipleDispatchersDoNotSendTheSameClaimedEvent()
    {
        var connectionString = Environment.GetEnvironmentVariable("INVENTORY_TEST_CONNECTION_STRING");
        Assert.False(string.IsNullOrWhiteSpace(connectionString),
            "INVENTORY_TEST_CONNECTION_STRING must reference a migrated PostgreSQL test database.");

        var eventId = Guid.NewGuid();
        await using (var connection = new NpgsqlConnection(connectionString))
        {
            await connection.OpenAsync();
            await using var command = new NpgsqlCommand("""
                INSERT INTO outbox_events (tenant_id, event_type, payload)
                SELECT id, 'Outbox.ConcurrencyTest', '{}'::jsonb
                FROM tenants
                LIMIT 1
                RETURNING id
                """, connection);

            var insertedId = await command.ExecuteScalarAsync();
            Assert.NotNull(insertedId);
            eventId = (Guid)insertedId;
        }

        var sender = new BlockingOutboxSender();
        var services = new ServiceCollection();
        services.AddDbContext<OutboxDbContext>(options => options.UseNpgsql(connectionString));
        services.AddScoped<IOutboxEventSender>(_ => sender);
        using var provider = services.BuildServiceProvider();

        var first = new OutboxDispatcherService(
            provider.GetRequiredService<IServiceScopeFactory>(),
            NullLogger<OutboxDispatcherService>.Instance);
        var second = new OutboxDispatcherService(
            provider.GetRequiredService<IServiceScopeFactory>(),
            NullLogger<OutboxDispatcherService>.Instance);

        try
        {
            await first.StartAsync(CancellationToken.None);
            await second.StartAsync(CancellationToken.None);
            await sender.Started.Task.WaitAsync(TimeSpan.FromSeconds(10));
            await Task.Delay(TimeSpan.FromMilliseconds(500));
            sender.Release();
            await sender.Completed.Task.WaitAsync(TimeSpan.FromSeconds(10));
        }
        finally
        {
            sender.Release();
            await first.StopAsync(CancellationToken.None);
            await second.StopAsync(CancellationToken.None);

            await using var cleanupConnection = new NpgsqlConnection(connectionString);
            await cleanupConnection.OpenAsync();
            await using var cleanup = new NpgsqlCommand(
                "DELETE FROM outbox_events WHERE id = @event_id",
                cleanupConnection);
            cleanup.Parameters.AddWithValue("event_id", eventId);
            await cleanup.ExecuteNonQueryAsync();
        }

        Assert.Equal(1, sender.CountFor(eventId));
    }

    private sealed class BlockingOutboxSender : IOutboxEventSender
    {
        private readonly ConcurrentDictionary<Guid, int> _sendCounts = new();
        private readonly TaskCompletionSource _release =
            new(TaskCreationOptions.RunContinuationsAsynchronously);

        public TaskCompletionSource Started { get; } =
            new(TaskCreationOptions.RunContinuationsAsynchronously);
        public TaskCompletionSource Completed { get; } =
            new(TaskCreationOptions.RunContinuationsAsynchronously);

        public async Task SendAsync(OutboxEvent evt, CancellationToken ct)
        {
            _sendCounts.AddOrUpdate(evt.Id, 1, (_, count) => count + 1);
            Started.TrySetResult();
            await _release.Task.WaitAsync(ct);
            Completed.TrySetResult();
        }

        public int CountFor(Guid eventId) =>
            _sendCounts.TryGetValue(eventId, out var count) ? count : 0;

        public void Release() => _release.TrySetResult();
    }
}
