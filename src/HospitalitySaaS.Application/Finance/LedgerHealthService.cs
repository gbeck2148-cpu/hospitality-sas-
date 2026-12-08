using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record LedgerHealthReport(
    Guid Id,
    DateTimeOffset RunAt,
    string Status,
    int FindingCount,
    IReadOnlyList<LedgerHealthFinding> Findings);

public sealed class LedgerHealthService
{
    private const int MaximumFindingsPerRun = 1000;
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly AccountingSourceExistenceService _sourceExistence;

    public LedgerHealthService(
        AppDbContext db,
        ITenantContext tenantContext,
        AccountingSourceExistenceService? sourceExistence = null)
    {
        _db = db;
        _tenantContext = tenantContext;
        _sourceExistence = sourceExistence ?? new AccountingSourceExistenceService(db);
    }

    public async Task<LedgerHealthReport> RunAsync(Guid? actorUserId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            throw new InvalidOperationException("No tenant resolved for ledger health.");

        var findings = new List<LedgerHealthFinding>();

        var unbalanced = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where entry.Status == "Posted"
                group line by new { entry.Id, entry.SourceType, entry.SourceId } into journalLines
                where journalLines.Sum(line => line.Debit) != journalLines.Sum(line => line.Credit)
                select new
                {
                    journalLines.Key.Id,
                    journalLines.Key.SourceType,
                    journalLines.Key.SourceId,
                    Debit = journalLines.Sum(line => line.Debit),
                    Credit = journalLines.Sum(line => line.Credit)
                })
            .Take(MaximumFindingsPerRun)
            .ToListAsync(ct);
        findings.AddRange(unbalanced.Select(item => Finding(
            tenantId,
            "UnbalancedJournal",
            item.SourceType,
            item.SourceId ?? item.Id,
            $"Posted journal debits {item.Debit} do not equal credits {item.Credit}.")));

        var missingLinks = await _db.JournalEntries.AsNoTracking()
            .Where(entry => entry.Status == "Posted" &&
                entry.SourceId != null &&
                !_db.AccountingSourceJournalLinks.Any(link =>
                    link.SourceType == entry.SourceType &&
                    link.SourceId == entry.SourceId &&
                    link.JournalEntryId == entry.Id))
            .Select(entry => new { entry.Id, entry.SourceType, entry.SourceId })
            .Take(MaximumFindingsPerRun - findings.Count)
            .ToListAsync(ct);
        findings.AddRange(missingLinks.Select(item => Finding(
            tenantId,
            "MissingSourceLink",
            item.SourceType,
            item.SourceId,
            $"Posted journal {item.Id} has no source-to-journal link.")));

        if (findings.Count < MaximumFindingsPerRun)
        {
            var sourceReferences = await _db.JournalEntries.AsNoTracking()
                .Where(entry => entry.Status == "Posted" &&
                    entry.SourceId != null &&
                    entry.SourceType != "manual")
                .OrderBy(entry => entry.JournalDate)
                .Select(entry => new { entry.SourceType, entry.SourceId })
                .Take(MaximumFindingsPerRun - findings.Count)
                .ToListAsync(ct);
            var sourceChecks = await _sourceExistence.CheckAsync(
                sourceReferences
                    .Where(item => item.SourceId != null)
                    .Select(item => new AccountingSourceReference(item.SourceType, item.SourceId!.Value))
                    .ToArray(),
                ct);
            findings.AddRange(sourceChecks
                .Where(check => !check.IsSupported || !check.Exists)
                .Take(MaximumFindingsPerRun - findings.Count)
                .Select(check => Finding(
                    tenantId,
                    check.IsSupported ? "OrphanSource" : "UnverifiableSource",
                    check.Source.SourceType,
                    check.Source.SourceId,
                    check.IsSupported
                        ? $"Posted journal source {check.Source.SourceType}/{check.Source.SourceId} no longer exists in its tenant source table."
                        : $"Posted journal source type '{check.Source.SourceType}' has no source-document resolver.")));
        }

        var pendingPostings = await _db.AccountingPostingRequests.AsNoTracking()
            .Where(request => request.Status != "Posted")
            .OrderBy(request => request.CreatedAt)
            .Select(request => new
            {
                request.EventType,
                request.SourceType,
                request.SourceId,
                request.Status,
                request.LastError
            })
            .Take(MaximumFindingsPerRun - findings.Count)
            .ToListAsync(ct);
        findings.AddRange(pendingPostings.Select(item => Finding(
            tenantId,
            "PendingPosting",
            item.SourceType,
            item.SourceId,
            $"Posting event {item.EventType} is {item.Status}. {item.LastError}".Trim())));

        var controlVariances = await _db.ControlAccountReconciliationLines.AsNoTracking()
            .Where(line => line.Variance != 0)
            .Join(_db.ControlAccountReconciliations.AsNoTracking(),
                line => line.ReconciliationId,
                reconciliation => reconciliation.Id,
                (line, reconciliation) => new
                {
                    reconciliation.ReconciliationType,
                    ReconciliationId = reconciliation.Id,
                    line.AccountId,
                    line.Variance
                })
            .OrderBy(item => item.ReconciliationId)
            .Take(MaximumFindingsPerRun - findings.Count)
            .ToListAsync(ct);
        findings.AddRange(controlVariances.Select(item => Finding(
            tenantId,
            "ControlVariance",
            item.ReconciliationType,
            item.ReconciliationId,
            $"Account {item.AccountId} has a control-account variance of {item.Variance}.",
            DateTimeOffset.UtcNow)));

        if (findings.Count < MaximumFindingsPerRun)
        {
            var apVariances = await _db.ApControlReconciliationLines.AsNoTracking()
                .Where(line => line.Variance != 0)
                .Join(_db.ApControlReconciliations.AsNoTracking(),
                    line => line.ReconciliationId,
                    reconciliation => reconciliation.Id,
                    (line, reconciliation) => new
                    {
                        ReconciliationId = reconciliation.Id,
                        line.AccountId,
                        line.Variance
                    })
                .OrderBy(item => item.ReconciliationId)
                .Take(MaximumFindingsPerRun - findings.Count)
                .ToListAsync(ct);
            findings.AddRange(apVariances.Select(item => Finding(
                tenantId,
                "ControlVariance",
                "AP",
                item.ReconciliationId,
                $"AP control account {item.AccountId} has a variance of {item.Variance}.",
                DateTimeOffset.UtcNow)));
        }

        var now = DateTimeOffset.UtcNow;
        var run = new LedgerHealthRun
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            RunAt = now,
            Status = findings.Count == 0 ? "Healthy" : "Findings",
            FindingCount = findings.Count,
            CreatedByUserId = actorUserId
        };
        foreach (var finding in findings)
        {
            finding.RunId = run.Id;
            finding.CreatedAt = now;
        }
        _db.LedgerHealthRuns.Add(run);
        _db.LedgerHealthFindings.AddRange(findings);
        await _db.SaveChangesAsync(ct);
        return new LedgerHealthReport(run.Id, run.RunAt, run.Status, run.FindingCount, findings);
    }

    public async Task<LedgerHealthReport?> GetLatestAsync(CancellationToken ct)
    {
        var run = await _db.LedgerHealthRuns.AsNoTracking()
            .OrderByDescending(item => item.RunAt)
            .FirstOrDefaultAsync(ct);
        if (run is null)
            return null;
        var findings = await _db.LedgerHealthFindings.AsNoTracking()
            .Where(item => item.RunId == run.Id)
            .OrderBy(item => item.Category)
            .ThenBy(item => item.SourceType)
            .ToListAsync(ct);
        return new LedgerHealthReport(run.Id, run.RunAt, run.Status, run.FindingCount, findings);
    }

    private static LedgerHealthFinding Finding(
        Guid tenantId,
        string category,
        string? sourceType,
        Guid? sourceId,
        string details,
        DateTimeOffset? createdAt = null) =>
        new()
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            Category = category,
            SourceType = sourceType,
            SourceId = sourceId,
            Details = details,
            CreatedAt = createdAt ?? DateTimeOffset.UtcNow
        };
}
