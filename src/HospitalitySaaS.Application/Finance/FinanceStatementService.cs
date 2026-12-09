using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record FinanceStatementLine(
    Guid AccountId,
    string Code,
    string Name,
    string AccountType,
    decimal Amount,
    decimal ComparativeAmount);

public sealed record IncomeStatementReport(
    DateOnly From,
    DateOnly To,
    DateOnly ComparativeFrom,
    DateOnly ComparativeTo,
    Guid? VenueId,
    string CurrencyCode,
    IReadOnlyList<FinanceStatementLine> Lines,
    decimal Revenue,
    decimal Expenses,
    decimal NetIncome,
    decimal ComparativeNetIncome);

public sealed record BalanceSheetReport(
    DateOnly AsOf,
    DateOnly ComparativeAsOf,
    Guid? VenueId,
    string CurrencyCode,
    IReadOnlyList<FinanceStatementLine> Lines,
    decimal Assets,
    decimal Liabilities,
    decimal Equity,
    decimal BalanceDifference,
    decimal ComparativeAssets,
    decimal ComparativeLiabilities,
    decimal ComparativeEquity,
    decimal ComparativeBalanceDifference);

public sealed record CashFlowSection(string Category, decimal Amount, decimal ComparativeAmount);

public sealed record CashFlowReport(
    DateOnly From,
    DateOnly To,
    DateOnly ComparativeFrom,
    DateOnly ComparativeTo,
    Guid? VenueId,
    string CurrencyCode,
    IReadOnlyList<CashFlowSection> Sections,
    decimal NetIncome,
    decimal NetChangeInCash,
    decimal LedgerCashMovement,
    decimal ReconciliationDifference,
    bool IsComplete,
    IReadOnlyList<Guid> UnclassifiedAccountIds);

public sealed record GeneralLedgerDetailLine(
    Guid JournalId,
    DateOnly JournalDate,
    string SourceType,
    Guid? SourceId,
    string? Description,
    string Status,
    Guid AccountId,
    string AccountCode,
    string AccountName,
    decimal Debit,
    decimal Credit,
    string? Memo,
    bool HasSourceJournalLink);

public sealed record GeneralLedgerDetailReport(
    Guid AccountId,
    string AccountCode,
    string AccountName,
    DateOnly From,
    DateOnly To,
    Guid? VenueId,
    decimal OpeningBalance,
    IReadOnlyList<GeneralLedgerDetailLine> Lines);

public static class FinanceStatementMath
{
    public static decimal NaturalAmount(
        string normalBalance,
        decimal debit,
        decimal credit) =>
        normalBalance == "Credit" ? credit - debit : debit - credit;

    public static decimal BalanceDifference(decimal assets, decimal liabilities, decimal equity) =>
        assets - liabilities - equity;

    public static decimal CashFlowDifference(decimal netChange, decimal ledgerCashMovement) =>
        decimal.Round(netChange - ledgerCashMovement, 4, MidpointRounding.AwayFromZero);
}

public sealed class FinanceStatementService
{
    private static readonly string[] CashFlowClassifications =
    [
        "OperatingAsset",
        "OperatingLiability",
        "InvestingAsset",
        "FinancingLiabilityEquity",
        "NonCashExpense",
        "Cash"
    ];

    private readonly AppDbContext _db;

    public FinanceStatementService(AppDbContext db) => _db = db;

    public async Task<FinanceOperationResult> SetCashFlowClassificationAsync(
        Guid accountId,
        string? classification,
        CancellationToken ct)
    {
        var normalized = string.IsNullOrWhiteSpace(classification) ? null : classification.Trim();
        if (normalized is not null && !CashFlowClassifications.Contains(normalized, StringComparer.Ordinal))
            return new FinanceOperationResult(false, "Unsupported cash-flow classification.");
        var account = await _db.ChartOfAccounts.FirstOrDefaultAsync(item => item.Id == accountId, ct);
        if (account is null)
            return new FinanceOperationResult(false, "Account not found.", NotFound: true);
        var classificationMatchesType = normalized switch
        {
            "OperatingAsset" or "InvestingAsset" or "Cash" => account.AccountType == "Asset",
            "OperatingLiability" => account.AccountType == "Liability",
            "FinancingLiabilityEquity" => account.AccountType is "Liability" or "Equity",
            "NonCashExpense" => account.AccountType == "Expense",
            _ => true
        };
        if (!classificationMatchesType)
            return new FinanceOperationResult(false, "Cash-flow classification does not match the account type.");
        account.CashFlowClassification = normalized;
        await _db.SaveChangesAsync(ct);
        return new FinanceOperationResult(true, null, account.Id);
    }

    public async Task<IncomeStatementReport> GetIncomeStatementAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        DateOnly? comparativeFrom,
        DateOnly? comparativeTo,
        CancellationToken ct)
    {
        ValidateRange(fromDate, toDate);
        var (compareFrom, compareTo) = ComparisonRange(fromDate, toDate, comparativeFrom, comparativeTo);
        var current = await GetTotalsAsync(fromDate, toDate, venueId, ct);
        var comparative = await GetTotalsAsync(compareFrom, compareTo, venueId, ct);
        var accounts = current.Keys.Union(comparative.Keys).ToList();
        var metadata = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accounts.Contains(account.Id))
            .ToDictionaryAsync(account => account.Id, ct);

        var lines = accounts
            .Where(id => metadata[id].AccountType is "Revenue" or "Expense")
            .Select(id =>
            {
                var account = metadata[id];
                var currentAmount = NaturalAmount(account.NormalBalance, current.GetValueOrDefault(id));
                var comparisonAmount = NaturalAmount(account.NormalBalance, comparative.GetValueOrDefault(id));
                return new FinanceStatementLine(
                    id,
                    account.Code,
                    account.Name,
                    account.AccountType,
                    currentAmount,
                    comparisonAmount);
            })
            .OrderBy(line => line.AccountType)
            .ThenBy(line => line.Code)
            .ToArray();
        var revenue = lines.Where(line => line.AccountType == "Revenue").Sum(line => line.Amount);
        var expenses = lines.Where(line => line.AccountType == "Expense").Sum(line => line.Amount);
        var comparativeNetIncome = lines.Sum(line =>
            line.AccountType == "Revenue" ? line.ComparativeAmount : -line.ComparativeAmount);
        return new IncomeStatementReport(
            fromDate,
            toDate,
            compareFrom,
            compareTo,
            venueId,
            await GetBaseCurrencyAsync(ct),
            lines,
            revenue,
            expenses,
            revenue - expenses,
            comparativeNetIncome);
    }

    public async Task<BalanceSheetReport> GetBalanceSheetAsync(
        DateOnly asOf,
        Guid? venueId,
        DateOnly? comparativeAsOf,
        CancellationToken ct)
    {
        var comparisonDate = comparativeAsOf ?? asOf.AddYears(-1);
        var current = await GetTotalsThroughAsync(asOf, venueId, ct);
        var comparative = await GetTotalsThroughAsync(comparisonDate, venueId, ct);
        var accountIds = current.Keys.Union(comparative.Keys).ToArray();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id))
            .ToDictionaryAsync(account => account.Id, ct);
        var lines = new List<FinanceStatementLine>();
        foreach (var id in accountIds)
        {
            var account = accounts[id];
            if (account.AccountType is not ("Asset" or "Liability" or "Equity"))
                continue;
            lines.Add(new FinanceStatementLine(
                id,
                account.Code,
                account.Name,
                account.AccountType,
                NaturalAmount(account.NormalBalance, current.GetValueOrDefault(id)),
                NaturalAmount(account.NormalBalance, comparative.GetValueOrDefault(id))));
        }

        var currentIncome = await GetNetIncomeThroughAsync(asOf, venueId, ct);
        var comparativeIncome = await GetNetIncomeThroughAsync(comparisonDate, venueId, ct);
        lines.Add(new FinanceStatementLine(
            Guid.Empty,
            "RETAINED-EARNINGS",
            "Current and prior earnings",
            "Equity",
            currentIncome,
            comparativeIncome));
        var sorted = lines.OrderBy(line => line.AccountType).ThenBy(line => line.Code).ToArray();
        var assets = sorted.Where(line => line.AccountType == "Asset").Sum(line => line.Amount);
        var liabilities = sorted.Where(line => line.AccountType == "Liability").Sum(line => line.Amount);
        var equity = sorted.Where(line => line.AccountType == "Equity").Sum(line => line.Amount);
        var comparativeAssets = sorted.Where(line => line.AccountType == "Asset").Sum(line => line.ComparativeAmount);
        var comparativeLiabilities = sorted.Where(line => line.AccountType == "Liability").Sum(line => line.ComparativeAmount);
        var comparativeEquity = sorted.Where(line => line.AccountType == "Equity").Sum(line => line.ComparativeAmount);
        return new BalanceSheetReport(
            asOf,
            comparisonDate,
            venueId,
            await GetBaseCurrencyAsync(ct),
            sorted,
            assets,
            liabilities,
            equity,
            FinanceStatementMath.BalanceDifference(assets, liabilities, equity),
            comparativeAssets,
            comparativeLiabilities,
            comparativeEquity,
            FinanceStatementMath.BalanceDifference(comparativeAssets, comparativeLiabilities, comparativeEquity));
    }

    public async Task<CashFlowReport> GetCashFlowAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        DateOnly? comparativeFrom,
        DateOnly? comparativeTo,
        CancellationToken ct)
    {
        ValidateRange(fromDate, toDate);
        var (compareFrom, compareTo) = ComparisonRange(fromDate, toDate, comparativeFrom, comparativeTo);
        var current = await CalculateCashFlowAsync(fromDate, toDate, venueId, ct);
        var comparative = await CalculateCashFlowAsync(compareFrom, compareTo, venueId, ct);
        var categories = new[] { "Operating", "Investing", "Financing" };
        var sections = categories.Select(category => new CashFlowSection(
            category,
            current.Sections.GetValueOrDefault(category),
            comparative.Sections.GetValueOrDefault(category))).ToArray();
        var netChange = sections.Sum(section => section.Amount);
        var difference = FinanceStatementMath.CashFlowDifference(netChange, current.LedgerCashMovement);
        var unclassified = current.UnclassifiedAccountIds;
        return new CashFlowReport(
            fromDate,
            toDate,
            compareFrom,
            compareTo,
            venueId,
            await GetBaseCurrencyAsync(ct),
            sections,
            current.NetIncome,
            netChange,
            current.LedgerCashMovement,
            difference,
            unclassified.Count == 0 && difference == 0,
            unclassified);
    }

    public async Task<GeneralLedgerDetailReport?> GetGeneralLedgerDetailAsync(
        Guid accountId,
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        CancellationToken ct)
    {
        ValidateRange(fromDate, toDate);
        var account = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => item.Id == accountId)
            .Select(item => new { item.Id, item.Code, item.Name, item.NormalBalance, item.VenueId })
            .FirstOrDefaultAsync(ct);
        if (account is null || (account.VenueId is not null && account.VenueId != venueId))
            return null;

        var prior = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where line.AccountId == accountId &&
                      entry.Status == "Posted" &&
                      entry.JournalDate < fromDate &&
                      (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by line.AccountId into accountGroup
                select new { Debit = accountGroup.Sum(line => line.Debit), Credit = accountGroup.Sum(line => line.Credit) })
            .FirstOrDefaultAsync(ct);
        var openingBalance = prior is null
            ? 0m
            : NaturalAmount(account.NormalBalance, (prior.Debit, prior.Credit));
        var lines = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where line.AccountId == accountId &&
                      entry.Status == "Posted" &&
                      entry.JournalDate >= fromDate &&
                      entry.JournalDate <= toDate &&
                      (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                orderby entry.JournalDate, entry.CreatedAt, line.Id
                select new GeneralLedgerDetailLine(
                    entry.Id,
                    entry.JournalDate,
                    entry.SourceType,
                    entry.SourceId,
                    entry.Description,
                    entry.Status,
                    account.Id,
                    account.Code,
                    account.Name,
                    line.Debit,
                    line.Credit,
                    line.Memo,
                    _db.AccountingSourceJournalLinks.Any(link =>
                        link.JournalEntryId == entry.Id &&
                        link.SourceType == entry.SourceType &&
                        link.SourceId == entry.SourceId)))
            .ToListAsync(ct);
        return new GeneralLedgerDetailReport(
            accountId, account.Code, account.Name, fromDate, toDate, venueId, openingBalance, lines);
    }

    private async Task<Dictionary<Guid, (decimal Debit, decimal Credit)>> GetTotalsAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        CancellationToken ct) =>
        await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where entry.Status == "Posted" &&
                      entry.JournalDate >= fromDate &&
                      entry.JournalDate <= toDate &&
                      (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by line.AccountId into accountGroup
                select new
                {
                    AccountId = accountGroup.Key,
                    Debit = accountGroup.Sum(line => line.Debit),
                    Credit = accountGroup.Sum(line => line.Credit)
                })
            .ToDictionaryAsync(item => item.AccountId, item => (item.Debit, item.Credit), ct);

    private async Task<Dictionary<Guid, (decimal Debit, decimal Credit)>> GetTotalsThroughAsync(
        DateOnly asOf,
        Guid? venueId,
        CancellationToken ct) =>
        await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where entry.Status == "Posted" &&
                      entry.JournalDate <= asOf &&
                      (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by line.AccountId into accountGroup
                select new
                {
                    AccountId = accountGroup.Key,
                    Debit = accountGroup.Sum(line => line.Debit),
                    Credit = accountGroup.Sum(line => line.Credit)
                })
            .ToDictionaryAsync(item => item.AccountId, item => (item.Debit, item.Credit), ct);

    private async Task<decimal> GetNetIncomeThroughAsync(DateOnly asOf, Guid? venueId, CancellationToken ct)
    {
        var totals = await GetTotalsThroughAsync(asOf, venueId, ct);
        var accountIds = totals.Keys.ToArray();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id) &&
                (account.AccountType == "Revenue" || account.AccountType == "Expense"))
            .ToListAsync(ct);
        return accounts.Sum(account =>
        {
            var amount = NaturalAmount(account.NormalBalance, totals.GetValueOrDefault(account.Id));
            return account.AccountType == "Revenue" ? amount : -amount;
        });
    }

    private async Task<CashFlowCalculation> CalculateCashFlowAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        CancellationToken ct)
    {
        var openingDate = fromDate.AddDays(-1);
        var opening = await GetTotalsThroughAsync(openingDate, venueId, ct);
        var closing = await GetTotalsThroughAsync(toDate, venueId, ct);
        var period = await GetTotalsAsync(fromDate, toDate, venueId, ct);
        var accountIds = opening.Keys.Union(closing.Keys).Union(period.Keys).ToArray();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id))
            .ToListAsync(ct);
        var bankAccountIds = await _db.BankAccounts.AsNoTracking()
            .Where(account => account.GlAccountId != null &&
                (venueId == null || account.VenueId == venueId))
            .Select(account => account.GlAccountId!.Value)
            .Distinct()
            .ToListAsync(ct);
        var classifiedCashAccountIds = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => account.CashFlowClassification == "Cash" &&
                (venueId == null || account.VenueId == null || account.VenueId == venueId))
            .Select(account => account.Id)
            .ToListAsync(ct);
        bankAccountIds = bankAccountIds.Union(classifiedCashAccountIds).Distinct().ToList();

        var sections = new Dictionary<string, decimal>
        {
            ["Operating"] = await GetNetIncomeInRangeAsync(fromDate, toDate, venueId, ct),
            ["Investing"] = 0,
            ["Financing"] = 0
        };
        var unclassified = new List<Guid>();
        foreach (var account in accounts)
        {
            if (bankAccountIds.Contains(account.Id) || account.CashFlowClassification == "Cash")
                continue;
            var openingAmount = NaturalAmount(account.NormalBalance, opening.GetValueOrDefault(account.Id));
            var closingAmount = NaturalAmount(account.NormalBalance, closing.GetValueOrDefault(account.Id));
            var periodAmount = NaturalAmount(account.NormalBalance, period.GetValueOrDefault(account.Id));
            switch (account.CashFlowClassification)
            {
                case "OperatingAsset":
                    sections["Operating"] += openingAmount - closingAmount;
                    break;
                case "OperatingLiability":
                    sections["Operating"] += closingAmount - openingAmount;
                    break;
                case "InvestingAsset":
                    sections["Investing"] += openingAmount - closingAmount;
                    break;
                case "FinancingLiabilityEquity":
                    sections["Financing"] += closingAmount - openingAmount;
                    break;
                case "NonCashExpense":
                    sections["Operating"] += periodAmount;
                    break;
                default:
                    if (account.AccountType is "Asset" or "Liability" or "Equity")
                        unclassified.Add(account.Id);
                    break;
            }
        }

        var bankIds = bankAccountIds.ToArray();
        var cashMovement = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where bankIds.Contains(line.AccountId) &&
                      entry.Status == "Posted" &&
                      entry.JournalDate >= fromDate &&
                      entry.JournalDate <= toDate &&
                      (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                select line.Debit - line.Credit)
            .SumAsync(ct);
        return new CashFlowCalculation(
            sections,
            await GetNetIncomeInRangeAsync(fromDate, toDate, venueId, ct),
            cashMovement,
            unclassified.Distinct().Order().ToArray());
    }

    private async Task<decimal> GetNetIncomeInRangeAsync(
        DateOnly fromDate,
        DateOnly toDate,
        Guid? venueId,
        CancellationToken ct)
    {
        var totals = await GetTotalsAsync(fromDate, toDate, venueId, ct);
        var accountIds = totals.Keys.ToArray();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id) &&
                (account.AccountType == "Revenue" || account.AccountType == "Expense"))
            .ToListAsync(ct);
        return accounts.Sum(account =>
        {
            var amount = NaturalAmount(account.NormalBalance, totals.GetValueOrDefault(account.Id));
            return account.AccountType == "Revenue" ? amount : -amount;
        });
    }

    private async Task<string> GetBaseCurrencyAsync(CancellationToken ct) =>
        await _db.TenantFinanceSettings.AsNoTracking()
            .Select(settings => settings.BaseCurrencyCode)
            .FirstOrDefaultAsync(ct) ?? string.Empty;

    private static decimal NaturalAmount(
        string normalBalance,
        (decimal Debit, decimal Credit)? totals) =>
        totals is null
            ? 0m
            : FinanceStatementMath.NaturalAmount(normalBalance, totals.Value.Debit, totals.Value.Credit);

    private static (DateOnly From, DateOnly To) ComparisonRange(
        DateOnly fromDate,
        DateOnly toDate,
        DateOnly? comparativeFrom,
        DateOnly? comparativeTo)
    {
        if (comparativeFrom is not null || comparativeTo is not null)
        {
            if (comparativeFrom is null || comparativeTo is null)
                throw new ArgumentException("Both comparative dates must be supplied.");
            ValidateRange(comparativeFrom.Value, comparativeTo.Value);
            return (comparativeFrom.Value, comparativeTo.Value);
        }
        var days = toDate.DayNumber - fromDate.DayNumber + 1;
        var compareTo = fromDate.AddDays(-1);
        return (compareTo.AddDays(1 - days), compareTo);
    }

    private static void ValidateRange(DateOnly fromDate, DateOnly toDate)
    {
        if (toDate < fromDate)
            throw new ArgumentException("The end date must be on or after the start date.");
    }

    private sealed record CashFlowCalculation(
        IReadOnlyDictionary<string, decimal> Sections,
        decimal NetIncome,
        decimal LedgerCashMovement,
        IReadOnlyList<Guid> UnclassifiedAccountIds);
}
