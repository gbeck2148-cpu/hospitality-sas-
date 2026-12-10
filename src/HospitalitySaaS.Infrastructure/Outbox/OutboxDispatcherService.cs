using HospitalitySaaS.Domain.Entities;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace HospitalitySaaS.Infrastructure.Outbox;

/// <summary>
/// Polls outbox_events across ALL tenants and dispatches them. This is
/// the piece a plain outbox TABLE is missing — without a consumer,
/// "transactional outbox" is just an unread table.
///
/// TENANT-SCOPING NOTE (read before changing this class):
/// This background service runs outside any HTTP request, so
/// ITenantContext (Scoped-per-request) is never populated here — it
/// needs to see EVERY tenant's pending events. That means:
///   1. It uses OutboxDbContext, not AppDbContext — no global query
///      filter to bypass, because that context maps only outbox_events
///      and was never given the tenant filter in the first place.
///   2. OutboxDbContext is configured (Program.cs) with a SEPARATE
///      role, `app_worker`, which has BYPASSRLS — bypassing Postgres
///      RLS too.
///
/// This is a real, deliberate widening of the "app_user never bypasses
/// RLS" invariant established for the request-serving path. Scope it
/// as tightly as the job allows:
///   - app_worker is used ONLY by OutboxDbContext, never by
///     request-serving connections (separate connection string).
///   - app_worker's DB grants are limited to the explicit allow-list
///     required by dispatchers (migration 099).
///   - Every row it processes still carries its own tenant_id, read
///     explicitly from the row — never assume or hardcode a tenant.
///
/// MULTIPLE SENDERS: every registered IOutboxEventSender runs for
/// every event (each decides independently whether it cares about
/// that event type — see NotificationOutboxEventSender's and
/// WebhookOutboxEventSender's doc comments for their own
/// switch-with-default-noop pattern). AT-LEAST-ONCE, NOT
/// EXACTLY-ONCE, same as before this was ever multiple senders: if
/// sender A succeeds and sender B throws, the whole event is retried
/// (see the catch block below) — meaning sender A runs AGAIN on
/// retry. For SMS that means a possible duplicate text; for webhooks
/// it means a possible duplicate delivery. This was already true of
/// this dispatcher (a crash between a successful send and
/// ProcessedAt being persisted has always been able to double-send)
/// — adding a second sender widens where that existing risk can come
/// from, it doesn't introduce a new kind of risk. A receiver that
/// needs true idempotency should dedupe on OutboxEvent.Id (webhook
/// payloads include it — see WebhookOutboxEventSender).
///
/// Workers claim rows atomically with SKIP LOCKED and a five-minute
/// lease. Each event gets its own DI scope so bounded parallel dispatch
/// never shares a scoped DbContext across concurrent operations.
/// </summary>
public class OutboxDispatcherService : BackgroundService
{
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<OutboxDispatcherService> _logger;

    private static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(5);
    private const int MaxRetries = 5;
    private static readonly TimeSpan ClaimLease = TimeSpan.FromMinutes(5);
    private const int MaxConcurrency = 4;

    public OutboxDispatcherService(IServiceScopeFactory scopeFactory, ILogger<OutboxDispatcherService> logger)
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
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                // A batch-level failure (e.g. DB connection drop) should
                // never kill the background service — log and retry
                // next tick rather than crashing the whole host.
                _logger.LogError(ex, "Outbox dispatch batch failed");
            }

            await Task.Delay(PollInterval, stoppingToken);
        }
    }

    private async Task ProcessBatchAsync(CancellationToken ct)
    {
        var claimToken = Guid.NewGuid();
        List<OutboxEvent> batch;

        using (var scope = _scopeFactory.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OutboxDbContext>();
            batch = await db.OutboxEvents
                .FromSqlInterpolated($"""
                    WITH candidates AS (
                        SELECT id
                        FROM outbox_events
                        WHERE processed_at IS NULL
                          AND dead_lettered_at IS NULL
                          AND (claim_expires_at IS NULL OR claim_expires_at < NOW())
                        ORDER BY created_at, id
                        FOR UPDATE SKIP LOCKED
                        LIMIT {MaxConcurrency}
                    )
                    UPDATE outbox_events AS target
                    SET claim_token = {claimToken},
                        claim_expires_at = NOW() + {ClaimLease}
                    FROM candidates
                    WHERE target.id = candidates.id
                    RETURNING target.*
                    """)
                .AsNoTracking()
                .ToListAsync(ct);
        }

        await Parallel.ForEachAsync(
            batch,
            new ParallelOptions
            {
                MaxDegreeOfParallelism = MaxConcurrency,
                CancellationToken = ct
            },
            async (evt, token) => await ProcessEventAsync(evt, claimToken, token));
    }

    private async Task ProcessEventAsync(OutboxEvent evt, Guid claimToken, CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OutboxDbContext>();
        var senders = scope.ServiceProvider.GetServices<IOutboxEventSender>();

        try
        {
            foreach (var sender in senders)
                await sender.SendAsync(evt, ct);

            var updated = await db.OutboxEvents
                .Where(e => e.Id == evt.Id && e.ClaimToken == claimToken &&
                            e.ProcessedAt == null && e.DeadLetteredAt == null)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(e => e.ProcessedAt, DateTimeOffset.UtcNow)
                    .SetProperty(e => e.ClaimToken, (Guid?)null)
                    .SetProperty(e => e.ClaimExpiresAt, (DateTimeOffset?)null), ct);

            if (updated == 0)
                _logger.LogWarning("Outbox event {EventId} completed after its claim expired or was replaced", evt.Id);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            var retryCount = evt.RetryCount + 1;
            var deadLettered = retryCount >= MaxRetries;
            var now = DateTimeOffset.UtcNow;
            var updated = await db.OutboxEvents
                .Where(e => e.Id == evt.Id && e.ClaimToken == claimToken &&
                            e.ProcessedAt == null && e.DeadLetteredAt == null)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(e => e.RetryCount, retryCount)
                    .SetProperty(e => e.LastError, ex.Message)
                    .SetProperty(e => e.DeadLetteredAt, deadLettered ? now : (DateTimeOffset?)null)
                    .SetProperty(e => e.ClaimToken, (Guid?)null)
                    .SetProperty(e => e.ClaimExpiresAt, (DateTimeOffset?)null), ct);

            if (updated == 0)
            {
                _logger.LogWarning(ex, "Outbox event {EventId} failed after its claim expired or was replaced", evt.Id);
            }
            else if (deadLettered)
            {
                _logger.LogError(ex, "Outbox event {EventId} ({EventType}) dead-lettered after {Retries} retries",
                    evt.Id, evt.EventType, retryCount);
            }
            else
            {
                _logger.LogWarning(ex, "Outbox event {EventId} ({EventType}) failed, retry {Retry}/{Max}",
                    evt.Id, evt.EventType, retryCount, MaxRetries);
            }
        }
    }
}

/// <summary>
/// The actual delivery mechanism now lives in
/// HospitalitySaaS.Infrastructure.Notifications — see
/// NotificationOutboxEventSender (real dispatch: decides which event
/// types are customer-facing and sends via ISmsSender) and its
/// TwilioSmsSender/UnconfiguredSmsSender implementations. This interface
/// stays here since OutboxDispatcherService is what calls it; the old
/// previous outbox logging sender that used to implement it directly
/// (logging every event type indiscriminately, with no notion of
/// which ones were actually worth sending to a customer) has been
/// removed now that a real implementation exists.
/// </summary>
public interface IOutboxEventSender
{
    Task SendAsync(OutboxEvent evt, CancellationToken ct);
}
