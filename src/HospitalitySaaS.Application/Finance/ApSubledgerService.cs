using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record ApAgingLine(
    Guid SupplierId,
    string SupplierName,
    string CurrencyCode,
    decimal Current,
    decimal Days1To30,
    decimal Days31To60,
    decimal Days61To90,
    decimal Over90,
    decimal Total);

public sealed record ApControlBalanceLine(
    Guid AccountId,
    string AccountCode,
    string AccountName,
    decimal SubledgerBalance,
    decimal GeneralLedgerBalance,
    decimal Variance);

public sealed record ApSubledgerMovementView(
    Guid Id,
    string SourceType,
    Guid SourceId,
    Guid JournalEntryId,
    Guid AccountId,
    string CurrencyCode,
    decimal SignedDocumentAmount,
    decimal SignedBaseAmount,
    DateOnly PostingDate);

public sealed class ApSubledgerService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public ApSubledgerService(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<IReadOnlyList<ApAgingLine>> GetAgingAsync(DateOnly asOfDate, CancellationToken ct)
    {
        var invoices = await _db.ApInvoices.AsNoTracking()
            .Where(item => item.Balance > 0 &&
                (item.Status == "Open" || item.Status == "Partial") &&
                item.InvoiceDate <= asOfDate &&
                item.SupplierId != null)
            .Join(_db.Suppliers.AsNoTracking(),
                invoice => invoice.SupplierId,
                supplier => supplier.Id,
                (invoice, supplier) => new
                {
                    supplier.Id,
                    SupplierName = supplier.Name,
                    invoice.CurrencyCode,
                    invoice.Balance,
                    invoice.DueDate
                })
            .ToListAsync(ct);

        return invoices
            .GroupBy(item => new { item.Id, item.SupplierName, item.CurrencyCode })
            .Select(group =>
            {
                var current = 0m;
                var days1To30 = 0m;
                var days31To60 = 0m;
                var days61To90 = 0m;
                var over90 = 0m;
                foreach (var invoice in group)
                {
                    var age = invoice.DueDate is null || invoice.DueDate.Value >= asOfDate
                        ? 0
                        : asOfDate.DayNumber - invoice.DueDate.Value.DayNumber;
                    if (age == 0) current += invoice.Balance;
                    else if (age <= 30) days1To30 += invoice.Balance;
                    else if (age <= 60) days31To60 += invoice.Balance;
                    else if (age <= 90) days61To90 += invoice.Balance;
                    else over90 += invoice.Balance;
                }
                return new ApAgingLine(
                    group.Key.Id,
                    group.Key.SupplierName,
                    group.Key.CurrencyCode,
                    current,
                    days1To30,
                    days31To60,
                    days61To90,
                    over90,
                    current + days1To30 + days31To60 + days61To90 + over90);
            })
            .OrderBy(item => item.SupplierName)
            .ThenBy(item => item.CurrencyCode)
            .ToList();
    }

    public async Task<IReadOnlyList<ApSubledgerMovementView>> GetSupplierStatementAsync(
        Guid supplierId,
        DateOnly? from,
        DateOnly? to,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return [];
        var invoiceIds = await _db.ApInvoices.AsNoTracking()
            .Where(item => item.SupplierId == supplierId)
            .Select(item => item.Id)
            .ToListAsync(ct);
        if (invoiceIds.Count == 0)
            return [];

        var paymentIds = await _db.ApPayments.AsNoTracking()
            .Where(item => invoiceIds.Contains(item.InvoiceId))
            .Select(item => item.Id)
            .ToListAsync(ct);
        var applicationIds = await _db.SupplierAdvanceApplications.AsNoTracking()
            .Where(item => invoiceIds.Contains(item.InvoiceId))
            .Select(item => item.Id)
            .ToListAsync(ct);
        var movementQuery = _db.ApSubledgerMovements.AsNoTracking()
            .Where(item =>
                item.SourceType == "ap_invoice" && invoiceIds.Contains(item.SourceId) ||
                item.SourceType == "ap_credit_note" && invoiceIds.Contains(item.SourceId) ||
                item.SourceType == "ap_debit_note" && invoiceIds.Contains(item.SourceId) ||
                item.SourceType == "ap_payment" && paymentIds.Contains(item.SourceId) ||
                item.SourceType == "ap_advance_application" && applicationIds.Contains(item.SourceId));
        if (from is not null)
            movementQuery = movementQuery.Where(item => item.PostingDate >= from.Value);
        if (to is not null)
            movementQuery = movementQuery.Where(item => item.PostingDate <= to.Value);
        return await movementQuery
            .OrderBy(item => item.PostingDate)
            .ThenBy(item => item.CreatedAt)
            .Select(item => new ApSubledgerMovementView(
                item.Id,
                item.SourceType,
                item.SourceId,
                item.JournalEntryId,
                item.AccountId,
                item.CurrencyCode,
                item.SignedDocumentAmount,
                item.SignedBaseAmount,
                item.PostingDate))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<ApControlBalanceLine>> GetControlBalancesAsync(
        DateOnly asOfDate,
        CancellationToken ct)
    {
        var subledgerRows = await _db.ApSubledgerMovements.AsNoTracking()
            .Where(item => item.PostingDate <= asOfDate)
            .GroupBy(item => item.AccountId)
            .Select(group => new
            {
                AccountId = group.Key,
                Balance = group.Sum(item => item.SignedBaseAmount)
            })
            .ToListAsync(ct);
        var accountIds = subledgerRows.Select(item => item.AccountId).Distinct().ToList();
        if (accountIds.Count == 0)
            return [];
        var glByAccount = new Dictionary<Guid, decimal>();
        var accountById = new Dictionary<Guid, (string Code, string Name)>();
        foreach (var accountId in accountIds)
        {
            var glBalance = await (
                    from line in _db.JournalLines.AsNoTracking()
                    join entry in _db.JournalEntries.AsNoTracking()
                        on line.JournalEntryId equals entry.Id
                    where line.AccountId == accountId &&
                        entry.Status == "Posted" &&
                        entry.JournalDate <= asOfDate
                    select line.Credit - line.Debit)
                .SumAsync(ct);
            glByAccount[accountId] = glBalance;
            var account = await _db.ChartOfAccounts.AsNoTracking()
                .Where(item => item.Id == accountId)
                .Select(item => new { item.Code, item.Name })
                .FirstOrDefaultAsync(ct);
            if (account is not null)
                accountById[accountId] = (account.Code, account.Name);
        }
        return subledgerRows
            .Where(item => accountById.ContainsKey(item.AccountId))
            .Select(item =>
            {
                var gl = glByAccount.GetValueOrDefault(item.AccountId);
                var account = accountById[item.AccountId];
                return new ApControlBalanceLine(
                    item.AccountId,
                    account.Code,
                    account.Name,
                    item.Balance,
                    gl,
                    gl - item.Balance);
            })
            .OrderBy(item => item.AccountCode)
            .ToList();
    }

    public async Task<FinanceOperationResult> CreateReconciliationAsync(
        DateOnly asOfDate,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (actorUserId == Guid.Empty)
            return new(false, "An authenticated user is required.");
        var lines = await GetControlBalancesAsync(asOfDate, ct);
        var balanced = lines.All(item => item.Variance == 0);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var reconciliation = new ApControlReconciliation
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            AsOfDate = asOfDate,
            Status = balanced ? "Balanced" : "Variance",
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.ApControlReconciliations.Add(reconciliation);
        await _db.SaveChangesAsync(ct);
        _db.ApControlReconciliationLines.AddRange(lines.Select(line => new ApControlReconciliationLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ReconciliationId = reconciliation.Id,
            AccountId = line.AccountId,
            SubledgerBalance = line.SubledgerBalance,
            GeneralLedgerBalance = line.GeneralLedgerBalance,
            Variance = line.Variance,
            CreatedAt = DateTimeOffset.UtcNow
        }));
        await _db.SaveChangesAsync(ct);
        _db.ApControlReconciliationEvents.Add(NewEvent(tenantId, reconciliation.Id, actorUserId, "Created", null));
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new(true, null, reconciliation.Id);
    }

    public async Task<FinanceOperationResult> SignOffAsync(
        Guid reconciliationId,
        Guid actorUserId,
        string? note,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new(false, "No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || note?.Length > 500)
            return new(false, "An authenticated signer and a short optional note are required.");
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var reconciliation = await _db.ApControlReconciliations
            .FromSqlInterpolated($"SELECT * FROM ap_control_reconciliations WHERE id = {reconciliationId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (reconciliation is null)
            return new(false, "AP control reconciliation not found.", NotFound: true);
        if (reconciliation.CreatedByUserId == actorUserId)
            return new(false, "The reconciliation creator cannot sign off the same reconciliation.");
        if (reconciliation.Status == "SignedOff")
            return reconciliation.SignedOffByUserId == actorUserId &&
                   string.Equals(reconciliation.SignoffNote, Normalize(note), StringComparison.Ordinal)
                ? new(true, null, reconciliation.Id, AlreadyApplied: true)
                : new(false, "This reconciliation has already been signed off.");
        if (reconciliation.Status != "Balanced")
            return new(false, "An AP control reconciliation with variances cannot be signed off.");

        var currentBalances = await GetControlBalancesAsync(reconciliation.AsOfDate, ct);
        var storedLines = await _db.ApControlReconciliationLines.AsNoTracking()
            .Where(item => item.ReconciliationId == reconciliation.Id)
            .ToListAsync(ct);
        if (currentBalances.Count != storedLines.Count ||
            currentBalances.Any(current => storedLines.All(stored =>
                stored.AccountId != current.AccountId ||
                stored.SubledgerBalance != current.SubledgerBalance ||
                stored.GeneralLedgerBalance != current.GeneralLedgerBalance ||
                stored.Variance != current.Variance)))
            return new(false, "AP control balances changed after this reconciliation was created; create a fresh reconciliation.");

        reconciliation.Status = "SignedOff";
        reconciliation.SignedOffByUserId = actorUserId;
        reconciliation.SignedOffAt = DateTimeOffset.UtcNow;
        reconciliation.SignoffNote = Normalize(note);
        _db.ApControlReconciliationEvents.Add(NewEvent(
            _tenantContext.TenantId!.Value, reconciliation.Id, actorUserId, "SignedOff", reconciliation.SignoffNote));
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new(true, null, reconciliation.Id);
    }

    private static ApControlReconciliationEvent NewEvent(
        Guid tenantId,
        Guid reconciliationId,
        Guid actorUserId,
        string eventType,
        string? note) =>
        new()
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ReconciliationId = reconciliationId,
            ActorUserId = actorUserId,
            EventType = eventType,
            Note = note,
            CreatedAt = DateTimeOffset.UtcNow
        };

    private static string? Normalize(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
