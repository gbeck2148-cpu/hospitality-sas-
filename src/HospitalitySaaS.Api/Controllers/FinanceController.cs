using System.Security.Claims;
using System.Text.Json;
using HospitalitySaaS.Api.Common;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Application.Automations;

namespace HospitalitySaaS.Api.Controllers;

public sealed record CreateChartAccountDto(
    Guid? VenueId,
    string Code,
    string Name,
    string AccountType,
    string NormalBalance,
    Guid? ParentId);

public sealed record SetAccountActiveDto(bool IsActive);
public sealed record SetCashFlowClassificationDto(string? Classification);
public sealed record AccountingBackfillDto(IReadOnlyList<AccountingBackfillItemRequest> Items);
public sealed record ApproveAccountingBackfillDto(string? Note);
public sealed record CreateAccountingPeriodDto(DateOnly PeriodStart, DateOnly PeriodEnd, Guid? VenueId);
public sealed record ReopenAccountingPeriodDto(string Reason, Guid? ProposalId);
public sealed record CreateJournalLineDto(Guid AccountId, decimal Debit, decimal Credit, string? Memo);
public sealed record CreateJournalDraftDto(
    Guid IdempotencyKey,
    DateOnly JournalDate,
    Guid? VenueId,
    string? Description,
    List<CreateJournalLineDto> Lines);
public sealed record ReverseJournalDto(Guid IdempotencyKey, DateOnly? ReversalDate, string Reason);
public sealed record UpdateFinanceSettingsDto(
    string BaseCurrencyCode,
    string AccountingBasis,
    short FiscalYearStartMonth,
    short FiscalYearStartDay,
    Guid? RealizedFxGainAccountId,
    Guid? RealizedFxLossAccountId,
    string? PurchaseOrderReceiveFinanceMode,
    string? VerifiedPaymentPostingMode);
public sealed record CreateExchangeRateDto(
    string SourceCurrencyCode,
    string TargetCurrencyCode,
    decimal Rate,
    DateOnly EffectiveFrom,
    string? RateSource);
public sealed record ReviewExchangeRateDto(string? Note);
public sealed record CreateArInvoiceDto(
    Guid IdempotencyKey,
    Guid CustomerId,
    Guid? VenueId,
    string InvoiceNumber,
    string CurrencyCode,
    DateOnly InvoiceDate,
    decimal Subtotal,
    decimal Tax,
    Guid? ReceivableAccountId,
    Guid RevenueAccountId,
    Guid? TaxAccountId,
    DateOnly? DueDate,
    string? Memo);
public sealed record CreateApInvoiceDto(
    Guid IdempotencyKey,
    Guid SupplierId,
    Guid? VenueId,
    string InvoiceNumber,
    string CurrencyCode,
    DateOnly InvoiceDate,
    decimal Subtotal,
    decimal Tax,
    Guid? PayableAccountId,
    Guid ExpenseAccountId,
    Guid? TaxAccountId,
    DateOnly? DueDate,
    string? Memo,
    Guid? PurchaseOrderId = null,
    IReadOnlyList<CreateApInvoiceLineDto>? Lines = null);
public sealed record CreateApInvoiceLineDto(
    Guid PurchaseOrderLineId,
    Guid ReceiptLineId,
    decimal Quantity,
    decimal UnitPrice);
public sealed record UpdateDraftApInvoiceDto(
    Guid SupplierId,
    Guid? VenueId,
    string InvoiceNumber,
    string CurrencyCode,
    DateOnly InvoiceDate,
    decimal Subtotal,
    decimal Tax,
    Guid? PayableAccountId,
    Guid ExpenseAccountId,
    Guid? TaxAccountId,
    DateOnly? DueDate,
    string? Memo,
    Guid? PurchaseOrderId = null);
public sealed record SettleInvoiceDto(
    Guid IdempotencyKey,
    Guid BankAccountId,
    decimal InvoiceAmount,
    decimal Amount,
    DateOnly TransactionDate,
    string? PaymentMethod,
    string? Reference,
    decimal WithholdingAmount = 0,
    Guid? WithholdingAccountId = null);
public sealed record CreateSupplierPaymentRunItemDto(
    Guid SupplierId,
    Guid BeneficiaryId,
    decimal Amount,
    Guid? InvoiceId = null,
    bool IsAdvance = false);
public sealed record CreateSupplierPaymentRunDto(
    Guid IdempotencyKey,
    Guid BankAccountId,
    Guid VenueId,
    string CurrencyCode,
    DateOnly PaymentDate,
    IReadOnlyList<CreateSupplierPaymentRunItemDto> Items);
public sealed record ApplySupplierAdvanceDto(
    Guid IdempotencyKey,
    Guid AdvanceId,
    Guid InvoiceId,
    decimal Amount,
    DateOnly ApplicationDate);
public sealed record SignOffApReconciliationDto(string? Note);
public sealed record SignOffBankReconciliationDto(string? Note);
public sealed record OverrideFinanceDataReadinessDto(
    Guid AssessmentId,
    string ActionType,
    string SourceDocumentType,
    Guid SourceDocumentId,
    string Reason);
public sealed record CreateControlReconciliationDto(
    string ReconciliationType,
    DateOnly AsOfDate,
    Guid? VenueId,
    string CurrencyCode,
    IReadOnlyList<ControlSubledgerBalanceRequest> Lines);
public sealed record CreateSubledgerReconciliationDto(
    string ReconciliationType,
    DateOnly AsOfDate,
    Guid? VenueId);
public sealed record SignOffControlReconciliationDto(string? Note);
public sealed record ResolveApMatchExceptionDto(string Reason);
public sealed record ReconcileSupplierPaymentDto(Guid BankTransactionId);
public sealed record CreateBankAccountDto(
    Guid? VenueId,
    Guid GlAccountId,
    string Name,
    string? AccountNumberMask,
    string CurrencyCode,
    decimal OpeningBalance);
public sealed record CreateBankReconciliationDto(
    Guid BankAccountId,
    DateOnly StatementFrom,
    DateOnly StatementTo,
    decimal OpeningBalance,
    decimal ClosingBalance);
public sealed record ImportBankTransactionDto(
    Guid IdempotencyKey,
    DateOnly TransactionDate,
    string? Description,
    decimal Amount,
    string? ExternalReference);
public sealed record MatchBankTransactionDto(Guid JournalLineId);
public sealed record SaveAccountingPostingRuleDto(
    string EventType,
    Guid? VenueId,
    string? DepartmentCode,
    string? TaxCode,
    IReadOnlyList<AccountingPostingRuleLineRequest> Lines);
public sealed record SetAccountingPostingRuleActiveDto(bool IsActive);
public sealed record CreateFinancialAuditPlanDto(
    string Title, string Scope, DateOnly PeriodStart, DateOnly PeriodEnd, DateOnly? DueDate, string Status);
public sealed record CreateFinancialAuditFindingDto(
    Guid? PlanId, string Title, string Description, string Severity, string Status,
    Guid? ManagementOwnerUserId, DateOnly? DueDate, string? ManagementResponse);
public sealed record CreateFinancialAuditEvidenceDto(
    Guid? PlanId, Guid? FindingId, string Title, string? Description, string Reference);

[ApiController]
[Route("api/v1/finance")]
[Authorize(Roles = "Owner,Manager")]
[RequireModuleEntitlement("finance_accounting")]
public sealed class FinanceController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly FinanceService _service;
    private readonly SupplierPaymentRunService _paymentRuns;
    private readonly ApSubledgerService _apSubledger;
    private readonly AccountingPostingRuleService _postingRules;
    private readonly ControlAccountReconciliationService _controlReconciliations;
    private readonly LedgerHealthService _ledgerHealth;
    private readonly FinanceStatementService _statements;
    private readonly AccountingBackfillService _backfill;
    private readonly FinancialAuditService _audit;
    private readonly FinanceDataReadinessService _dataReadiness;
    private readonly AutomationService _automations;

    public FinanceController(
        AppDbContext db,
        FinanceService service,
        SupplierPaymentRunService paymentRuns,
        ApSubledgerService apSubledger,
        AccountingPostingRuleService postingRules,
        ControlAccountReconciliationService controlReconciliations,
        LedgerHealthService ledgerHealth,
        FinanceStatementService statements,
        AccountingBackfillService backfill,
        FinancialAuditService audit,
        FinanceDataReadinessService dataReadiness,
        AutomationService automations)
    {
        _db = db;
        _service = service;
        _paymentRuns = paymentRuns;
        _apSubledger = apSubledger;
        _postingRules = postingRules;
        _controlReconciliations = controlReconciliations;
        _ledgerHealth = ledgerHealth;
        _statements = statements;
        _backfill = backfill;
        _audit = audit;
        _dataReadiness = dataReadiness;
        _automations = automations;
    }

    [HttpGet("posting-rules")]
    public async Task<IActionResult> ListPostingRules(CancellationToken ct) =>
        Ok(await _postingRules.ListAsync(ct));

    [HttpPost("posting-rules")]
    public async Task<IActionResult> CreatePostingRule(
        [FromBody] SaveAccountingPostingRuleDto dto,
        CancellationToken ct)
    {
        var result = await _postingRules.CreateAsync(
            new SaveAccountingPostingRuleRequest(
                dto.EventType,
                dto.VenueId,
                dto.DepartmentCode,
                dto.TaxCode,
                dto.Lines),
            CurrentActorId(),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(ListPostingRules), new { id = result.Id }, new { id = result.Id })
            : Conflict(new { error = result.Error });
    }

    [HttpPatch("posting-rules/{id:guid}/active")]
    public async Task<IActionResult> SetPostingRuleActive(
        Guid id,
        [FromBody] SetAccountingPostingRuleActiveDto dto,
        CancellationToken ct)
    {
        var result = await _postingRules.SetActiveAsync(id, dto.IsActive, ct);
        return result.Success
            ? NoContent()
            : result.NotFound ? NotFound(new { error = result.Error }) : Conflict(new { error = result.Error });
    }

    [HttpGet("settings")]
    public async Task<IActionResult> GetSettings(CancellationToken ct)
    {
        var settings = await _service.GetSettingsAsync(ct);
        return settings is null ? NotFound() : Ok(settings);
    }

    [HttpPut("settings")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> UpdateSettings([FromBody] UpdateFinanceSettingsDto dto, CancellationToken ct)
    {
        var result = await _service.UpdateSettingsAsync(
            new UpdateFinanceSettingsRequest(
                dto.BaseCurrencyCode,
                dto.AccountingBasis,
                dto.FiscalYearStartMonth,
                dto.FiscalYearStartDay,
                dto.RealizedFxGainAccountId,
                dto.RealizedFxLossAccountId,
                dto.PurchaseOrderReceiveFinanceMode ?? "Manual",
                dto.VerifiedPaymentPostingMode),
            ct);
        return OperationResult(result);
    }

    [HttpGet("currencies")]
    public async Task<IActionResult> ListCurrencies(CancellationToken ct)
    {
        var currencies = await _db.IsoCurrencies.AsNoTracking()
            .OrderBy(currency => currency.Code)
            .Select(currency => new { currency.Code, currency.Name, currency.MinorUnits })
            .ToListAsync(ct);
        return Ok(currencies);
    }

    [HttpGet("exchange-rates")]
    public async Task<IActionResult> ListExchangeRates(
        [FromQuery] string? status,
        [FromQuery] string? sourceCurrencyCode,
        CancellationToken ct)
    {
        var query = _db.TenantExchangeRates.AsNoTracking().AsQueryable();
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(rate => rate.Status == status);
        if (!string.IsNullOrWhiteSpace(sourceCurrencyCode))
            query = query.Where(rate => rate.SourceCurrencyCode == sourceCurrencyCode.ToUpper());

        var rates = await query
            .OrderByDescending(rate => rate.EffectiveFrom)
            .ThenBy(rate => rate.SourceCurrencyCode)
            .Select(rate => new
            {
                rate.Id,
                rate.SourceCurrencyCode,
                rate.TargetCurrencyCode,
                rate.Rate,
                rate.EffectiveFrom,
                rate.Status,
                rate.RateSource,
                rate.CreatedByUserId,
                rate.ReviewedByUserId,
                rate.ReviewedAt,
                rate.ReviewNote,
                rate.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(rates);
    }

    [HttpPost("exchange-rates")]
    public async Task<IActionResult> CreateExchangeRateDraft(
        [FromBody] CreateExchangeRateDto dto,
        CancellationToken ct)
    {
        var result = await _service.CreateExchangeRateDraftAsync(
            new CreateExchangeRateRequest(
                dto.SourceCurrencyCode,
                dto.TargetCurrencyCode,
                dto.Rate,
                dto.EffectiveFrom,
                dto.RateSource),
            CurrentActorId(),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetExchangeRate), new { id = result.Id }, new { id = result.Id, status = "Draft" })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("exchange-rates/{id:guid}")]
    public async Task<IActionResult> GetExchangeRate(Guid id, CancellationToken ct)
    {
        var rate = await _db.TenantExchangeRates.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.SourceCurrencyCode,
                item.TargetCurrencyCode,
                item.Rate,
                item.EffectiveFrom,
                item.Status,
                item.RateSource,
                item.CreatedByUserId,
                item.ReviewedByUserId,
                item.ReviewedAt,
                item.ReviewNote,
                item.CreatedAt
            })
            .FirstOrDefaultAsync(ct);
        return rate is null ? NotFound() : Ok(rate);
    }

    [HttpPost("exchange-rates/{id:guid}/approve")]
    public async Task<IActionResult> ApproveExchangeRate(
        Guid id,
        [FromBody] ReviewExchangeRateDto dto,
        CancellationToken ct)
    {
        var result = await _service.ReviewExchangeRateAsync(id, CurrentActorId(), true, dto.Note, ct);
        return OperationResult(result);
    }

    [HttpPost("exchange-rates/{id:guid}/reject")]
    public async Task<IActionResult> RejectExchangeRate(
        Guid id,
        [FromBody] ReviewExchangeRateDto dto,
        CancellationToken ct)
    {
        var result = await _service.ReviewExchangeRateAsync(id, CurrentActorId(), false, dto.Note, ct);
        return OperationResult(result);
    }

    [HttpGet("accounts")]
    public async Task<IActionResult> ListAccounts([FromQuery] Guid? venueId, CancellationToken ct)
    {
        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => venueId == null || account.VenueId == null || account.VenueId == venueId)
            .OrderBy(account => account.Code)
            .Select(account => new
            {
                account.Id,
                account.VenueId,
                account.Code,
                account.Name,
                account.AccountType,
                account.NormalBalance,
                account.CashFlowClassification,
                account.ParentId,
                account.IsActive
            })
            .ToListAsync(ct);
        return Ok(accounts);
    }

    [HttpPost("accounts")]
    public async Task<IActionResult> CreateAccount([FromBody] CreateChartAccountDto dto, CancellationToken ct)
    {
        var result = await _service.CreateAccountAsync(
            new CreateChartAccountRequest(dto.VenueId, dto.Code, dto.Name, dto.AccountType, dto.NormalBalance, dto.ParentId),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetAccount), new { id = result.Id }, new { id = result.Id })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("accounts/{id:guid}")]
    public async Task<IActionResult> GetAccount(Guid id, CancellationToken ct)
    {
        var account = await _db.ChartOfAccounts.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.Code,
                item.Name,
                item.AccountType,
                item.NormalBalance,
                item.CashFlowClassification,
                item.ParentId,
                item.IsActive
            })
            .FirstOrDefaultAsync(ct);
        return account is null ? NotFound() : Ok(account);
    }

    [HttpPatch("accounts/{id:guid}/active")]
    public async Task<IActionResult> SetAccountActive(Guid id, [FromBody] SetAccountActiveDto dto, CancellationToken ct)
    {
        var result = await _service.SetAccountActiveAsync(id, dto.IsActive, ct);
        if (result.Success)
            return NoContent();
        return result.Error == "Account not found."
            ? NotFound(new { error = result.Error })
            : Conflict(new { error = result.Error });
    }

    [HttpPatch("accounts/{id:guid}/cash-flow-classification")]
    public async Task<IActionResult> SetCashFlowClassification(
        Guid id,
        [FromBody] SetCashFlowClassificationDto dto,
        CancellationToken ct)
    {
        var result = await _statements.SetCashFlowClassificationAsync(id, dto.Classification, ct);
        if (result.Success)
            return NoContent();
        return result.NotFound
            ? NotFound(new { error = result.Error })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("periods")]
    public async Task<IActionResult> ListPeriods(CancellationToken ct)
    {
        var periods = await _db.AccountingPeriods.AsNoTracking()
            .OrderByDescending(period => period.PeriodStart)
            .Select(period => new
            {
                period.Id,
                period.VenueId,
                period.PeriodStart,
                period.PeriodEnd,
                period.Status,
                period.ClosedAt,
                period.ClosedByUserId,
                period.ReopenedAt,
                period.ReopenedByUserId,
                period.LastReopenReason
            })
            .ToListAsync(ct);
        return Ok(periods);
    }

    [HttpPost("periods")]
    public async Task<IActionResult> CreatePeriod([FromBody] CreateAccountingPeriodDto dto, CancellationToken ct)
    {
        var result = await _service.CreatePeriodAsync(
            new CreateAccountingPeriodRequest(dto.PeriodStart, dto.PeriodEnd, dto.VenueId), ct);
        return result.Success
            ? CreatedAtAction(nameof(GetPeriod), new { id = result.Id }, new { id = result.Id })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("periods/{id:guid}")]
    public async Task<IActionResult> GetPeriod(Guid id, CancellationToken ct)
    {
        var period = await _db.AccountingPeriods.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.PeriodStart,
                item.PeriodEnd,
                item.Status,
                item.ClosedAt,
                item.ClosedByUserId,
                item.ReopenedAt,
                item.ReopenedByUserId,
                item.LastReopenReason
            })
            .FirstOrDefaultAsync(ct);
        return period is null ? NotFound() : Ok(period);
    }

    [HttpPost("periods/{id:guid}/close")]
    public async Task<IActionResult> ClosePeriod(
        Guid id, [FromQuery] Guid? proposalId, CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (proposalId is not Guid validProposalId)
            return Conflict(new { error = "A proposal ID is required to close an accounting period." });
        var period = await _db.AccountingPeriods.AsNoTracking().FirstOrDefaultAsync(item => item.Id == id, ct);
        if (period is null)
            return NotFound();
        var proposal = await _db.ErpProposals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == validProposalId, ct);
        if (proposal is null ||
            !ProposalTargetsAccountingPeriod(proposal.TargetType, proposal.TargetId, period.Id))
            return Conflict(new { error = "The approved proposal must target this accounting period." });
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            validProposalId, actorId, "PeriodClose", period.VenueId, null, null, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });
        var result = await _service.ClosePeriodAsync(id, actorId, ct);
        if (result.Success)
        {
            await _automations.ExecuteApprovedProposalAsync(
                validProposalId,
                actorId,
                new ExecuteErpProposalRequest(
                    "AccountingPeriod", id, null, null,
                    JsonSerializer.Serialize(new { status = "Closed" })),
                ct);
        }
        return OperationResult(result);
    }

    [HttpGet("periods/{id:guid}/close-checklist")]
    public async Task<IActionResult> GetPeriodCloseChecklist(Guid id, CancellationToken ct)
    {
        var checklist = await _service.GetPeriodCloseChecklistAsync(id, ct);
        return checklist is null ? NotFound() : Ok(checklist);
    }

    [HttpPost("periods/{id:guid}/soft-close")]
    public async Task<IActionResult> SoftClosePeriod(Guid id, CancellationToken ct)
    {
        var result = await _service.SoftClosePeriodAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPost("periods/{id:guid}/lock")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> LockPeriod(Guid id, CancellationToken ct)
    {
        var result = await _service.LockPeriodAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPost("periods/{id:guid}/reopen")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> ReopenPeriod(
        Guid id,
        [FromBody] ReopenAccountingPeriodDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (dto.ProposalId is not Guid proposalId)
            return Conflict(new { error = "A proposal ID is required to reopen an accounting period." });
        var period = await _db.AccountingPeriods.AsNoTracking().FirstOrDefaultAsync(item => item.Id == id, ct);
        if (period is null)
            return NotFound();
        var proposal = await _db.ErpProposals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == proposalId, ct);
        if (proposal is null ||
            !ProposalTargetsAccountingPeriod(proposal.TargetType, proposal.TargetId, period.Id))
            return Conflict(new { error = "The approved proposal must target this accounting period." });
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            proposalId, actorId, "PeriodReopen", period.VenueId, null, null, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });
        var result = await _service.ReopenPeriodAsync(id, actorId, dto.Reason, ct);
        if (result.Success)
        {
            await _automations.ExecuteApprovedProposalAsync(
                proposalId,
                actorId,
                new ExecuteErpProposalRequest(
                    "AccountingPeriod", id, null, null,
                    JsonSerializer.Serialize(new { status = "Open", reason = dto.Reason })),
                ct);
        }
        return OperationResult(result);
    }

    [HttpGet("journals")]
    public async Task<IActionResult> ListJournals(
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        [FromQuery] Guid? venueId,
        [FromQuery] string? status,
        [FromQuery] PageRequest page,
        CancellationToken ct)
    {
        var query = _db.JournalEntries.AsNoTracking().AsQueryable();
        if (from is not null)
            query = query.Where(entry => entry.JournalDate >= from);
        if (to is not null)
            query = query.Where(entry => entry.JournalDate <= to);
        if (venueId is not null)
            query = query.Where(entry => entry.VenueId == venueId);
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(entry => entry.Status == status);

        var journals = await query
            .OrderByDescending(entry => entry.JournalDate)
            .ThenByDescending(entry => entry.CreatedAt)
            .Select(entry => new
            {
                entry.Id,
                entry.JournalDate,
                entry.VenueId,
                entry.SourceType,
                entry.SourceId,
                entry.Description,
                entry.Status,
                entry.CurrencyCode,
                entry.PostedAt,
                entry.CreatedAt,
                entry.ReversalOfId
            })
            .ToPagedResultAsync(page, ct);
        return Ok(journals);
    }

    [HttpGet("journals/{id:guid}")]
    public async Task<IActionResult> GetJournal(Guid id, CancellationToken ct)
    {
        var journal = await _db.JournalEntries.AsNoTracking()
            .Where(entry => entry.Id == id)
            .Select(entry => new
            {
                entry.Id,
                entry.JournalDate,
                entry.VenueId,
                entry.SourceType,
                entry.SourceId,
                entry.Description,
                entry.Status,
                entry.CurrencyCode,
                entry.IdempotencyKey,
                entry.PostedAt,
                entry.CreatedAt,
                entry.ReversalOfId,
                Lines = _db.JournalLines
                    .Where(line => line.JournalEntryId == entry.Id)
                    .Join(_db.ChartOfAccounts,
                        line => line.AccountId,
                        account => account.Id,
                        (line, account) => new
                        {
                            line.Id,
                            line.AccountId,
                            AccountCode = account.Code,
                            AccountName = account.Name,
                            line.Debit,
                            line.Credit,
                            line.Memo,
                            line.TransactionCurrencyCode,
                            line.TransactionAmount
                        })
                    .ToList()
            })
            .FirstOrDefaultAsync(ct);
        return journal is null ? NotFound() : Ok(journal);
    }

    [HttpPost("journals")]
    public async Task<IActionResult> CreateJournalDraft([FromBody] CreateJournalDraftDto dto, CancellationToken ct)
    {
        var result = await _service.CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                dto.IdempotencyKey,
                dto.JournalDate,
                dto.VenueId,
                dto.Description,
                dto.Lines.Select(line => new JournalLineRequest(line.AccountId, line.Debit, line.Credit, line.Memo)).ToArray()),
            ct);
        if (!result.Success)
            return Conflict(new { error = result.Error });
        return result.AlreadyApplied
            ? Ok(new { id = result.Id, alreadyApplied = true })
            : CreatedAtAction(nameof(GetJournal), new { id = result.Id }, new { id = result.Id, status = "Draft" });
    }

    [HttpPost("journals/{id:guid}/post")]
    public async Task<IActionResult> PostJournal(
        Guid id, [FromQuery] Guid? proposalId, CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (proposalId is not Guid validProposalId)
            return Conflict(new { error = "A proposal ID is required to post a manual journal." });
        var journal = await _db.JournalEntries.AsNoTracking().FirstOrDefaultAsync(item => item.Id == id, ct);
        if (journal is null)
            return NotFound();
        var proposal = await _db.ErpProposals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == validProposalId, ct);
        if (proposal is null ||
            !ProposalTargetsJournal(proposal.TargetType, proposal.TargetId, journal.Id))
            return Conflict(new { error = "The approved proposal must target this journal entry." });
        var journalAmount = await _db.JournalLines.AsNoTracking()
            .Where(line => line.JournalEntryId == id)
            .SumAsync(line => line.Debit, ct);
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            validProposalId, actorId, "ManualJournal", journal.VenueId,
            journalAmount, journal.CurrencyCode, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });
        var result = await _service.PostJournalAsync(id, ct);
        if (result.Success)
        {
            await _automations.ExecuteApprovedProposalAsync(
                validProposalId,
                actorId,
                new ExecuteErpProposalRequest(
                    "JournalEntry", id,
                    result.Id, null,
                    JsonSerializer.Serialize(new { status = "Posted", journalId = id })),
                ct);
        }
        return OperationResult(result);
    }

    internal static bool ProposalTargetsJournal(
        string? proposalTargetType,
        Guid? proposalTargetId,
        Guid journalId) =>
        proposalTargetType == "JournalEntry" && proposalTargetId == journalId;

    internal static bool ProposalTargetsAccountingPeriod(
        string? proposalTargetType,
        Guid? proposalTargetId,
        Guid periodId) =>
        proposalTargetType == "AccountingPeriod" && proposalTargetId == periodId;

    [HttpDelete("journals/{id:guid}")]
    public async Task<IActionResult> DeleteJournalDraft(Guid id, CancellationToken ct)
    {
        var result = await _service.DeleteJournalDraftAsync(id, ct);
        return result.Success ? NoContent() : OperationResult(result);
    }

    [HttpPost("journals/{id:guid}/reverse")]
    public async Task<IActionResult> ReverseJournal(Guid id, [FromBody] ReverseJournalDto dto, CancellationToken ct)
    {
        var result = await _service.ReverseJournalAsync(id, dto.IdempotencyKey, dto.ReversalDate, dto.Reason, ct);
        return OperationResult(result);
    }

    [HttpGet("reports/trial-balance")]
    public async Task<IActionResult> TrialBalance(
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (from is null || to is null)
            return BadRequest(new { error = "Both from and to dates are required." });
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });

        var lines = await _service.GetTrialBalanceAsync(from.Value, to.Value, venueId, ct);
        return Ok(new
        {
            From = from,
            To = to,
            Lines = lines,
            TotalDebit = lines.Sum(line => line.Debit),
            TotalCredit = lines.Sum(line => line.Credit)
        });
    }

    [HttpGet("reports/income-statement")]
    public async Task<IActionResult> IncomeStatement(
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        [FromQuery] Guid? venueId,
        [FromQuery] DateOnly? comparativeFrom,
        [FromQuery] DateOnly? comparativeTo,
        CancellationToken ct)
    {
        if (from is null || to is null)
            return BadRequest(new { error = "Both from and to dates are required." });
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        if ((comparativeFrom is null) != (comparativeTo is null))
            return BadRequest(new { error = "Both comparative dates must be supplied together." });
        if (comparativeFrom is not null && comparativeTo < comparativeFrom)
            return BadRequest(new { error = "The comparative end date must be on or after its start date." });

        return Ok(await _statements.GetIncomeStatementAsync(
            from.Value, to.Value, venueId, comparativeFrom, comparativeTo, ct));
    }

    [HttpGet("reports/balance-sheet")]
    public async Task<IActionResult> BalanceSheet(
        [FromQuery] DateOnly? asOf,
        [FromQuery] Guid? venueId,
        [FromQuery] DateOnly? comparativeAsOf,
        CancellationToken ct)
    {
        if (asOf is null)
            return BadRequest(new { error = "An as-of date is required." });
        return Ok(await _statements.GetBalanceSheetAsync(asOf.Value, venueId, comparativeAsOf, ct));
    }

    [HttpGet("reports/cash-flow")]
    public async Task<IActionResult> CashFlow(
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        [FromQuery] Guid? venueId,
        [FromQuery] DateOnly? comparativeFrom,
        [FromQuery] DateOnly? comparativeTo,
        CancellationToken ct)
    {
        if (from is null || to is null)
            return BadRequest(new { error = "Both from and to dates are required." });
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        if ((comparativeFrom is null) != (comparativeTo is null))
            return BadRequest(new { error = "Both comparative dates must be supplied together." });
        if (comparativeFrom is not null && comparativeTo < comparativeFrom)
            return BadRequest(new { error = "The comparative end date must be on or after its start date." });

        return Ok(await _statements.GetCashFlowAsync(
            from.Value, to.Value, venueId, comparativeFrom, comparativeTo, ct));
    }

    [HttpGet("reports/general-ledger/{accountId:guid}")]
    public async Task<IActionResult> GeneralLedgerDetail(
        Guid accountId,
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (from is null || to is null)
            return BadRequest(new { error = "Both from and to dates are required." });
        if (to < from)
            return BadRequest(new { error = "The end date must be on or after the start date." });
        var report = await _statements.GetGeneralLedgerDetailAsync(
            accountId, from.Value, to.Value, venueId, ct);
        return report is null ? NotFound() : Ok(report);
    }

    [HttpPost("accounting-backfill/dry-run")]
    public async Task<IActionResult> DryRunAccountingBackfill(
        [FromBody] AccountingBackfillDto dto,
        CancellationToken ct)
    {
        var report = await _backfill.DryRunAsync(dto.Items, ct);
        return Ok(report);
    }

    [HttpPost("accounting-backfill")]
    public async Task<IActionResult> PrepareAccountingBackfill(
        [FromBody] AccountingBackfillDto dto,
        CancellationToken ct)
    {
        var result = await _backfill.PrepareAsync(dto.Items, CurrentActorId(), ct);
        return result.Success
            ? CreatedAtAction(nameof(GetAccountingBackfill), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("accounting-backfill/{id:guid}")]
    public async Task<IActionResult> GetAccountingBackfill(Guid id, CancellationToken ct)
    {
        var batch = await _backfill.GetAsync(id, ct);
        return batch is null ? NotFound() : Ok(batch);
    }

    [HttpPost("accounting-backfill/{id:guid}/approve")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> ApproveAccountingBackfill(
        Guid id,
        [FromBody] ApproveAccountingBackfillDto dto,
        CancellationToken ct)
    {
        var result = await _backfill.ApproveAsync(id, CurrentActorId(), dto.Note, ct);
        return OperationResult(result);
    }

    [HttpPost("accounting-backfill/{id:guid}/post")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> PostAccountingBackfill(Guid id, CancellationToken ct)
    {
        var result = await _backfill.PostApprovedAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPost("ledger-health/run")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> RunLedgerHealth(CancellationToken ct)
    {
        var report = await _ledgerHealth.RunAsync(CurrentActorId(), ct);
        return report.Status == "Failed" ? StatusCode(500, report) : Ok(report);
    }

    [HttpGet("ledger-health/latest")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetLatestLedgerHealth(CancellationToken ct)
    {
        var report = await _ledgerHealth.GetLatestAsync(ct);
        return report is null ? NotFound() : Ok(report);
    }

    [HttpPost("periods/{periodId:guid}/readiness/evaluate")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> EvaluateDataReadiness(
        Guid periodId,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        var result = await _dataReadiness.EvaluateAsync(periodId, venueId, CurrentActorId(), ct);
        return result is null ? NotFound() : Ok(result);
    }

    [HttpGet("periods/{periodId:guid}/readiness")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetLatestDataReadiness(
        Guid periodId,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        var result = await _dataReadiness.GetLatestAsync(periodId, venueId, ct);
        return result is null ? NotFound() : Ok(result);
    }

    [HttpGet("periods/{periodId:guid}/readiness/history")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetDataReadinessHistory(
        Guid periodId,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (!await _db.AccountingPeriods.AnyAsync(item => item.Id == periodId, ct))
            return NotFound();
        return Ok(await _dataReadiness.GetHistoryAsync(periodId, venueId, ct));
    }

    [HttpPost("readiness/overrides")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> OverrideDataReadiness(
        [FromBody] OverrideFinanceDataReadinessDto dto,
        CancellationToken ct)
    {
        var result = await _dataReadiness.RecordOverrideAsync(
            new FinanceReadinessOverrideRequest(
                dto.AssessmentId,
                dto.ActionType,
                dto.SourceDocumentType,
                dto.SourceDocumentId,
                dto.Reason),
            CurrentActorId(),
            ct);
        if (result.Success)
            return Ok(new { id = result.Id });
        return result.NotFound
            ? NotFound(new { error = result.Error })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("audit-plans")]
    public async Task<IActionResult> ListAuditPlans(CancellationToken ct) =>
        Ok(await _audit.PlansAsync(ct));

    [HttpGet("audit-users")]
    public async Task<IActionResult> ListAuditUsers(CancellationToken ct) =>
        Ok(await _db.UserAccounts.AsNoTracking()
            .Where(user => user.IsActive)
            .OrderBy(user => user.Email)
            .Select(user => new { user.Id, user.Email })
            .ToListAsync(ct));

    [HttpPost("audit-plans")]
    public async Task<IActionResult> CreateAuditPlan([FromBody] CreateFinancialAuditPlanDto dto, CancellationToken ct)
    {
        var result = await _audit.CreatePlanAsync(
            new FinancialAuditPlanRequest(dto.Title, dto.Scope, dto.PeriodStart, dto.PeriodEnd, dto.DueDate, dto.Status),
            CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPut("audit-plans/{id:guid}")]
    public async Task<IActionResult> UpdateAuditPlan(Guid id, [FromBody] CreateFinancialAuditPlanDto dto, CancellationToken ct)
    {
        var result = await _audit.UpdatePlanAsync(id,
            new FinancialAuditPlanRequest(dto.Title, dto.Scope, dto.PeriodStart, dto.PeriodEnd, dto.DueDate, dto.Status), ct);
        return OperationResult(result);
    }

    [HttpPost("audit-plans/{id:guid}/sign-off")]
    public async Task<IActionResult> SignOffAuditPlan(Guid id, CancellationToken ct)
    {
        var result = await _audit.SignOffPlanAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpGet("audit-findings")]
    public async Task<IActionResult> ListAuditFindings(CancellationToken ct) =>
        Ok(await _audit.FindingsAsync(ct));

    [HttpPost("audit-findings")]
    public async Task<IActionResult> CreateAuditFinding([FromBody] CreateFinancialAuditFindingDto dto, CancellationToken ct)
    {
        var result = await _audit.CreateFindingAsync(
            new FinancialAuditFindingRequest(dto.PlanId, dto.Title, dto.Description, dto.Severity, dto.Status,
                dto.ManagementOwnerUserId, dto.DueDate, dto.ManagementResponse), CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPut("audit-findings/{id:guid}")]
    public async Task<IActionResult> UpdateAuditFinding(Guid id, [FromBody] CreateFinancialAuditFindingDto dto, CancellationToken ct)
    {
        var result = await _audit.UpdateFindingAsync(id,
            new FinancialAuditFindingRequest(dto.PlanId, dto.Title, dto.Description, dto.Severity, dto.Status,
                dto.ManagementOwnerUserId, dto.DueDate, dto.ManagementResponse), ct);
        return OperationResult(result);
    }

    [HttpPost("audit-findings/{id:guid}/sign-off")]
    public async Task<IActionResult> SignOffAuditFinding(Guid id, CancellationToken ct)
    {
        var result = await _audit.SignOffFindingAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpGet("audit-evidence")]
    public async Task<IActionResult> ListAuditEvidence(CancellationToken ct) =>
        Ok(await _audit.EvidenceAsync(ct));

    [HttpPost("audit-evidence")]
    public async Task<IActionResult> CreateAuditEvidence([FromBody] CreateFinancialAuditEvidenceDto dto, CancellationToken ct)
    {
        var result = await _audit.CreateEvidenceAsync(
            new FinancialAuditEvidenceRequest(dto.PlanId, dto.FindingId, dto.Title, dto.Description, dto.Reference),
            CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpGet("ar/invoices")]
    public async Task<IActionResult> ListArInvoices([FromQuery] string? status, CancellationToken ct)
    {
        var query = _db.ArInvoices.AsNoTracking().AsQueryable();
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(invoice => invoice.Status == status);
        var invoices = await query
            .OrderByDescending(invoice => invoice.InvoiceDate)
            .ThenBy(invoice => invoice.InvoiceNumber)
            .Select(invoice => new
            {
                invoice.Id,
                invoice.CustomerId,
                invoice.VenueId,
                invoice.InvoiceNumber,
                invoice.CurrencyCode,
                invoice.InvoiceDate,
                invoice.Subtotal,
                invoice.Tax,
                invoice.Total,
                invoice.Balance,
                invoice.Status,
                invoice.DueDate,
                invoice.JournalEntryId
            })
            .ToListAsync(ct);
        return Ok(invoices);
    }

    [HttpPost("ar/invoices")]
    public async Task<IActionResult> CreateArInvoice([FromBody] CreateArInvoiceDto dto, CancellationToken ct)
    {
        var result = await _service.CreateArInvoiceAsync(
            new CreateArInvoiceRequest(
                dto.IdempotencyKey, dto.CustomerId, dto.VenueId, dto.InvoiceNumber, dto.CurrencyCode,
                dto.InvoiceDate, dto.Subtotal, dto.Tax, dto.ReceivableAccountId, dto.RevenueAccountId,
                dto.TaxAccountId, dto.DueDate, dto.Memo),
            ct);
        return result.Success
            ? result.AlreadyApplied
                ? Ok(new { id = result.Id, alreadyApplied = true })
                : CreatedAtAction(nameof(GetArInvoice), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("ar/invoices/{id:guid}")]
    public async Task<IActionResult> GetArInvoice(Guid id, CancellationToken ct)
    {
        var invoice = await _db.ArInvoices.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.CustomerId,
                item.VenueId,
                item.InvoiceNumber,
                item.CurrencyCode,
                item.InvoiceDate,
                item.AccountingBasis,
                item.InvoiceFxRate,
                item.Subtotal,
                item.Tax,
                item.Total,
                item.Balance,
                item.BaseTotal,
                item.BaseBalance,
                item.Status,
                item.DueDate,
                item.JournalEntryId,
                Receipts = _db.ArReceipts.Where(receipt => receipt.InvoiceId == item.Id)
                    .OrderBy(receipt => receipt.ReceivedAt)
                    .Select(receipt => new
                    {
                        receipt.Id,
                        receipt.Amount,
                        receipt.CurrencyCode,
                        receipt.SettlementAmount,
                        receipt.SettlementCurrencyCode,
                        receipt.InvoiceSettlementFxRate,
                        receipt.BaseAmount,
                        receipt.CarryingBaseAmount,
                        receipt.PaymentMethod,
                        receipt.Reference,
                        receipt.ReceivedAt,
                        receipt.JournalEntryId
                    }).ToList()
            })
            .FirstOrDefaultAsync(ct);
        return invoice is null ? NotFound() : Ok(invoice);
    }

    [HttpPost("ar/invoices/{id:guid}/receipts")]
    public async Task<IActionResult> ReceiveArPayment(
        Guid id,
        [FromBody] SettleInvoiceDto dto,
        CancellationToken ct)
    {
        var result = await _service.ReceiveArPaymentAsync(
            id,
            new SettleInvoiceRequest(
                dto.IdempotencyKey, dto.BankAccountId, dto.InvoiceAmount, dto.Amount,
                dto.TransactionDate, dto.PaymentMethod, dto.Reference),
            ct);
        return OperationResult(result);
    }

    [HttpGet("ap/invoices")]
    public async Task<IActionResult> ListApInvoices([FromQuery] string? status, CancellationToken ct)
    {
        var query = _db.ApInvoices.AsNoTracking().AsQueryable();
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(invoice => invoice.Status == status);
        var invoices = await query
            .OrderByDescending(invoice => invoice.InvoiceDate)
            .ThenBy(invoice => invoice.InvoiceNumber)
            .Select(invoice => new
            {
                invoice.Id,
                invoice.SupplierId,
                invoice.VenueId,
                invoice.InvoiceNumber,
                invoice.CurrencyCode,
                invoice.InvoiceDate,
                invoice.Subtotal,
                invoice.Tax,
                invoice.Total,
                invoice.Balance,
                invoice.Status,
                invoice.DueDate,
                invoice.JournalEntryId,
                invoice.PurchaseOrderId
            })
            .ToListAsync(ct);
        return Ok(invoices);
    }

    [HttpPost("ap/invoices")]
    public async Task<IActionResult> CreateApInvoice([FromBody] CreateApInvoiceDto dto, CancellationToken ct)
    {
        var result = await _service.CreateApInvoiceAsync(
            new CreateApInvoiceRequest(
                dto.IdempotencyKey, dto.SupplierId, dto.VenueId, dto.InvoiceNumber, dto.CurrencyCode,
                dto.InvoiceDate, dto.Subtotal, dto.Tax, dto.PayableAccountId, dto.ExpenseAccountId,
                dto.TaxAccountId, dto.DueDate, dto.Memo, dto.PurchaseOrderId,
                dto.Lines?.Select(line => new CreateApInvoiceLineRequest(
                    line.PurchaseOrderLineId, line.ReceiptLineId, line.Quantity, line.UnitPrice)).ToArray(),
                CurrentActorId()),
            ct);
        return result.Success
            ? result.AlreadyApplied
                ? Ok(new { id = result.Id, alreadyApplied = true })
                : CreatedAtAction(nameof(GetApInvoice), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpPut("ap/invoices/{id:guid}/draft")]
    public async Task<IActionResult> UpdateDraftApInvoice(Guid id, [FromBody] UpdateDraftApInvoiceDto dto, CancellationToken ct)
    {
        var result = await _service.UpdateDraftApInvoiceAsync(
            id,
            new CreateApInvoiceRequest(
                Guid.NewGuid(), dto.SupplierId, dto.VenueId, dto.InvoiceNumber, dto.CurrencyCode,
                dto.InvoiceDate, dto.Subtotal, dto.Tax, dto.PayableAccountId, dto.ExpenseAccountId,
                dto.TaxAccountId, dto.DueDate, dto.Memo, dto.PurchaseOrderId),
            ct);
        return result.Success ? Ok(new { id = result.Id }) : OperationResult(result);
    }

    [HttpPost("ap/invoices/{id:guid}/post")]
    public async Task<IActionResult> PostDraftApInvoice(Guid id, CancellationToken ct)
    {
        var result = await _service.PostDraftApInvoiceAsync(id, ct);
        return result.Success ? Ok(new { id = result.Id }) : OperationResult(result);
    }

    [HttpGet("ap/invoices/{id:guid}")]
    public async Task<IActionResult> GetApInvoice(Guid id, CancellationToken ct)
    {
        var invoice = await _db.ApInvoices.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.SupplierId,
                item.VenueId,
                item.InvoiceNumber,
                item.CurrencyCode,
                item.InvoiceDate,
                item.AccountingBasis,
                item.InvoiceFxRate,
                item.Subtotal,
                item.Tax,
                item.Total,
                item.Balance,
                item.BaseTotal,
                item.BaseBalance,
                item.Status,
                item.DueDate,
                item.JournalEntryId,
                item.PurchaseOrderId,
                item.PayableAccountId,
                item.ExpenseAccountId,
                item.TaxAccountId,
                Payments = _db.ApPayments.Where(payment => payment.InvoiceId == item.Id)
                    .OrderBy(payment => payment.PaidAt)
                    .Select(payment => new
                    {
                        payment.Id,
                        payment.Amount,
                        payment.CurrencyCode,
                        payment.SettlementAmount,
                        payment.SettlementCurrencyCode,
                        payment.InvoiceSettlementFxRate,
                        payment.BaseAmount,
                        payment.CarryingBaseAmount,
                        payment.PaymentMethod,
                        payment.Reference,
                        payment.PaidAt,
                        payment.JournalEntryId
                    }).ToList()
            })
            .FirstOrDefaultAsync(ct);
        return invoice is null ? NotFound() : Ok(invoice);
    }

    [HttpPost("ap/invoices/{id:guid}/payments")]
    public async Task<IActionResult> PayApInvoice(
        Guid id,
        [FromBody] SettleInvoiceDto dto,
        CancellationToken ct)
    {
        var result = await _service.PayApInvoiceAsync(
            id,
            new SettleInvoiceRequest(
                dto.IdempotencyKey, dto.BankAccountId, dto.InvoiceAmount, dto.Amount,
                dto.TransactionDate, dto.PaymentMethod, dto.Reference,
                dto.WithholdingAmount, dto.WithholdingAccountId),
            ct);
        return OperationResult(result);
    }

    [HttpGet("bank-accounts")]
    public async Task<IActionResult> ListBankAccounts(CancellationToken ct)
    {
        var accounts = await _db.BankAccounts.AsNoTracking()
            .OrderBy(account => account.Name)
            .Select(account => new
            {
                account.Id,
                account.VenueId,
                account.GlAccountId,
                account.Name,
                account.AccountNumberMask,
                account.CurrencyCode,
                account.OpeningBalance,
                account.IsActive
            })
            .ToListAsync(ct);
        return Ok(accounts);
    }

    [HttpGet("bank-accounts/{id:guid}")]
    public async Task<IActionResult> GetBankAccount(Guid id, CancellationToken ct)
    {
        var account = await _db.BankAccounts.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.GlAccountId,
                item.Name,
                item.AccountNumberMask,
                item.CurrencyCode,
                item.OpeningBalance,
                item.IsActive
            })
            .FirstOrDefaultAsync(ct);
        return account is null ? NotFound() : Ok(account);
    }

    [HttpPost("bank-accounts")]
    public async Task<IActionResult> CreateBankAccount([FromBody] CreateBankAccountDto dto, CancellationToken ct)
    {
        var result = await _service.CreateBankAccountAsync(
            new CreateBankAccountRequest(
                dto.VenueId, dto.GlAccountId, dto.Name, dto.AccountNumberMask, dto.CurrencyCode, dto.OpeningBalance),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetBankAccount), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("bank-reconciliations")]
    public async Task<IActionResult> ListBankReconciliations(
        [FromQuery] Guid? bankAccountId,
        CancellationToken ct)
    {
        var query = _db.BankReconciliations.AsNoTracking().AsQueryable();
        if (bankAccountId is not null)
            query = query.Where(item => item.BankAccountId == bankAccountId);
        var reconciliations = await query
            .OrderByDescending(item => item.StatementFrom)
            .Select(item => new
            {
                item.Id,
                item.BankAccountId,
                item.StatementFrom,
                item.StatementTo,
                item.OpeningBalance,
                item.ClosingBalance,
                item.Status,
                item.CreatedAt,
                item.CompletedAt,
                item.CompletedByUserId
            })
            .ToListAsync(ct);
        return Ok(reconciliations);
    }

    [HttpPost("bank-reconciliations")]
    public async Task<IActionResult> CreateBankReconciliation(
        [FromBody] CreateBankReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _service.CreateBankReconciliationAsync(
            new CreateBankReconciliationRequest(
                dto.BankAccountId, dto.StatementFrom, dto.StatementTo, dto.OpeningBalance, dto.ClosingBalance),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetBankReconciliation), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("bank-reconciliations/{id:guid}")]
    public async Task<IActionResult> GetBankReconciliation(Guid id, CancellationToken ct)
    {
        var reconciliation = await _db.BankReconciliations.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.BankAccountId,
                item.StatementFrom,
                item.StatementTo,
                item.OpeningBalance,
                item.ClosingBalance,
                item.Status,
                item.CreatedAt,
                item.CompletedAt,
                item.CompletedByUserId,
                Transactions = _db.BankTransactions.Where(transaction => transaction.ReconciliationId == item.Id)
                    .OrderBy(transaction => transaction.TransactionDate)
                    .Select(transaction => new
                    {
                        transaction.Id,
                        transaction.TransactionDate,
                        transaction.Description,
                        transaction.Amount,
                        transaction.ExternalReference,
                        transaction.MatchedJournalLineId,
                        transaction.ReconciledAt
                    }).ToList()
            })
            .FirstOrDefaultAsync(ct);
        return reconciliation is null ? NotFound() : Ok(reconciliation);
    }

    [HttpPost("bank-reconciliations/{id:guid}/transactions")]
    public async Task<IActionResult> ImportBankTransaction(
        Guid id,
        [FromBody] ImportBankTransactionDto dto,
        CancellationToken ct)
    {
        var result = await _service.ImportBankTransactionAsync(
            id,
            new ImportBankTransactionRequest(
                dto.IdempotencyKey, dto.TransactionDate, dto.Description, dto.Amount, dto.ExternalReference),
            ct);
        return OperationResult(result);
    }

    [HttpGet("bank-transactions/{id:guid}/match-options")]
    public async Task<IActionResult> BankTransactionMatchOptions(Guid id, CancellationToken ct)
    {
        var transaction = await _db.BankTransactions.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.BankAccountId,
                item.TransactionDate,
                item.Amount,
                item.ReconciliationId
            })
            .FirstOrDefaultAsync(ct);
        if (transaction is null)
            return NotFound();
        var reconciliation = await _db.BankReconciliations.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == transaction.ReconciliationId, ct);
        var account = await _db.BankAccounts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == transaction.BankAccountId, ct);
        if (reconciliation is null || account?.GlAccountId is not Guid glAccountId)
            return Conflict(new { error = "Bank transaction is not linked to a configured reconciliation and GL account." });

        var candidates = await (
                from line in _db.JournalLines.AsNoTracking()
                join entry in _db.JournalEntries.AsNoTracking() on line.JournalEntryId equals entry.Id
                join chart in _db.ChartOfAccounts.AsNoTracking() on line.AccountId equals chart.Id
                where line.AccountId == glAccountId &&
                      entry.Status == "Posted" &&
                      entry.JournalDate >= reconciliation.StatementFrom &&
                      entry.JournalDate <= reconciliation.StatementTo &&
                      !_db.BankTransactions.Any(other => other.MatchedJournalLineId == line.Id)
                orderby entry.JournalDate, entry.CreatedAt
                select new
                {
                    line.Id,
                    entry.JournalDate,
                    entry.Description,
                    chart.Code,
                    chart.Name,
                    line.Debit,
                    line.Credit,
                    line.TransactionCurrencyCode,
                    line.TransactionAmount
                })
            .ToListAsync(ct);
        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null)
            return Conflict(new { error = "Finance settings were not initialized for this tenant." });

        return Ok(candidates.Where(line =>
            line.TransactionAmount is decimal transactionAmount &&
            line.TransactionCurrencyCode == account.CurrencyCode
                ? transactionAmount == transaction.Amount
                : account.CurrencyCode == settings.BaseCurrencyCode &&
                  (line.TransactionCurrencyCode is null ||
                   line.TransactionCurrencyCode == settings.BaseCurrencyCode) &&
                  line.Debit - line.Credit == transaction.Amount));
    }

    [HttpPost("bank-transactions/{id:guid}/match")]
    public async Task<IActionResult> MatchBankTransaction(
        Guid id,
        [FromBody] MatchBankTransactionDto dto,
        CancellationToken ct)
    {
        var result = await _service.MatchBankTransactionAsync(id, dto.JournalLineId, ct);
        return OperationResult(result);
    }

    [HttpPost("bank-reconciliations/{id:guid}/complete")]
    public async Task<IActionResult> CompleteBankReconciliation(Guid id, CancellationToken ct)
    {
        var result = await _service.CompleteBankReconciliationAsync(id, CurrentActorId(), ct);
        return OperationResult(result);
    }

    [HttpPost("bank-reconciliations/{id:guid}/sign-off")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> SignOffBankReconciliation(
        Guid id,
        [FromBody] SignOffBankReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _service.SignOffBankReconciliationAsync(id, CurrentActorId(), dto.Note, ct);
        return OperationResult(result);
    }

    [HttpGet("ap/ageing")]
    public async Task<IActionResult> GetApAgeing([FromQuery] DateOnly? asOf, CancellationToken ct)
    {
        var date = asOf ?? DateOnly.FromDateTime(DateTime.UtcNow);
        return Ok(new { asOf = date, suppliers = await _apSubledger.GetAgingAsync(date, ct) });
    }

    [HttpGet("ap/suppliers/{supplierId:guid}/statement")]
    public async Task<IActionResult> GetSupplierStatement(
        Guid supplierId,
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        CancellationToken ct)
    {
        if (!await _db.Suppliers.AnyAsync(item => item.Id == supplierId, ct))
            return NotFound(new { error = "Supplier not found." });
        if (from is not null && to is not null && from > to)
            return BadRequest(new { error = "Statement end date must be on or after its start date." });
        return Ok(new
        {
            supplierId,
            from,
            to,
            entries = await _apSubledger.GetSupplierStatementAsync(supplierId, from, to, ct)
        });
    }

    [HttpGet("ap/control-balances")]
    public async Task<IActionResult> GetApControlBalances([FromQuery] DateOnly? asOf, CancellationToken ct)
    {
        var date = asOf ?? DateOnly.FromDateTime(DateTime.UtcNow);
        return Ok(new { asOf = date, accounts = await _apSubledger.GetControlBalancesAsync(date, ct) });
    }

    [HttpPost("ap/reconciliations")]
    public async Task<IActionResult> CreateApReconciliation(
        [FromQuery] DateOnly asOf,
        CancellationToken ct)
    {
        var result = await _apSubledger.CreateReconciliationAsync(asOf, CurrentActorId(), ct);
        return result.Success
            ? CreatedAtAction(nameof(GetApReconciliation), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("ap/reconciliations/{id:guid}")]
    public async Task<IActionResult> GetApReconciliation(Guid id, CancellationToken ct)
    {
        var reconciliation = await _db.ApControlReconciliations.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.AsOfDate,
                item.Status,
                item.CreatedByUserId,
                item.CreatedAt,
                item.SignedOffByUserId,
                item.SignedOffAt,
                item.SignoffNote,
                Lines = _db.ApControlReconciliationLines
                    .Where(line => line.ReconciliationId == item.Id)
                    .OrderBy(line => line.AccountId)
                    .Select(line => new
                    {
                        line.AccountId,
                        AccountCode = _db.ChartOfAccounts
                            .Where(account => account.Id == line.AccountId)
                            .Select(account => account.Code)
                            .FirstOrDefault(),
                        AccountName = _db.ChartOfAccounts
                            .Where(account => account.Id == line.AccountId)
                            .Select(account => account.Name)
                            .FirstOrDefault(),
                        line.SubledgerBalance,
                        line.GeneralLedgerBalance,
                        line.Variance
                    }).ToList(),
                Events = _db.ApControlReconciliationEvents
                    .Where(entry => entry.ReconciliationId == item.Id)
                    .OrderBy(entry => entry.CreatedAt)
                    .Select(entry => new { entry.EventType, entry.ActorUserId, entry.Note, entry.CreatedAt })
                    .ToList()
            })
            .FirstOrDefaultAsync(ct);
        return reconciliation is null ? NotFound() : Ok(reconciliation);
    }

    [HttpPost("ap/reconciliations/{id:guid}/sign-off")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> SignOffApReconciliation(
        Guid id,
        [FromBody] SignOffApReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _apSubledger.SignOffAsync(id, CurrentActorId(), dto.Note, ct);
        return OperationResult(result);
    }

    [HttpPost("control-reconciliations")]
    public async Task<IActionResult> CreateControlReconciliation(
        [FromBody] CreateControlReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _controlReconciliations.CreateAsync(
            new CreateControlReconciliationRequest(
                dto.ReconciliationType,
                dto.AsOfDate,
                dto.VenueId,
                dto.CurrencyCode,
                dto.Lines),
            CurrentActorId(),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetControlReconciliation), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("control-reconciliations/preview")]
    public async Task<IActionResult> PreviewControlReconciliation(
        [FromQuery] string reconciliationType,
        [FromQuery] DateOnly? asOfDate,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (asOfDate is null)
            return BadRequest(new { error = "An as-of date is required." });
        if (string.IsNullOrWhiteSpace(reconciliationType))
            return BadRequest(new { error = "A reconciliation type is required." });
        try
        {
            return Ok(await _controlReconciliations.PreviewFromSubledgerAsync(
                reconciliationType, asOfDate.Value, venueId, ct));
        }
        catch (ArgumentException exception)
        {
            return BadRequest(new { error = exception.Message });
        }
        catch (InvalidOperationException exception)
        {
            return BadRequest(new { error = exception.Message });
        }
    }

    [HttpPost("control-reconciliations/from-subledger")]
    public async Task<IActionResult> CreateControlReconciliationFromSubledger(
        [FromBody] CreateSubledgerReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _controlReconciliations.CreateFromSubledgerAsync(
            dto.ReconciliationType,
            dto.AsOfDate,
            dto.VenueId,
            CurrentActorId(),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetControlReconciliation), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("control-reconciliations/{id:guid}")]
    public async Task<IActionResult> GetControlReconciliation(Guid id, CancellationToken ct)
    {
        var reconciliation = await _controlReconciliations.GetAsync(id, ct);
        return reconciliation is null ? NotFound() : Ok(reconciliation);
    }

    [HttpPost("control-reconciliations/{id:guid}/sign-off")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> SignOffControlReconciliation(
        Guid id,
        [FromBody] SignOffControlReconciliationDto dto,
        CancellationToken ct)
    {
        var result = await _controlReconciliations.SignOffAsync(id, CurrentActorId(), dto.Note, ct);
        return OperationResult(result);
    }

    [HttpGet("ap/match-exceptions")]
    public async Task<IActionResult> ListApMatchExceptions([FromQuery] string? status, CancellationToken ct)
    {
        var query =
            from exception in _db.ApInvoiceMatchExceptions.AsNoTracking()
            join invoice in _db.ApInvoices.AsNoTracking() on exception.InvoiceId equals invoice.Id
            join supplier in _db.Suppliers.AsNoTracking() on invoice.SupplierId equals supplier.Id
            select new
            {
                exception.Id,
                exception.InvoiceId,
                invoice.InvoiceNumber,
                invoice.SupplierId,
                SupplierName = supplier.Name,
                invoice.VenueId,
                exception.ExceptionType,
                exception.Details,
                exception.Status,
                exception.ResolutionReason,
                exception.ResolvedByUserId,
                exception.CreatedAt,
                exception.ResolvedAt,
                invoice.CreatedByUserId
            };
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(item => item.Status == status);
        return Ok(await query.OrderByDescending(item => item.CreatedAt).ToListAsync(ct));
    }

    [HttpPost("ap/match-exceptions/{id:guid}/resolve")]
    public async Task<IActionResult> ResolveApMatchException(
        Guid id,
        [FromBody] ResolveApMatchExceptionDto dto,
        CancellationToken ct)
    {
        var result = await _service.ResolveApInvoiceMatchExceptionAsync(
            id, CurrentActorId(), dto.Reason, ct);
        return OperationResult(result);
    }

    [HttpGet("ap/payment-runs")]
    public async Task<IActionResult> ListSupplierPaymentRuns(CancellationToken ct)
    {
        var runs = await _db.SupplierPaymentRuns.AsNoTracking()
            .OrderByDescending(item => item.CreatedAt)
            .Take(100)
            .ToListAsync(ct);
        var result = new List<object>();
        foreach (var run in runs)
        {
            var items = await _db.SupplierPaymentRunItems.AsNoTracking()
                .Where(item => item.PaymentRunId == run.Id)
                .Select(item => new
                {
                    item.Id,
                    item.SupplierId,
                    SupplierName = _db.Suppliers.Where(supplier => supplier.Id == item.SupplierId)
                        .Select(supplier => supplier.Name).FirstOrDefault(),
                    item.InvoiceId,
                    item.BeneficiaryId,
                    InvoiceNumber = _db.ApInvoices.Where(invoice => invoice.Id == item.InvoiceId)
                        .Select(invoice => invoice.InvoiceNumber).FirstOrDefault(),
                    item.IsAdvance,
                    item.InvoiceAmount,
                    item.WithholdingAmount,
                    item.NetAmount,
                    item.CurrencyCode,
                    item.Status,
                    item.Error,
                    item.JournalEntryId,
                    item.BankTransactionId,
                    item.ReconciledAt,
                    LastAttempt = _db.SupplierPaymentAttempts
                        .Where(attempt => attempt.PaymentRunItemId == item.Id)
                        .OrderByDescending(attempt => attempt.AttemptNumber)
                        .Select(attempt => new { attempt.Status, attempt.ProviderReference, attempt.Error })
                        .FirstOrDefault()
                })
                .ToListAsync(ct);
            result.Add(new
            {
                run.Id,
                run.VenueId,
                run.BankAccountId,
                run.CurrencyCode,
                run.PaymentDate,
                run.Status,
                run.CreatedByUserId,
                run.ApprovedByUserId,
                run.ReleasedByUserId,
                run.CreatedAt,
                run.ApprovedAt,
                run.ReleasedAt,
                Items = items
            });
        }
        return Ok(result);
    }

    [HttpPost("ap/payment-runs")]
    public async Task<IActionResult> CreateSupplierPaymentRun(
        [FromBody] CreateSupplierPaymentRunDto dto,
        CancellationToken ct)
    {
        var result = await _paymentRuns.CreateAsync(
            new CreateSupplierPaymentRunRequest(
                dto.IdempotencyKey,
                dto.BankAccountId,
                dto.VenueId,
                dto.CurrencyCode,
                dto.PaymentDate,
                dto.Items.Select(item => new CreateSupplierPaymentRunItemRequest(
                    item.SupplierId, item.BeneficiaryId, item.Amount, item.InvoiceId, item.IsAdvance)).ToArray()),
            CurrentActorId(),
            ct);
        return result.Success
            ? result.AlreadyApplied
                ? Ok(new { id = result.Id, alreadyApplied = true })
                : CreatedAtAction(nameof(GetSupplierPaymentRun), new { id = result.Id }, new { id = result.Id })
            : OperationResult(result);
    }

    [HttpGet("ap/payment-runs/{id:guid}")]
    public async Task<IActionResult> GetSupplierPaymentRun(Guid id, CancellationToken ct)
    {
        var run = await _db.SupplierPaymentRuns.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (run is null)
            return NotFound();
        var items = await _db.SupplierPaymentRunItems.AsNoTracking()
            .Where(item => item.PaymentRunId == run.Id)
            .OrderBy(item => item.CreatedAt)
            .Select(item => new
            {
                item.Id,
                item.SupplierId,
                SupplierName = _db.Suppliers.Where(supplier => supplier.Id == item.SupplierId)
                    .Select(supplier => supplier.Name).FirstOrDefault(),
                item.InvoiceId,
                InvoiceNumber = _db.ApInvoices.Where(invoice => invoice.Id == item.InvoiceId)
                    .Select(invoice => invoice.InvoiceNumber).FirstOrDefault(),
                item.BeneficiaryId,
                BeneficiaryLabel = _db.SupplierPaymentBeneficiaries
                    .Where(beneficiary => beneficiary.Id == item.BeneficiaryId)
                    .Select(beneficiary => beneficiary.Label).FirstOrDefault(),
                item.IsAdvance,
                item.InvoiceAmount,
                item.WithholdingAmount,
                item.NetAmount,
                item.CurrencyCode,
                item.Status,
                item.Error,
                item.AdvanceId,
                item.JournalEntryId,
                Attempts = _db.SupplierPaymentAttempts
                    .Where(attempt => attempt.PaymentRunItemId == item.Id)
                    .OrderBy(attempt => attempt.AttemptNumber)
                    .Select(attempt => new
                    {
                        attempt.Id,
                        attempt.AttemptNumber,
                        attempt.Provider,
                        attempt.TransactionId,
                        attempt.ProviderReference,
                        attempt.Amount,
                        attempt.CurrencyCode,
                        attempt.Status,
                        attempt.Error,
                        attempt.CreatedAt,
                        attempt.UpdatedAt,
                        Events = _db.SupplierPaymentAttemptEvents
                            .Where(eventRow => eventRow.AttemptId == attempt.Id)
                            .OrderBy(eventRow => eventRow.CreatedAt)
                            .Select(eventRow => new
                            {
                                eventRow.Status,
                                eventRow.Detail,
                                eventRow.ActorUserId,
                                eventRow.CreatedAt
                            }).ToList()
                    }).ToList()
            })
            .ToListAsync(ct);
        return Ok(new
        {
            run.Id,
            run.VenueId,
            run.BankAccountId,
            run.CurrencyCode,
            run.PaymentDate,
            run.Status,
            run.CreatedByUserId,
            run.ApprovedByUserId,
            run.ReleasedByUserId,
            run.CreatedAt,
            run.ApprovedAt,
            run.ReleasedAt,
            Items = items
        });
    }

    [HttpPost("ap/payment-runs/{id:guid}/approve")]
    public async Task<IActionResult> ApproveSupplierPaymentRun(
        Guid id, [FromQuery] Guid? proposalId, CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (proposalId is not Guid validProposalId)
            return Conflict(new { error = "A proposal ID is required to approve a supplier payment run." });
        var run = await _db.SupplierPaymentRuns.AsNoTracking().FirstOrDefaultAsync(item => item.Id == id, ct);
        if (run is null)
            return NotFound();
        var amount = await _db.SupplierPaymentRunItems.AsNoTracking()
            .Where(item => item.PaymentRunId == id)
            .SumAsync(item => item.NetAmount, ct);
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            validProposalId, actorId, "SupplierPaymentRun", run.VenueId, amount, run.CurrencyCode, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });
        var result = await _paymentRuns.ApproveAsync(id, actorId, ct);
        if (result.Success)
            await _automations.ExecuteApprovedProposalAsync(
                validProposalId, actorId,
                new ExecuteErpProposalRequest(
                    "SupplierPaymentRun", id, null, null,
                    JsonSerializer.Serialize(new { status = "Approved", amount })),
                ct);
        return OperationResult(result);
    }

    [HttpPost("ap/payment-runs/{id:guid}/release")]
    public async Task<IActionResult> ReleaseSupplierPaymentRun(
        Guid id, [FromQuery] Guid? proposalId, CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (proposalId is not Guid validProposalId)
            return Conflict(new { error = "A proposal ID is required to release a supplier payment run." });
        var run = await _db.SupplierPaymentRuns.AsNoTracking().FirstOrDefaultAsync(item => item.Id == id, ct);
        if (run is null)
            return NotFound();
        var amount = await _db.SupplierPaymentRunItems.AsNoTracking()
            .Where(item => item.PaymentRunId == id)
            .SumAsync(item => item.NetAmount, ct);
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            validProposalId, actorId, "SupplierPaymentRun", run.VenueId, amount, run.CurrencyCode, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });
        var result = await _paymentRuns.ReleaseAsync(id, actorId, ct);
        if (result.Success)
            await _automations.ExecuteApprovedProposalAsync(
                validProposalId, actorId,
                new ExecuteErpProposalRequest(
                    "SupplierPaymentRun", id, null, null,
                    JsonSerializer.Serialize(new { status = "Released", amount })),
                ct);
        return OperationResult(result);
    }

    [HttpPost("ap/payment-runs/{runId:guid}/items/{itemId:guid}/refresh")]
    public async Task<IActionResult> RefreshSupplierPayment(
        Guid runId,
        Guid itemId,
        CancellationToken ct) =>
        OperationResult(await _paymentRuns.RefreshItemAsync(runId, itemId, CurrentActorId(), ct));

    [HttpPost("ap/payment-runs/{runId:guid}/items/{itemId:guid}/retry")]
    public async Task<IActionResult> RetrySupplierPayment(
        Guid runId,
        Guid itemId,
        CancellationToken ct) =>
        OperationResult(await _paymentRuns.RetryFailedItemAsync(runId, itemId, CurrentActorId(), ct));

    [HttpPost("ap/payment-runs/{runId:guid}/items/{itemId:guid}/reconcile")]
    public async Task<IActionResult> ReconcileSupplierPayment(
        Guid runId,
        Guid itemId,
        [FromBody] ReconcileSupplierPaymentDto dto,
        CancellationToken ct) =>
        OperationResult(await _paymentRuns.ReconcileItemAsync(
            runId, itemId, dto.BankTransactionId, CurrentActorId(), ct));

    [HttpPost("ap/advances/apply")]
    public async Task<IActionResult> ApplySupplierAdvance(
        [FromBody] ApplySupplierAdvanceDto dto,
        CancellationToken ct)
    {
        var result = await _service.ApplySupplierAdvanceAsync(
            new ApplySupplierAdvanceRequest(
                dto.IdempotencyKey, dto.AdvanceId, dto.InvoiceId, dto.Amount, dto.ApplicationDate, CurrentActorId()),
            ct);
        return OperationResult(result);
    }

    [HttpGet("ap/advances")]
    public async Task<IActionResult> ListSupplierAdvances(CancellationToken ct)
    {
        var advances = await _db.SupplierAdvances.AsNoTracking()
            .OrderByDescending(item => item.CreatedAt)
            .Select(item => new
            {
                item.Id,
                item.SupplierId,
                item.PaymentRunItemId,
                item.AccountId,
                item.JournalEntryId,
                item.CurrencyCode,
                item.OriginalAmount,
                item.Balance,
                item.OriginalBaseAmount,
                item.BaseBalance,
                item.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(advances);
    }

    [HttpGet("ap/advances/applications")]
    public async Task<IActionResult> ListSupplierAdvanceApplications(CancellationToken ct)
    {
        var applications = await _db.SupplierAdvanceApplications.AsNoTracking()
            .OrderByDescending(item => item.CreatedAt)
            .Select(item => new
            {
                item.Id,
                item.AdvanceId,
                item.InvoiceId,
                item.IdempotencyKey,
                item.Amount,
                item.BaseAmount,
                item.JournalEntryId,
                item.AppliedByUserId,
                item.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(applications);
    }

    private Guid CurrentActorId()
    {
        var actorId = User.FindFirstValue(ClaimTypes.NameIdentifier);
        if (!Guid.TryParse(actorId, out var parsed))
            throw new InvalidOperationException("Finance management request has no valid authenticated actor ID.");
        return parsed;
    }

    private IActionResult OperationResult(FinanceOperationResult result)
    {
        if (result.Success)
            return Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied });
        if (result.NotFound)
            return NotFound(new { error = result.Error });
        return Conflict(new { error = result.Error });
    }
}
