using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record ControlSubledgerBalanceRequest(
    Guid AccountId,
    decimal Balance,
    string? SourceReference);

public sealed record CreateControlReconciliationRequest(
    string ReconciliationType,
    DateOnly AsOfDate,
    Guid? VenueId,
    string CurrencyCode,
    IReadOnlyList<ControlSubledgerBalanceRequest> Lines);

public sealed record ControlReconciliationLineView(
    Guid AccountId,
    string AccountCode,
    string AccountName,
    decimal SubledgerBalance,
    decimal GeneralLedgerBalance,
    decimal Variance,
    string? SourceReference);

public sealed record ControlReconciliationView(
    Guid Id,
    string ReconciliationType,
    DateOnly AsOfDate,
    Guid? VenueId,
    string CurrencyCode,
    string Status,
    Guid CreatedByUserId,
    DateTimeOffset CreatedAt,
    IReadOnlyList<ControlReconciliationLineView> Lines,
    IReadOnlyList<ControlAccountReconciliationEvent> Events);

public static class ControlReconciliationMath
{
    public static decimal NaturalBalance(string normalBalance, decimal debit, decimal credit) =>
        normalBalance == "Credit" ? credit - debit : debit - credit;
}

public sealed class ControlAccountReconciliationService
{
    private static readonly string[] SupportedTypes =
        ["AR", "Inventory", "PayrollLiability", "Deposits", "ProviderSettlement"];

    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly ControlSubledgerBalanceService _subledgerBalances;

    public ControlAccountReconciliationService(
        AppDbContext db,
        ITenantContext tenantContext,
        ControlSubledgerBalanceService? subledgerBalances = null)
    {
        _db = db;
        _tenantContext = tenantContext;
        _subledgerBalances = subledgerBalances ?? new ControlSubledgerBalanceService(db, tenantContext);
    }

    public Task<ControlSubledgerBalancePreview> PreviewFromSubledgerAsync(
        string reconciliationType,
        DateOnly asOfDate,
        Guid? venueId,
        CancellationToken ct) =>
        _subledgerBalances.BuildAsync(reconciliationType, asOfDate, venueId, ct);

    public async Task<FinanceOperationResult> CreateFromSubledgerAsync(
        string reconciliationType,
        DateOnly asOfDate,
        Guid? venueId,
        Guid actorId,
        CancellationToken ct)
    {
        var preview = await PreviewFromSubledgerAsync(reconciliationType, asOfDate, venueId, ct);
        if (!preview.IsComplete)
            return Failure(string.Join(" ", preview.Issues));
        if (preview.Lines.Count == 0)
            return Failure("The source subledger produced no control balances.");
        return await CreateAsync(
            new CreateControlReconciliationRequest(
                preview.ReconciliationType,
                preview.AsOfDate,
                preview.VenueId,
                preview.CurrencyCode,
                preview.Lines.Select(line => new ControlSubledgerBalanceRequest(
                    line.AccountId,
                    line.Balance,
                    line.SourceReference)).ToArray()),
            actorId,
            ct);
    }

    public async Task<FinanceOperationResult> CreateAsync(
        CreateControlReconciliationRequest request,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (!SupportedTypes.Contains(request.ReconciliationType, StringComparer.Ordinal))
            return Failure("Unsupported reconciliation type. AP uses the dedicated AP control reconciliation.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        if (request.Lines is null || request.Lines.Count == 0 || request.Lines.Count > 500)
            return Failure("At least one and no more than 500 reconciliation lines are required.");
        if (request.Lines.Select(line => line.AccountId).Distinct().Count() != request.Lines.Count)
            return Failure("Each control account may appear only once in a reconciliation.");
        if (request.Lines.Any(line =>
                line.AccountId == Guid.Empty ||
                decimal.Round(line.Balance, 4) != line.Balance ||
                Math.Abs(line.Balance) > 999_999_999_999_999.9999m ||
                line.SourceReference?.Length > 200))
            return Failure("Reconciliation balances must use at most four decimals and source references at most 200 characters.");
        if (string.IsNullOrWhiteSpace(request.CurrencyCode))
            return Failure("Currency code is required.");

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        var currencyCode = request.CurrencyCode.Trim().ToUpperInvariant();
        if (currencyCode != settings.BaseCurrencyCode)
            return Failure("General-ledger control balances must use the tenant base currency.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return Failure("Venue not found in this tenant.");

        var accountIds = request.Lines.Select(line => line.AccountId).ToArray();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id) && account.IsActive)
            .ToListAsync(ct);
        if (accounts.Count != accountIds.Length)
            return Failure("Every reconciliation account must be active and belong to this tenant.");
        if (accounts.Any(account => account.VenueId is not null && account.VenueId != request.VenueId))
            return Failure("A venue-specific control account must match the reconciliation venue.");

        var glBalances = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where accountIds.Contains(line.AccountId) &&
                      entry.Status == "Posted" &&
                      entry.JournalDate <= request.AsOfDate &&
                      (request.VenueId == null || entry.VenueId == request.VenueId)
                group line by line.AccountId into accountGroup
                select new
                {
                    AccountId = accountGroup.Key,
                    Debit = accountGroup.Sum(line => line.Debit),
                    Credit = accountGroup.Sum(line => line.Credit)
                })
            .ToDictionaryAsync(item => item.AccountId, ct);

        var now = DateTimeOffset.UtcNow;
        var reconciliation = new ControlAccountReconciliation
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ReconciliationType = request.ReconciliationType,
            VenueId = request.VenueId,
            AsOfDate = request.AsOfDate,
            CurrencyCode = currencyCode,
            Status = "Open",
            CreatedByUserId = actorId,
            CreatedAt = now
        };
        var lines = request.Lines.Select(line =>
        {
            var account = accounts.Single(item => item.Id == line.AccountId);
            var (debit, credit) = glBalances.TryGetValue(line.AccountId, out var gl)
                ? (gl.Debit, gl.Credit)
                : (0m, 0m);
            var naturalBalance = ControlReconciliationMath.NaturalBalance(
                account.NormalBalance,
                debit,
                credit);
            var variance = decimal.Round(naturalBalance - line.Balance, 4, MidpointRounding.AwayFromZero);
            return new ControlAccountReconciliationLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                ReconciliationId = reconciliation.Id,
                AccountId = line.AccountId,
                SourceReference = line.SourceReference?.Trim(),
                SubledgerBalance = line.Balance,
                GeneralLedgerBalance = naturalBalance,
                Variance = variance,
                CreatedAt = now
            };
        }).ToArray();

        if (lines.Any(line => line.Variance != 0))
            reconciliation.Status = "Variance";

        _db.ControlAccountReconciliations.Add(reconciliation);
        _db.ControlAccountReconciliationLines.AddRange(lines);
        _db.ControlAccountReconciliationEvents.Add(new ControlAccountReconciliationEvent
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ReconciliationId = reconciliation.Id,
            ActorUserId = actorId,
            EventType = "Created",
            CreatedAt = now
        });
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, reconciliation.Id);
    }

    public async Task<FinanceOperationResult> SignOffAsync(
        Guid reconciliationId,
        Guid actorId,
        string? note,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        if (note?.Length > 500)
            return Failure("Sign-off note must be at most 500 characters.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var reconciliation = await _db.ControlAccountReconciliations
            .FromSqlInterpolated($"SELECT * FROM control_account_reconciliations WHERE id = {reconciliationId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (reconciliation is null)
            return Failure("Reconciliation not found.", notFound: true);
        if (reconciliation.Status == "SignedOff")
            return new FinanceOperationResult(true, null, reconciliation.Id, AlreadyApplied: true);
        if (reconciliation.CreatedByUserId == actorId)
            return Failure("The reconciliation creator cannot sign off the same reconciliation.");
        if (reconciliation.Status == "Variance" && string.IsNullOrWhiteSpace(note))
            return Failure("A variance reconciliation requires a sign-off note.");

        reconciliation.Status = "SignedOff";
        _db.ControlAccountReconciliationEvents.Add(new ControlAccountReconciliationEvent
        {
            Id = Guid.NewGuid(),
            TenantId = reconciliation.TenantId,
            ReconciliationId = reconciliation.Id,
            ActorUserId = actorId,
            EventType = "SignedOff",
            Note = note?.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new FinanceOperationResult(true, null, reconciliation.Id);
    }

    public async Task<ControlReconciliationView?> GetAsync(Guid id, CancellationToken ct)
    {
        var reconciliation = await _db.ControlAccountReconciliations.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (reconciliation is null)
            return null;
        var lines = await _db.ControlAccountReconciliationLines.AsNoTracking()
            .Where(line => line.ReconciliationId == id)
            .Join(_db.ChartOfAccounts.AsNoTracking(),
                line => line.AccountId,
                account => account.Id,
                (line, account) => new ControlReconciliationLineView(
                    account.Id,
                    account.Code,
                    account.Name,
                    line.SubledgerBalance,
                    line.GeneralLedgerBalance,
                    line.Variance,
                    line.SourceReference))
            .OrderBy(line => line.AccountCode)
            .ToListAsync(ct);
        var events = await _db.ControlAccountReconciliationEvents.AsNoTracking()
            .Where(item => item.ReconciliationId == id)
            .OrderBy(item => item.CreatedAt)
            .ToListAsync(ct);
        return new ControlReconciliationView(
            reconciliation.Id,
            reconciliation.ReconciliationType,
            reconciliation.AsOfDate,
            reconciliation.VenueId,
            reconciliation.CurrencyCode,
            reconciliation.Status,
            reconciliation.CreatedByUserId,
            reconciliation.CreatedAt,
            lines,
            events);
    }

    private static FinanceOperationResult Failure(string error, bool notFound = false) =>
        new(false, error, NotFound: notFound);
}
