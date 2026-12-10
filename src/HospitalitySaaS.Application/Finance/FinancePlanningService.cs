using System.Text.Json;
using System.Globalization;
using System.Text;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed record FinancePlanningResult<T>(
    bool Success, string? Error, T? Value = default, bool NotFound = false, bool Conflict = false);

public sealed record CreateFinanceBudgetRequest(
    Guid? VenueId,
    int FiscalYear,
    string Name,
    Guid? BasedOnVersionId,
    string DriversJson,
    DateOnly? BaselineFrom = null,
    DateOnly? BaselineTo = null,
    bool IncludeProvisional = false,
    string? ProvisionalAcknowledgement = null);

public sealed record FinanceBudgetLineRequest(
    DateOnly PeriodStart,
    Guid AccountId,
    Guid? DepartmentId,
    decimal Amount,
    string DriverType,
    Dictionary<string, decimal>? DriverInputs,
    string? Commentary);

public sealed record FinanceBudgetSummary(
    Guid Id,
    Guid? VenueId,
    int FiscalYear,
    int VersionNumber,
    string Name,
    string Status,
    Guid CreatedByUserId,
    Guid? ApprovedByUserId,
    DateTimeOffset CreatedAt,
    int LineCount,
    string TrustStatus,
    bool IsStale,
    string? StaleReason);

public sealed record FinanceBudgetVarianceLine(
    DateOnly PeriodStart,
    Guid AccountId,
    string AccountCode,
    string AccountName,
    string AccountType,
    Guid? DepartmentId,
    decimal Budget,
    decimal? Actual,
    FinanceVariance? Variance,
    IReadOnlyList<FinanceVarianceSource> Sources,
    string ActualAttribution);

public sealed record FinanceBudgetVarianceReport(
    Guid BudgetVersionId,
    Guid? VenueId,
    IReadOnlyList<FinanceBudgetVarianceLine> Lines,
    decimal BudgetRevenue,
    decimal ActualRevenue,
    decimal BudgetExpenses,
    decimal ActualExpenses,
    decimal ActualNetIncome,
    bool IncomeStatementReconciles,
    IReadOnlyList<object> PeriodTrust,
    bool BaselineIsStale,
    string? BaselineStaleReason,
    JsonElement BaselineTrust);

public sealed record FinanceVarianceSource(
    Guid JournalEntryId,
    DateOnly JournalDate,
    string SourceType,
    Guid? SourceId,
    decimal Amount);

public sealed record CreateFinanceScenarioRequest(
    Guid BudgetVersionId,
    string Name,
    decimal RevenuePriceChangePercent,
    decimal OccupancyChangePercent,
    decimal WageCostChangePercent,
    decimal SupplierCostChangePercent,
    IReadOnlyList<Guid> WageAccountIds,
    IReadOnlyList<Guid> SupplierAccountIds);

public sealed record FinanceScenarioLine(
    DateOnly PeriodStart,
    Guid AccountId,
    string AccountCode,
    string AccountName,
    string AccountType,
    decimal ApprovedBudget,
    decimal ScenarioBudget,
    decimal Change);

public sealed record FinanceScenarioView(
    Guid Id,
    Guid? VenueId,
    Guid BaseBudgetVersionId,
    string Name,
    JsonElement Assumptions,
    IReadOnlyList<FinanceScenarioLine> Lines,
    decimal ApprovedTotal,
    decimal ScenarioTotal,
    decimal Change,
    DateTimeOffset CreatedAt);

public sealed record CreateFinanceForecastRequest(
    Guid? VenueId,
    Guid? AccountId,
    string Name,
    string Measure,
    DateOnly DataFrom,
    DateOnly DataTo,
    int WindowSize,
    int Horizon,
    bool IncludeProvisional,
    string? ProvisionalAcknowledgement,
    string Method = "MovingAverage");

public sealed record FinanceForecastView(
    Guid Id,
    Guid? VenueId,
    Guid? AccountId,
    string Name,
    string Measure,
    string Method,
    int WindowSize,
    int Horizon,
    DateOnly DataFrom,
    DateOnly DataTo,
    bool IsStale,
    string? StaleReason,
    JsonElement DataTrust,
    JsonElement MethodDetails,
    JsonElement Accuracy,
    IReadOnlyList<FinanceForecastPointView> Points);

public sealed record FinanceForecastPointView(
    DateOnly PeriodStart,
    decimal Estimate,
    decimal LowerBound,
    decimal UpperBound,
    decimal? BacktestActual,
    decimal? BacktestEstimate);

public sealed record FinanceLaborAnalysisReport(
    DateOnly From,
    DateOnly To,
    Guid? VenueId,
    decimal PostedPayrollExpense,
    decimal Revenue,
    decimal? LaborCostPercentOfRevenue,
    decimal PayrollHours,
    decimal PayrollOvertimeHours,
    decimal ScheduledHours,
    decimal? HoursVariance,
    decimal Covers,
    decimal OccupiedRoomNights,
    decimal? CostPerCover,
    decimal? CostPerOccupiedRoomNight,
    decimal UnallocatedPayrollExpense);

public sealed record CreateFinanceReforecastRequest(
    DateOnly DataTo,
    int Horizon,
    bool IncludeProvisional,
    string? ProvisionalAcknowledgement);

public sealed record FinanceReforecastReport(
    FinanceForecastView Forecast,
    IReadOnlyList<FinanceForecastPointView> ActualsToDate);

public sealed class FinancePlanningService
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly FinanceDataReadinessService _readiness;
    private readonly FinanceStatementService _statements;

    public FinancePlanningService(
        AppDbContext db,
        ITenantContext tenantContext,
        FinanceDataReadinessService readiness,
        FinanceStatementService statements)
    {
        _db = db;
        _tenantContext = tenantContext;
        _readiness = readiness;
        _statements = statements;
    }

    public async Task<IReadOnlyList<FinanceBudgetSummary>> ListBudgetsAsync(
        int? fiscalYear,
        Guid? venueId,
        CancellationToken ct)
    {
        var budgets = await _db.FinanceBudgetVersions.AsNoTracking()
            .Where(item => (fiscalYear == null || item.FiscalYear == fiscalYear) &&
                item.VenueId == venueId)
            .OrderByDescending(item => item.FiscalYear)
            .ThenByDescending(item => item.VersionNumber)
            .Take(250)
            .ToListAsync(ct);
        var ids = budgets.Select(item => item.Id).ToArray();
        var budgetIds = ids.ToList();
        var counts = await _db.FinanceBudgetLines.AsNoTracking()
            .Where(item => budgetIds.Contains(item.BudgetVersionId))
            .GroupBy(item => item.BudgetVersionId)
            .Select(group => new { Id = group.Key, Count = group.Count() })
            .ToDictionaryAsync(item => item.Id, item => item.Count, ct);
        var summaries = new List<FinanceBudgetSummary>(budgets.Count);
        foreach (var budget in budgets)
        {
            var staleReason = await GetBudgetStaleReasonAsync(budget, ct);
            summaries.Add(ToSummary(
                budget,
                counts.GetValueOrDefault(budget.Id),
                staleReason is not null,
                staleReason));
        }
        return summaries;
    }

    public async Task<FinancePlanningResult<int>> ImportBudgetCsvAsync(
        Guid budgetVersionId,
        string csv,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(csv) || csv.Length > 2_000_000)
            return Failure<int>("CSV import must contain at most 2 MB of data.");
        var parsed = ParseCsv(csv);
        if (parsed.Error is not null)
            return Failure<int>(parsed.Error);
        if (parsed.Rows.Count is < 2 or > 10_001)
            return Failure<int>("CSV must contain a header and between 1 and 10,000 budget lines.");
        var expectedHeader = new[]
        {
            "periodStart", "accountId", "departmentId", "amount", "driverType",
            "driverInputsJson", "commentary"
        };
        if (!parsed.Rows[0].SequenceEqual(expectedHeader, StringComparer.Ordinal))
            return Failure<int>("CSV header must be: " + string.Join(',', expectedHeader));
        var budget = await _db.FinanceBudgetVersions.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<int>("Budget version not found.", notFound: true);
        if (budget.Status != "Draft")
            return Failure<int>("Only Draft budgets accept CSV imports.");

        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var uniqueKeys = new HashSet<string>(StringComparer.Ordinal);
        for (var index = 1; index < parsed.Rows.Count; index++)
        {
            var row = parsed.Rows[index];
            if (row.Count != expectedHeader.Length)
                return Failure<int>($"CSV row {index + 1} must contain exactly {expectedHeader.Length} columns.");
            if (!DateOnly.TryParseExact(row[0], "yyyy-MM-dd", CultureInfo.InvariantCulture,
                    DateTimeStyles.None, out var periodStart) ||
                !Guid.TryParse(row[1], out var accountId) ||
                (row[2].Length > 0 && !Guid.TryParse(row[2], out _)) ||
                !decimal.TryParse(row[3], NumberStyles.Number, CultureInfo.InvariantCulture, out var amount))
                return Failure<int>($"CSV row {index + 1} has an invalid period, ID, or amount.");
            Guid? departmentId = row[2].Length == 0 ? null : Guid.Parse(row[2]);
            var uniqueKey = $"{periodStart:yyyy-MM-dd}:{accountId:D}:{departmentId?.ToString("D") ?? ""}";
            if (!uniqueKeys.Add(uniqueKey))
                return Failure<int>($"CSV contains duplicate budget lines at row {index + 1}.");
            Dictionary<string, decimal>? driverInputs;
            try
            {
                driverInputs = JsonSerializer.Deserialize<Dictionary<string, decimal>>(row[5]);
            }
            catch (JsonException)
            {
                return Failure<int>($"CSV row {index + 1} contains invalid driver-input JSON.");
            }
            var result = await SaveBudgetLineAsync(
                budgetVersionId,
                new FinanceBudgetLineRequest(
                    periodStart, accountId, departmentId, amount, row[4], driverInputs, row[6]),
                actorUserId,
                ct);
            if (!result.Success)
                return Failure<int>($"CSV row {index + 1}: {result.Error}");
        }
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new(true, null, parsed.Rows.Count - 1);
    }

    public async Task<FinancePlanningResult<string>> ExportBudgetCsvAsync(
        Guid budgetVersionId,
        CancellationToken ct)
    {
        if (!await _db.FinanceBudgetVersions.AnyAsync(item => item.Id == budgetVersionId, ct))
            return Failure<string>("Budget version not found.", notFound: true);
        var lines = await _db.FinanceBudgetLines.AsNoTracking()
            .Where(item => item.BudgetVersionId == budgetVersionId)
            .OrderBy(item => item.PeriodStart).ThenBy(item => item.AccountId).ThenBy(item => item.DepartmentId)
            .ToListAsync(ct);
        var builder = new StringBuilder("periodStart,accountId,departmentId,amount,driverType,driverInputsJson,commentary\r\n");
        foreach (var line in lines)
        {
            var fields = new[]
            {
                line.PeriodStart.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                line.AccountId.ToString("D"),
                line.DepartmentId?.ToString("D") ?? "",
                line.Amount.ToString(CultureInfo.InvariantCulture),
                line.DriverType,
                line.DriverInputsJson,
                line.Commentary ?? ""
            };
            builder.AppendLine(string.Join(',', fields.Select(EscapeCsv)));
        }
        return new(true, null, builder.ToString());
    }

    public async Task<FinancePlanningResult<FinanceScenarioView>> CreateScenarioAsync(
        CreateFinanceScenarioRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId || actorUserId == Guid.Empty)
            return Failure<FinanceScenarioView>("A tenant-scoped authenticated user is required.");
        if (string.IsNullOrWhiteSpace(request.Name) || request.Name.Trim().Length > 160 ||
            new[] { request.RevenuePriceChangePercent, request.OccupancyChangePercent,
                request.WageCostChangePercent, request.SupplierCostChangePercent }
                .Any(value => value is < -100m or > 500m))
            return Failure<FinanceScenarioView>("Scenario name and percentage assumptions are invalid.");
        var budget = await _db.FinanceBudgetVersions.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.BudgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceScenarioView>("Base budget version not found.", notFound: true);
        if (budget.Status is not ("Approved" or "Locked"))
            return Failure<FinanceScenarioView>("Scenarios can only compare against an approved or locked budget.");
        var staleReason = await GetBudgetStaleReasonAsync(budget, ct);
        if (staleReason is not null)
            return Failure<FinanceScenarioView>($"Base budget trust is stale: {staleReason}");
        if (string.IsNullOrWhiteSpace(budget.DataTrustJson) ||
            !await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId, ct))
            return Failure<FinanceScenarioView>("Scenario creator was not found in this tenant.");

        var wageIds = request.WageAccountIds.Distinct().ToList();
        var supplierIds = request.SupplierAccountIds.Distinct().ToList();
        if (wageIds.Intersect(supplierIds).Any())
            return Failure<FinanceScenarioView>("An expense account cannot be both wage and supplier-cost driven.");
        var scopedIds = wageIds.Concat(supplierIds).Distinct().ToList();
        var scopedAccounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => scopedIds.Contains(item.Id) && item.AccountType == "Expense" &&
                (item.VenueId == null || item.VenueId == budget.VenueId))
            .Select(item => item.Id)
            .ToListAsync(ct);
        if (scopedAccounts.Count != scopedIds.Count)
            return Failure<FinanceScenarioView>("Every scenario expense driver must be an expense account in the base-budget scope.");

        var lines = await _db.FinanceBudgetLines.AsNoTracking()
            .Where(item => item.BudgetVersionId == budget.Id)
            .OrderBy(item => item.PeriodStart).ThenBy(item => item.AccountId)
            .ToListAsync(ct);
        var accountIds = lines.Select(item => item.AccountId).Distinct().ToList();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => accountIds.Contains(item.Id)).ToDictionaryAsync(item => item.Id, ct);
        var priceFactor = 1m + request.RevenuePriceChangePercent / 100m;
        var occupancyFactor = 1m + request.OccupancyChangePercent / 100m;
        var projected = lines.Select(line =>
        {
            var account = accounts[line.AccountId];
            var factor = account.AccountType == "Revenue"
                ? priceFactor * occupancyFactor
                : wageIds.Contains(line.AccountId)
                    ? 1m + request.WageCostChangePercent / 100m
                    : supplierIds.Contains(line.AccountId)
                        ? 1m + request.SupplierCostChangePercent / 100m
                        : 1m;
            var scenarioAmount = decimal.Round(line.Amount * factor, 4, MidpointRounding.AwayFromZero);
            return new FinanceScenarioLine(
                line.PeriodStart, line.AccountId, account.Code, account.Name,
                account.AccountType, line.Amount, scenarioAmount, scenarioAmount - line.Amount);
        }).ToArray();
        var assumptions = new
        {
            request.RevenuePriceChangePercent,
            request.OccupancyChangePercent,
            request.WageCostChangePercent,
            request.SupplierCostChangePercent,
            WageAccountIds = wageIds,
            SupplierAccountIds = supplierIds,
            Formula = "Revenue = approved budget × (1 + price change) × (1 + occupancy change); selected expense accounts use their corresponding cost factor."
        };
        var approvedTotal = projected.Sum(item => item.ApprovedBudget);
        var scenarioTotal = projected.Sum(item => item.ScenarioBudget);
        var now = DateTimeOffset.UtcNow;
        var scenario = new FinancePlanningScenario
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = budget.VenueId,
            BaseBudgetVersionId = budget.Id,
            Name = request.Name.Trim(),
            AssumptionsJson = JsonSerializer.Serialize(assumptions, JsonOptions),
            ReportJson = JsonSerializer.Serialize(new
            {
                Lines = projected, ApprovedTotal = approvedTotal,
                ScenarioTotal = scenarioTotal, Change = scenarioTotal - approvedTotal
            }, JsonOptions),
            CreatedByUserId = actorUserId,
            CreatedAt = now
        };
        _db.FinancePlanningScenarios.Add(scenario);
        await _db.SaveChangesAsync(ct);
        return new(true, null, ToScenarioView(scenario, projected, approvedTotal, scenarioTotal));
    }

    public async Task<IReadOnlyList<FinanceScenarioView>> ListScenariosAsync(
        Guid? venueId,
        CancellationToken ct)
    {
        var scenarios = await _db.FinancePlanningScenarios.AsNoTracking()
            .Where(item => item.VenueId == venueId)
            .OrderByDescending(item => item.CreatedAt)
            .Take(100)
            .ToListAsync(ct);
        return scenarios.Select(item =>
        {
            var report = JsonSerializer.Deserialize<FinanceScenarioReport>(item.ReportJson, JsonOptions)
                ?? throw new JsonException($"Stored scenario report {item.Id} is invalid.");
            return ToScenarioView(item, report.Lines, report.ApprovedTotal, report.ScenarioTotal);
        }).ToArray();
    }

    public async Task<FinancePlanningResult<FinanceBudgetSummary>> CreateBudgetAsync(
        CreateFinanceBudgetRequest request,
        Guid actorUserId,
        CancellationToken ct,
        bool mayIncludeProvisional = false)
    {
        if (_tenantContext.TenantId is not Guid tenantId || actorUserId == Guid.Empty)
            return Failure<FinanceBudgetSummary>("A tenant-scoped authenticated user is required.");
        if (request.FiscalYear is < 2000 or > 2200 ||
            string.IsNullOrWhiteSpace(request.Name) || request.Name.Trim().Length > 160)
            return Failure<FinanceBudgetSummary>("Fiscal year and budget name are invalid.");
        if (!await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId, ct))
            return Failure<FinanceBudgetSummary>("Budget preparer was not found in this tenant.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(item => item.Id == venueId, ct))
            return Failure<FinanceBudgetSummary>("Venue was not found in this tenant.", notFound: true);
        FinanceBudgetVersion? basedOn = null;
        if (request.BasedOnVersionId is Guid basedOnId)
        {
            basedOn = await _db.FinanceBudgetVersions.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == basedOnId &&
                    item.VenueId == request.VenueId && item.FiscalYear == request.FiscalYear, ct);
            if (basedOn is null)
                return Failure<FinanceBudgetSummary>("Base budget version was not found in this scope.", notFound: true);
            var staleReason = await GetBudgetStaleReasonAsync(basedOn, ct);
            if (staleReason is not null)
                return Failure<FinanceBudgetSummary>($"Base budget trust is stale: {staleReason}");
        }
        if ((request.BaselineFrom is null) != (request.BaselineTo is null) ||
            (request.BaselineFrom is DateOnly baselineFrom &&
                request.BaselineTo is DateOnly baselineTo &&
                (baselineTo < baselineFrom || baselineFrom.AddMonths(35) < baselineTo)))
            return Failure<FinanceBudgetSummary>("Budget baseline must be a complete range of at most 36 monthly periods.");

        JsonDocument drivers;
        try
        {
            drivers = JsonDocument.Parse(string.IsNullOrWhiteSpace(request.DriversJson) ? "{}" : request.DriversJson);
        }
        catch (JsonException)
        {
            return Failure<FinanceBudgetSummary>("Budget drivers must be valid JSON.");
        }
        using (drivers)
        {
            if (drivers.RootElement.ValueKind != JsonValueKind.Object)
                return Failure<FinanceBudgetSummary>("Budget drivers must be a JSON object.");
        }

        var trustSnapshot = request.BaselineFrom is null && basedOn is not null
            ? JsonSerializer.Deserialize<List<PlanningTrustPeriod>>(basedOn.DataTrustJson, JsonOptions) ?? []
            : [];
        var baselineStart = request.BaselineFrom ?? basedOn?.BaselineFrom;
        var baselineEnd = request.BaselineTo ?? basedOn?.BaselineTo;
        if (request.BaselineFrom is DateOnly from && request.BaselineTo is DateOnly to)
        {
            trustSnapshot.Clear();
            var firstMonth = new DateOnly(from.Year, from.Month, 1);
            var lastMonth = new DateOnly(to.Year, to.Month, 1);
            for (var month = firstMonth; month <= lastMonth; month = month.AddMonths(1))
            {
                var readiness = await GetReadinessForMonthAsync(
                    month, month.AddMonths(1).AddDays(-1), request.VenueId, ct);
                var status = readiness is null ? "Unassessed" : readiness.IsStale ? "Stale" : readiness.Status;
                trustSnapshot.Add(new PlanningTrustPeriod(
                    month, status, readiness?.Id, readiness?.EvidenceFingerprint,
                    readiness?.IsStale, readiness?.StaleReason, readiness?.Checks));
            }
        }
        var provisionalUsed = trustSnapshot.Any(item => item.Status != "Trusted" || item.IsStale == true);
        var acknowledgement = request.ProvisionalAcknowledgement?.Trim();
        if (provisionalUsed &&
            (!request.IncludeProvisional || !mayIncludeProvisional || string.IsNullOrWhiteSpace(acknowledgement)))
            return Failure<FinanceBudgetSummary>(
                "Budget baseline has untrusted or stale periods. An Owner must explicitly include them and record a reason.");
        if (acknowledgement?.Length > 1000)
            return Failure<FinanceBudgetSummary>("Provisional acknowledgement cannot exceed 1000 characters.");

        var versionNumber = (await _db.FinanceBudgetVersions
            .Where(item => item.FiscalYear == request.FiscalYear && item.VenueId == request.VenueId)
            .Select(item => (int?)item.VersionNumber)
            .MaxAsync(ct) ?? 0) + 1;
        var now = DateTimeOffset.UtcNow;
        var budget = new FinanceBudgetVersion
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            BasedOnVersionId = request.BasedOnVersionId,
            FiscalYear = request.FiscalYear,
            VersionNumber = versionNumber,
            Name = request.Name.Trim(),
            DriversJson = request.DriversJson,
            BaselineFrom = baselineStart.HasValue
                ? new DateOnly(baselineStart.Value.Year, baselineStart.Value.Month, 1)
                : null,
            BaselineTo = baselineEnd.HasValue
                ? new DateOnly(baselineEnd.Value.Year, baselineEnd.Value.Month, 1)
                : null,
            DataTrustJson = JsonSerializer.Serialize(trustSnapshot, JsonOptions),
            ProvisionalAcknowledgement = provisionalUsed ? acknowledgement : null,
            CreatedByUserId = actorUserId,
            CreatedAt = now,
            UpdatedAt = now
        };
        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        _db.FinanceBudgetVersions.Add(budget);
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            return Failure<FinanceBudgetSummary>(
                "Another budget version was created for this venue and fiscal year at the same time. Refresh the budget list and try again.",
                conflict: true);
        }
        if (basedOn is not null)
        {
            var baseLines = await _db.FinanceBudgetLines.AsNoTracking()
                .Where(line => line.BudgetVersionId == basedOn.Id)
                .ToListAsync(ct);
            _db.FinanceBudgetLines.AddRange(baseLines.Select(line => new FinanceBudgetLine
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                BudgetVersionId = budget.Id,
                PeriodStart = line.PeriodStart,
                AccountId = line.AccountId,
                DepartmentId = line.DepartmentId,
                Amount = line.Amount,
                DriverType = line.DriverType,
                DriverInputsJson = line.DriverInputsJson,
                Commentary = line.Commentary
            }));
        }
        _db.FinanceBudgetEvents.Add(NewEvent(tenantId, budget.Id, actorUserId, "Created", null, now));
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new(true, null, ToSummary(budget, 0));
    }

    public async Task<FinancePlanningResult<FinanceBudgetLine>> SaveBudgetLineAsync(
        Guid budgetVersionId,
        FinanceBudgetLineRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        var budget = await _db.FinanceBudgetVersions
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceBudgetLine>("Budget version not found.", notFound: true);
        if (budget.Status != "Draft")
            return Failure<FinanceBudgetLine>("Only Draft budgets can be changed.");
        if (actorUserId == Guid.Empty || !await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId, ct))
            return Failure<FinanceBudgetLine>("A tenant-scoped authenticated user is required.");
        if (request.PeriodStart.Day != 1 || request.PeriodStart.Year != budget.FiscalYear)
            return Failure<FinanceBudgetLine>("Budget lines must start on the first day of a month in the budget fiscal year.");
        var account = await _db.ChartOfAccounts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.AccountId, ct);
        if (account is null)
            return Failure<FinanceBudgetLine>("Account not found in this tenant.", notFound: true);
        if (account.AccountType is not ("Revenue" or "Expense"))
            return Failure<FinanceBudgetLine>("Budgets can only be entered for revenue and expense accounts.");
        if (account.VenueId is Guid accountVenue && accountVenue != budget.VenueId)
            return Failure<FinanceBudgetLine>("Account is not available in the budget venue.");
        if (request.DepartmentId is Guid departmentId)
        {
            var department = await _db.Departments.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == departmentId, ct);
            if (department is null)
                return Failure<FinanceBudgetLine>("Department not found in this tenant.", notFound: true);
            if (department.VenueId is Guid departmentVenue && departmentVenue != budget.VenueId)
                return Failure<FinanceBudgetLine>("Department is not available in the budget venue.");
        }
        if (string.IsNullOrWhiteSpace(request.DriverType) ||
            request.DriverType is not ("Manual" or "CoversAverageCheck" or "OccupancyAverageRate" or "HoursWageRate"))
            return Failure<FinanceBudgetLine>("Unsupported budget driver.");
        if (!string.IsNullOrWhiteSpace(request.Commentary) && request.Commentary.Length > 1000)
            return Failure<FinanceBudgetLine>("Commentary cannot exceed 1000 characters.");

        var driverInputs = request.DriverInputs ?? [];
        decimal amount;
        try
        {
            amount = request.DriverType switch
            {
                "Manual" => request.Amount,
                "CoversAverageCheck" => DriverProduct(driverInputs, "covers", "averageCheck"),
                "OccupancyAverageRate" => DriverProduct(driverInputs, "occupiedRooms", "averageRate"),
                "HoursWageRate" => DriverProduct(driverInputs, "hours", "wageRate"),
                _ => request.Amount
            };
        }
        catch (ArgumentException exception)
        {
            return Failure<FinanceBudgetLine>(exception.Message);
        }
        if (amount < 0)
            return Failure<FinanceBudgetLine>("Budget amount cannot be negative.");

        var line = await _db.FinanceBudgetLines.FirstOrDefaultAsync(item =>
            item.BudgetVersionId == budgetVersionId && item.PeriodStart == request.PeriodStart &&
            item.AccountId == request.AccountId && item.DepartmentId == request.DepartmentId, ct);
        if (line is null)
        {
            line = new FinanceBudgetLine
            {
                Id = Guid.NewGuid(),
                TenantId = budget.TenantId,
                BudgetVersionId = budgetVersionId,
                PeriodStart = request.PeriodStart,
                AccountId = request.AccountId,
                DepartmentId = request.DepartmentId
            };
            _db.FinanceBudgetLines.Add(line);
        }
        line.Amount = amount;
        line.DriverType = request.DriverType;
        line.DriverInputsJson = JsonSerializer.Serialize(driverInputs, JsonOptions);
        line.Commentary = request.Commentary?.Trim();
        var now = DateTimeOffset.UtcNow;
        budget.UpdatedAt = now;
        _db.FinanceBudgetEvents.Add(NewEvent(
            budget.TenantId, budget.Id, actorUserId, "LineSaved", line.Commentary, now));
        await _db.SaveChangesAsync(ct);
        return new(true, null, line);
    }

    public async Task<FinancePlanningResult<FinanceBudgetSummary>> SubmitBudgetAsync(
        Guid budgetVersionId,
        Guid actorUserId,
        string? comment,
        CancellationToken ct)
    {
        var budget = await _db.FinanceBudgetVersions
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceBudgetSummary>("Budget version not found.", notFound: true);
        if (budget.Status != "Draft" || budget.CreatedByUserId != actorUserId)
            return Failure<FinanceBudgetSummary>("Only its preparer can submit a Draft budget for approval.");
        if (!await _db.FinanceBudgetLines.AnyAsync(item => item.BudgetVersionId == budgetVersionId, ct))
            return Failure<FinanceBudgetSummary>("A budget must contain at least one line before approval.");
        var now = DateTimeOffset.UtcNow;
        budget.Status = "PendingApproval";
        budget.SubmittedAt = now;
        budget.UpdatedAt = now;
        _db.FinanceBudgetEvents.Add(NewEvent(budget.TenantId, budget.Id, actorUserId, "Submitted", comment, now));
        await _db.SaveChangesAsync(ct);
        return new(true, null, ToSummary(budget, await _db.FinanceBudgetLines.CountAsync(
            item => item.BudgetVersionId == budget.Id, ct)));
    }

    public async Task<FinancePlanningResult<FinanceBudgetSummary>> DecideBudgetAsync(
        Guid budgetVersionId,
        Guid actorUserId,
        bool approve,
        string comment,
        CancellationToken ct)
    {
        var normalized = comment?.Trim();
        if (actorUserId == Guid.Empty || string.IsNullOrWhiteSpace(normalized) || normalized.Length > 1000)
            return Failure<FinanceBudgetSummary>("An approver and a reasoned decision comment are required.");
        if (!await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId && item.Role == UserRole.Owner, ct))
            return Failure<FinanceBudgetSummary>("Only a tenant Owner can approve or reject a budget.");
        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var budget = await _db.FinanceBudgetVersions
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceBudgetSummary>("Budget version not found.", notFound: true);
        if (budget.Status != "PendingApproval")
            return Failure<FinanceBudgetSummary>("Only pending budgets can be approved or rejected.");
        if (budget.CreatedByUserId == actorUserId)
            return Failure<FinanceBudgetSummary>("The requester cannot approve their own budget.");
        var now = DateTimeOffset.UtcNow;
        _db.FinanceBudgetApprovals.Add(new FinanceBudgetApproval
        {
            Id = Guid.NewGuid(),
            TenantId = budget.TenantId,
            BudgetVersionId = budget.Id,
            ApproverUserId = actorUserId,
            Decision = approve ? "Approved" : "Rejected",
            Comment = normalized,
            DecidedAt = now
        });
        await _db.SaveChangesAsync(ct);
        budget.Status = approve ? "Approved" : "Draft";
        budget.ApprovedByUserId = approve ? actorUserId : null;
        budget.ApprovedAt = approve ? now : null;
        budget.UpdatedAt = now;
        _db.FinanceBudgetEvents.Add(NewEvent(
            budget.TenantId, budget.Id, actorUserId, approve ? "Approved" : "Rejected", normalized, now));
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new(true, null, ToSummary(budget, await _db.FinanceBudgetLines.CountAsync(
            item => item.BudgetVersionId == budget.Id, ct)));
    }

    public async Task<FinancePlanningResult<FinanceBudgetSummary>> LockBudgetAsync(
        Guid budgetVersionId,
        Guid actorUserId,
        CancellationToken ct)
    {
        var budget = await _db.FinanceBudgetVersions
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceBudgetSummary>("Budget version not found.", notFound: true);
        if (!await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId && item.Role == UserRole.Owner, ct))
            return Failure<FinanceBudgetSummary>("Only a tenant Owner can lock a budget.");
        if (budget.Status != "Approved")
            return Failure<FinanceBudgetSummary>("Only an approved budget can be locked.");
        var now = DateTimeOffset.UtcNow;
        budget.Status = "Locked";
        budget.LockedByUserId = actorUserId;
        budget.LockedAt = now;
        budget.UpdatedAt = now;
        _db.FinanceBudgetEvents.Add(NewEvent(budget.TenantId, budget.Id, actorUserId, "Locked", null, now));
        await _db.SaveChangesAsync(ct);
        return new(true, null, ToSummary(budget, await _db.FinanceBudgetLines.CountAsync(
            item => item.BudgetVersionId == budget.Id, ct)));
    }

    public async Task<FinancePlanningResult<FinanceBudgetVarianceReport>> GetBudgetVarianceAsync(
        Guid budgetVersionId,
        CancellationToken ct)
    {
        var budget = await _db.FinanceBudgetVersions.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == budgetVersionId, ct);
        if (budget is null)
            return Failure<FinanceBudgetVarianceReport>("Budget version not found.", notFound: true);
        var lines = await _db.FinanceBudgetLines.AsNoTracking()
            .Where(item => item.BudgetVersionId == budgetVersionId)
            .OrderBy(item => item.PeriodStart).ThenBy(item => item.AccountId)
            .ThenBy(item => item.DepartmentId)
            .ToListAsync(ct);
        var budgetAccountIds = lines.Select(line => line.AccountId).Distinct().ToList();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => budgetAccountIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        var departmentIds = lines.Where(item => item.DepartmentId != null)
            .Select(item => item.DepartmentId!.Value).Distinct().ToList();
        var departments = await _db.Departments.AsNoTracking()
            .Where(item => departmentIds.Contains(item.Id))
            .ToDictionaryAsync(item => item.Id, ct);
        var periods = lines.Select(item => item.PeriodStart).Distinct().Order().ToArray();
        var trust = new List<object>();
        var scale = await GetBaseCurrencyScaleAsync(ct);
        var reportLines = new List<FinanceBudgetVarianceLine>();
        decimal statementRevenue = 0;
        decimal statementExpenses = 0;
        decimal actualRevenue = 0;
        decimal actualExpenses = 0;
        foreach (var periodStart in periods)
        {
            var end = periodStart.AddMonths(1).AddDays(-1);
            var actuals = await GetActualsAsync(periodStart, end, budget.VenueId, ct);
            var actualsByDepartment = await GetActualsByDepartmentAsync(periodStart, end, budget.VenueId, ct);
            var statementForMonth = await _statements.GetIncomeStatementAsync(
                periodStart, end, budget.VenueId, null, null, ct);
            statementRevenue += statementForMonth.Revenue;
            statementExpenses += statementForMonth.Expenses;
            var actualAccountIds = actuals.Keys.ToList();
            var actualAccountTypes = await _db.ChartOfAccounts.AsNoTracking()
                .Where(item => actualAccountIds.Contains(item.Id))
                .ToDictionaryAsync(item => item.Id, item => item.AccountType, ct);
            actualRevenue += actuals.Where(item =>
                actualAccountTypes.GetValueOrDefault(item.Key) == "Revenue").Sum(item => item.Value);
            actualExpenses += actuals.Where(item =>
                actualAccountTypes.GetValueOrDefault(item.Key) == "Expense").Sum(item => item.Value);
            var readiness = await GetReadinessForMonthAsync(periodStart, end, budget.VenueId, ct);
            trust.Add(new
            {
                PeriodStart = periodStart,
                Status = readiness?.Status ?? "Unassessed",
                readiness?.Id,
                readiness?.IsStale,
                readiness?.StaleReason,
                Checks = readiness?.Checks
            });
            foreach (var line in lines.Where(item => item.PeriodStart == periodStart))
            {
                var account = accounts[line.AccountId];
                var actual = line.DepartmentId is null
                    ? actuals.GetValueOrDefault(line.AccountId)
                    : actualsByDepartment.GetValueOrDefault((line.AccountId, line.DepartmentId));
                var variance = actual is decimal actualAmount
                    ? FinancePlanningMath.CalculateVariance(
                        actualAmount, line.Amount, account.AccountType, scale)
                    : null;
                var sources = await GetVarianceSourcesAsync(
                    periodStart, end, budget.VenueId, line.AccountId, line.DepartmentId, account, ct);
                reportLines.Add(new FinanceBudgetVarianceLine(
                    periodStart,
                    line.AccountId,
                    account.Code,
                    account.Name,
                    account.AccountType,
                    line.DepartmentId,
                    line.Amount,
                    actual,
                    variance,
                    sources,
                    line.DepartmentId is null
                        ? "Venue/account posted GL"
                        : $"Posted GL tagged to department '{departments.GetValueOrDefault(line.DepartmentId.Value)?.Name ?? "unknown"}'; untagged historical journal lines are not included."));
            }
        }

        var budgetRevenue = reportLines.Where(item => item.AccountType == "Revenue").Sum(item => item.Budget);
        var budgetExpenses = reportLines.Where(item => item.AccountType == "Expense").Sum(item => item.Budget);
        var baselineStaleReason = await GetBudgetStaleReasonAsync(budget, ct);
        using var baselineTrust = JsonDocument.Parse(budget.DataTrustJson);
        return new(true, null, new FinanceBudgetVarianceReport(
            budget.Id,
            budget.VenueId,
            reportLines,
            budgetRevenue,
            actualRevenue,
            budgetExpenses,
            actualExpenses,
            actualRevenue - actualExpenses,
            actualRevenue == statementRevenue && actualExpenses == statementExpenses,
            trust,
            baselineStaleReason is not null,
            baselineStaleReason,
            baselineTrust.RootElement.Clone()));
    }

    public async Task<FinancePlanningResult<FinanceLaborAnalysisReport>> GetLaborAnalysisAsync(
        DateOnly from,
        DateOnly to,
        Guid? venueId,
        CancellationToken ct)
    {
        if (to < from || from.AddYears(2) < to)
            return Failure<FinanceLaborAnalysisReport>("Labor analysis range must be no more than 24 months.");
        if (venueId is Guid scopedVenue &&
            !await _db.Venues.AnyAsync(item => item.Id == scopedVenue, ct))
            return Failure<FinanceLaborAnalysisReport>("Venue was not found in this tenant.", notFound: true);

        var includedPayrollRunIds = await _db.PayrollRuns.AsNoTracking()
            .Where(run => (run.Status == PayrollRunStatus.Finalized || run.Status == PayrollRunStatus.Paid) &&
                run.PeriodStart >= from && run.PeriodEnd <= to)
            .Select(run => run.Id)
            .ToListAsync(ct);
        var dateFrom = StartOfDay(from);
        var dateUntil = StartOfDay(to.AddDays(1));
        var postedPayrollExpense = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                join account in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals account.Id
                where entry.Status == "Posted" && entry.SourceType == "payroll_run" &&
                    entry.SourceId != null && includedPayrollRunIds.Contains(entry.SourceId.Value) &&
                    entry.JournalDate >= @from && entry.JournalDate <= to &&
                    account.AccountType == "Expense" &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                select line.Debit - line.Credit)
            .SumAsync(ct);
        var unallocatedPayrollExpense = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                join account in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals account.Id
                where entry.Status == "Posted" && entry.SourceType == "payroll_run" &&
                    entry.SourceId != null && includedPayrollRunIds.Contains(entry.SourceId.Value) &&
                    entry.JournalDate >= @from && entry.JournalDate <= to &&
                    account.AccountType == "Expense" && line.VenueId == null && entry.VenueId == null
                select line.Debit - line.Credit)
            .SumAsync(ct);
        var revenue = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                join account in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals account.Id
                where entry.Status == "Posted" && entry.JournalDate >= @from && entry.JournalDate <= to &&
                    account.AccountType == "Revenue" &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                select line.Credit - line.Debit)
            .SumAsync(ct);
        var payrollHours = await (
                from line in _db.PayrollLineItems.AsNoTracking()
                join run in _db.PayrollRuns.AsNoTracking() on line.PayrollRunId equals run.Id
                where includedPayrollRunIds.Contains(run.Id) &&
                    (venueId == null || line.VenueIdSnapshot == venueId)
                select new { line.RegularHours, line.OvertimeHours })
            .ToListAsync(ct);
        var payrollRegularHours = payrollHours.Sum(item => item.RegularHours);
        var payrollOvertimeHours = payrollHours.Sum(item => item.OvertimeHours);

        var scheduledShiftRows = await (
                from assignment in _db.ShiftAssignments.AsNoTracking()
                join shift in _db.OperationalShifts.AsNoTracking() on assignment.ShiftId equals shift.Id
                where assignment.Status != AssignmentStatus.Cancelled &&
                    shift.StartsAt < dateUntil && shift.EndsAt > dateFrom &&
                    (venueId == null || shift.VenueId == venueId)
                select new { shift.StartsAt, shift.EndsAt })
            .ToListAsync(ct);
        var scheduledHours = scheduledShiftRows.Sum(shift =>
        {
            var start = shift.StartsAt > dateFrom ? shift.StartsAt : dateFrom;
            var end = shift.EndsAt < dateUntil ? shift.EndsAt : dateUntil;
            return end > start ? (decimal)(end - start).TotalHours : 0m;
        });
        var covers = await _db.Reservations.AsNoTracking()
            .Where(item => item.ReservationTime >= dateFrom && item.ReservationTime < dateUntil &&
                (item.Status == ReservationStatus.Confirmed ||
                 item.Status == ReservationStatus.Seated ||
                 item.Status == ReservationStatus.Completed) &&
                (venueId == null || item.VenueId == venueId))
            .SumAsync(item => (decimal)item.PartySize, ct);
        var roomRows = await _db.HotelReservations.AsNoTracking()
            .Where(item => item.CheckIn < to.AddDays(1) && item.CheckOut > from &&
                item.RoomId != null && (item.Status == "CheckedIn" || item.Status == "CheckedOut") &&
                (venueId == null || item.VenueId == venueId))
            .Select(item => new { item.CheckIn, item.CheckOut })
            .ToListAsync(ct);
        var occupiedRoomNights = roomRows.Sum(item =>
        {
            var start = item.CheckIn > from ? item.CheckIn : from;
            var end = item.CheckOut < to.AddDays(1) ? item.CheckOut : to.AddDays(1);
            return Math.Max(0, end.DayNumber - start.DayNumber);
        });

        return new(true, null, new FinanceLaborAnalysisReport(
            from,
            to,
            venueId,
            postedPayrollExpense,
            revenue,
            revenue == 0m ? null : decimal.Round(postedPayrollExpense / revenue * 100m, 2,
                MidpointRounding.AwayFromZero),
            payrollRegularHours + payrollOvertimeHours,
            payrollOvertimeHours,
            scheduledHours,
            payrollRegularHours + payrollOvertimeHours - scheduledHours,
            covers,
            occupiedRoomNights,
            covers == 0m ? null : decimal.Round(postedPayrollExpense / covers, 2, MidpointRounding.AwayFromZero),
            occupiedRoomNights == 0 ? null : decimal.Round(postedPayrollExpense / occupiedRoomNights, 2,
                MidpointRounding.AwayFromZero),
            unallocatedPayrollExpense));
    }

    public async Task<FinancePlanningResult<FinanceForecastView>> CreateForecastAsync(
        CreateFinanceForecastRequest request,
        Guid actorUserId,
        bool mayIncludeProvisional,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId || actorUserId == Guid.Empty)
            return Failure<FinanceForecastView>("A tenant-scoped authenticated user is required.");
        var measure = request.Measure.Trim();
        var method = request.Method.Trim();
        if (string.IsNullOrWhiteSpace(request.Name) || request.Name.Trim().Length > 160 ||
            measure is not ("Revenue" or "Expense" or "Account" or "Occupancy" or "Covers" or "Purchasing" or "CashFlow") ||
            method is not ("MovingAverage" or "SeasonalTrend" or "BookingPace"))
            return Failure<FinanceForecastView>("Forecast name, measure, or method is invalid.");
        if (measure == "Account" && request.AccountId is null)
            return Failure<FinanceForecastView>("An account is required for an account forecast.");
        if (measure != "Account" && request.AccountId is not null)
            return Failure<FinanceForecastView>("An account can only be selected for an Account forecast.");
        if (method == "BookingPace" && measure is not ("Occupancy" or "Covers"))
            return Failure<FinanceForecastView>("Booking-pace forecasts require Occupancy or Covers data.");
        if (request.AccountId is Guid accountId)
        {
            var account = await _db.ChartOfAccounts.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == accountId, ct);
            if (account is null || account.AccountType is not ("Revenue" or "Expense") ||
                (account.VenueId is Guid accountVenue && accountVenue != request.VenueId))
                return Failure<FinanceForecastView>("Forecast account is not a revenue or expense account in this venue.");
        }
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(item => item.Id == venueId, ct))
            return Failure<FinanceForecastView>("Venue not found in this tenant.", notFound: true);
        if (!await _db.UserAccounts.AnyAsync(item => item.Id == actorUserId, ct))
            return Failure<FinanceForecastView>("Forecast creator was not found in this tenant.");
        if (request.WindowSize is < 2 or > 24 || request.Horizon is < 1 or > 36 ||
            request.DataTo < request.DataFrom)
            return Failure<FinanceForecastView>("Forecast window, horizon, or date range is invalid.");

        var firstMonth = new DateOnly(request.DataFrom.Year, request.DataFrom.Month, 1);
        var lastMonth = new DateOnly(request.DataTo.Year, request.DataTo.Month, 1);
        if (lastMonth < firstMonth || firstMonth.AddMonths(35) < lastMonth)
            return Failure<FinanceForecastView>("Forecast baseline can span at most 36 monthly periods.");
        var observations = new List<ForecastObservation>();
        var trustSnapshot = new List<object>();
        var provisionalUsed = false;
        var periodCount = lastMonth.Month - firstMonth.Month + (lastMonth.Year - firstMonth.Year) * 12 + 1;
        for (var index = 0; index < periodCount; index++)
        {
            var month = firstMonth.AddMonths(index);
            var monthEnd = month.AddMonths(1).AddDays(-1);
            var readiness = await GetReadinessForMonthAsync(month, monthEnd, request.VenueId, ct);
            var trustStatus = readiness is null ? "Unassessed" : readiness.IsStale ? "Stale" : readiness.Status;
            var trusted = readiness is { Status: "Trusted", IsStale: false };
            if (!trusted)
            {
                provisionalUsed = true;
                if (!request.IncludeProvisional || !mayIncludeProvisional)
                    return Failure<FinanceForecastView>(
                        $"Forecast baseline includes {trustStatus} period {month:yyyy-MM}. Reconcile and reassess it, or use the authorized provisional option with a reason.");
            }
            trustSnapshot.Add(new
            {
                PeriodStart = month,
                Status = trustStatus,
                ReadinessAssessmentId = readiness?.Id,
                readiness?.IsStale,
                readiness?.StaleReason,
                Checks = readiness?.Checks
            });
            observations.Add(new ForecastObservation(
                month,
                await GetMonthlyMeasureAsync(month, monthEnd, request.VenueId, request.AccountId, measure, ct)));
        }
        var minimumObservations = method switch
        {
            "SeasonalTrend" => 24,
            "BookingPace" => 3,
            _ => request.WindowSize
        };
        if (observations.Count < minimumObservations)
            return Failure<FinanceForecastView>(
                $"{method} requires at least {minimumObservations} monthly observations in the baseline.");
        var acknowledgement = request.ProvisionalAcknowledgement?.Trim();
        if (provisionalUsed && string.IsNullOrWhiteSpace(acknowledgement))
            return Failure<FinanceForecastView>("A reason is required to include provisional or stale periods.");
        if (acknowledgement?.Length > 1000)
            return Failure<FinanceForecastView>("Provisional acknowledgement cannot exceed 1000 characters.");

        var scale = await GetBaseCurrencyScaleAsync(ct);
        var historicalPredictions = new List<decimal>();
        var historicalActuals = new List<decimal>();
        var historicalBacktests = new List<(ForecastPoint Point, decimal Actual)>();
        for (var index = minimumObservations; index < observations.Count; index++)
        {
            var history = observations.Take(index).ToArray();
            var predicted = BuildForecast(
                method,
                history,
                observations[index].Period,
                1,
                request.WindowSize,
                scale);
            var point = predicted.Points[0];
            historicalPredictions.Add(point.Estimate);
            historicalActuals.Add(observations[index].Value);
            historicalBacktests.Add((point, observations[index].Value));
        }
        var accuracy = FinancePlanningMath.CalculateMape(historicalActuals, historicalPredictions);
        var forecast = BuildForecast(
            method,
            observations,
            lastMonth.AddMonths(1),
            request.Horizon,
            request.WindowSize,
            scale);
        var now = DateTimeOffset.UtcNow;
        var entity = new FinanceForecast
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            AccountId = request.AccountId,
            Name = request.Name.Trim(),
            Measure = measure,
            Method = forecast.Method,
            WindowSize = forecast.WindowSize,
            Horizon = request.Horizon,
            DataFrom = firstMonth,
            DataTo = lastMonth,
            DataTrustJson = JsonSerializer.Serialize(trustSnapshot, JsonOptions),
            MethodDetailsJson = JsonSerializer.Serialize(new
            {
                forecast.Method,
                forecast.RangeMethod,
                forecast.DataFrom,
                forecast.DataTo,
                forecast.WindowSize,
                DataWindowMonths = observations.Count,
                Measure = measure,
                SourceDefinition = GetMeasureDefinition(measure),
                AccuracyMethod = method
            }, JsonOptions),
            AccuracyJson = JsonSerializer.Serialize(accuracy, JsonOptions),
            ProvisionalAcknowledgement = provisionalUsed ? acknowledgement : null,
            CreatedByUserId = actorUserId,
            CreatedAt = now
        };
        _db.FinanceForecasts.Add(entity);
        var storedPoints = historicalBacktests.Select(item => new FinanceForecastPoint
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ForecastId = entity.Id,
            PeriodStart = item.Point.Period,
            Estimate = item.Point.Estimate,
            LowerBound = item.Point.LowerBound,
            UpperBound = item.Point.UpperBound,
            BacktestActual = item.Actual,
            BacktestEstimate = item.Point.Estimate
        }).Concat(forecast.Points.Select(item => new FinanceForecastPoint
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ForecastId = entity.Id,
            PeriodStart = item.Period,
            Estimate = item.Estimate,
            LowerBound = item.LowerBound,
            UpperBound = item.UpperBound
        })).ToArray();
        _db.FinanceForecastPoints.AddRange(storedPoints);
        await _db.SaveChangesAsync(ct);
        return new(true, null, ToForecastView(entity, storedPoints, isStale: false, staleReason: null));
    }

    public async Task<FinancePlanningResult<FinanceReforecastReport>> CreateReforecastAsync(
        Guid forecastId,
        CreateFinanceReforecastRequest request,
        Guid actorUserId,
        bool mayIncludeProvisional,
        CancellationToken ct)
    {
        var source = await _db.FinanceForecasts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == forecastId, ct);
        if (source is null)
            return Failure<FinanceReforecastReport>("Forecast not found.", notFound: true);
        if (request.DataTo < source.DataFrom ||
            new DateOnly(request.DataTo.Year, request.DataTo.Month, 1) < source.DataFrom ||
            request.Horizon is < 1 or > 36)
            return Failure<FinanceReforecastReport>("Reforecast actual-through period or horizon is invalid.");

        var name = $"{source.Name} reforecast {request.DataTo:yyyy-MM}";
        if (name.Length > 160)
            name = name[..160];
        var created = await CreateForecastAsync(
            new CreateFinanceForecastRequest(
                source.VenueId,
                source.AccountId,
                name,
                source.Measure,
                source.DataFrom,
                request.DataTo,
                source.WindowSize,
                request.Horizon,
                request.IncludeProvisional,
                request.ProvisionalAcknowledgement,
                source.Method),
            actorUserId,
            mayIncludeProvisional,
            ct);
        if (!created.Success || created.Value is null)
            return Failure<FinanceReforecastReport>(created.Error ?? "Could not create rolling reforecast.", created.NotFound);

        var lastActualMonth = new DateOnly(request.DataTo.Year, request.DataTo.Month, 1);
        var actuals = new List<FinanceForecastPointView>();
        for (var month = new DateOnly(source.DataFrom.Year, source.DataFrom.Month, 1);
             month <= lastActualMonth;
             month = month.AddMonths(1))
        {
            var actual = await GetMonthlyMeasureAsync(
                month, month.AddMonths(1).AddDays(-1), source.VenueId, source.AccountId, source.Measure, ct);
            actuals.Add(new FinanceForecastPointView(month, actual, actual, actual, actual, null));
        }
        return new(true, null, new FinanceReforecastReport(created.Value, actuals));
    }

    public async Task<IReadOnlyList<FinanceForecastView>> ListForecastsAsync(
        Guid? venueId,
        CancellationToken ct)
    {
        var forecasts = await _db.FinanceForecasts.AsNoTracking()
            .Where(item => item.VenueId == venueId)
            .OrderByDescending(item => item.CreatedAt)
            .Take(100)
            .ToListAsync(ct);
        var ids = forecasts.Select(item => item.Id).ToArray();
        var forecastIds = ids.ToList();
        var points = await _db.FinanceForecastPoints.AsNoTracking()
            .Where(item => forecastIds.Contains(item.ForecastId))
            .OrderBy(item => item.PeriodStart)
            .ToListAsync(ct);
        var pointsByForecast = points.GroupBy(item => item.ForecastId)
            .ToDictionary(group => group.Key, group => (IReadOnlyList<FinanceForecastPoint>)group.ToArray());
        var views = new List<FinanceForecastView>(forecasts.Count);
        foreach (var forecast in forecasts)
        {
            var stale = await IsForecastStaleAsync(forecast, ct);
            views.Add(ToForecastView(forecast, pointsByForecast.GetValueOrDefault(forecast.Id, []),
                stale, stale ? "At least one baseline period is stale or has a newer readiness assessment." : null));
        }
        return views;
    }

    private async Task<bool> IsForecastStaleAsync(FinanceForecast forecast, CancellationToken ct)
    {
        using var document = JsonDocument.Parse(forecast.DataTrustJson);
        foreach (var period in document.RootElement.EnumerateArray())
        {
            var periodStart = DateOnly.Parse(
                period.GetProperty("periodStart").GetString()!,
                System.Globalization.CultureInfo.InvariantCulture);
            var periodEnd = periodStart.AddMonths(1).AddDays(-1);
            var oldId = period.TryGetProperty("readinessAssessmentId", out var idElement) &&
                idElement.ValueKind == JsonValueKind.String
                    ? idElement.GetGuid()
                    : (Guid?)null;
            var current = await GetReadinessForMonthAsync(periodStart, periodEnd, forecast.VenueId, ct);
            if (current?.IsStale == true || oldId != current?.Id)
                return true;
        }
        return false;
    }

    private async Task<string?> GetBudgetStaleReasonAsync(
        FinanceBudgetVersion budget,
        CancellationToken ct)
    {
        using var trust = JsonDocument.Parse(budget.DataTrustJson);
        foreach (var period in trust.RootElement.EnumerateArray())
        {
            var start = DateOnly.Parse(
                period.GetProperty("periodStart").GetString()!,
                System.Globalization.CultureInfo.InvariantCulture);
            var oldId = period.TryGetProperty("readinessAssessmentId", out var idElement) &&
                idElement.ValueKind == JsonValueKind.String
                    ? idElement.GetGuid()
                    : (Guid?)null;
            var oldFingerprint = period.TryGetProperty("evidenceFingerprint", out var fingerprintElement) &&
                fingerprintElement.ValueKind == JsonValueKind.String
                    ? fingerprintElement.GetString()
                    : null;
            var current = await GetReadinessForMonthAsync(
                start, start.AddMonths(1).AddDays(-1), budget.VenueId, ct);
            if (current?.IsStale == true || oldId != current?.Id ||
                !string.Equals(oldFingerprint, current?.EvidenceFingerprint, StringComparison.Ordinal))
                return $"Readiness evidence for {start:yyyy-MM} changed or is stale.";
        }
        return null;
    }

    private async Task<FinanceDataReadinessAssessmentView?> GetReadinessForMonthAsync(
        DateOnly from,
        DateOnly to,
        Guid? venueId,
        CancellationToken ct)
    {
        var period = await _db.AccountingPeriods.AsNoTracking()
            .Where(item => item.PeriodStart <= from && item.PeriodEnd >= to &&
                (item.VenueId == null || item.VenueId == venueId))
            .OrderByDescending(item => item.VenueId == venueId)
            .ThenByDescending(item => item.PeriodStart)
            .FirstOrDefaultAsync(ct);
        return period is null
            ? null
            : await _readiness.GetLatestAsync(period.Id, venueId, ct);
    }

    private async Task<Dictionary<Guid, decimal>> GetActualsAsync(
        DateOnly startDate,
        DateOnly to,
        Guid? venueId,
        CancellationToken ct)
    {
        var raw = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where entry.Status == "Posted" &&
                    entry.JournalDate >= startDate && entry.JournalDate <= to &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by line.AccountId into accountLines
                select new
                {
                    AccountId = accountLines.Key,
                    Debit = accountLines.Sum(item => item.Debit),
                    Credit = accountLines.Sum(item => item.Credit)
                })
            .ToListAsync(ct);
        var accountIds = raw.Select(item => item.AccountId).ToArray();
        var accountIdList = accountIds.ToList();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => accountIdList.Contains(item.Id) &&
                (item.AccountType == "Revenue" || item.AccountType == "Expense"))
            .ToDictionaryAsync(item => item.Id, ct);
        return raw.Where(item => accounts.ContainsKey(item.AccountId))
            .ToDictionary(item => item.AccountId, item =>
                FinanceStatementMath.NaturalAmount(accounts[item.AccountId].NormalBalance, item.Debit, item.Credit));
    }

    private async Task<Dictionary<(Guid AccountId, Guid? DepartmentId), decimal>> GetActualsByDepartmentAsync(
        DateOnly startDate,
        DateOnly to,
        Guid? venueId,
        CancellationToken ct)
    {
        var raw = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where entry.Status == "Posted" &&
                    entry.JournalDate >= startDate && entry.JournalDate <= to &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group line by new { line.AccountId, line.DepartmentId } into accountLines
                select new
                {
                    accountLines.Key.AccountId,
                    accountLines.Key.DepartmentId,
                    Debit = accountLines.Sum(item => item.Debit),
                    Credit = accountLines.Sum(item => item.Credit)
                })
            .ToListAsync(ct);
        var accountIds = raw.Select(item => item.AccountId).Distinct().ToList();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => accountIds.Contains(item.Id) &&
                (item.AccountType == "Revenue" || item.AccountType == "Expense"))
            .ToDictionaryAsync(item => item.Id, ct);
        return raw.Where(item => accounts.ContainsKey(item.AccountId))
            .ToDictionary(
                item => (item.AccountId, item.DepartmentId),
                item => FinanceStatementMath.NaturalAmount(
                    accounts[item.AccountId].NormalBalance, item.Debit, item.Credit));
    }

    private async Task<IReadOnlyList<FinanceVarianceSource>> GetVarianceSourcesAsync(
        DateOnly startDate,
        DateOnly endDate,
        Guid? venueId,
        Guid accountId,
        Guid? departmentId,
        ChartOfAccount account,
        CancellationToken ct)
    {
        var sourceRows = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                where line.AccountId == accountId &&
                    (departmentId == null || line.DepartmentId == departmentId) &&
                    entry.Status == "Posted" && entry.JournalDate >= startDate && entry.JournalDate <= endDate &&
                    (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                group new { line, entry } by new
                {
                    entry.Id,
                    entry.JournalDate,
                    entry.SourceType,
                    entry.SourceId
                } into journalLines
                select new
                {
                    journalLines.Key.Id,
                    journalLines.Key.JournalDate,
                    journalLines.Key.SourceType,
                    journalLines.Key.SourceId,
                    Debit = journalLines.Sum(item => item.line.Debit),
                    Credit = journalLines.Sum(item => item.line.Credit)
                })
            .OrderBy(item => item.JournalDate)
            .ThenBy(item => item.Id)
            .Take(1000)
            .ToListAsync(ct);
        return sourceRows.Select(item => new FinanceVarianceSource(
            item.Id,
            item.JournalDate,
            item.SourceType,
            item.SourceId,
            FinanceStatementMath.NaturalAmount(account.NormalBalance, item.Debit, item.Credit)))
            .ToArray();
    }

    private async Task<decimal> GetMonthlyMeasureAsync(
        DateOnly startDate,
        DateOnly to,
        Guid? venueId,
        Guid? accountId,
        string measure,
        CancellationToken ct)
    {
        if (measure == "Covers")
        {
            return await _db.Reservations.AsNoTracking()
                .Where(item => item.ReservationTime >= StartOfDay(startDate) &&
                    item.ReservationTime < StartOfDay(to.AddDays(1)) &&
                    (item.Status == ReservationStatus.Confirmed ||
                     item.Status == ReservationStatus.Seated ||
                     item.Status == ReservationStatus.Completed) &&
                    (venueId == null || item.VenueId == venueId))
                .SumAsync(item => (decimal)item.PartySize, ct);
        }
        if (measure == "Occupancy")
        {
            var reservations = await _db.HotelReservations.AsNoTracking()
                .Where(item => item.CheckIn < to.AddDays(1) && item.CheckOut > startDate &&
                    item.RoomId != null && (item.Status == "CheckedIn" || item.Status == "CheckedOut") &&
                    (venueId == null || item.VenueId == venueId))
                .Select(item => new { item.CheckIn, item.CheckOut })
                .ToListAsync(ct);
            var occupiedRoomNights = reservations.Sum(item =>
            {
                var firstNight = item.CheckIn > startDate ? item.CheckIn : startDate;
                var checkoutExclusive = to.AddDays(1);
                var lastNightExclusive = item.CheckOut < checkoutExclusive ? item.CheckOut : checkoutExclusive;
                return Math.Max(0, lastNightExclusive.DayNumber - firstNight.DayNumber);
            });
            var roomCount = await _db.HotelRooms.AsNoTracking()
                .CountAsync(item => item.Status != "OutOfService" &&
                    (venueId == null || item.VenueId == venueId), ct);
            var availableRoomNights = roomCount * (to.DayNumber - startDate.DayNumber + 1);
            return availableRoomNights == 0
                ? 0
                : decimal.Round((decimal)occupiedRoomNights / availableRoomNights * 100m, 2,
                    MidpointRounding.AwayFromZero);
        }
        if (measure == "Purchasing")
        {
            return await (
                    from line in _db.PurchaseOrderReceiptLines.AsNoTracking()
                    join receipt in _db.PurchaseOrderReceipts.AsNoTracking()
                        on line.ReceiptId equals receipt.Id
                    where receipt.Status == "Posted" &&
                        receipt.ReceiptDate >= startDate && receipt.ReceiptDate <= to &&
                        (venueId == null || receipt.VenueId == venueId)
                    select line.ExtendedCost)
                .SumAsync(ct);
        }
        if (measure == "CashFlow")
        {
            return await (
                    from line in _db.JournalLines.AsNoTracking()
                    join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                    join account in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals account.Id
                    where entry.Status == "Posted" && entry.JournalDate >= startDate &&
                        entry.JournalDate <= to && account.CashFlowClassification == "Cash" &&
                        (venueId == null || (line.VenueId ?? entry.VenueId) == venueId)
                    select account.NormalBalance == "Credit"
                        ? line.Credit - line.Debit
                        : line.Debit - line.Credit)
                .SumAsync(ct);
        }
        var actuals = await GetActualsAsync(startDate, to, venueId, ct);
        var actualAccountIds = actuals.Keys.ToList();
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => actualAccountIds.Contains(item.Id))
            .ToListAsync(ct);
        return accountId is Guid selected
            ? actuals.GetValueOrDefault(selected)
            : actuals.Where(item => measure == "Revenue"
                    ? accounts.FirstOrDefault(account => account.Id == item.Key)?.AccountType == "Revenue"
                    : measure == "Expense"
                        ? accounts.FirstOrDefault(account => account.Id == item.Key)?.AccountType == "Expense"
                        : true)
                .Sum(item => item.Value);
    }

    private static MovingAverageForecast BuildForecast(
        string method,
        IReadOnlyList<ForecastObservation> history,
        DateOnly firstPeriod,
        int horizon,
        int windowSize,
        int currencyScale) =>
        method switch
        {
            "SeasonalTrend" => FinancePlanningMath.BuildSeasonalTrendForecast(
                history, firstPeriod, horizon, currencyScale),
            "BookingPace" => FinancePlanningMath.BuildBookingPaceForecast(
                history, firstPeriod, horizon, currencyScale),
            _ => FinancePlanningMath.BuildMovingAverageForecast(
                history, windowSize, firstPeriod, horizon, currencyScale)
        };

    private static string GetMeasureDefinition(string measure) =>
        measure switch
        {
            "Revenue" => "Posted general-ledger revenue using account normal balances.",
            "Expense" => "Posted general-ledger expenses using account normal balances.",
            "Account" => "Posted general-ledger actuals for the selected revenue or expense account.",
            "Occupancy" => "Checked-in and checked-out assigned room nights divided by physical rooms available in the month.",
            "Covers" => "Party sizes on confirmed, seated, and completed table reservations in the month; walk-ins are excluded.",
            "Purchasing" => "Posted purchase-order receipt line extended cost by receipt date; this is receipts, not payment cash flow.",
            "CashFlow" => "Net movement on chart-of-account lines classified as Cash; timing assumptions beyond posted movement are not modeled.",
            _ => "Unsupported forecast measure."
        };

    private static DateTimeOffset StartOfDay(DateOnly day) =>
        new(day.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

    private async Task<int> GetBaseCurrencyScaleAsync(CancellationToken ct)
    {
        var currency = await _db.TenantFinanceSettings.AsNoTracking()
            .Select(item => item.BaseCurrencyCode)
            .FirstOrDefaultAsync(ct);
        var minorUnits = currency is null
            ? null
            : await _db.IsoCurrencies.AsNoTracking()
                .Where(item => item.Code == currency)
                .Select(item => item.MinorUnits)
                .FirstOrDefaultAsync(ct);
        return int.TryParse(minorUnits, out var scale) && scale is >= 0 and <= 6 ? scale : 2;
    }

    private static decimal DriverProduct(
        IReadOnlyDictionary<string, decimal> inputs,
        string quantityKey,
        string rateKey)
    {
        if (!inputs.TryGetValue(quantityKey, out var quantity) ||
            !inputs.TryGetValue(rateKey, out var rate) ||
            quantity < 0 || rate < 0)
            throw new ArgumentException($"Driver requires nonnegative '{quantityKey}' and '{rateKey}' values.");
        return quantity * rate;
    }

    private static FinanceScenarioView ToScenarioView(
        FinancePlanningScenario scenario,
        IReadOnlyList<FinanceScenarioLine> lines,
        decimal approvedTotal,
        decimal scenarioTotal) =>
        new FinanceScenarioView(
            scenario.Id,
            scenario.VenueId,
            scenario.BaseBudgetVersionId,
            scenario.Name,
            JsonDocument.Parse(scenario.AssumptionsJson).RootElement.Clone(),
            lines,
            approvedTotal,
            scenarioTotal,
            scenarioTotal - approvedTotal,
            scenario.CreatedAt);

    private static string EscapeCsv(string value) =>
        value.IndexOfAny([',', '"', '\r', '\n']) < 0
            ? value
            : $"\"{value.Replace("\"", "\"\"", StringComparison.Ordinal)}\"";

    private static (IReadOnlyList<List<string>> Rows, string? Error) ParseCsv(string csv)
    {
        var rows = new List<List<string>>();
        var row = new List<string>();
        var field = new StringBuilder();
        var quoted = false;
        var fieldClosed = false;
        for (var index = 0; index < csv.Length; index++)
        {
            var character = csv[index];
            if (quoted)
            {
                if (character == '"' && index + 1 < csv.Length && csv[index + 1] == '"')
                {
                    field.Append('"');
                    index++;
                }
                else if (character == '"')
                {
                    quoted = false;
                    fieldClosed = true;
                }
                else
                {
                    field.Append(character);
                }
                continue;
            }
            if (fieldClosed && character is not (',' or '\r' or '\n'))
                return ([], "CSV has unexpected characters after a quoted field.");
            if (character == '"' && field.Length == 0 && !fieldClosed)
            {
                quoted = true;
                continue;
            }
            if (character == ',')
            {
                row.Add(field.ToString());
                field.Clear();
                fieldClosed = false;
                continue;
            }
            if (character is '\r' or '\n')
            {
                row.Add(field.ToString());
                field.Clear();
                fieldClosed = false;
                if (row.Any(value => value.Length > 0))
                    rows.Add(row);
                row = [];
                if (character == '\r' && index + 1 < csv.Length && csv[index + 1] == '\n')
                    index++;
                continue;
            }
            if (character == '"')
                return ([], "CSV contains a quote inside an unquoted field.");
            field.Append(character);
        }
        if (quoted)
            return ([], "CSV contains an unterminated quoted field.");
        if (field.Length > 0 || fieldClosed || row.Count > 0)
        {
            row.Add(field.ToString());
            if (row.Any(value => value.Length > 0))
                rows.Add(row);
        }
        return (rows, null);
    }

    private static FinanceBudgetSummary ToSummary(
        FinanceBudgetVersion budget,
        int lineCount,
        bool isStale = false,
        string? staleReason = null)
    {
        using var trust = JsonDocument.Parse(budget.DataTrustJson);
        var periods = trust.RootElement.EnumerateArray().ToArray();
        var trustStatus = periods.Length == 0
            ? "NoBaseline"
            : isStale
                ? "Stale"
                : periods.All(item => item.GetProperty("status").GetString() == "Trusted")
                    ? "Trusted"
                    : "Provisional";
        return new FinanceBudgetSummary(
            budget.Id,
            budget.VenueId,
            budget.FiscalYear,
            budget.VersionNumber,
            budget.Name,
            budget.Status,
            budget.CreatedByUserId,
            budget.ApprovedByUserId,
            budget.CreatedAt,
            lineCount,
            trustStatus,
            isStale,
            staleReason);
    }

    private static FinanceForecastView ToForecastView(
        FinanceForecast forecast,
        IReadOnlyList<FinanceForecastPoint> points,
        bool isStale,
        string? staleReason) =>
        new(
            forecast.Id, forecast.VenueId, forecast.AccountId, forecast.Name, forecast.Measure,
            forecast.Method, forecast.WindowSize, forecast.Horizon, forecast.DataFrom, forecast.DataTo,
            isStale, staleReason,
            JsonDocument.Parse(forecast.DataTrustJson).RootElement.Clone(),
            JsonDocument.Parse(forecast.MethodDetailsJson).RootElement.Clone(),
            JsonDocument.Parse(forecast.AccuracyJson).RootElement.Clone(),
            points.Select(item => new FinanceForecastPointView(
                item.PeriodStart,
                item.Estimate,
                item.LowerBound,
                item.UpperBound,
                item.BacktestActual,
                item.BacktestEstimate)).ToArray());

    private static FinanceBudgetEvent NewEvent(
        Guid tenantId,
        Guid budgetId,
        Guid actorUserId,
        string eventType,
        string? comment,
        DateTimeOffset createdAt) =>
        new()
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BudgetVersionId = budgetId,
            ActorUserId = actorUserId,
            EventType = eventType,
            Comment = comment?.Trim(),
            CreatedAt = createdAt
        };

    private static FinancePlanningResult<T> Failure<T>(
        string error, bool notFound = false, bool conflict = false) =>
        new(false, error, default, notFound, conflict);

    private sealed record PlanningTrustPeriod(
        DateOnly PeriodStart,
        string Status,
        Guid? ReadinessAssessmentId,
        string? EvidenceFingerprint,
        bool? IsStale,
        string? StaleReason,
        IReadOnlyList<FinanceDataReadinessEvidenceView>? Checks);

    private sealed record FinanceScenarioReport(
        IReadOnlyList<FinanceScenarioLine> Lines,
        decimal ApprovedTotal,
        decimal ScenarioTotal);
}
