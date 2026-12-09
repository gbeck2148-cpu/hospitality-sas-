using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record FinanceDataReadinessEvidenceView(
    Guid? Id,
    string CheckKey,
    string Result,
    string Reason,
    JsonElement Evidence,
    DateTimeOffset CreatedAt);

public sealed record FinanceDataReadinessAssessmentView(
    Guid Id,
    Guid PeriodId,
    Guid? VenueId,
    string Status,
    DateTimeOffset EvaluatedAt,
    Guid EvaluatedByUserId,
    string EvidenceFingerprint,
    bool IsStale,
    string? StaleReason,
    IReadOnlyList<FinanceDataReadinessEvidenceView> Checks);

public sealed record FinanceReadinessOverrideRequest(
    Guid AssessmentId,
    string ActionType,
    string SourceDocumentType,
    Guid SourceDocumentId,
    string Reason);

public sealed record FinanceDataReadinessOperationResult(
    bool Success,
    string? Error,
    Guid? Id = null,
    bool NotFound = false);

public sealed class FinanceDataReadinessService
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private static readonly string[] ControlTypes =
        ["AR", "Inventory", "Deposits", "ProviderSettlement", "PayrollLiability"];

    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly LedgerHealthService _ledgerHealth;
    private readonly ControlSubledgerBalanceService _subledgerBalances;
    private readonly ApSubledgerService _apSubledger;

    public FinanceDataReadinessService(
        AppDbContext db,
        ITenantContext tenantContext,
        LedgerHealthService ledgerHealth,
        ControlSubledgerBalanceService subledgerBalances,
        ApSubledgerService apSubledger)
    {
        _db = db;
        _tenantContext = tenantContext;
        _ledgerHealth = ledgerHealth;
        _subledgerBalances = subledgerBalances;
        _apSubledger = apSubledger;
    }

    public async Task<FinanceDataReadinessAssessmentView?> EvaluateAsync(
        Guid periodId,
        Guid? venueId,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            throw new InvalidOperationException("No tenant resolved for finance readiness.");
        if (actorUserId == Guid.Empty)
            throw new InvalidOperationException("An authenticated evaluator is required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(
            System.Data.IsolationLevel.RepeatableRead, ct);
        var period = await GetPeriodAsync(periodId, venueId, ct);
        if (period is null)
            return null;
        var checks = await BuildChecksAsync(period, venueId, actorUserId, runLedgerHealth: true, ct);
        var fingerprint = Fingerprint(checks);
        var status = checks.Any(check => check.Result is "Fail" or "Warning")
            ? "Provisional"
            : "Trusted";
        var assessment = new FinanceDataReadinessAssessment
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            PeriodId = period.Id,
            VenueId = venueId,
            Status = status,
            EvaluatedAt = DateTimeOffset.UtcNow,
            EvaluatedByUserId = actorUserId,
            EvidenceFingerprint = fingerprint
        };
        _db.FinanceDataReadinessAssessments.Add(assessment);
        _db.FinanceDataReadinessEvidence.AddRange(checks.Select(check =>
            new FinanceDataReadinessEvidence
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                AssessmentId = assessment.Id,
                CheckKey = check.Key,
                Result = check.Result,
                Reason = check.Reason,
                EvidenceJson = check.EvidenceJson,
                CreatedAt = assessment.EvaluatedAt
            }));
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return ToView(assessment, checks, isStale: false, staleReason: null);
    }

    public async Task<FinanceDataReadinessAssessmentView?> GetLatestAsync(
        Guid periodId,
        Guid? venueId,
        CancellationToken ct)
    {
        var period = await GetPeriodAsync(periodId, venueId, ct);
        if (period is null)
            return null;
        var assessment = await _db.FinanceDataReadinessAssessments.AsNoTracking()
            .Where(item => item.PeriodId == periodId && item.VenueId == venueId)
            .OrderByDescending(item => item.EvaluatedAt)
            .FirstOrDefaultAsync(ct);
        if (assessment is null)
            return null;

        var evidence = await _db.FinanceDataReadinessEvidence.AsNoTracking()
            .Where(item => item.AssessmentId == assessment.Id)
            .OrderBy(item => item.CheckKey)
            .ToListAsync(ct);
        var currentChecks = await BuildChecksAsync(period, venueId, assessment.EvaluatedByUserId,
            runLedgerHealth: false, ct);
        var stale = !string.Equals(
            assessment.EvidenceFingerprint, Fingerprint(currentChecks), StringComparison.Ordinal);
        return ToView(
            assessment,
            evidence.Select(ToCheck).ToArray(),
            stale,
            stale ? "The period or one or more source records changed after this assessment." : null);
    }

    public async Task<IReadOnlyList<FinanceDataReadinessAssessmentView>> GetHistoryAsync(
        Guid periodId,
        Guid? venueId,
        CancellationToken ct)
    {
        if (await GetPeriodAsync(periodId, venueId, ct) is null)
            return [];
        var assessments = await _db.FinanceDataReadinessAssessments.AsNoTracking()
            .Where(item => item.PeriodId == periodId && item.VenueId == venueId)
            .OrderByDescending(item => item.EvaluatedAt)
            .Take(100)
            .ToListAsync(ct);
        var evidence = await (
                from item in _db.FinanceDataReadinessEvidence.AsNoTracking()
                join assessment in _db.FinanceDataReadinessAssessments.AsNoTracking()
                    on item.AssessmentId equals assessment.Id
                where assessment.PeriodId == periodId && assessment.VenueId == venueId
                orderby item.CheckKey
                select item)
            .ToListAsync(ct);
        var period = await GetPeriodAsync(periodId, venueId, ct);
        if (period is null || assessments.Count == 0)
            return [];
        var currentChecks = await BuildChecksAsync(
            period, venueId, assessments[0].EvaluatedByUserId, runLedgerHealth: false, ct);
        var currentFingerprint = Fingerprint(currentChecks);
        var byAssessment = evidence.GroupBy(item => item.AssessmentId)
            .ToDictionary(group => group.Key, group => group.ToArray());
        return assessments.Select(item =>
        {
            var stale = !string.Equals(
                item.EvidenceFingerprint, currentFingerprint, StringComparison.Ordinal);
            return ToView(
                item,
                byAssessment.GetValueOrDefault(item.Id, []),
                stale,
                stale ? "The period or one or more source records changed after this assessment." : null);
        }).ToArray();
    }

    public async Task<FinanceDataReadinessOperationResult> RecordOverrideAsync(
        FinanceReadinessOverrideRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new(false, "No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || request.SourceDocumentId == Guid.Empty ||
            string.IsNullOrWhiteSpace(request.ActionType) ||
            string.IsNullOrWhiteSpace(request.SourceDocumentType) ||
            string.IsNullOrWhiteSpace(request.Reason) || request.Reason.Trim().Length > 1000)
            return new(false, "A valid actor, source document, action, and reason are required.");

        var assessment = await _db.FinanceDataReadinessAssessments
            .FirstOrDefaultAsync(item => item.Id == request.AssessmentId, ct);
        if (assessment is null)
            return new(false, "Readiness assessment not found.", NotFound: true);
        if (assessment.Status != "Provisional")
            return new(false, "Only a provisional assessment can be overridden.");
        var current = await GetLatestAsync(assessment.PeriodId, assessment.VenueId, ct);
        if (current is null || current.Id != assessment.Id || current.IsStale)
            return new(false, "The assessment is no longer current. Re-evaluate readiness before overriding.");

        var entry = new FinanceDataReadinessOverride
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId.Value,
            AssessmentId = assessment.Id,
            ActionType = request.ActionType.Trim(),
            SourceDocumentType = request.SourceDocumentType.Trim(),
            SourceDocumentId = request.SourceDocumentId,
            ActorUserId = actorUserId,
            Reason = request.Reason.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FinanceDataReadinessOverrides.Add(entry);
        await _db.SaveChangesAsync(ct);
        return new(true, null, entry.Id);
    }

    private async Task<AccountingPeriod?> GetPeriodAsync(
        Guid periodId,
        Guid? venueId,
        CancellationToken ct)
    {
        var period = await _db.AccountingPeriods.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == periodId, ct);
        if (period is null)
            return null;
        if (period.VenueId is Guid periodVenueId && periodVenueId != venueId)
            return null;
        if (venueId is Guid requestedVenueId &&
            !await _db.Venues.AnyAsync(item => item.Id == requestedVenueId, ct))
            return null;
        return period;
    }

    private async Task<IReadOnlyList<CheckDraft>> BuildChecksAsync(
        AccountingPeriod period,
        Guid? venueId,
        Guid actorUserId,
        bool runLedgerHealth,
        CancellationToken ct)
    {
        var checks = new List<CheckDraft>();
        Add(checks, "period-closed",
            period.Status is "Closed" or "Locked",
            period.Status is "Closed" or "Locked"
                ? "The accounting period is closed."
                : $"The accounting period is '{period.Status}', not Closed or Locked.",
            new { period.Id, period.PeriodStart, period.PeriodEnd, period.VenueId, period.Status,
                period.ClosedAt, period.ReopenedAt, period.LastReopenReason });

        var ledger = runLedgerHealth
            ? await _ledgerHealth.RunScopedAsync(period.Id, venueId, actorUserId, ct)
            : await InspectLedgerHealthAsync(period, venueId, ct);
        Add(checks, "ledger-health", ledger.Status == "Healthy",
            ledger.Status == "Healthy"
                ? "Scoped ledger health found no blocking findings."
                : ledger.FailureReason ?? $"Scoped ledger health found {ledger.FindingCount} finding(s).",
            new
            {
                ledger.Status,
                ledger.FindingCount,
                Findings = ledger.Findings.Select(item => new
                {
                    item.Category, item.SourceType, item.SourceId, item.Details
                }).ToArray()
            });

        await AddControlChecksAsync(checks, period, venueId, ct);
        await AddApControlCheckAsync(checks, period, venueId, ct);
        await AddBankCheckAsync(checks, period, venueId, ct);
        await AddInventoryCheckAsync(checks, period, venueId, ct);
        await AddUnallocatedCheckAsync(checks, period, venueId, ct);
        return checks.OrderBy(item => item.Key, StringComparer.Ordinal).ToArray();
    }

    private async Task<ScopedLedgerHealthReport> InspectLedgerHealthAsync(
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        var postedEntries = _db.JournalEntries.AsNoTracking()
            .Where(entry => entry.JournalDate >= period.PeriodStart &&
                entry.JournalDate <= period.PeriodEnd &&
                entry.Status == "Posted" &&
                (venueId == null || entry.VenueId == venueId ||
                 _db.JournalLines.Any(line => line.JournalEntryId == entry.Id && line.VenueId == venueId)));
        var unbalanced = await (
                from entry in postedEntries
                join line in _db.JournalLines.AsNoTracking() on entry.Id equals line.JournalEntryId
                group line by new { entry.Id, entry.SourceType, entry.SourceId } into lines
                where lines.Sum(line => line.Debit) != lines.Sum(line => line.Credit)
                select new { lines.Key.Id, lines.Key.SourceType, lines.Key.SourceId,
                    Debit = lines.Sum(line => line.Debit), Credit = lines.Sum(line => line.Credit) })
            .Take(1000)
            .ToListAsync(ct);
        var missingLinks = await postedEntries
            .Where(entry => entry.SourceId != null &&
                !_db.AccountingSourceJournalLinks.Any(link =>
                    link.SourceType == entry.SourceType && link.SourceId == entry.SourceId &&
                    link.JournalEntryId == entry.Id))
            .Select(entry => new { entry.Id, entry.SourceType, entry.SourceId })
            .Take(1000)
            .ToListAsync(ct);
        var pending = await _db.AccountingPostingRequests.AsNoTracking()
            .Where(request => request.JournalDate >= period.PeriodStart &&
                request.JournalDate <= period.PeriodEnd &&
                request.Status != "Posted" &&
                (venueId == null || request.VenueId == venueId))
            .Select(request => new { request.EventType, request.SourceType, request.SourceId,
                request.Status, request.LastError })
            .Take(1000)
            .ToListAsync(ct);
        var findings = new List<LedgerHealthFinding>();
        findings.AddRange(unbalanced.Select(item => new LedgerHealthFinding
        {
            Category = "UnbalancedJournal",
            SourceType = item.SourceType,
            SourceId = item.SourceId ?? item.Id,
            Details = $"Posted journal debits {item.Debit} do not equal credits {item.Credit}."
        }));
        findings.AddRange(missingLinks.Select(item => new LedgerHealthFinding
        {
            Category = "MissingSourceLink",
            SourceType = item.SourceType,
            SourceId = item.SourceId,
            Details = $"Posted journal {item.Id} has no source-to-journal link."
        }));
        findings.AddRange(pending.Select(item => new LedgerHealthFinding
        {
            Category = "PendingPosting",
            SourceType = item.SourceType,
            SourceId = item.SourceId,
            Details = $"Posting event {item.EventType} is {item.Status}. {item.LastError}".Trim()
        }));
        var sourceRefs = await postedEntries
            .Where(entry => entry.SourceId != null && entry.SourceType != "manual")
            .Select(entry => new { entry.SourceType, entry.SourceId })
            .Take(1000)
            .ToListAsync(ct);
        var sourceChecks = await new AccountingSourceExistenceService(_db).CheckAsync(
            sourceRefs.Select(item => new AccountingSourceReference(
                item.SourceType, item.SourceId!.Value)).ToArray(), ct);
        findings.AddRange(sourceChecks.Where(item => !item.IsSupported || !item.Exists)
            .Select(item => new LedgerHealthFinding
            {
                Category = item.IsSupported ? "OrphanSource" : "UnverifiableSource",
                SourceType = item.Source.SourceType,
                SourceId = item.Source.SourceId,
                Details = item.IsSupported
                    ? $"Posted journal source {item.Source.SourceType}/{item.Source.SourceId} no longer exists in its tenant source table."
                    : $"Posted journal source type '{item.Source.SourceType}' has no source-document resolver."
            }));
        return new ScopedLedgerHealthReport(
            Guid.Empty, period.Id, venueId, DateTimeOffset.UtcNow,
            findings.Count == 0 ? "Healthy" : "Findings", findings.Count, findings);
    }

    private async Task AddControlChecksAsync(
        List<CheckDraft> checks,
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        foreach (var type in ControlTypes)
        {
            if (type == "PayrollLiability" && venueId is not null)
                continue;
            try
            {
                var preview = await _subledgerBalances.BuildAsync(type, period.PeriodEnd, venueId, ct);
                var hasNoActivity = preview.Lines.Count == 0 &&
                    preview.Issues.All(issue => issue.StartsWith($"No {type} control-account data", StringComparison.Ordinal));
                if (hasNoActivity)
                {
                    Add(checks, $"control-{type}", "NotApplicable",
                        $"No {type} subledger balances exist in this scope; reconciliation is not applicable.",
                        new { preview.AsOfDate, preview.VenueId, Lines = preview.Lines });
                    continue;
                }

                var reconciliation = await _db.ControlAccountReconciliations.AsNoTracking()
                    .Where(item => item.ReconciliationType == type &&
                        item.AsOfDate == period.PeriodEnd &&
                        item.VenueId == venueId)
                    .OrderByDescending(item => item.CreatedAt)
                    .FirstOrDefaultAsync(ct);
                if (reconciliation is null)
                {
                    Add(checks, $"control-{type}", false,
                        $"No {type} reconciliation exists for {period.PeriodEnd:yyyy-MM-dd} and this venue scope.",
                        new { preview.AsOfDate, preview.VenueId, preview.IsComplete, preview.Issues, preview.Lines });
                    continue;
                }

                var lines = await _db.ControlAccountReconciliationLines.AsNoTracking()
                    .Where(item => item.ReconciliationId == reconciliation.Id)
                    .OrderBy(item => item.AccountId)
                    .ToListAsync(ct);
                var signoff = await _db.ControlAccountReconciliationEvents.AsNoTracking()
                    .Where(item => item.ReconciliationId == reconciliation.Id &&
                        item.EventType == "SignedOff")
                    .OrderByDescending(item => item.CreatedAt)
                    .FirstOrDefaultAsync(ct);
                var balanced = lines.All(item => item.Variance == 0);
                var currentBalances = await CurrentGlBalancesAsync(
                    lines.Select(line => line.AccountId).ToArray(), period.PeriodEnd, venueId, ct);
                var glUnchanged = lines.All(line =>
                    currentBalances.GetValueOrDefault(line.AccountId) == line.GeneralLedgerBalance);
                var subledgerUnchanged = preview.IsComplete &&
                    lines.Count == preview.Lines.Count &&
                    preview.Lines.All(current => lines.Any(saved =>
                        saved.AccountId == current.AccountId && saved.SubledgerBalance == current.Balance));
                var signedByIndependentUser = signoff is not null &&
                    signoff.ActorUserId != reconciliation.CreatedByUserId;
                var passed = preview.IsComplete && reconciliation.Status == "SignedOff" &&
                    balanced && glUnchanged && subledgerUnchanged && signedByIndependentUser;
                var reasons = new List<string>();
                if (!preview.IsComplete)
                    reasons.AddRange(preview.Issues);
                if (reconciliation.Status != "SignedOff")
                    reasons.Add("Reconciliation is not signed off.");
                if (!balanced)
                    reasons.Add("One or more control-account variances are nonzero.");
                if (!glUnchanged || !subledgerUnchanged)
                    reasons.Add("Reconciliation balances changed after it was prepared.");
                if (!signedByIndependentUser)
                    reasons.Add("Independent sign-off by a different user is required.");
                Add(checks, $"control-{type}", passed,
                    passed ? $"{type} subledger and control accounts reconcile with independent sign-off."
                        : string.Join(" ", reasons),
                    new
                    {
                        reconciliation.Id,
                        reconciliation.Status,
                        reconciliation.AsOfDate,
                        reconciliation.VenueId,
                        reconciliation.CreatedByUserId,
                        Signoff = signoff is null ? null : new { signoff.ActorUserId, signoff.CreatedAt },
                        Preview = preview.Lines,
                        Lines = lines.Select(line => new
                        {
                            line.AccountId, line.SubledgerBalance, line.GeneralLedgerBalance, line.Variance
                        })
                    });
            }
            catch (InvalidOperationException exception)
            {
                Add(checks, $"control-{type}", false, exception.Message,
                    new { PeriodEnd = period.PeriodEnd, VenueId = venueId });
            }
        }
    }

    private async Task AddApControlCheckAsync(
        List<CheckDraft> checks,
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        if (venueId is not null)
        {
            var balances = await _apSubledger.GetControlBalancesAsync(period.PeriodEnd, ct);
            var unallocated = balances.Sum(item => Math.Abs(item.SubledgerBalance));
            if (balances.Count == 0)
                Add(checks, "control-AP-unallocated", "NotApplicable",
                    "No tenant-wide AP balances exist outside this venue scope.",
                    new { Label = "unallocated", Amount = 0m, Currency = await GetBaseCurrencyAsync(ct) });
            else
                Add(checks, "control-AP-unallocated", "Warning",
                    "Tenant-wide AP balances are excluded from this venue; they are covered by the tenant-wide readiness assessment.",
                    new { Label = "unallocated", Amount = unallocated, Currency = await GetBaseCurrencyAsync(ct) });
            return;
        }

        var balancesForTenant = await _apSubledger.GetControlBalancesAsync(period.PeriodEnd, ct);
        if (balancesForTenant.Count == 0)
        {
            Add(checks, "control-AP", "NotApplicable", "No AP control balances exist; reconciliation is not applicable.",
                new { PeriodEnd = period.PeriodEnd, Lines = balancesForTenant });
            return;
        }
        var reconciliation = await _db.ApControlReconciliations.AsNoTracking()
            .Where(item => item.AsOfDate == period.PeriodEnd)
            .OrderByDescending(item => item.CreatedAt)
            .FirstOrDefaultAsync(ct);
        if (reconciliation is null)
        {
            Add(checks, "control-AP", false,
                $"No AP control reconciliation exists for {period.PeriodEnd:yyyy-MM-dd}.",
                new { PeriodEnd = period.PeriodEnd, Lines = balancesForTenant });
            return;
        }
        var storedLines = await _db.ApControlReconciliationLines.AsNoTracking()
            .Where(item => item.ReconciliationId == reconciliation.Id)
            .ToListAsync(ct);
        var unchanged = storedLines.Count == balancesForTenant.Count &&
            balancesForTenant.All(current => storedLines.Any(saved =>
                saved.AccountId == current.AccountId &&
                saved.SubledgerBalance == current.SubledgerBalance &&
                saved.GeneralLedgerBalance == current.GeneralLedgerBalance &&
                saved.Variance == current.Variance));
        var independent = reconciliation.SignedOffByUserId is Guid signer &&
            signer != reconciliation.CreatedByUserId;
        var passed = reconciliation.Status == "SignedOff" && independent && unchanged &&
            storedLines.All(line => line.Variance == 0);
        Add(checks, "control-AP", passed,
            passed ? "AP subledger and control accounts reconcile with independent sign-off."
                : "AP reconciliation must be current, signed off by an independent user, and have zero variance.",
            new
            {
                reconciliation.Id,
                reconciliation.Status,
                reconciliation.AsOfDate,
                reconciliation.CreatedByUserId,
                reconciliation.SignedOffByUserId,
                reconciliation.SignedOffAt,
                CurrentLines = balancesForTenant,
                StoredLines = storedLines.Select(line => new
                {
                    line.AccountId, line.SubledgerBalance, line.GeneralLedgerBalance, line.Variance
                })
            });
    }

    private async Task AddBankCheckAsync(
        List<CheckDraft> checks,
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        var accounts = await _db.BankAccounts.AsNoTracking()
            .Where(item => item.IsActive && (venueId == null || item.VenueId == venueId))
            .OrderBy(item => item.Id)
            .ToListAsync(ct);
        var reconciliations = await _db.BankReconciliations.AsNoTracking()
            .Where(item => item.StatementFrom <= period.PeriodEnd &&
                item.StatementTo >= period.PeriodStart &&
                (venueId == null || _db.BankAccounts.Any(account =>
                    account.Id == item.BankAccountId && account.VenueId == venueId)))
            .OrderBy(item => item.BankAccountId)
            .ThenBy(item => item.StatementFrom)
            .ToListAsync(ct);
        var reconciliationIds = reconciliations.Select(item => item.Id).ToList();
        var signoffs = await _db.BankReconciliationSignoffs.AsNoTracking()
            .Where(item => reconciliationIds.Contains(item.BankReconciliationId))
            .ToDictionaryAsync(item => item.BankReconciliationId, ct);
        var transactionSnapshots = await _db.BankTransactions.AsNoTracking()
            .Where(item => item.ReconciliationId != null &&
                reconciliationIds.Contains(item.ReconciliationId.Value))
            .OrderBy(item => item.Id)
            .Select(item => new
            {
                item.Id, item.ReconciliationId, item.TransactionDate, item.Amount,
                item.MatchedJournalLineId, item.ReconciledAt
            })
            .ToListAsync(ct);
        var problems = new List<string>();
        foreach (var account in accounts)
        {
            var accountReconciliations = reconciliations
                .Where(item => item.BankAccountId == account.Id)
                .ToArray();
            var cursor = period.PeriodStart;
            foreach (var reconciliation in accountReconciliations)
            {
                if (reconciliation.StatementFrom > cursor)
                    break;
                if (reconciliation.Status != "Completed")
                    problems.Add($"Bank reconciliation {reconciliation.Id} is not completed.");
                if (!signoffs.TryGetValue(reconciliation.Id, out var signoff) ||
                    signoff.SignedOffByUserId == reconciliation.CompletedByUserId ||
                    reconciliation.SignedOffByUserId != signoff.SignedOffByUserId ||
                    reconciliation.SignedOffAt != signoff.SignedOffAt)
                    problems.Add($"Bank reconciliation {reconciliation.Id} lacks independent sign-off.");
                var txns = transactionSnapshots.Where(item => item.ReconciliationId == reconciliation.Id).ToArray();
                if (txns.Any(item => item.MatchedJournalLineId is null || item.ReconciledAt is null) ||
                    reconciliation.OpeningBalance + txns.Sum(item => item.Amount) != reconciliation.ClosingBalance)
                    problems.Add($"Bank reconciliation {reconciliation.Id} no longer agrees to its statement transactions.");
                if (reconciliation.StatementTo >= cursor)
                {
                    if (reconciliation.StatementTo == DateOnly.MaxValue)
                    {
                        cursor = DateOnly.MaxValue;
                        break;
                    }
                    cursor = reconciliation.StatementTo.AddDays(1);
                }
                if (cursor > period.PeriodEnd)
                    break;
            }
            if (accountReconciliations.Length == 0 || cursor <= period.PeriodEnd)
                problems.Add($"Bank account {account.Name} has a statement coverage gap for this period.");
        }
        var passed = problems.Count == 0;
        var bankResult = accounts.Count == 0 ? "NotApplicable" : passed ? "Pass" : "Fail";
        Add(checks, "bank-reconciliations", bankResult,
            accounts.Count == 0
                ? "No active venue-scoped bank accounts require reconciliation."
                : passed
                    ? "Every relevant bank account is covered by completed and independently signed-off statements."
                    : string.Join(" ", problems.Distinct(StringComparer.Ordinal)),
            new
            {
                period.PeriodStart,
                period.PeriodEnd,
                Accounts = accounts.Select(item => new { item.Id, item.Name, item.VenueId }),
                Reconciliations = reconciliations.Select(item => new
                {
                    item.Id, item.BankAccountId, item.StatementFrom, item.StatementTo,
                    item.Status, item.OpeningBalance, item.ClosingBalance,
                    item.CompletedByUserId, item.SignedOffByUserId, item.SignedOffAt,
                    Signoff = signoffs.GetValueOrDefault(item.Id)
                }),
                Transactions = transactionSnapshots
            });
    }

    private async Task AddInventoryCheckAsync(
        List<CheckDraft> checks,
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        var hasStock = await _db.InventoryItems.AsNoTracking()
            .AnyAsync(item => venueId == null || item.VenueId == venueId, ct);
        var completedCounts = await _db.InventoryCounts.AsNoTracking()
            .Where(item => item.Status == "Completed" &&
                item.CompletedAt >= StartOfDay(period.PeriodStart) &&
                item.CompletedAt < StartOfDay(period.PeriodEnd.AddDays(1)) &&
                (venueId == null || item.VenueId == venueId))
            .OrderBy(item => item.Id)
            .ToListAsync(ct);
        var countIds = completedCounts.Select(item => item.Id).ToList();
        var lines = await _db.InventoryCountLines.AsNoTracking()
            .Where(item => countIds.Contains(item.InventoryCountId))
            .OrderBy(item => item.Id)
            .Select(item => new
            {
                item.InventoryCountId, item.InventoryItemId, item.IsCounted,
                item.SystemQuantity, item.CountedQuantity, item.VarianceValue
            })
            .ToListAsync(ct);
        var problems = new List<string>();
        if (hasStock && completedCounts.Count == 0)
            problems.Add("No completed inventory count exists in the period.");
        if (completedCounts.Any(item => item.ApprovedAt is null || item.ApprovedByUserId is null))
            problems.Add("Every inventory count must be independently approved.");
        if (lines.Any(item => !item.IsCounted))
            problems.Add("An inventory count contains uncounted lines.");
        if (completedCounts.Count > 0 && lines.Count == 0)
            problems.Add("Completed inventory counts have no recorded lines.");
        var passed = problems.Count == 0;
        var inventoryResult = !hasStock && completedCounts.Count == 0
            ? "NotApplicable"
            : passed ? "Pass" : "Fail";
        Add(checks, "inventory-reconciliation", inventoryResult,
            !hasStock && completedCounts.Count == 0
                ? "No inventory items are configured in this scope; stocktake is not applicable."
                : passed
                    ? "Inventory counts are complete and independently approved; the inventory control-account check is reported separately."
                    : string.Join(" ", problems),
            new
            {
                period.PeriodStart,
                period.PeriodEnd,
                HasStock = hasStock,
                Counts = completedCounts.Select(item => new
                {
                    item.Id, item.VenueId, item.CompletedAt, item.ApprovedByUserId, item.ApprovedAt,
                    item.JournalEntryId
                }),
                Lines = lines
            });
    }

    private async Task AddUnallocatedCheckAsync(
        List<CheckDraft> checks,
        AccountingPeriod period,
        Guid? venueId,
        CancellationToken ct)
    {
        if (venueId is null)
            return;
        var unallocated = await (
                from entry in _db.JournalEntries.AsNoTracking()
                join line in _db.JournalLines.AsNoTracking() on entry.Id equals line.JournalEntryId
                where entry.Status == "Posted" && entry.VenueId == null &&
                    entry.JournalDate >= period.PeriodStart && entry.JournalDate <= period.PeriodEnd
                group line by entry.Id into lines
                select new
                {
                    JournalId = lines.Key,
                    Debit = lines.Sum(line => line.Debit),
                    Credit = lines.Sum(line => line.Credit)
                })
            .OrderBy(item => item.JournalId)
            .ToListAsync(ct);
        var currency = await GetBaseCurrencyAsync(ct);
        Add(checks, "unallocated-tenant-wide", unallocated.Count == 0 ? "Pass" : "Warning",
            unallocated.Count == 0
                ? "No tenant-wide journal amounts are unallocated to this venue."
                : "Tenant-wide journal amounts are excluded from this venue baseline and are covered by the tenant-wide assessment.",
            new
            {
                Label = "unallocated",
                Currency = currency,
                Debit = unallocated.Sum(item => item.Debit),
                Credit = unallocated.Sum(item => item.Credit),
                Journals = unallocated
            });
    }

    private async Task<Dictionary<Guid, decimal>> CurrentGlBalancesAsync(
        Guid[] accountIds,
        DateOnly through,
        Guid? venueId,
        CancellationToken ct)
    {
        if (accountIds.Length == 0)
            return [];
        var scopedAccountIds = accountIds.ToList();
        var raw = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where scopedAccountIds.Contains(line.AccountId) &&
                    entry.Status == "Posted" && entry.JournalDate <= through &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by line.AccountId into accountLines
                select new
                {
                    AccountId = accountLines.Key,
                    Debit = accountLines.Sum(line => line.Debit),
                    Credit = accountLines.Sum(line => line.Credit)
                })
            .ToListAsync(ct);
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => scopedAccountIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        return raw.ToDictionary(item => item.AccountId, item =>
            accounts[item.AccountId].NormalBalance == "Credit"
                ? item.Credit - item.Debit
                : item.Debit - item.Credit);
    }

    private async Task<string> GetBaseCurrencyAsync(CancellationToken ct) =>
        await _db.TenantFinanceSettings.AsNoTracking()
            .Select(item => item.BaseCurrencyCode)
            .FirstOrDefaultAsync(ct) ?? string.Empty;

    private static DateTimeOffset StartOfDay(DateOnly date) =>
        new(date.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

    private static void Add(
        List<CheckDraft> checks,
        string key,
        bool passed,
        string reason,
        object evidence) =>
        Add(checks, key, passed ? "Pass" : "Fail", reason, evidence);

    private static void Add(
        List<CheckDraft> checks,
        string key,
        string result,
        string reason,
        object evidence) =>
        checks.Add(new CheckDraft(key, result, reason, JsonSerializer.Serialize(evidence, JsonOptions)));

    private static string Fingerprint(IEnumerable<CheckDraft> checks)
    {
        var canonical = string.Join('\n', checks
            .OrderBy(item => item.Key, StringComparer.Ordinal)
            .Select(item => $"{item.Key}\n{item.Result}\n{item.Reason}\n{item.EvidenceJson}"));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
    }

    private static FinanceDataReadinessAssessmentView ToView(
        FinanceDataReadinessAssessment assessment,
        IEnumerable<CheckDraft> checks,
        bool isStale,
        string? staleReason) =>
        new(assessment.Id, assessment.PeriodId, assessment.VenueId, isStale ? "Provisional" : assessment.Status,
            assessment.EvaluatedAt, assessment.EvaluatedByUserId, assessment.EvidenceFingerprint, isStale, staleReason,
            checks.Select(check => new FinanceDataReadinessEvidenceView(
                null, check.Key, check.Result, check.Reason,
                JsonDocument.Parse(check.EvidenceJson).RootElement.Clone(), assessment.EvaluatedAt)).ToArray());

    private static FinanceDataReadinessAssessmentView ToView(
        FinanceDataReadinessAssessment assessment,
        IEnumerable<FinanceDataReadinessEvidence> checks,
        bool isStale,
        string? staleReason) =>
        new(assessment.Id, assessment.PeriodId, assessment.VenueId, isStale ? "Provisional" : assessment.Status,
            assessment.EvaluatedAt, assessment.EvaluatedByUserId, assessment.EvidenceFingerprint, isStale, staleReason,
            checks.Select(item => new FinanceDataReadinessEvidenceView(
                item.Id, item.CheckKey, item.Result, item.Reason,
                JsonDocument.Parse(item.EvidenceJson).RootElement.Clone(), item.CreatedAt)).ToArray());

    private static CheckDraft ToCheck(FinanceDataReadinessEvidence item) =>
        new(item.CheckKey, item.Result, item.Reason, item.EvidenceJson);

    private sealed record CheckDraft(string Key, string Result, string Reason, string EvidenceJson);
}
