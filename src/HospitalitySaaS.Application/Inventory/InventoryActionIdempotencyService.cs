using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Inventory;

public sealed record InventoryActionReplay(int StatusCode, string ResponseJson);

public sealed record InventoryActionStart(
    string? Error,
    InventoryActionReplay? Replay,
    Guid TenantId,
    Guid IdempotencyKey,
    string ActionType,
    string RequestHash);

public sealed class InventoryActionIdempotencyService
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IRequestAuditContext _auditContext;

    public InventoryActionIdempotencyService(
        AppDbContext db,
        ITenantContext tenantContext,
        IRequestAuditContext auditContext)
    {
        _db = db;
        _tenantContext = tenantContext;
        _auditContext = auditContext;
    }

    public async Task<InventoryActionStart> BeginAsync(
        Guid idempotencyKey,
        string actionType,
        object request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (idempotencyKey == Guid.Empty)
            return Failure("A non-empty idempotency key is required.");
        if (_db.Database.CurrentTransaction is null)
            throw new InvalidOperationException("Idempotent inventory actions require an active transaction.");

        var lockKey = $"{tenantId:N}:{idempotencyKey:N}";
        await _db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT pg_advisory_xact_lock(hashtextextended({lockKey}, 0))",
            ct);

        var requestHash = Convert.ToHexString(SHA256.HashData(
            Encoding.UTF8.GetBytes(JsonSerializer.Serialize(request, JsonOptions))));
        var existing = await _db.InventoryActionIdempotencyRequests.AsNoTracking()
            .FirstOrDefaultAsync(entry => entry.IdempotencyKey == idempotencyKey, ct);
        if (existing is not null)
        {
            if (existing.ActionType != actionType || existing.RequestHash != requestHash)
                return Failure("This idempotency key was already used for a different request.");

            return new InventoryActionStart(
                null,
                new InventoryActionReplay(existing.ResponseStatusCode, existing.ResponseJson),
                tenantId,
                idempotencyKey,
                actionType,
                requestHash);
        }

        return new InventoryActionStart(null, null, tenantId, idempotencyKey, actionType, requestHash);
    }

    public async Task CompleteAsync(
        InventoryActionStart action,
        int statusCode,
        object response,
        CancellationToken ct)
    {
        if (action.Error is not null || action.Replay is not null)
            throw new InvalidOperationException("Only a new idempotent action can be completed.");

        _db.InventoryActionIdempotencyRequests.Add(new InventoryActionIdempotencyRequest
        {
            TenantId = action.TenantId,
            IdempotencyKey = action.IdempotencyKey,
            ActionType = action.ActionType,
            RequestHash = action.RequestHash,
            ResponseStatusCode = statusCode,
            ResponseJson = JsonSerializer.Serialize(response, JsonOptions),
            ActorUserId = _auditContext.ActorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        });
        await _db.SaveChangesAsync(ct);
    }

    private static InventoryActionStart Failure(string error) =>
        new(error, null, Guid.Empty, Guid.Empty, string.Empty, string.Empty);
}
