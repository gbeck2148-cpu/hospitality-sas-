using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed record FinanceOperationResult(
    bool Success,
    string? Error,
    Guid? Id = null,
    bool AlreadyApplied = false,
    bool NotFound = false);

public sealed record CreateChartAccountRequest(
    Guid? VenueId,
    string Code,
    string Name,
    string AccountType,
    string NormalBalance,
    Guid? ParentId);

public sealed record ApplyStandardChartAccountsResult(
    bool Success,
    string? Error,
    int Added,
    int Existing,
    bool AlreadyApplied = false);

public sealed record CreateAccountingPeriodRequest(
    DateOnly PeriodStart,
    DateOnly PeriodEnd,
    Guid? VenueId);

public sealed record JournalLineRequest(
    Guid AccountId,
    decimal Debit,
    decimal Credit,
    string? Memo,
    string? TransactionCurrencyCode = null,
    decimal? TransactionAmount = null,
    Guid? DepartmentId = null,
    Guid? VenueId = null);

public sealed record CreateJournalDraftRequest(
    Guid IdempotencyKey,
    DateOnly JournalDate,
    Guid? VenueId,
    string? Description,
    IReadOnlyList<JournalLineRequest> Lines,
    Guid? SourceId = null,
    string SourceType = "manual");

public sealed record FinanceSettingsView(
    string BaseCurrencyCode,
    string AccountingBasis,
    short FiscalYearStartMonth,
    short FiscalYearStartDay,
    Guid? RealizedFxGainAccountId,
    Guid? RealizedFxLossAccountId,
    string PurchaseOrderReceiveFinanceMode,
    string VerifiedPaymentPostingMode);

public sealed record UpdateFinanceSettingsRequest(
    string BaseCurrencyCode,
    string AccountingBasis,
    short FiscalYearStartMonth,
    short FiscalYearStartDay,
    Guid? RealizedFxGainAccountId,
    Guid? RealizedFxLossAccountId,
    string PurchaseOrderReceiveFinanceMode,
    string? VerifiedPaymentPostingMode = null);

public sealed record CreateExchangeRateRequest(
    string SourceCurrencyCode,
    string TargetCurrencyCode,
    decimal Rate,
    DateOnly EffectiveFrom,
    string? RateSource);

public sealed record TrialBalanceLine(
    Guid AccountId,
    string Code,
    string Name,
    string AccountType,
    decimal Debit,
    decimal Credit);

public sealed record PeriodCloseChecklist(
    Guid PeriodId,
    string Status,
    int DraftJournalCount,
    int PendingPostingCount,
    int UnresolvedInvoiceMatchCount,
    int UnfinishedBankReconciliationCount,
    int PendingPaymentRunCount,
    int PendingApprovalCount,
    int UnfinishedRequiredReconciliationCount)
{
    public bool CanClose =>
        DraftJournalCount == 0 &&
        PendingPostingCount == 0 &&
        UnresolvedInvoiceMatchCount == 0 &&
        UnfinishedBankReconciliationCount == 0 &&
        PendingPaymentRunCount == 0 &&
        PendingApprovalCount == 0 &&
        UnfinishedRequiredReconciliationCount == 0;
}

public static class PeriodControlMath
{
    public static DateOnly? NextOpenPeriodStart(
        IEnumerable<(DateOnly PeriodStart, string Status)> periods,
        DateOnly originalJournalDate) =>
        periods
            .Where(period => period.Status == "Open" && period.PeriodStart > originalJournalDate)
            .Select(period => (DateOnly?)period.PeriodStart)
            .OrderBy(date => date)
            .FirstOrDefault();
}

public sealed partial class FinanceService : IPostingService
{
    private static readonly string[] AccountTypes = ["Asset", "Liability", "Equity", "Revenue", "Expense"];
    private static readonly string[] NormalBalances = ["Debit", "Credit"];
    private const decimal MaximumJournalLineAmount = 99_999_999_999_999.9999m;

    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public FinanceService(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<FinanceSettingsView?> GetSettingsAsync(CancellationToken ct)
    {
        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        return settings is null
            ? null
            : new FinanceSettingsView(
                settings.BaseCurrencyCode,
                settings.AccountingBasis,
                settings.FiscalYearStartMonth,
                settings.FiscalYearStartDay,
                settings.RealizedFxGainAccountId,
                settings.RealizedFxLossAccountId,
                NormalizePurchaseOrderReceiveFinanceMode(settings.PurchaseOrderReceiveFinanceMode),
                NormalizeVerifiedPaymentPostingMode(settings.VerifiedPaymentPostingMode));
    }

    public async Task<FinanceOperationResult> UpdateSettingsAsync(
        UpdateFinanceSettingsRequest request,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.BaseCurrencyCode))
            return Failure("Base currency is required.");
        var currencyCode = request.BaseCurrencyCode.Trim().ToUpperInvariant();
        if (!await _db.IsoCurrencies.AnyAsync(currency => currency.Code == currencyCode, ct))
            return Failure("Base currency must be a supported ISO 4217 currency.");
        if (request.AccountingBasis is not ("Accrual" or "Cash"))
            return Failure("Accounting basis must be Accrual or Cash.");
        if (request.FiscalYearStartMonth is < 1 or > 12 ||
            request.FiscalYearStartDay < 1 ||
            request.FiscalYearStartDay > DateTime.DaysInMonth(
                2000, Math.Clamp((int)request.FiscalYearStartMonth, 1, 12)))
            return Failure("Fiscal year start date is invalid.");
        var poReceiveFinanceMode = NormalizePurchaseOrderReceiveFinanceMode(request.PurchaseOrderReceiveFinanceMode);
        if (!IsSupportedPurchaseOrderReceiveFinanceMode(poReceiveFinanceMode))
            return Failure("Purchase order receive finance mode must be Manual or AutoDraftAp.");
        var verifiedPaymentPostingMode = request.VerifiedPaymentPostingMode is null
            ? null
            : NormalizeVerifiedPaymentPostingMode(request.VerifiedPaymentPostingMode);
        if (verifiedPaymentPostingMode is not null && !IsSupportedVerifiedPaymentPostingMode(verifiedPaymentPostingMode))
            return Failure("Verified payment posting mode must be AutoPost or DraftForReview.");

        var gainAccountId = request.RealizedFxGainAccountId;
        var lossAccountId = request.RealizedFxLossAccountId;
        var accountsToValidate = new[] { gainAccountId, lossAccountId }
            .Where(id => id is not null)
            .Select(id => id!.Value)
            .Distinct()
            .ToArray();
        if (accountsToValidate.Length > 0)
        {
            var accountQuery = _db.ChartOfAccounts.AsNoTracking();
            if (gainAccountId is Guid gainIdForQuery && lossAccountId is Guid lossIdForQuery)
                accountQuery = accountQuery.Where(account =>
                    account.Id == gainIdForQuery || account.Id == lossIdForQuery);
            else if (gainAccountId is Guid onlyGainId)
                accountQuery = accountQuery.Where(account => account.Id == onlyGainId);
            else if (lossAccountId is Guid onlyLossId)
                accountQuery = accountQuery.Where(account => account.Id == onlyLossId);

            var accounts = await accountQuery
                .Where(account => account.IsActive)
                .ToListAsync(ct);
            if (accounts.Count != accountsToValidate.Length)
                return Failure("FX gain and loss mappings must reference active tenant accounts.");
            if (accounts.Any(account => account.VenueId is not null))
                return Failure("Tenant FX gain and loss mappings must use tenant-wide accounts.");
            if (gainAccountId is Guid gainId &&
                accounts.Single(account => account.Id == gainId).AccountType != "Revenue")
                return Failure("The realized FX gain mapping must be a Revenue account.");
            if (lossAccountId is Guid lossId &&
                accounts.Single(account => account.Id == lossId).AccountType != "Expense")
                return Failure("The realized FX loss mapping must be an Expense account.");
        }

        var settings = await _db.TenantFinanceSettings.FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        if (settings.BaseCurrencyCode != currencyCode &&
            (await _db.JournalEntries.AnyAsync(ct) ||
             await _db.ArInvoices.AnyAsync(ct) ||
             await _db.ApInvoices.AnyAsync(ct) ||
             await _db.BankAccounts.AnyAsync(ct) ||
             await _db.TenantExchangeRates.AnyAsync(ct)))
            return Failure("Tenant base currency cannot change after finance transactions, bank accounts, or exchange rates have been created.");
        settings.BaseCurrencyCode = currencyCode;
        settings.AccountingBasis = request.AccountingBasis;
        settings.FiscalYearStartMonth = request.FiscalYearStartMonth;
        settings.FiscalYearStartDay = request.FiscalYearStartDay;
        settings.RealizedFxGainAccountId = request.RealizedFxGainAccountId;
        settings.RealizedFxLossAccountId = request.RealizedFxLossAccountId;
        settings.PurchaseOrderReceiveFinanceMode = poReceiveFinanceMode;
        if (verifiedPaymentPostingMode is not null)
            settings.VerifiedPaymentPostingMode = verifiedPaymentPostingMode;
        settings.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return Success(settings.Id);
    }

    private static string NormalizePurchaseOrderReceiveFinanceMode(string? mode) =>
        string.IsNullOrWhiteSpace(mode) ? "Manual" : mode.Trim();

    private static bool IsSupportedPurchaseOrderReceiveFinanceMode(string mode) =>
        mode is "Manual" or "AutoDraftAp";

    private static string NormalizeVerifiedPaymentPostingMode(string? mode) =>
        string.IsNullOrWhiteSpace(mode) ? "AutoPost" : mode.Trim();

    private static bool IsSupportedVerifiedPaymentPostingMode(string mode) =>
        mode is "AutoPost" or "DraftForReview";

    public async Task<FinanceOperationResult> CreateExchangeRateDraftAsync(
        CreateExchangeRateRequest request,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");

        if (string.IsNullOrWhiteSpace(request.SourceCurrencyCode) ||
            string.IsNullOrWhiteSpace(request.TargetCurrencyCode))
            return Failure("Source and target currency codes are required.");
        var sourceCode = request.SourceCurrencyCode.Trim().ToUpperInvariant();
        var targetCode = request.TargetCurrencyCode.Trim().ToUpperInvariant();
        if (sourceCode == targetCode)
            return Failure("Source and target currencies must differ.");
        if (request.Rate <= 0 ||
            request.Rate > 9_999_999_999.99999999m ||
            decimal.Round(request.Rate, 8) != request.Rate)
            return Failure("Exchange rate must be positive and have no more than eight decimal places.");
        if (string.IsNullOrWhiteSpace(request.RateSource) || request.RateSource.Trim().Length > 80)
            return Failure("Rate source is required and must be at most 80 characters.");

        var currencies = await _db.IsoCurrencies.AsNoTracking()
            .Where(currency => currency.Code == sourceCode || currency.Code == targetCode)
            .Select(currency => currency.Code)
            .ToListAsync(ct);
        if (currencies.Count != 2)
            return Failure("Both currencies must be supported ISO 4217 currencies.");

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        if (targetCode != settings.BaseCurrencyCode)
            return Failure("Exchange-rate target currency must be the tenant base currency.");

        var rate = new TenantExchangeRate
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            SourceCurrencyCode = sourceCode,
            TargetCurrencyCode = targetCode,
            Rate = request.Rate,
            EffectiveFrom = request.EffectiveFrom,
            Status = "Draft",
            RateSource = request.RateSource.Trim(),
            CreatedByUserId = actorId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TenantExchangeRates.Add(rate);
        await _db.SaveChangesAsync(ct);
        return Success(rate.Id);
    }

    public async Task<FinanceOperationResult> ReviewExchangeRateAsync(
        Guid rateId,
        Guid actorId,
        bool approve,
        string? note,
        CancellationToken ct)
    {
        if (note is not null && note.Trim().Length > 500)
            return Failure("Review note must be at most 500 characters.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var rate = await _db.TenantExchangeRates
            .FromSqlInterpolated($"SELECT * FROM tenant_exchange_rates WHERE id = {rateId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (rate is null)
            return Failure("Exchange rate not found.", notFound: true);

        var nextStatus = approve ? "Approved" : "Rejected";
        if (rate.Status == nextStatus)
            return Success(rate.Id, alreadyApplied: true);
        if (rate.Status != "Draft")
            return Failure("Only a draft exchange rate can be reviewed.");

        if (approve)
        {
            var settings = await _db.TenantFinanceSettings
                .FromSqlInterpolated($"SELECT * FROM tenant_finance_settings WHERE tenant_id = {rate.TenantId} FOR SHARE")
                .FirstOrDefaultAsync(ct);
            if (settings is null || rate.TargetCurrencyCode != settings.BaseCurrencyCode)
                return Failure("The rate target must match the current tenant base currency.");
        }

        rate.Status = nextStatus;
        rate.ReviewedByUserId = actorId;
        rate.ReviewedAt = DateTimeOffset.UtcNow;
        rate.ReviewNote = note?.Trim();
        try
        {
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
            return Success(rate.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            return Failure("An approved rate already exists for this currency pair and effective date.");
        }
    }

    public async Task<FinanceOperationResult> CreateAccountAsync(
        CreateChartAccountRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");

        if (string.IsNullOrWhiteSpace(request.Code) || string.IsNullOrWhiteSpace(request.Name))
            return Failure("Account code and name are required.");
        var code = request.Code.Trim();
        var name = request.Name.Trim();
        if (code.Length is 0 or > 32 || name.Length is 0 or > 160)
            return Failure("Account code and name are required and must be within their supported lengths.");
        if (!AccountTypes.Contains(request.AccountType, StringComparer.Ordinal))
            return Failure("Account type must be Asset, Liability, Equity, Revenue, or Expense.");
        if (!NormalBalances.Contains(request.NormalBalance, StringComparer.Ordinal))
            return Failure("Normal balance must be Debit or Credit.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return Failure("Venue not found in this tenant.");

        if (await _db.ChartOfAccounts.AnyAsync(account =>
                account.Code == code && account.VenueId == request.VenueId, ct))
            return Failure("An account with this code already exists in this scope.");

        if (request.ParentId is Guid parentId &&
            !await _db.ChartOfAccounts.AnyAsync(account =>
                account.Id == parentId &&
                (account.VenueId == request.VenueId || account.VenueId == null), ct))
            return Failure("Parent account not found in this tenant and venue scope.");

        var account = new ChartOfAccount
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            Code = code,
            Name = name,
            AccountType = request.AccountType,
            NormalBalance = request.NormalBalance,
            ParentId = request.ParentId,
            IsActive = true
        };

        _db.ChartOfAccounts.Add(account);
        try
        {
            await _db.SaveChangesAsync(ct);
            return Success(account.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            return Failure("An account with this code already exists in this scope.");
        }
    }

    public async Task<ApplyStandardChartAccountsResult> ApplyStandardChartOfAccountsAsync(CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.", 0, 0);

        for (var attempt = 0; attempt < 2; attempt++)
        {
            var existingCodes = await _db.ChartOfAccounts.AsNoTracking()
                .Where(account => account.VenueId == null)
                .Select(account => account.Code)
                .ToListAsync(ct);
            var missing = StandardChartOfAccounts.Missing(existingCodes);
            var existingCount = StandardChartOfAccounts.Definitions.Count - missing.Count;
            if (missing.Count == 0)
                return new(true, null, 0, existingCount, AlreadyApplied: true);

            _db.ChartOfAccounts.AddRange(missing.Select(definition => new ChartOfAccount
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                VenueId = null,
                Code = definition.Code,
                Name = definition.Name,
                AccountType = definition.AccountType,
                NormalBalance = definition.NormalBalance,
                IsActive = true
            }));

            try
            {
                await _db.SaveChangesAsync(ct);
                return new(true, null, missing.Count, existingCount);
            }
            catch (DbUpdateException exception) when (
                exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
            {
                foreach (var entry in _db.ChangeTracker.Entries<ChartOfAccount>()
                             .Where(entry => entry.State == EntityState.Added)
                             .ToList())
                    entry.State = EntityState.Detached;
            }
        }

        return new(false, "Standard accounts could not be applied because account codes changed concurrently.", 0, 0);
    }

    public async Task<FinanceOperationResult> SetAccountActiveAsync(
        Guid accountId,
        bool isActive,
        CancellationToken ct)
    {
        var account = await _db.ChartOfAccounts.FirstOrDefaultAsync(item => item.Id == accountId, ct);
        if (account is null)
            return Failure("Account not found.");
        if (account.IsActive == isActive)
            return Success(account.Id, alreadyApplied: true);

        account.IsActive = isActive;
        await _db.SaveChangesAsync(ct);
        return Success(account.Id);
    }

    public async Task<FinanceOperationResult> CreatePeriodAsync(
        CreateAccountingPeriodRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (request.PeriodEnd < request.PeriodStart)
            return Failure("Period end must be on or after period start.");
        if (request.VenueId is not null)
            return Failure("Accounting periods are tenant-wide; property scope is applied to journals and reports.");

        var period = new AccountingPeriod
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = null,
            PeriodStart = request.PeriodStart,
            PeriodEnd = request.PeriodEnd,
            Status = "Open"
        };
        _db.AccountingPeriods.Add(period);

        try
        {
            await _db.SaveChangesAsync(ct);
            return Success(period.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.ExclusionViolation })
        {
            return Failure("This period overlaps another accounting period for the tenant.");
        }
    }

    public async Task<FinanceOperationResult> ClosePeriodAsync(
        Guid periodId,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var period = await _db.AccountingPeriods
            .FromSqlInterpolated($"SELECT * FROM accounting_periods WHERE id = {periodId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (period is null)
            return Failure("Accounting period not found.", notFound: true);
        if (period.Status is "Closed" or "Locked")
            return Success(period.Id, alreadyApplied: true);
        if (period.Status is not ("Open" or "SoftClosed"))
            return Failure("Only an open or soft-closed accounting period can be closed.");
        var checklist = await GetPeriodCloseChecklistAsync(period, ct);
        if (!checklist.CanClose)
            return Failure("The close checklist has blockers; resolve them before closing this period.");

        var oldStatus = period.Status;
        period.Status = "Closed";
        period.ClosedAt = DateTimeOffset.UtcNow;
        period.ClosedByUserId = actorId;
        AddPeriodEvent(period, actorId, oldStatus, "Closed", "Close checklist passed.");
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(period.Id);
    }

    public async Task<FinanceOperationResult> SoftClosePeriodAsync(
        Guid periodId,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var period = await _db.AccountingPeriods
            .FromSqlInterpolated($"SELECT * FROM accounting_periods WHERE id = {periodId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (period is null)
            return Failure("Accounting period not found.", notFound: true);
        if (period.Status == "SoftClosed")
            return Success(period.Id, alreadyApplied: true);
        if (period.Status != "Open")
            return Failure("Only an open accounting period can be soft-closed.");
        var checklist = await GetPeriodCloseChecklistAsync(period, ct);
        if (!checklist.CanClose)
            return Failure("The close checklist has blockers; resolve them before soft-closing this period.");

        period.Status = "SoftClosed";
        AddPeriodEvent(period, actorId, "Open", "SoftClosed", null);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(period.Id);
    }

    public async Task<PeriodCloseChecklist?> GetPeriodCloseChecklistAsync(Guid periodId, CancellationToken ct)
    {
        var period = await _db.AccountingPeriods.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == periodId, ct);
        return period is null ? null : await GetPeriodCloseChecklistAsync(period, ct);
    }

    private async Task<PeriodCloseChecklist> GetPeriodCloseChecklistAsync(
        AccountingPeriod period,
        CancellationToken ct)
    {
        var draftJournals = await _db.JournalEntries.AsNoTracking().CountAsync(entry =>
            entry.JournalDate >= period.PeriodStart &&
            entry.JournalDate <= period.PeriodEnd &&
            entry.Status == "Draft", ct);
        var pendingPostings = await _db.AccountingPostingRequests.AsNoTracking().CountAsync(request =>
            request.JournalDate >= period.PeriodStart &&
            request.JournalDate <= period.PeriodEnd &&
            request.Status != "Posted", ct);
        var unresolvedMatches = await (
                from exception in _db.ApInvoiceMatchExceptions.AsNoTracking()
                join invoice in _db.ApInvoices.AsNoTracking() on exception.InvoiceId equals invoice.Id
                where invoice.InvoiceDate >= period.PeriodStart &&
                      invoice.InvoiceDate <= period.PeriodEnd &&
                      exception.Status != "Resolved"
                select exception.Id)
            .CountAsync(ct);
        var unfinishedBankReconciliations = await _db.BankReconciliations.AsNoTracking()
            .CountAsync(item => item.StatementFrom <= period.PeriodEnd &&
                item.StatementTo >= period.PeriodStart &&
                item.Status != "Completed", ct);
        var pendingPaymentRuns = await _db.SupplierPaymentRuns.AsNoTracking()
            .CountAsync(run => run.PaymentDate >= period.PeriodStart &&
                run.PaymentDate <= period.PeriodEnd &&
                (run.Status == "Draft" || run.Status == "Approved"), ct);
        var periodStartUtc = new DateTimeOffset(period.PeriodStart.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
        var periodEndExclusiveUtc = new DateTimeOffset(period.PeriodEnd.AddDays(1).ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
        var pendingApprovals =
            await _db.InventoryWasteDocuments.AsNoTracking().CountAsync(item =>
                item.Status == "PendingApproval" &&
                item.CreatedAt >= periodStartUtc &&
                item.CreatedAt < periodEndExclusiveUtc, ct) +
            await _db.InventoryCounts.AsNoTracking().CountAsync(item =>
                item.Status == "PendingApproval" &&
                item.CreatedAt >= periodStartUtc &&
                item.CreatedAt < periodEndExclusiveUtc, ct) +
            await _db.ProcurementRequisitions.AsNoTracking().CountAsync(item =>
                item.Status == "PendingApproval" &&
                item.SubmittedAt >= periodStartUtc &&
                item.SubmittedAt < periodEndExclusiveUtc, ct);
        var requiredTypes = new[] { "AR", "Inventory", "PayrollLiability", "Deposits", "ProviderSettlement" };
        var unfinishedRequiredReconciliations = 0;
        foreach (var requiredType in requiredTypes)
        {
            var latest = await _db.ControlAccountReconciliations.AsNoTracking()
                .Where(item => item.ReconciliationType == requiredType &&
                    item.AsOfDate >= period.PeriodStart &&
                    item.AsOfDate <= period.PeriodEnd)
                .OrderByDescending(item => item.AsOfDate)
                .ThenByDescending(item => item.CreatedAt)
                .FirstOrDefaultAsync(ct);
            if (latest is null || latest.Status != "SignedOff")
                unfinishedRequiredReconciliations++;
        }
        return new PeriodCloseChecklist(
            period.Id,
            period.Status,
            draftJournals,
            pendingPostings,
            unresolvedMatches,
            unfinishedBankReconciliations,
            pendingPaymentRuns,
            pendingApprovals,
            unfinishedRequiredReconciliations);
    }

    private void AddPeriodEvent(
        AccountingPeriod period,
        Guid actorId,
        string oldStatus,
        string newStatus,
        string? reason)
    {
        _db.AccountingPeriodEvents.Add(new AccountingPeriodEvent
        {
            Id = Guid.NewGuid(),
            TenantId = period.TenantId,
            PeriodId = period.Id,
            ActorUserId = actorId,
            OldStatus = oldStatus,
            NewStatus = newStatus,
            Reason = reason,
            CreatedAt = DateTimeOffset.UtcNow
        });
    }

    public async Task<FinanceOperationResult> LockPeriodAsync(
        Guid periodId,
        Guid actorId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (actorId == Guid.Empty)
            return Failure("An authenticated user is required.");
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var period = await _db.AccountingPeriods
            .FromSqlInterpolated($"SELECT * FROM accounting_periods WHERE id = {periodId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (period is null)
            return Failure("Accounting period not found.", notFound: true);
        if (period.Status == "Locked")
            return Success(period.Id, alreadyApplied: true);
        if (period.Status != "Closed")
            return Failure("Only a closed accounting period can be locked.");

        period.Status = "Locked";
        AddPeriodEvent(period, actorId, "Closed", "Locked", null);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(period.Id);
    }

    public async Task<FinanceOperationResult> ReopenPeriodAsync(
        Guid periodId,
        Guid actorId,
        string reason,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500)
            return Failure("A reopening reason of at most 500 characters is required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var period = await _db.AccountingPeriods
            .FromSqlInterpolated($"SELECT * FROM accounting_periods WHERE id = {periodId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (period is null)
            return Failure("Accounting period not found.", notFound: true);
        if (period.Status == "Open")
            return Success(period.Id, alreadyApplied: true);
        if (period.Status is not ("Closed" or "Locked"))
            return Failure("Only a closed or locked accounting period can be reopened.");

        var oldStatus = period.Status;
        period.Status = "Open";
        period.ReopenedAt = DateTimeOffset.UtcNow;
        period.ReopenedByUserId = actorId;
        period.LastReopenReason = reason.Trim();
        AddPeriodEvent(period, actorId, oldStatus, "Open", reason.Trim());
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(period.Id);
    }

    public Task<FinanceOperationResult> CreateJournalDraftAsync(
        CreateJournalDraftRequest request,
        CancellationToken ct) =>
        CreateJournalDraftAsync(request, request.SourceType, ct);

    public Task<FinanceOperationResult> CreatePayrollJournalDraftAsync(
        CreateJournalDraftRequest request,
        CancellationToken ct) =>
        CreateJournalDraftAsync(request, "payroll_accrual", ct);

    public Task<FinanceOperationResult> CreatePayrollPaymentJournalDraftAsync(
        CreateJournalDraftRequest request,
        CancellationToken ct) =>
        CreateJournalDraftAsync(request, "payroll_payment", ct);

    public Task<FinanceOperationResult> CreateEganowJournalDraftAsync(
        CreateJournalDraftRequest request,
        string transactionType,
        CancellationToken ct)
    {
        if (transactionType is not ("collection" or "refund" or "payout" or "internal_transfer" or "order_payment"))
            return Task.FromResult(Failure("Unsupported Eganow journal transaction type."));
        return CreateJournalDraftAsync(request, $"eganow_{transactionType}", ct);
    }

    public Task<FinanceOperationResult> CreateOrderPaymentJournalDraftAsync(
        CreateJournalDraftRequest request,
        CancellationToken ct) =>
        CreateJournalDraftAsync(request, "order_payment", ct);

    private async Task<FinanceOperationResult> CreateJournalDraftAsync(
        CreateJournalDraftRequest request,
        string sourceType,
        CancellationToken ct,
        string? requestHashOverride = null)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        var normalizedSourceType = sourceType.Trim().ToLowerInvariant();
        if (normalizedSourceType.Length is 0 or > 100)
            return Failure("Journal source type is required and must be at most 100 characters.");
        if (request.SourceId == Guid.Empty ||
            (normalizedSourceType != "manual" && request.SourceId is null))
            return Failure("A source document ID is required for operational journals.");
        if (request.IdempotencyKey == Guid.Empty)
            return Failure("A non-empty idempotency key is required.");
        if (request.Lines is null || request.Lines.Count < 2 || request.Lines.Count > 500)
            return Failure("A journal entry must contain between 2 and 500 lines.");
        if (request.Lines.Any(line =>
                line.AccountId == Guid.Empty ||
                line.Debit < 0 ||
                line.Credit < 0 ||
                line.Debit > MaximumJournalLineAmount ||
                line.Credit > MaximumJournalLineAmount ||
                (line.Debit > 0) == (line.Credit > 0) ||
                decimal.Round(line.Debit, 4) != line.Debit ||
                decimal.Round(line.Credit, 4) != line.Credit ||
                (line.TransactionAmount is null) != (line.TransactionCurrencyCode is null) ||
                (line.TransactionAmount is decimal transactionAmount &&
                    (decimal.Round(transactionAmount, 4) != transactionAmount ||
                     Math.Abs(transactionAmount) > MaximumJournalLineAmount))))
            return Failure("Each line must have exactly one positive debit or credit, fit the ledger amount range, and use no more than four decimal places.");

        var departmentIds = request.Lines.Where(line => line.DepartmentId is not null)
            .Select(line => line.DepartmentId!.Value).Distinct().ToList();
        var lineVenueIds = request.Lines.Where(line => line.VenueId is not null)
            .Select(line => line.VenueId!.Value).Distinct().ToList();
        if (lineVenueIds.Count > 0)
        {
            var validVenueIds = await _db.Venues.AsNoTracking()
                .Where(item => lineVenueIds.Contains(item.Id))
                .Select(item => item.Id)
                .ToListAsync(ct);
            if (validVenueIds.Count != lineVenueIds.Count ||
                (request.VenueId is Guid journalVenue && lineVenueIds.Any(id => id != journalVenue)))
                return Failure("Every journal line venue must belong to this tenant and match the journal venue scope.");
        }
        var departmentsById = new Dictionary<Guid, Department>();
        if (departmentIds.Count > 0)
        {
            var departments = await _db.Departments.AsNoTracking()
                .Where(item => departmentIds.Contains(item.Id))
                .ToListAsync(ct);
            if (departments.Count != departmentIds.Count ||
                departments.Any(item => item.VenueId is Guid departmentVenue &&
                    (request.VenueId is Guid journalVenue && departmentVenue != journalVenue ||
                     request.Lines.Any(line => line.DepartmentId == item.Id &&
                         line.VenueId is Guid lineVenue && lineVenue != departmentVenue))))
                return Failure("Every journal line department must belong to this tenant and journal venue.");
            departmentsById = departments.ToDictionary(item => item.Id);
        }

        var debitTotal = request.Lines.Sum(line => line.Debit);
        var creditTotal = request.Lines.Sum(line => line.Credit);
        if (debitTotal <= 0 || debitTotal != creditTotal)
            return Failure("Journal debits and credits must be equal and non-zero.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return Failure("Venue not found in this tenant.");

        var requestHash = requestHashOverride ?? ComputeRequestHash(request, normalizedSourceType);
        var existing = await _db.JournalEntries.AsNoTracking()
            .FirstOrDefaultAsync(entry => entry.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return existing.RequestHash == requestHash
                ? Success(existing.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different journal request.");
        var existingPostingRequest = await _db.AccountingPostingRequests
            .FirstOrDefaultAsync(row => row.IdempotencyKey == request.IdempotencyKey, ct);
        if (existingPostingRequest is not null &&
            (existingPostingRequest.SourceType != normalizedSourceType ||
             existingPostingRequest.SourceId != request.SourceId))
            return Failure("This idempotency key is already associated with a different posting source.");
        if (existingPostingRequest?.RequestKind == "Journal" &&
            existingPostingRequest.RequestHash != requestHash)
            return Failure("This source event already has a different journal request.");

        var accountIds = request.Lines.Select(line => line.AccountId).Distinct().ToList();
        var accounts = new List<ChartOfAccount>(accountIds.Count);
        foreach (var accountId in accountIds)
        {
            var account = await _db.ChartOfAccounts.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == accountId && item.IsActive, ct);
            if (account is null)
                return Failure("Every journal line must reference an active account in this tenant.");
            accounts.Add(account);
        }
        if (request.Lines.Any(line =>
                accounts.First(account => account.Id == line.AccountId).VenueId is Guid accountVenue &&
                accountVenue != (line.VenueId ??
                    (line.DepartmentId is Guid departmentId
                        ? departmentsById.GetValueOrDefault(departmentId)?.VenueId
                        : null) ??
                    request.VenueId)))
            return Failure("A venue-specific account cannot be used for a different venue.");

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Failure("Finance settings were not initialized for this tenant.");
        var currencyCode = settings.BaseCurrencyCode;
        var transactionCurrencyCodes = request.Lines
            .Where(line => line.TransactionCurrencyCode is not null)
            .Select(line => line.TransactionCurrencyCode!.Trim().ToUpperInvariant())
            .Distinct()
            .ToArray();
        foreach (var transactionCode in transactionCurrencyCodes)
        {
            if (!await _db.IsoCurrencies.AnyAsync(currency => currency.Code == transactionCode, ct))
                return Failure("Journal lines contain an unsupported transaction currency.");
        }

        var ownsTransaction = _db.Database.CurrentTransaction is null;
        await using var transaction = ownsTransaction
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var openPeriod = await LockOpenPeriodAsync(request.JournalDate, ct);
        if (openPeriod is null)
            return Failure("No open accounting period covers this journal date.");

        var journal = new JournalEntry
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            JournalDate = request.JournalDate,
            SourceType = normalizedSourceType,
            SourceId = request.SourceId,
            Description = request.Description?.Trim(),
            Status = "Draft",
            CreatedAt = DateTimeOffset.UtcNow,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CurrencyCode = currencyCode
        };
        var now = DateTimeOffset.UtcNow;
        var typedPostingRequest = normalizedSourceType == "manual" || existingPostingRequest is not null
            ? null
            : new AccountingPostingRequest
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                RequestKind = "Journal",
                EventType = normalizedSourceType,
                SourceType = normalizedSourceType,
                SourceId = request.SourceId!.Value,
                IdempotencyKey = request.IdempotencyKey,
                RequestHash = requestHash,
                JournalDate = request.JournalDate,
                VenueId = request.VenueId,
                CurrencyCode = currencyCode,
                Amount = debitTotal,
                Description = request.Description?.Trim(),
                Status = "Pending",
                NextAttemptAt = DateTimeOffset.MaxValue,
                CreatedAt = now,
                UpdatedAt = now
            };

        var lines = request.Lines.Select(line => new JournalLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            JournalEntryId = journal.Id,
            AccountId = line.AccountId,
            Debit = line.Debit,
            Credit = line.Credit,
            Memo = line.Memo?.Trim(),
            TransactionCurrencyCode = line.TransactionCurrencyCode?.Trim().ToUpperInvariant() ?? currencyCode,
            TransactionAmount = line.TransactionAmount ?? line.Debit - line.Credit,
            DepartmentId = line.DepartmentId,
            VenueId = line.VenueId ??
                (line.DepartmentId is Guid departmentId ? departmentsById.GetValueOrDefault(departmentId)?.VenueId : null) ??
                request.VenueId
        }).ToArray();

        _db.JournalEntries.Add(journal);
        _db.JournalLines.AddRange(lines);
        if (typedPostingRequest is not null)
            _db.AccountingPostingRequests.Add(typedPostingRequest);
        try
        {
            await _db.SaveChangesAsync(ct);
            if (ownsTransaction)
                await transaction!.CommitAsync(ct);
            return Success(journal.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            if (!ownsTransaction)
                throw;
            await transaction!.RollbackAsync(ct);
            _db.Entry(journal).State = EntityState.Detached;
            if (typedPostingRequest is not null)
                _db.Entry(typedPostingRequest).State = EntityState.Detached;
            foreach (var line in lines)
                _db.Entry(line).State = EntityState.Detached;

            var concurrentEntry = await _db.JournalEntries.AsNoTracking()
                .FirstOrDefaultAsync(entry => entry.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentEntry is null)
            {
                if (typedPostingRequest is not null &&
                    await _db.AccountingPostingRequests.AsNoTracking().AnyAsync(row =>
                        row.EventType == normalizedSourceType &&
                        row.SourceType == normalizedSourceType &&
                        row.SourceId == request.SourceId, ct))
                    return Failure("This source event already has a posting request.");
                throw;
            }
            return concurrentEntry.RequestHash == requestHash
                ? Success(concurrentEntry.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different journal request.");
        }
    }

    public async Task<FinanceOperationResult> PostJournalAsync(Guid journalId, CancellationToken ct)
    {
        var result = await PostJournalCoreAsync(journalId, ct);
        if (!result.Success && !result.NotFound && _tenantContext.TenantId is not null)
            await RecordTypedJournalPostingFailureAsync(journalId, result.Error ?? "Journal posting failed.", ct);
        return result;
    }

    private async Task<FinanceOperationResult> PostJournalCoreAsync(Guid journalId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");

        var ownsTransaction = _db.Database.CurrentTransaction is null;
        await using var transaction = ownsTransaction
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var journal = await _db.JournalEntries
            .FromSqlInterpolated($"SELECT * FROM journal_entries WHERE id = {journalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (journal is null)
            return Failure("Journal entry not found.", notFound: true);
        if (journal.Status == "Posted")
        {
            await CompletePostingRequestAsync(journal, ct);
            await _db.SaveChangesAsync(ct);
            if (ownsTransaction)
                await transaction!.CommitAsync(ct);
            return Success(journal.Id, alreadyApplied: true);
        }
        if (journal.Status != "Draft")
            return Failure("Only a draft journal entry can be posted.");

        if (await LockOpenPeriodAsync(journal.JournalDate, ct) is null)
            return Failure("The journal date is not in an open accounting period.");

        var lines = await _db.JournalLines.AsNoTracking()
            .Where(line => line.JournalEntryId == journal.Id)
            .ToListAsync(ct);
        if (lines.Count < 2 ||
            lines.Sum(line => line.Debit) <= 0 ||
            lines.Sum(line => line.Debit) != lines.Sum(line => line.Credit))
            return Failure("Journal debits and credits must be equal and non-zero before posting.");
        foreach (var line in lines)
        {
            var accountValid = await _db.ChartOfAccounts.AsNoTracking()
                .AnyAsync(account =>
                    account.Id == line.AccountId &&
                    account.IsActive &&
                    (account.VenueId == null ||
                     account.VenueId == (line.VenueId ?? journal.VenueId)), ct);
            if (!accountValid)
                return Failure("Journal entries can only be posted with active accounts in the selected venue scope.");
        }
        var accountIds = lines.Select(line => line.AccountId).Distinct().ToList();
        if (await IsInCompletedBankStatementAsync(accountIds, journal.JournalDate, ct))
            return Failure("A completed bank reconciliation prevents new ledger postings to that account and statement date.");

        journal.Status = "Posted";
        journal.PostedAt = DateTimeOffset.UtcNow;
        await CompletePostingRequestAsync(journal, ct);
        await _db.SaveChangesAsync(ct);
        if (journal.SourceId is Guid sourceId)
        {
            await EnsureSourceJournalLinkAsync(
                journal.TenantId,
                journal.SourceType,
                sourceId,
                journal.Id,
                ct);
            await _db.SaveChangesAsync(ct);
        }
        if (ownsTransaction)
            await transaction!.CommitAsync(ct);
        return Success(journal.Id);
    }

    private async Task CompletePostingRequestAsync(JournalEntry journal, CancellationToken ct)
    {
        var request = await _db.AccountingPostingRequests
            .FirstOrDefaultAsync(item => item.IdempotencyKey == journal.IdempotencyKey, ct);
        if (request is null)
            return;
        if (request.SourceType != journal.SourceType || request.SourceId != journal.SourceId)
            throw new InvalidOperationException("Posting request source does not match its journal.");

        request.Status = "Posted";
        request.JournalEntryId = journal.Id;
        request.LastError = null;
        request.CompletedAt = DateTimeOffset.UtcNow;
        request.UpdatedAt = DateTimeOffset.UtcNow;
    }

    private async Task RecordTypedJournalPostingFailureAsync(
        Guid journalId,
        string error,
        CancellationToken ct)
    {
        var idempotencyKey = await _db.JournalEntries.AsNoTracking()
            .Where(item => item.Id == journalId)
            .Select(item => (Guid?)item.IdempotencyKey)
            .FirstOrDefaultAsync(ct);
        if (idempotencyKey is null)
            return;
        var request = await _db.AccountingPostingRequests
            .FirstOrDefaultAsync(item => item.IdempotencyKey == idempotencyKey, ct);
        if (request is null || request.RequestKind != "Journal" || request.Status == "Posted")
            return;
        await RecordJournalPostingFailureAsync(request, error, ct);
    }

    public async Task<FinanceOperationResult> DeleteJournalDraftAsync(Guid journalId, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var journal = await _db.JournalEntries
            .FromSqlInterpolated($"SELECT * FROM journal_entries WHERE id = {journalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (journal is null)
            return Failure("Journal entry not found.", notFound: true);
        if (journal.Status != "Draft")
            return Failure("Only a draft journal entry can be deleted.");
        if (await _db.AccountingPostingRequests.AnyAsync(
                request => request.RequestKind == "Journal" &&
                           request.IdempotencyKey == journal.IdempotencyKey,
                ct))
            return Failure("A journal draft with a posting request cannot be deleted.");

        _db.JournalEntries.Remove(journal);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Success(journal.Id);
    }

    public async Task<FinanceOperationResult> ReverseJournalAsync(
        Guid journalId,
        Guid idempotencyKey,
        DateOnly? reversalDate,
        string reason,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (idempotencyKey == Guid.Empty)
            return Failure("A non-empty idempotency key is required.");
        if (string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500)
            return Failure("A reversal reason of at most 500 characters is required.");

        var ownsTransaction = _db.Database.CurrentTransaction is null;
        await using var transaction = ownsTransaction
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var original = await _db.JournalEntries
            .FromSqlInterpolated($"SELECT * FROM journal_entries WHERE id = {journalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (original is null)
            return Failure("Journal entry not found.", notFound: true);
        if (original.Status != "Posted")
            return Failure("Only a posted journal entry can be reversed.");

        var resolvedReversalDate = reversalDate;
        if (resolvedReversalDate is null)
        {
            var openPeriods = await _db.AccountingPeriods.AsNoTracking()
                .Where(period => period.Status == "Open")
                .Select(period => new { period.PeriodStart, period.Status })
                .ToListAsync(ct);
            resolvedReversalDate = PeriodControlMath.NextOpenPeriodStart(
                openPeriods.Select(period => (period.PeriodStart, period.Status)),
                original.JournalDate);
        }
        if (resolvedReversalDate is null)
            return Failure("No next open accounting period is available for the reversal.");
        var requestHash = HashText($"{original.Id:N}|{resolvedReversalDate:yyyy-MM-dd}|{reason.Trim()}");
        var keyedEntry = await _db.JournalEntries.AsNoTracking()
            .FirstOrDefaultAsync(entry => entry.IdempotencyKey == idempotencyKey, ct);
        if (keyedEntry is not null)
            return keyedEntry.ReversalOfId == original.Id &&
                   (reversalDate is null || keyedEntry.JournalDate == reversalDate.Value) &&
                   keyedEntry.Description == reason.Trim()
                ? Success(keyedEntry.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different journal request.");

        var priorReversal = await _db.JournalEntries.AsNoTracking()
            .FirstOrDefaultAsync(entry => entry.ReversalOfId == original.Id, ct);
        if (priorReversal is not null)
            return Success(priorReversal.Id, alreadyApplied: true);
        if (await LockOpenPeriodAsync(resolvedReversalDate.Value, ct) is null)
            return Failure("The reversal date is not in an open accounting period.");

        var originalLines = await _db.JournalLines.AsNoTracking()
            .Where(line => line.JournalEntryId == original.Id)
            .ToListAsync(ct);
        if (await IsInCompletedBankStatementAsync(
                originalLines.Select(line => line.AccountId),
                resolvedReversalDate.Value,
                ct))
            return Failure("A completed bank reconciliation prevents reversals to that account and statement date.");

        var reversal = new JournalEntry
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = original.VenueId,
            JournalDate = resolvedReversalDate.Value,
            SourceType = "reversal",
            SourceId = original.Id,
            Description = reason.Trim(),
            Status = "Draft",
            CreatedAt = DateTimeOffset.UtcNow,
            IdempotencyKey = idempotencyKey,
            RequestHash = requestHash,
            CurrencyCode = original.CurrencyCode,
            ReversalOfId = original.Id
        };
        var reversalLines = originalLines.Select(line => new JournalLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            JournalEntryId = reversal.Id,
            AccountId = line.AccountId,
            Debit = line.Credit,
            Credit = line.Debit,
            Memo = $"Reversal: {line.Memo}".Trim(),
            TransactionCurrencyCode = line.TransactionCurrencyCode,
            TransactionAmount = line.TransactionAmount is null ? null : -line.TransactionAmount,
            DepartmentId = line.DepartmentId,
            VenueId = line.VenueId
        }).ToArray();

        _db.JournalEntries.Add(reversal);
        _db.JournalLines.AddRange(reversalLines);
        try
        {
            await _db.SaveChangesAsync(ct);
            reversal.Status = "Posted";
            reversal.PostedAt = DateTimeOffset.UtcNow;
            if (reversal.SourceId is Guid sourceId)
                await EnsureSourceJournalLinkAsync(
                    reversal.TenantId,
                    reversal.SourceType,
                    sourceId,
                    reversal.Id,
                    ct);
            await _db.SaveChangesAsync(ct);
            if (transaction is not null)
                await transaction.CommitAsync(ct);
            return Success(reversal.Id);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            if (transaction is null)
                throw;
            await transaction.RollbackAsync(ct);
            _db.Entry(reversal).State = EntityState.Detached;
            foreach (var line in reversalLines)
                _db.Entry(line).State = EntityState.Detached;

            var concurrentEntry = await _db.JournalEntries.AsNoTracking()
                .FirstOrDefaultAsync(entry => entry.IdempotencyKey == idempotencyKey, ct);
            if (concurrentEntry is null)
                throw;
            return concurrentEntry.RequestHash == requestHash
                ? Success(concurrentEntry.Id, alreadyApplied: true)
                : Failure("This idempotency key was already used with a different journal request.");
        }
    }

    public async Task<IReadOnlyList<TrialBalanceLine>> GetTrialBalanceAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        CancellationToken ct)
    {
        if (toDate < fromDate)
            throw new ArgumentException("The end date must be on or after the start date.", nameof(toDate));

        var query =
            from line in _db.JournalLines.AsNoTracking()
            join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
            join account in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals account.Id
            where entry.Status == "Posted" &&
                  entry.JournalDate >= fromDate &&
                  entry.JournalDate <= toDate &&
                  (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
            group line by new
            {
                account.Id,
                account.Code,
                account.Name,
                account.AccountType
            }
            into totals
            orderby totals.Key.Code
            select new TrialBalanceLine(
                totals.Key.Id,
                totals.Key.Code,
                totals.Key.Name,
                totals.Key.AccountType,
                totals.Sum(line => line.Debit),
                totals.Sum(line => line.Credit));

        return await query.ToListAsync(ct);
    }

    private async Task<AccountingPeriod?> LockOpenPeriodAsync(DateOnly date, CancellationToken ct)
    {
        return await _db.AccountingPeriods
            .FromSqlInterpolated($"""
                SELECT * FROM accounting_periods
                WHERE period_start <= {date} AND period_end >= {date}
                FOR UPDATE
                """)
            .FirstOrDefaultAsync(period => period.Status == "Open", ct);
    }

    private async Task<bool> IsInCompletedBankStatementAsync(
        IEnumerable<Guid> accountIds,
        DateOnly journalDate,
        CancellationToken ct)
    {
        var accountIdArray = accountIds.Distinct().ToArray();
        if (accountIdArray.Length == 0)
            return false;

        var bankAccounts = await _db.BankAccounts
            .FromSqlInterpolated($"SELECT * FROM bank_accounts WHERE gl_account_id = ANY({accountIdArray}) ORDER BY id FOR UPDATE")
            .ToListAsync(ct);
        var bankAccountIds = bankAccounts.Select(account => account.Id).ToList();
        foreach (var bankAccountId in bankAccountIds)
        {
            if (await _db.BankReconciliations.AsNoTracking().AnyAsync(reconciliation =>
                    reconciliation.BankAccountId == bankAccountId &&
                    reconciliation.Status == "Completed" &&
                    journalDate >= reconciliation.StatementFrom &&
                    journalDate <= reconciliation.StatementTo, ct))
                return true;
        }
        return false;
    }

    private static string ComputeRequestHash(CreateJournalDraftRequest request, string sourceType)
    {
        var lines = request.Lines
            .OrderBy(line => line.AccountId)
            .ThenBy(line => line.Debit)
            .ThenBy(line => line.Credit)
            .Select(line => new
            {
                line.AccountId,
                Debit = line.Debit.ToString("G29", System.Globalization.CultureInfo.InvariantCulture),
                Credit = line.Credit.ToString("G29", System.Globalization.CultureInfo.InvariantCulture),
                Memo = line.Memo?.Trim()
            })
            .ToArray();
        var canonical = JsonSerializer.Serialize(new
        {
            request.JournalDate,
            request.VenueId,
            request.SourceId,
            sourceType,
            Description = request.Description?.Trim(),
            Lines = lines
        });
        return HashText(canonical);
    }

    private static string HashText(string value) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));

    private static FinanceOperationResult Success(Guid id, bool alreadyApplied = false) =>
        new(true, null, id, alreadyApplied);

    private static FinanceOperationResult Failure(string error, bool notFound = false) =>
        new(false, error, NotFound: notFound);
}
