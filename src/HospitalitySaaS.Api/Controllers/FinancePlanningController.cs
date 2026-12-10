using System.Security.Claims;
using System.Text;
using HospitalitySaaS.Api.Common;
using HospitalitySaaS.Application.Finance;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using HospitalitySaaS.Api.Security;

namespace HospitalitySaaS.Api.Controllers;

public sealed record CreateFinanceBudgetDto(
    Guid? VenueId,
    int FiscalYear,
    string Name,
    Guid? BasedOnVersionId,
    string DriversJson = "{}",
    DateOnly? BaselineFrom = null,
    DateOnly? BaselineTo = null,
    bool IncludeProvisional = false,
    string? ProvisionalAcknowledgement = null);

public sealed record SubmitFinanceBudgetDto(string? Comment);
public sealed record DecideFinanceBudgetDto(bool Approve, string Comment);
public sealed record FinanceBudgetLineDto(
    DateOnly PeriodStart,
    Guid AccountId,
    Guid? DepartmentId,
    decimal Amount,
    string DriverType,
    Dictionary<string, decimal>? DriverInputs,
    string? Commentary);
public sealed record CreateFinanceForecastDto(
    Guid? VenueId,
    Guid? AccountId,
    string Name,
    string Measure,
    DateOnly DataFrom,
    DateOnly DataTo,
    int WindowSize,
    int Horizon,
    bool IncludeProvisional = false,
    string? ProvisionalAcknowledgement = null,
    string Method = "MovingAverage");
public sealed record ImportFinanceBudgetCsvDto(string Csv);
public sealed record CreateFinanceScenarioDto(
    Guid BudgetVersionId,
    string Name,
    decimal RevenuePriceChangePercent,
    decimal OccupancyChangePercent,
    decimal WageCostChangePercent,
    decimal SupplierCostChangePercent,
    IReadOnlyList<Guid> WageAccountIds,
    IReadOnlyList<Guid> SupplierAccountIds);
public sealed record CreateFinanceReforecastDto(
    DateOnly DataTo,
    int Horizon = 3,
    bool IncludeProvisional = false,
    string? ProvisionalAcknowledgement = null);

[ApiController]
[Route("api/v1/finance/planning")]
[Authorize(Roles = "Owner,Manager")]
[RequireModuleEntitlement("finance_accounting")]
public sealed class FinancePlanningController : ControllerBase
{
    private readonly FinancePlanningService _planning;

    public FinancePlanningController(FinancePlanningService planning) => _planning = planning;

    [HttpGet("budgets")]
    public async Task<IActionResult> ListBudgets(
        [FromQuery] int? fiscalYear,
        [FromQuery] Guid? venueId,
        CancellationToken ct) =>
        Ok(await _planning.ListBudgetsAsync(fiscalYear, venueId, ct));

    [HttpPost("budgets")]
    public async Task<IActionResult> CreateBudget(
        [FromBody] CreateFinanceBudgetDto dto,
        CancellationToken ct)
    {
        var result = await _planning.CreateBudgetAsync(
            new CreateFinanceBudgetRequest(
                dto.VenueId, dto.FiscalYear, dto.Name, dto.BasedOnVersionId, dto.DriversJson,
                dto.BaselineFrom, dto.BaselineTo, dto.IncludeProvisional, dto.ProvisionalAcknowledgement),
            CurrentActorId(),
            ct,
            User.IsInRole("Owner"));
        return PlanningResult(result);
    }

    [HttpPut("budgets/{budgetVersionId:guid}/lines")]
    public async Task<IActionResult> SaveBudgetLine(
        Guid budgetVersionId,
        [FromBody] FinanceBudgetLineDto dto,
        CancellationToken ct)
    {
        var result = await _planning.SaveBudgetLineAsync(
            budgetVersionId,
            new FinanceBudgetLineRequest(
                dto.PeriodStart, dto.AccountId, dto.DepartmentId, dto.Amount,
                dto.DriverType, dto.DriverInputs, dto.Commentary),
            CurrentActorId(),
            ct);
        return PlanningResult(result);
    }

    [HttpGet("budgets/{budgetVersionId:guid}/export")]
    public async Task<IActionResult> ExportBudget(Guid budgetVersionId, CancellationToken ct)
    {
        var result = await _planning.ExportBudgetCsvAsync(budgetVersionId, ct);
        return result.Success
            ? File(Encoding.UTF8.GetBytes(result.Value!), "text/csv; charset=utf-8",
                $"budget-{budgetVersionId:D}.csv")
            : result.NotFound
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpPost("budgets/{budgetVersionId:guid}/import")]
    public async Task<IActionResult> ImportBudget(
        Guid budgetVersionId,
        [FromBody] ImportFinanceBudgetCsvDto dto,
        CancellationToken ct) =>
        PlanningResult(await _planning.ImportBudgetCsvAsync(
            budgetVersionId, dto.Csv, CurrentActorId(), ct));

    [HttpPost("budgets/{budgetVersionId:guid}/submit")]
    public async Task<IActionResult> SubmitBudget(
        Guid budgetVersionId,
        [FromBody] SubmitFinanceBudgetDto dto,
        CancellationToken ct) =>
        PlanningResult(await _planning.SubmitBudgetAsync(
            budgetVersionId, CurrentActorId(), dto.Comment, ct));

    [HttpPost("budgets/{budgetVersionId:guid}/decision")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> DecideBudget(
        Guid budgetVersionId,
        [FromBody] DecideFinanceBudgetDto dto,
        CancellationToken ct) =>
        PlanningResult(await _planning.DecideBudgetAsync(
            budgetVersionId, CurrentActorId(), dto.Approve, dto.Comment, ct));

    [HttpPost("budgets/{budgetVersionId:guid}/lock")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> LockBudget(Guid budgetVersionId, CancellationToken ct) =>
        PlanningResult(await _planning.LockBudgetAsync(budgetVersionId, CurrentActorId(), ct));

    [HttpGet("budgets/{budgetVersionId:guid}/variance")]
    public async Task<IActionResult> GetBudgetVariance(Guid budgetVersionId, CancellationToken ct) =>
        PlanningResult(await _planning.GetBudgetVarianceAsync(budgetVersionId, ct));

    [HttpGet("labor")]
    public async Task<IActionResult> GetLaborAnalysis(
        [FromQuery] DateOnly from,
        [FromQuery] DateOnly to,
        [FromQuery] Guid? venueId,
        CancellationToken ct) =>
        PlanningResult(await _planning.GetLaborAnalysisAsync(from, to, venueId, ct));

    [HttpGet("scenarios")]
    public async Task<IActionResult> ListScenarios([FromQuery] Guid? venueId, CancellationToken ct) =>
        Ok(await _planning.ListScenariosAsync(venueId, ct));

    [HttpPost("scenarios")]
    public async Task<IActionResult> CreateScenario(
        [FromBody] CreateFinanceScenarioDto dto,
        CancellationToken ct) =>
        PlanningResult(await _planning.CreateScenarioAsync(
            new CreateFinanceScenarioRequest(
                dto.BudgetVersionId, dto.Name, dto.RevenuePriceChangePercent,
                dto.OccupancyChangePercent, dto.WageCostChangePercent,
                dto.SupplierCostChangePercent, dto.WageAccountIds, dto.SupplierAccountIds),
            CurrentActorId(),
            ct));

    [HttpGet("forecasts")]
    public async Task<IActionResult> ListForecasts(
        [FromQuery] Guid? venueId,
        CancellationToken ct) =>
        Ok(await _planning.ListForecastsAsync(venueId, ct));

    [HttpPost("forecasts")]
    public async Task<IActionResult> CreateForecast(
        [FromBody] CreateFinanceForecastDto dto,
        CancellationToken ct)
    {
        var result = await _planning.CreateForecastAsync(
            new CreateFinanceForecastRequest(
                dto.VenueId, dto.AccountId, dto.Name, dto.Measure, dto.DataFrom, dto.DataTo,
                dto.WindowSize, dto.Horizon, dto.IncludeProvisional, dto.ProvisionalAcknowledgement,
                dto.Method),
            CurrentActorId(),
            User.IsInRole("Owner"),
            ct);
        return PlanningResult(result);
    }

    [HttpPost("forecasts/{forecastId:guid}/reforecast")]
    public async Task<IActionResult> CreateReforecast(
        Guid forecastId,
        [FromBody] CreateFinanceReforecastDto dto,
        CancellationToken ct) =>
        PlanningResult(await _planning.CreateReforecastAsync(
            forecastId,
            new CreateFinanceReforecastRequest(
                dto.DataTo, dto.Horizon, dto.IncludeProvisional, dto.ProvisionalAcknowledgement),
            CurrentActorId(),
            User.IsInRole("Owner"),
            ct));

    private IActionResult PlanningResult<T>(FinancePlanningResult<T> result)
    {
        if (result.Success)
            return Ok(result.Value);
        if (result.NotFound)
            return NotFound(new { error = result.Error });
        if (result.Conflict)
            return Conflict(new { error = result.Error });
        return BadRequest(new { error = result.Error });
    }

    private Guid CurrentActorId()
    {
        var value = User.FindFirstValue(ClaimTypes.NameIdentifier);
        if (!Guid.TryParse(value, out var actorId))
            throw new InvalidOperationException("Finance planning request has no valid authenticated actor ID.");
        return actorId;
    }
}
