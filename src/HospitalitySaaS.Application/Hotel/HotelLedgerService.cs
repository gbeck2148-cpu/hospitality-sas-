using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace HospitalitySaaS.Application.Hotel;

public sealed class HotelLedgerService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IPostingService _postingService;

    public HotelLedgerService(AppDbContext db, ITenantContext tenantContext)
        : this(db, tenantContext, new FinanceService(db, tenantContext))
    {
    }

    public HotelLedgerService(
        AppDbContext db,
        ITenantContext tenantContext,
        IPostingService postingService)
    {
        _db = db;
        _tenantContext = tenantContext;
        _postingService = postingService;
    }

    public async Task<FinanceOperationResult> PostJournalAsync(
        Guid venueId,
        DateOnly journalDate,
        Guid idempotencyKey,
        string sourceType,
        Guid sourceId,
        string description,
        IReadOnlyList<JournalLineRequest> lines,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (idempotencyKey == Guid.Empty || lines.Count < 2 ||
            lines.Any(line => line.AccountId == Guid.Empty || line.Debit < 0 || line.Credit < 0 ||
                              (line.Debit > 0) == (line.Credit > 0) ||
                              decimal.Round(line.Debit, 4) != line.Debit ||
                              decimal.Round(line.Credit, 4) != line.Credit) ||
            lines.Sum(line => line.Debit) <= 0 ||
            lines.Sum(line => line.Debit) != lines.Sum(line => line.Credit))
            return Failure("A valid idempotency key and a balanced journal with at least two valid lines are required.");

        var ownedTransaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        try
        {
            var draftRequest = new CreateJournalDraftRequest(
                idempotencyKey,
                journalDate,
                venueId,
                description,
                lines,
                sourceId,
                sourceType);
            var existing = await _db.JournalEntries.AsNoTracking()
                .FirstOrDefaultAsync(entry => entry.IdempotencyKey == idempotencyKey, ct);
            if (existing is not null)
            {
                var legacyHash = ComputeLegacyRequestHash(
                    venueId, journalDate, sourceType, sourceId, description, lines);
                if (existing.RequestHash == legacyHash && existing.Status == "Posted")
                {
                    if (ownedTransaction is not null)
                        await ownedTransaction.CommitAsync(ct);
                    return new FinanceOperationResult(true, null, existing.Id, AlreadyApplied: true);
                }
                if (existing.Status != "Draft" && existing.Status != "Posted")
                    return Failure("Only a draft journal entry can be posted.");

                if (existing.RequestHash != legacyHash)
                {
                    var matchingCentralDraft = await _postingService.CreateJournalDraftAsync(draftRequest, ct);
                    if (!matchingCentralDraft.Success || matchingCentralDraft.Id != existing.Id)
                        return matchingCentralDraft;
                }

                if (existing.Status == "Draft")
                {
                    var existingPost = await _postingService.PostJournalAsync(existing.Id, ct);
                    if (!existingPost.Success)
                        return existingPost;
                    if (ownedTransaction is not null)
                        await ownedTransaction.CommitAsync(ct);
                    return existingPost;
                }

                if (ownedTransaction is not null)
                    await ownedTransaction.CommitAsync(ct);
                return new FinanceOperationResult(true, null, existing.Id, AlreadyApplied: true);
            }

            var draft = await _postingService.CreateJournalDraftAsync(
                draftRequest,
                ct);
            if (!draft.Success || draft.Id is not Guid draftId)
                return draft;

            var posted = await _postingService.PostJournalAsync(draftId, ct);
            if (!posted.Success)
                return posted;
            if (ownedTransaction is not null)
                await ownedTransaction.CommitAsync(ct);
            return posted;
        }
        finally
        {
            if (ownedTransaction is not null)
                await ownedTransaction.DisposeAsync();
        }
    }

    private static string ComputeLegacyRequestHash(
        Guid venueId,
        DateOnly journalDate,
        string sourceType,
        Guid sourceId,
        string description,
        IReadOnlyList<JournalLineRequest> lines) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(JsonSerializer.Serialize(new
        {
            venueId,
            journalDate,
            sourceType,
            sourceId,
            description,
            lines = lines.Select(line => new
            {
                line.AccountId,
                line.Debit,
                line.Credit,
                line.Memo
            }).ToArray()
        }))));

    private static FinanceOperationResult Failure(string error) => new(false, error);
}
