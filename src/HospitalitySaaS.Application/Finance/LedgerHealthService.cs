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
    IReadOnlyList<LedgerHealthFinding> Findings,
    string? FailureReason = null);

public sealed record ScopedLedgerHealthReport(
    Guid Id,
    Guid PeriodId,
    Guid? VenueId,
    DateTimeOffset RunAt,
    string Status,
    int FindingCount,
    IReadOnlyList<LedgerHealthFinding> Findings,
    string? FailureReason = null);

public sealed class LedgerHealthService
{
    private const int MaximumFindingsPerRun = 1000;
    private const int MaximumFailureReasonLength = 2000;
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

        var now = DateTimeOffset.UtcNow;
        var run = new LedgerHealthRun
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            RunAt = now,
            Status = "Running",
            FindingCount = 0,
            CreatedByUserId = actorUserId
        };
        _db.LedgerHealthRuns.Add(run);
        await _db.SaveChangesAsync(ct);

        try
        {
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
            foreach (var item in controlVariances)
            {
                findings.Add(Finding(
                    tenantId,
                    "ControlVariance",
                    item.ReconciliationType,
                    item.ReconciliationId,
                    $"Account {item.AccountId} has a control-account variance of {item.Variance}.",
                    DateTimeOffset.UtcNow));
            }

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

            if (findings.Count < MaximumFindingsPerRun)
                findings.AddRange(await FindMissingPostingFindingsAsync(tenantId, findings.Count, ct));

            run.Status = findings.Count == 0 ? "Healthy" : "Findings";
            run.FindingCount = findings.Count;
            foreach (var finding in findings)
            {
                finding.RunId = run.Id;
                finding.CreatedAt = now;
            }
            _db.LedgerHealthFindings.AddRange(findings);
            await _db.SaveChangesAsync(ct);
            return new LedgerHealthReport(run.Id, run.RunAt, run.Status, run.FindingCount, findings);
        }
        catch (OperationCanceledException)
        {
            run.Status = "Failed";
            run.FailureReason = "Ledger-health run was canceled.";
            await _db.SaveChangesAsync(CancellationToken.None);
            throw;
        }
        catch (Exception exception)
        {
            foreach (var entry in _db.ChangeTracker.Entries<LedgerHealthFinding>()
                         .Where(entry => entry.State == EntityState.Added)
                         .ToArray())
                entry.State = EntityState.Detached;

            run.Status = "Failed";
            run.FindingCount = 0;
            run.FailureReason = LimitFailureReason(DescribeFailure(exception));
            await _db.SaveChangesAsync(ct);
            return new LedgerHealthReport(
                run.Id, run.RunAt, run.Status, run.FindingCount, Array.Empty<LedgerHealthFinding>(),
                run.FailureReason);
        }
    }

    public async Task<ScopedLedgerHealthReport> RunScopedAsync(
        Guid periodId,
        Guid? venueId,
        Guid? actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            throw new InvalidOperationException("No tenant resolved for ledger health.");

        var period = await _db.AccountingPeriods.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == periodId, ct);
        if (period is null || (period.VenueId is Guid periodVenueId && periodVenueId != venueId))
            throw new InvalidOperationException("Accounting period was not found in the requested venue scope.");
        if (venueId is Guid requestedVenueId &&
            !await _db.Venues.AnyAsync(item => item.Id == requestedVenueId, ct))
            throw new InvalidOperationException("Venue not found in this tenant.");

        var run = new LedgerHealthRun
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            PeriodId = periodId,
            VenueId = venueId,
            RunAt = DateTimeOffset.UtcNow,
            Status = "Running",
            CreatedByUserId = actorUserId
        };
        _db.LedgerHealthRuns.Add(run);
        await _db.SaveChangesAsync(ct);

        try
        {
            var findings = new List<LedgerHealthFinding>();
            var journals = _db.JournalEntries.AsNoTracking()
                .Where(entry => entry.JournalDate >= period.PeriodStart &&
                    entry.JournalDate <= period.PeriodEnd &&
                    (venueId == null || entry.VenueId == venueId ||
                     _db.JournalLines.Any(line => line.JournalEntryId == entry.Id && line.VenueId == venueId)));
            var unbalanced = await (
                    from entry in journals
                    join line in _db.JournalLines.AsNoTracking() on entry.Id equals line.JournalEntryId
                    where entry.Status == "Posted"
                    group line by new { entry.Id, entry.SourceType, entry.SourceId } into lines
                    where lines.Sum(line => line.Debit) != lines.Sum(line => line.Credit)
                    select new
                    {
                        lines.Key.Id, lines.Key.SourceType, lines.Key.SourceId,
                        Debit = lines.Sum(line => line.Debit), Credit = lines.Sum(line => line.Credit)
                    })
                .Take(MaximumFindingsPerRun)
                .ToListAsync(ct);
            findings.AddRange(unbalanced.Select(item => Finding(
                tenantId, "UnbalancedJournal", item.SourceType, item.SourceId ?? item.Id,
                $"Posted journal debits {item.Debit} do not equal credits {item.Credit}.", run.RunAt)));

            var missingLinks = await journals
                .Where(entry => entry.Status == "Posted" && entry.SourceId != null &&
                    !_db.AccountingSourceJournalLinks.Any(link =>
                        link.SourceType == entry.SourceType && link.SourceId == entry.SourceId &&
                        link.JournalEntryId == entry.Id))
                .Select(entry => new { entry.Id, entry.SourceType, entry.SourceId })
                .Take(MaximumFindingsPerRun - findings.Count)
                .ToListAsync(ct);
            findings.AddRange(missingLinks.Select(item => Finding(
                tenantId, "MissingSourceLink", item.SourceType, item.SourceId,
                $"Posted journal {item.Id} has no source-to-journal link.", run.RunAt)));

            var pending = await _db.AccountingPostingRequests.AsNoTracking()
                .Where(request => request.JournalDate >= period.PeriodStart &&
                    request.JournalDate <= period.PeriodEnd &&
                    (venueId == null || request.VenueId == venueId) &&
                    request.Status != "Posted")
                .Select(request => new
                {
                    request.EventType, request.SourceType, request.SourceId,
                    request.Status, request.LastError
                })
                .Take(MaximumFindingsPerRun - findings.Count)
                .ToListAsync(ct);
            findings.AddRange(pending.Select(item => Finding(
                tenantId, "PendingPosting", item.SourceType, item.SourceId,
                $"Posting event {item.EventType} is {item.Status}. {item.LastError}".Trim(), run.RunAt)));

            var sources = await journals
                .Where(entry => entry.Status == "Posted" && entry.SourceId != null &&
                    entry.SourceType != "manual")
                .Select(entry => new { entry.SourceType, entry.SourceId })
                .Take(MaximumFindingsPerRun - findings.Count)
                .ToListAsync(ct);
            var sourceChecks = await _sourceExistence.CheckAsync(
                sources.Select(item => new AccountingSourceReference(item.SourceType, item.SourceId!.Value))
                    .ToArray(), ct);
            findings.AddRange(sourceChecks.Where(item => !item.IsSupported || !item.Exists)
                .Take(MaximumFindingsPerRun - findings.Count)
                .Select(item => Finding(
                    tenantId,
                    item.IsSupported ? "OrphanSource" : "UnverifiableSource",
                    item.Source.SourceType,
                    item.Source.SourceId,
                    item.IsSupported
                        ? $"Posted journal source {item.Source.SourceType}/{item.Source.SourceId} no longer exists in its tenant source table."
                        : $"Posted journal source type '{item.Source.SourceType}' has no source-document resolver.",
                    run.RunAt)));

            run.Status = findings.Count == 0 ? "Healthy" : "Findings";
            run.FindingCount = findings.Count;
            foreach (var finding in findings)
                finding.RunId = run.Id;
            _db.LedgerHealthFindings.AddRange(findings);
            await _db.SaveChangesAsync(ct);
            return new ScopedLedgerHealthReport(
                run.Id, periodId, venueId, run.RunAt, run.Status, run.FindingCount, findings);
        }
        catch (OperationCanceledException)
        {
            run.Status = "Failed";
            run.FailureReason = "Scoped ledger-health run was canceled.";
            await _db.SaveChangesAsync(CancellationToken.None);
            throw;
        }
        catch (Exception exception)
        {
            foreach (var entry in _db.ChangeTracker.Entries<LedgerHealthFinding>()
                         .Where(entry => entry.State == EntityState.Added)
                         .ToArray())
                entry.State = EntityState.Detached;
            run.Status = "Failed";
            run.FailureReason = LimitFailureReason(DescribeFailure(exception));
            await _db.SaveChangesAsync(ct);
            return new ScopedLedgerHealthReport(
                run.Id, periodId, venueId, run.RunAt, run.Status, 0,
                Array.Empty<LedgerHealthFinding>(), run.FailureReason);
        }
    }

    public async Task<LedgerHealthReport> RecordFailedRunAsync(string failureReason, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            throw new InvalidOperationException("No tenant resolved for ledger health.");

        foreach (var entry in _db.ChangeTracker.Entries<LedgerHealthFinding>()
                     .Where(entry => entry.State == EntityState.Added)
                     .ToArray())
            entry.State = EntityState.Detached;

        var existingRunEntry = _db.ChangeTracker.Entries<LedgerHealthRun>()
            .FirstOrDefault(entry =>
                entry.Entity.TenantId == tenantId && entry.Entity.Status == "Running");
        var run = existingRunEntry?.Entity;
        if (run is null)
        {
            run = new LedgerHealthRun
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                RunAt = DateTimeOffset.UtcNow,
                Status = "Running",
                FindingCount = 0
            };
            _db.LedgerHealthRuns.Add(run);
            await _db.SaveChangesAsync(ct);
        }
        else if (existingRunEntry!.State == EntityState.Added)
        {
            run.FindingCount = 0;
            run.FailureReason = null;
            await _db.SaveChangesAsync(ct);
        }
        run.Status = "Failed";
        run.FindingCount = 0;
        run.FailureReason = LimitFailureReason(failureReason);
        await _db.SaveChangesAsync(ct);
        return new LedgerHealthReport(run.Id, run.RunAt, run.Status, 0,
            Array.Empty<LedgerHealthFinding>(), run.FailureReason);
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
        return new LedgerHealthReport(
            run.Id, run.RunAt, run.Status, run.FindingCount, findings, run.FailureReason);
    }

    private async Task<IReadOnlyList<LedgerHealthFinding>> FindMissingPostingFindingsAsync(
        Guid tenantId,
        int existingFindingCount,
        CancellationToken ct)
    {
        var limit = MaximumFindingsPerRun - existingFindingCount;
        var candidates = new List<MissingPostingCandidate>();

        candidates.AddRange(await _db.Payments.AsNoTracking()
            .Where(item => item.Status == PaymentRecordStatus.Succeeded && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "order_payment", item.Id, null, "A succeeded POS payment has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.Payments.AsNoTracking()
            .Where(item => item.Status == PaymentRecordStatus.Refunded && item.RefundJournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "order_refund", item.Id, null, "A refunded POS payment has no refund posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.Orders.AsNoTracking()
            .Where(item => item.PaymentStatus == PaymentStatus.Paid &&
                !_db.Payments.Any(payment => payment.OrderId == item.Id) &&
                !_db.GiftCardTransactions.Any(giftCardTransaction =>
                    giftCardTransaction.ReferenceOrderId == item.Id &&
                    giftCardTransaction.Type == GiftCardTransactionType.Redemption))
            .Select(item => new MissingPostingCandidate(
                "order", item.Id, null, "A paid POS order has no payment record or source journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.Orders.AsNoTracking()
            .Where(item => _db.InventoryCostTransactions.Any(transaction =>
                transaction.SourceId == item.Id &&
                (transaction.SourceType == "pos_sale" || transaction.SourceType == "restock") &&
                transaction.ValueDelta != 0))
            .Select(item => new MissingPostingCandidate(
                "inventory_cogs", item.Id, null, "An order with valued stock movements has no COGS journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.ArInvoices.AsNoTracking()
            .Where(item => item.JournalEntryId == null && item.AccountingBasis == "Accrual" &&
                item.Status != "Draft" && item.Status != "Cancelled")
            .Select(item => new MissingPostingCandidate(
                "ar_invoice", item.Id, item.IdempotencyKey, "An issued accrual AR invoice has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.ApInvoices.AsNoTracking()
            .Where(item => item.JournalEntryId == null && item.AccountingBasis == "Accrual" &&
                item.Status != "Draft" && item.Status != "Cancelled")
            .Select(item => new MissingPostingCandidate(
                "ap_invoice", item.Id, item.IdempotencyKey, "An issued accrual AP invoice has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.ArReceipts.AsNoTracking()
            .Where(item => item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "ar_receipt", item.Id, item.IdempotencyKey, "An AR receipt has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.ApPayments.AsNoTracking()
            .Where(item => item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "ap_payment", item.Id, item.IdempotencyKey, "An AP payment has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.PayrollRuns.AsNoTracking()
            .Where(item =>
                (item.Status == PayrollRunStatus.Finalized || item.Status == PayrollRunStatus.Paid) &&
                item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "payroll_accrual", item.Id, null, "A finalized payroll run has no accrual journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.PayrollRuns.AsNoTracking()
            .Where(item => item.Status == PayrollRunStatus.Paid && item.PaymentJournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "payroll_payment", item.Id, null, "A paid payroll run has no payout journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.PurchaseOrderReceipts.AsNoTracking()
            .Where(item => item.Status == "Posted" && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "purchase_order_receipt", item.Id, item.IdempotencyKey, "A posted purchase receipt has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.InventoryWasteDocuments.AsNoTracking()
            .Where(item => item.Status == "Posted" && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "inventory_waste", item.Id, null, "An approved inventory waste document has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.InventoryCounts.AsNoTracking()
            .Where(item => item.Status == "Completed" && item.JournalEntryId == null &&
                _db.InventoryCountLines.Any(line =>
                    line.InventoryCountId == item.Id && line.VarianceValue != null && line.VarianceValue != 0))
            .Select(item => new MissingPostingCandidate(
                "stocktake_adjustment", item.Id, null, "A completed stocktake with a variance has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await (
                from transfer in _db.InventoryTransfers.AsNoTracking()
                join sourceLocation in _db.InventoryLocations.AsNoTracking()
                    on transfer.SourceLocationId equals sourceLocation.Id
                join destinationLocation in _db.InventoryLocations.AsNoTracking()
                    on transfer.DestinationLocationId equals destinationLocation.Id
                join sourceEntity in _db.InventoryEntityMappings.AsNoTracking()
                    on new { transfer.TenantId, sourceLocation.VenueId }
                    equals new { sourceEntity.TenantId, sourceEntity.VenueId }
                join destinationEntity in _db.InventoryEntityMappings.AsNoTracking()
                    on new { transfer.TenantId, destinationLocation.VenueId }
                    equals new { destinationEntity.TenantId, destinationEntity.VenueId }
                where transfer.Status == "Received" &&
                    transfer.DestinationJournalEntryId == null &&
                    sourceEntity.EntityCode != destinationEntity.EntityCode &&
                    _db.InventoryTransferLines.Any(line =>
                        line.TransferId == transfer.Id && line.ReceivedQuantity > 0 &&
                        line.UnitCost != null && line.UnitCost > 0)
                select new MissingPostingCandidate(
                    "inventory_transfer_interentity",
                    transfer.Id,
                    transfer.Id,
                    "An inter-entity inventory transfer with value has no destination journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.FolioCharges.AsNoTracking()
            .Where(item => item.JournalEntryId == null && item.VoidedAt == null)
            .Select(item => new MissingPostingCandidate(
                "hotel_folio_charge", item.Id, item.IdempotencyKey, "A folio charge has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.FolioPayments.AsNoTracking()
            .Where(item => item.Status == "Posted" && item.VoidedAt == null && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                item.IsDeposit ? "hotel_deposit" : "hotel_folio_payment",
                item.Id, item.IdempotencyKey, "A posted folio payment has no posting request or journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.HotelNightAudits.AsNoTracking()
            .Where(item => item.ClosedAt != null && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "hotel_night_audit", item.Id, null, "A closed hotel night audit has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.BookingPaymentAttempts.AsNoTracking()
            .Where(item => item.BookingType == BookingPaymentType.TableReservation &&
                item.Status == BookingPaymentAttemptStatus.Succeeded && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "table_reservation_deposit", item.Id, null, "A succeeded table deposit has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.BookingPaymentAttempts.AsNoTracking()
            .Where(item => item.BookingType == BookingPaymentType.TableReservation &&
                item.Status == BookingPaymentAttemptStatus.Refunded && item.RefundJournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "table_reservation_refund", item.Id, null, "A refunded table deposit has no refund journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.GiftCardTransactions.AsNoTracking()
            .Where(item => item.Type != GiftCardTransactionType.Adjustment && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "gift_card_" + item.Type.ToString().ToLower(),
                item.Id, null, "A gift-card financial transaction has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.MealOrders.AsNoTracking()
            .Where(item => item.Status == "SERVED" && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "meal_order_service", item.Id, null, "A served meal order has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.CreditLedger.AsNoTracking()
            .Where(item => item.TransactionType == "TOP_UP" && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "meal_credit_top_up", item.Id, null, "A meal-credit top-up has no journal."))
            .Take(limit)
            .ToListAsync(ct));
        candidates.AddRange(await _db.EntityInvoices.AsNoTracking()
            .Where(item => item.Status == "PAID" && item.JournalEntryId == null)
            .Select(item => new MissingPostingCandidate(
                "meal_invoice_payment", item.Id, null, "A paid meal-contract invoice has no journal."))
            .Take(limit)
            .ToListAsync(ct));

        var boundedCandidates = candidates.Take(limit).ToArray();
        if (boundedCandidates.Length == 0)
            return Array.Empty<LedgerHealthFinding>();

        var sourceTypes = boundedCandidates.Select(item => item.SourceType).Distinct().ToArray();
        var sourceIds = boundedCandidates.Select(item => item.SourceId).Distinct().ToArray();
        var idempotencyKeys = boundedCandidates
            .Where(item => item.IdempotencyKey.HasValue)
            .Select(item => item.IdempotencyKey!.Value)
            .Distinct()
            .ToArray();
        var matchingJournals = await _db.JournalEntries.AsNoTracking()
            .Where(item => Enumerable.Contains(sourceTypes, item.SourceType) &&
                ((item.SourceId != null && Enumerable.Contains(sourceIds, item.SourceId.Value)) ||
                 (item.IdempotencyKey != null && Enumerable.Contains(idempotencyKeys, item.IdempotencyKey.Value))))
            .Select(item => new { item.SourceType, item.SourceId, item.IdempotencyKey })
            .ToListAsync(ct);
        var matchingRequests = await _db.AccountingPostingRequests.AsNoTracking()
            .Where(item => Enumerable.Contains(sourceTypes, item.SourceType) &&
                (Enumerable.Contains(sourceIds, item.SourceId) ||
                 Enumerable.Contains(idempotencyKeys, item.IdempotencyKey)))
            .Select(item => new { item.SourceType, item.SourceId, item.IdempotencyKey })
            .ToListAsync(ct);
        var journalSourceKeys = matchingJournals
            .Where(item => item.SourceId.HasValue)
            .Select(item => (item.SourceType, item.SourceId!.Value))
            .ToHashSet();
        var requestSourceKeys = matchingRequests
            .Select(item => (item.SourceType, item.SourceId))
            .ToHashSet();
        var journalIdempotencyKeys = matchingJournals
            .Where(item => item.IdempotencyKey.HasValue)
            .Select(item => (item.SourceType, item.IdempotencyKey!.Value))
            .ToHashSet();
        var requestIdempotencyKeys = matchingRequests
            .Select(item => (item.SourceType, item.IdempotencyKey))
            .ToHashSet();

        return boundedCandidates
            .Where(item =>
                !journalSourceKeys.Contains((item.SourceType, item.SourceId)) &&
                !requestSourceKeys.Contains((item.SourceType, item.SourceId)) &&
                (!item.IdempotencyKey.HasValue ||
                 (!journalIdempotencyKeys.Contains((item.SourceType, item.IdempotencyKey.Value)) &&
                  !requestIdempotencyKeys.Contains((item.SourceType, item.IdempotencyKey.Value)))))
            .Select(item => Finding(
                tenantId,
                "MissingPosting",
                item.SourceType,
                item.SourceId,
                item.Details))
            .ToArray();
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

    private static string LimitFailureReason(string failureReason) =>
        string.IsNullOrWhiteSpace(failureReason)
            ? "Ledger-health run failed without an error message."
            : failureReason.Length <= MaximumFailureReasonLength
                ? failureReason
                : failureReason[..MaximumFailureReasonLength];

    private static string DescribeFailure(Exception exception)
    {
        var rootCause = exception.GetBaseException();
        return ReferenceEquals(rootCause, exception)
            ? exception.Message
            : $"{exception.Message} Root cause: {rootCause.Message}";
    }

    private sealed record MissingPostingCandidate(
        string SourceType,
        Guid SourceId,
        Guid? IdempotencyKey,
        string Details);
}
