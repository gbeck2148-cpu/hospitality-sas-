using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed record AccountingBackfillItemRequest(
    string SourceType,
    Guid SourceId,
    Guid IdempotencyKey,
    DateOnly JournalDate,
    Guid? VenueId,
    string? Description,
    IReadOnlyList<JournalLineRequest> Lines);

public sealed record AccountingBackfillItemReview(
    string SourceType,
    Guid SourceId,
    bool IsValid,
    string? Error,
    decimal DebitTotal,
    decimal CreditTotal);

public sealed record AccountingBackfillDryRunReport(
    bool WouldChangeDatabase,
    IReadOnlyList<AccountingBackfillItemReview> Items);

public sealed record AccountingBackfillBatchView(
    Guid Id,
    string Status,
    Guid CreatedByUserId,
    Guid? ApprovedByUserId,
    DateTimeOffset CreatedAt,
    DateTimeOffset? ApprovedAt,
    DateTimeOffset? PostedAt,
    IReadOnlyList<AccountingBackfillItem> Items,
    IReadOnlyList<AccountingBackfillEvent> Events);

public static class AccountingBackfillMath
{
    public static bool IsBalanced(IReadOnlyList<JournalLineRequest> lines) =>
        lines.Count >= 2 &&
        lines.Sum(line => line.Debit) > 0 &&
        lines.Sum(line => line.Debit) == lines.Sum(line => line.Credit);
}

public sealed class AccountingBackfillService
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IPostingService _postingService;

    public AccountingBackfillService(
        AppDbContext db,
        ITenantContext tenantContext,
        IPostingService postingService)
    {
        _db = db;
        _tenantContext = tenantContext;
        _postingService = postingService;
    }

    public async Task<AccountingBackfillDryRunReport> DryRunAsync(
        IReadOnlyList<AccountingBackfillItemRequest> requests,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            throw new InvalidOperationException("No tenant resolved for accounting backfill.");
        if (requests is null || requests.Count == 0 || requests.Count > 500)
            return new(false, [new("", Guid.Empty, false, "Between 1 and 500 proposed journals are required.", 0, 0)]);

        var reviews = new List<AccountingBackfillItemReview>(requests.Count);
        foreach (var request in requests)
            reviews.Add(await ValidateItemAsync(request, ct));
        return new(false, reviews);
    }

    public async Task<FinanceOperationResult> PrepareAsync(
        IReadOnlyList<AccountingBackfillItemRequest> requests,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        var report = await DryRunAsync(requests, ct);
        if (report.Items.Any(item => !item.IsValid))
            return Failure("Every proposed backfill journal must pass dry-run validation.");

        var now = DateTimeOffset.UtcNow;
        var batch = new AccountingBackfillBatch
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            Status = "Prepared",
            CreatedByUserId = actorId,
            CreatedAt = now
        };
        var items = requests.Select(request => new AccountingBackfillItem
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BatchId = batch.Id,
            SourceType = request.SourceType.Trim(),
            SourceId = request.SourceId,
            IdempotencyKey = request.IdempotencyKey,
            JournalDate = request.JournalDate,
            VenueId = request.VenueId,
            Description = request.Description?.Trim(),
            LinesJson = JsonSerializer.Serialize(request.Lines, JsonOptions),
            CreatedAt = now
        }).ToArray();
        _db.AccountingBackfillBatches.Add(batch);
        _db.AccountingBackfillItems.AddRange(items);
        _db.AccountingBackfillEvents.Add(NewEvent(tenantId, batch.Id, actorId, "Prepared", null, now));
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            return Failure("A source event or idempotency key is already present in an accounting backfill.");
        }
        return new FinanceOperationResult(true, null, batch.Id);
    }

    public async Task<FinanceOperationResult> ApproveAsync(
        Guid batchId,
        Guid actorId,
        string? note,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (note?.Length > 500)
            return Failure("Approval note must be at most 500 characters.");
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var batch = await _db.AccountingBackfillBatches
            .FromSqlInterpolated($"SELECT * FROM accounting_backfill_batches WHERE id = {batchId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (batch is null)
            return Failure("Backfill batch not found.", notFound: true);
        if (batch.Status == "Approved" || batch.Status == "Posted")
            return new FinanceOperationResult(true, null, batch.Id, AlreadyApplied: true);
        if (batch.Status != "Prepared")
            return Failure("Only a prepared backfill batch can be approved.");
        if (batch.CreatedByUserId == actorId)
            return Failure("The backfill preparer cannot approve the same batch.");

        var items = await _db.AccountingBackfillItems.AsNoTracking()
            .Where(item => item.BatchId == batchId)
            .ToListAsync(ct);
        foreach (var item in items)
        {
            if (await _db.AccountingSourceJournalLinks.AnyAsync(link =>
                    link.SourceType == item.SourceType && link.SourceId == item.SourceId, ct))
                return Failure($"Source {item.SourceType}/{item.SourceId} already has a journal link.");
        }

        batch.Status = "Approved";
        batch.ApprovedByUserId = actorId;
        batch.ApprovedAt = DateTimeOffset.UtcNow;
        _db.AccountingBackfillEvents.Add(NewEvent(
            batch.TenantId, batch.Id, actorId, "Approved", note?.Trim(), DateTimeOffset.UtcNow));
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new FinanceOperationResult(true, null, batch.Id);
    }

    public async Task<FinanceOperationResult> PostApprovedAsync(
        Guid batchId,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var batch = await _db.AccountingBackfillBatches
            .FromSqlInterpolated($"SELECT * FROM accounting_backfill_batches WHERE id = {batchId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (batch is null)
            return Failure("Backfill batch not found.", notFound: true);
        if (batch.Status == "Posted")
            return new FinanceOperationResult(true, null, batch.Id, AlreadyApplied: true);
        if (batch.Status != "Approved")
            return Failure("Only an approved backfill batch can be posted.");
        if (batch.CreatedByUserId == actorId || batch.ApprovedByUserId == actorId)
            return Failure("The preparer and approver cannot post the same backfill batch.");

        var items = await _db.AccountingBackfillItems
            .Where(item => item.BatchId == batchId)
            .OrderBy(item => item.JournalDate)
            .ThenBy(item => item.Id)
            .ToListAsync(ct);
        foreach (var item in items)
        {
            if (item.JournalEntryId is not null)
                continue;
            if (await _db.AccountingSourceJournalLinks.AnyAsync(link =>
                    link.SourceType == item.SourceType && link.SourceId == item.SourceId, ct))
                return Failure($"Source {item.SourceType}/{item.SourceId} was journaled after backfill approval.");

            var lines = JsonSerializer.Deserialize<JournalLineRequest[]>(item.LinesJson, JsonOptions);
            if (lines is null || lines.Length < 2)
                return Failure($"Backfill item {item.Id} has invalid stored journal lines.");
            var draft = await _postingService.CreateJournalDraftAsync(
                new CreateJournalDraftRequest(
                    item.IdempotencyKey,
                    item.JournalDate,
                    item.VenueId,
                    item.Description,
                    lines,
                    item.SourceId,
                    item.SourceType),
                ct);
            if (!draft.Success || draft.Id is null)
                return Failure($"Backfill item {item.Id} could not create a journal: {draft.Error}");
            var posted = await _postingService.PostJournalAsync(draft.Id.Value, ct);
            if (!posted.Success)
                return Failure($"Backfill item {item.Id} could not post its journal: {posted.Error}");
            item.JournalEntryId = draft.Id;
        }

        var now = DateTimeOffset.UtcNow;
        batch.Status = "Posted";
        batch.PostedAt = now;
        _db.AccountingBackfillEvents.Add(NewEvent(batch.TenantId, batch.Id, actorId, "Posted", null, now));
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new FinanceOperationResult(true, null, batch.Id);
    }

    public async Task<AccountingBackfillBatchView?> GetAsync(Guid batchId, CancellationToken ct)
    {
        var batch = await _db.AccountingBackfillBatches.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == batchId, ct);
        if (batch is null)
            return null;
        var items = await _db.AccountingBackfillItems.AsNoTracking()
            .Where(item => item.BatchId == batchId)
            .OrderBy(item => item.JournalDate)
            .ThenBy(item => item.Id)
            .ToListAsync(ct);
        var events = await _db.AccountingBackfillEvents.AsNoTracking()
            .Where(item => item.BatchId == batchId)
            .OrderBy(item => item.CreatedAt)
            .ToListAsync(ct);
        return new AccountingBackfillBatchView(
            batch.Id,
            batch.Status,
            batch.CreatedByUserId,
            batch.ApprovedByUserId,
            batch.CreatedAt,
            batch.ApprovedAt,
            batch.PostedAt,
            items,
            events);
    }

    private async Task<AccountingBackfillItemReview> ValidateItemAsync(
        AccountingBackfillItemRequest request,
        CancellationToken ct)
    {
        var debit = request.Lines?.Sum(line => line.Debit) ?? 0m;
        var credit = request.Lines?.Sum(line => line.Credit) ?? 0m;
        string? error = null;
        if (string.IsNullOrWhiteSpace(request.SourceType) || request.SourceType.Trim().Length > 100)
            error = "Source type is required and must be at most 100 characters.";
        else if (request.SourceId == Guid.Empty || request.IdempotencyKey == Guid.Empty)
            error = "Source ID and idempotency key are required.";
        else if (request.Lines is null || request.Lines.Count < 2 || request.Lines.Count > 500)
            error = "A proposed journal must contain 2 to 500 lines.";
        else if (request.Lines.Any(line =>
                     line.AccountId == Guid.Empty ||
                     line.Debit < 0 ||
                     line.Credit < 0 ||
                     (line.Debit > 0) == (line.Credit > 0) ||
                     decimal.Round(line.Debit, 4) != line.Debit ||
                     decimal.Round(line.Credit, 4) != line.Credit))
            error = "Each line must have exactly one positive debit or credit with at most four decimals.";
        else if (!AccountingBackfillMath.IsBalanced(request.Lines))
            error = "Proposed journal debits and credits must balance to a non-zero amount.";
        else if (await _db.AccountingSourceJournalLinks.AnyAsync(link =>
                     link.SourceType == request.SourceType && link.SourceId == request.SourceId, ct))
            error = "The source already links to a journal.";
        else if (request.VenueId is Guid venueId &&
                 !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            error = "Venue not found in this tenant.";
        else if (await _db.AccountingPeriods.AsNoTracking().AnyAsync(period =>
                     period.PeriodStart <= request.JournalDate &&
                     period.PeriodEnd >= request.JournalDate &&
                     period.Status == "Open", ct) is false)
            error = "Journal date is not in an open accounting period.";

        if (error is null && request.Lines is not null)
        {
            var accountIds = request.Lines.Select(line => line.AccountId).Distinct().ToArray();
            var accounts = await _db.ChartOfAccounts.AsNoTracking()
                .Where(account => accountIds.Contains(account.Id) && account.IsActive)
                .ToListAsync(ct);
            if (accounts.Count != accountIds.Length)
                error = "Every line must use an active account in this tenant.";
            else if (accounts.Any(account => account.VenueId is not null && account.VenueId != request.VenueId))
                error = "A venue-specific account does not match the proposed venue.";
        }
        return new AccountingBackfillItemReview(
            request.SourceType,
            request.SourceId,
            error is null,
            error,
            debit,
            credit);
    }

    private static AccountingBackfillEvent NewEvent(
        Guid tenantId,
        Guid batchId,
        Guid actorId,
        string eventType,
        string? note,
        DateTimeOffset createdAt) =>
        new()
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BatchId = batchId,
            ActorUserId = actorId,
            EventType = eventType,
            Note = note,
            CreatedAt = createdAt
        };

    private static FinanceOperationResult Failure(string error, bool notFound = false) =>
        new(false, error, NotFound: notFound);
}
