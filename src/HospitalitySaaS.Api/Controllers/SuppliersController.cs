using HospitalitySaaS.Api.Common;
using HospitalitySaaS.Application.Suppliers;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using HospitalitySaaS.Api.Security;
using System.Security.Claims;
using System.Text.Json;
using HospitalitySaaS.Application.Automations;

namespace HospitalitySaaS.Api.Controllers;

public record CreateSupplierDto(
    string Name,
    string? ContactName,
    string? Email,
    string? Phone,
    string? Address,
    string? Notes,
    short PaymentTermsDays = 0,
    string? TaxRegistrationNumber = null,
    string? DefaultTaxCode = null,
    decimal DefaultTaxRate = 0,
    decimal WithholdingTaxRate = 0,
    string Status = "Active");
public record SetSupplierStatusDto(string Status);
public record SubmitSupplierBeneficiaryChangeDto(
    string? Action,
    Guid? BeneficiaryId,
    string? Label,
    string? Provider,
    string? PartnerCode,
    string? AccountType,
    string? AccountName,
    string? AccountNumber,
    string? CurrencyCode,
    bool IsActive = true);
public record DecideSupplierBeneficiaryChangeDto(string Decision, string? Reason, Guid? ProposalId);

public record CreatePurchaseOrderDto(
    Guid VenueId, Guid SupplierId, DateTimeOffset ExpectedDeliveryDate, string? Notes,
    List<PurchaseOrderLineDto> Lines,
    Guid? RequisitionId = null);
public record PurchaseOrderLineDto(Guid InventoryItemId, decimal QuantityOrdered, decimal UnitCost);
public record CreateRequisitionDto(
    Guid VenueId,
    string CurrencyCode,
    string Title,
    string? Notes,
    string? DepartmentCode,
    string? CostCenterCode,
    List<RequisitionLineDto> Lines);
public record RequisitionLineDto(
    Guid InventoryItemId,
    string Description,
    decimal Quantity,
    string? Unit,
    decimal EstimatedUnitCost,
    string? BudgetCode,
    string? CostCenterCode,
    Guid? PreferredSupplierId = null);
public record CreateProcurementApprovalRuleDto(
    Guid? VenueId,
    string? DepartmentCode,
    string CurrencyCode,
    decimal MinimumAmount,
    decimal? MaximumAmount,
    int Priority,
    int ApprovalStep,
    string ApproverRole);
public record DecideRequisitionDto(string Decision, string? Reason);
public record CreateProcurementDelegationDto(Guid DelegatorUserId, Guid DelegateUserId, DateTimeOffset ValidFrom, DateTimeOffset? ValidTo);
public record EndProcurementDelegationDto(DateTimeOffset ValidTo);
public record SubmitRequisitionDto(Guid IdempotencyKey);
public record ReceivePurchaseOrderDto(
    Guid IdempotencyKey,
    DateOnly ReceiptDate,
    List<PurchaseOrderReceiptLineDto> Lines,
    bool CloseWithShortage = false,
    decimal FreightCost = 0m,
    decimal DutyCost = 0m);
public record PurchaseOrderReceiptLineDto(
    Guid PurchaseOrderLineId,
    decimal QuantityReceived,
    decimal QuantityAccepted,
    string? RejectionNotes = null,
    string? LotCode = null,
    DateOnly? ExpiresAt = null);

[ApiController]
[Route("api/v1/suppliers")]
[RequireModuleEntitlement("procurement_suppliers")]
public class SuppliersController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly SupplierService _service;
    private readonly SupplierBeneficiaryService _beneficiaryService;
    private readonly ProcurementWorkflowService _procurementWorkflow;
    private readonly GoodsReceiptService _goodsReceiptService;
    private readonly AutomationService _automations;

    public SuppliersController(
        AppDbContext db,
        ITenantContext tenantContext,
        SupplierService service,
        SupplierBeneficiaryService beneficiaryService,
        ProcurementWorkflowService procurementWorkflow,
        GoodsReceiptService goodsReceiptService,
        AutomationService automations)
    {
        _db = db;
        _tenantContext = tenantContext;
        _service = service;
        _beneficiaryService = beneficiaryService;
        _procurementWorkflow = procurementWorkflow;
        _goodsReceiptService = goodsReceiptService;
        _automations = automations;
    }

    // ─── Suppliers ──────────────────────────────────────────────────

    [HttpGet]
    public async Task<IActionResult> ListSuppliers([FromQuery] bool activeOnly = true, [FromQuery] PageRequest? page = null, CancellationToken ct = default)
    {
        page ??= new PageRequest();
        var query = _db.Suppliers.AsNoTracking().AsQueryable();
        if (activeOnly)
            query = query.Where(s => s.IsActive);

        var result = await query
            .OrderBy(s => s.Name)
            .Select(s => new
            {
                s.Id, s.Name, s.ContactName, s.Email, s.Phone, s.Address, s.Notes, s.IsActive,
                s.Status, s.PaymentTermsDays, s.TaxRegistrationNumber, s.DefaultTaxCode,
                s.DefaultTaxRate, s.WithholdingTaxRate
            })
            .ToPagedResultAsync(page, ct);

        return Ok(result);
    }

    [HttpGet("currencies")]
    public async Task<IActionResult> ListSupportedCurrencies(CancellationToken ct)
    {
        var currencies = await _db.IsoCurrencies.AsNoTracking()
            .OrderBy(item => item.Code)
            .Select(item => new { item.Code, item.Name, item.MinorUnits })
            .ToListAsync(ct);
        return Ok(currencies);
    }

    [HttpGet("{id:guid}")]
    public async Task<IActionResult> GetSupplier(Guid id, CancellationToken ct)
    {
        var supplier = await _db.Suppliers.AsNoTracking()
            .FirstOrDefaultAsync(s => s.Id == id, ct);
        if (supplier is null) return NotFound();

        return Ok(new
        {
            supplier.Id, supplier.Name, supplier.ContactName, supplier.Email,
            supplier.Phone, supplier.Address, supplier.Notes, supplier.IsActive, supplier.Status,
            supplier.PaymentTermsDays, supplier.TaxRegistrationNumber, supplier.DefaultTaxCode,
            supplier.DefaultTaxRate, supplier.WithholdingTaxRate, supplier.CreatedAt
        });
    }

    [HttpGet("beneficiaries")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ListSupplierBeneficiaries(CancellationToken ct)
    {
        var beneficiaries = await _db.SupplierPaymentBeneficiaries.AsNoTracking()
            .Where(item => item.IsActive)
            .OrderBy(item => item.SupplierId)
            .ThenBy(item => item.Label)
            .Select(item => new
            {
                item.Id,
                item.SupplierId,
                item.Label,
                item.Provider,
                item.PartnerCode,
                item.CurrencyCode,
                item.AccountNumberMasked,
                item.IsActive
            })
            .ToListAsync(ct);
        return Ok(beneficiaries);
    }

    [HttpPost]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> CreateSupplier([FromBody] CreateSupplierDto dto, CancellationToken ct)
    {
        var result = await _service.CreateSupplierAsync(
            new CreateSupplierRequest(dto.Name, dto.ContactName, dto.Email, dto.Phone, dto.Address, dto.Notes,
                dto.PaymentTermsDays, dto.TaxRegistrationNumber, dto.DefaultTaxCode, dto.DefaultTaxRate,
                dto.WithholdingTaxRate, dto.Status), ct);
        return result.Success ? Ok(new { id = result.Id }) : Conflict(new { error = result.Error });
    }

    [HttpPatch("{id:guid}/status")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> SetSupplierStatus(Guid id, [FromBody] SetSupplierStatusDto dto, CancellationToken ct)
    {
        var result = await _service.SetSupplierStatusAsync(id, dto.Status, ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Supplier not found." ? NotFound(new { error = result.Error }) : Conflict(new { error = result.Error });
    }

    [HttpPost("{supplierId:guid}/beneficiary-changes")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> SubmitBeneficiaryChange(
        Guid supplierId,
        [FromBody] SubmitSupplierBeneficiaryChangeDto dto,
        [FromHeader(Name = "Idempotency-Key")] Guid idempotencyKey,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });

        var result = await _beneficiaryService.SubmitChangeAsync(
            supplierId,
            new SubmitSupplierBeneficiaryChangeRequest(
                dto.Action, dto.BeneficiaryId, dto.Label, dto.Provider, dto.PartnerCode,
                dto.AccountType, dto.AccountName, dto.AccountNumber, dto.CurrencyCode, dto.IsActive),
            actorId.Value,
            idempotencyKey,
            ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error is "Supplier not found." or "Supplier beneficiary not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpPost("beneficiary-changes/{id:guid}/decision")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> DecideBeneficiaryChange(
        Guid id,
        [FromBody] DecideSupplierBeneficiaryChangeDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        if (dto.ProposalId is not Guid proposalId)
            return Conflict(new { error = "A proposal ID is required to change supplier bank details." });
        var gate = await _automations.ValidateHumanApprovalGateAsync(
            proposalId, actorId.Value, "SupplierBankChange", null, null, null, ct);
        if (!gate.Success)
            return Conflict(new { error = gate.Error });

        var result = await _beneficiaryService.DecideChangeAsync(
            id, actorId.Value, dto.Decision, dto.Reason, ct);
        if (result.Success)
            await _automations.ExecuteApprovedProposalAsync(
                proposalId,
                actorId.Value,
                new ExecuteErpProposalRequest(
                    "SupplierBeneficiaryChange", id, null, null,
                    JsonSerializer.Serialize(new { decision = dto.Decision })),
                ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Beneficiary change request not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpGet("beneficiary-changes")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ListBeneficiaryChanges(CancellationToken ct)
    {
        var changes = await _db.SupplierBeneficiaryChangeRequests.AsNoTracking()
            .OrderByDescending(item => item.CreatedAt)
            .Select(item => new
            {
                item.Id,
                item.SupplierId,
                item.BeneficiaryId,
                item.RequestedAction,
                item.Label,
                item.Provider,
                item.PartnerCode,
                item.AccountType,
                item.AccountName,
                item.AccountNumberMasked,
                item.CurrencyCode,
                item.IsActive,
                item.CreatedByUserId,
                item.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(changes);
    }

    // ─── Purchase Orders ────────────────────────────────────────────

    [HttpGet("requisitions")]
    public async Task<IActionResult> ListRequisitions(
        [FromQuery] Guid? venueId,
        [FromQuery] string? status,
        CancellationToken ct)
    {
        var query = _db.ProcurementRequisitions.AsNoTracking().AsQueryable();
        if (venueId is not null)
            query = query.Where(item => item.VenueId == venueId);
        if (!string.IsNullOrWhiteSpace(status))
            query = query.Where(item => item.Status == status);
        var requisitions = await query
            .OrderByDescending(item => item.CreatedAt)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.RequestedByUserId,
                item.DepartmentCode,
                item.CostCenterCode,
                item.CurrencyCode,
                item.EstimatedTotal,
                item.Title,
                item.Status,
                item.SubmittedAt,
                item.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(requisitions);
    }

    [HttpGet("requisitions/{id:guid}")]
    public async Task<IActionResult> GetRequisition(Guid id, CancellationToken ct)
    {
        var requisition = await _db.ProcurementRequisitions.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.RequestedByUserId,
                item.DepartmentCode,
                item.CostCenterCode,
                item.CurrencyCode,
                item.EstimatedTotal,
                item.Title,
                item.Notes,
                item.Status,
                item.SubmittedAt,
                item.CreatedAt,
                Lines = _db.ProcurementRequisitionLines
                    .Where(line => line.RequisitionId == item.Id)
                    .OrderBy(line => line.CreatedAt)
                    .Select(line => new
                    {
                        line.Id,
                        line.InventoryItemId,
                        line.Description,
                        line.Quantity,
                        line.Unit,
                        line.EstimatedUnitCost,
                        line.EstimatedLineTotal,
                        line.BudgetCode,
                        line.CostCenterCode
                    }).ToList()
            })
            .FirstOrDefaultAsync(ct);
        return requisition is null ? NotFound() : Ok(requisition);
    }

    [HttpPost("requisitions")]
    [Authorize(Roles = "Owner,Manager,Staff")]
    public async Task<IActionResult> CreateRequisition(
        [FromBody] CreateRequisitionDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        var result = await _procurementWorkflow.CreateRequisitionAsync(
            new CreateProcurementRequisitionRequest(
                dto.VenueId,
                dto.CurrencyCode,
                dto.Title,
                dto.Notes,
                dto.DepartmentCode,
                dto.CostCenterCode,
                dto.Lines.Select(line => new ProcurementRequisitionLineRequest(
                    line.InventoryItemId,
                    line.Description,
                    line.Quantity,
                    line.Unit,
                    line.EstimatedUnitCost,
                    line.BudgetCode,
                    line.CostCenterCode,
                    line.PreferredSupplierId)).ToArray()),
            actorId.Value,
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetRequisition), new { id = result.Id }, new { id = result.Id })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("requisitions/{id:guid}/submit")]
    [Authorize(Roles = "Owner,Manager,Staff")]
    public async Task<IActionResult> SubmitRequisition(
        Guid id,
        [FromBody] SubmitRequisitionDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        var result = await _procurementWorkflow.SubmitRequisitionAsync(
            id, dto.IdempotencyKey, actorId.Value, ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Requisition not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpGet("approval-inbox")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetApprovalInbox(CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        var roles = User.FindAll(ClaimTypes.Role).Select(claim => claim.Value).ToArray();
        return Ok(await _procurementWorkflow.GetApprovalInboxAsync(actorId.Value, roles, ct));
    }

    [HttpPost("requisitions/{id:guid}/decision")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> DecideRequisition(
        Guid id,
        [FromBody] DecideRequisitionDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        var roles = User.FindAll(ClaimTypes.Role).Select(claim => claim.Value).ToArray();
        var result = await _procurementWorkflow.DecideRequisitionAsync(
            id, actorId.Value, roles, dto.Decision, dto.Reason, ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Requisition not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpGet("approval-rules")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ListApprovalRules(CancellationToken ct)
    {
        var rules = await _db.ProcurementApprovalRules.AsNoTracking()
            .OrderBy(item => item.Priority)
            .ThenBy(item => item.ApprovalStep)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.DepartmentCode,
                item.CurrencyCode,
                item.MinimumAmount,
                item.MaximumAmount,
                item.Priority,
                item.ApprovalStep,
                item.ApproverRole,
                item.IsActive,
                item.CreatedAt
            })
            .ToListAsync(ct);
        return Ok(rules);
    }

    [HttpGet("approval-rules/{id:guid}")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetApprovalRule(Guid id, CancellationToken ct)
    {
        var rule = await _db.ProcurementApprovalRules.AsNoTracking()
            .Where(item => item.Id == id)
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.DepartmentCode,
                item.CurrencyCode,
                item.MinimumAmount,
                item.MaximumAmount,
                item.Priority,
                item.ApprovalStep,
                item.ApproverRole,
                item.IsActive,
                item.CreatedAt
            })
            .FirstOrDefaultAsync(ct);
        return rule is null ? NotFound() : Ok(rule);
    }

    [HttpPost("approval-rules")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> CreateApprovalRule(
        [FromBody] CreateProcurementApprovalRuleDto dto,
        CancellationToken ct)
    {
        var result = await _procurementWorkflow.CreateApprovalRuleAsync(
            new CreateProcurementApprovalRuleRequest(
                dto.VenueId,
                dto.DepartmentCode,
                dto.CurrencyCode,
                dto.MinimumAmount,
                dto.MaximumAmount,
                dto.Priority,
                dto.ApprovalStep,
                dto.ApproverRole),
            ct);
        return result.Success
            ? CreatedAtAction(nameof(GetApprovalRule), new { id = result.Id }, new { id = result.Id })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("approval-delegations")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ListApprovalDelegations(CancellationToken ct) =>
        Ok(await _procurementWorkflow.ListDelegationsAsync(ct));

    [HttpPost("approval-delegations")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> CreateApprovalDelegation(
        [FromBody] CreateProcurementDelegationDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated owner is required." });
        var result = await _procurementWorkflow.CreateDelegationAsync(
            new CreateProcurementDelegationRequest(
                dto.DelegatorUserId,
                dto.DelegateUserId,
                dto.ValidFrom,
                dto.ValidTo),
            actorId.Value,
            ct);
        return result.Success ? Ok(new { id = result.Id }) : Conflict(new { error = result.Error });
    }

    [HttpPost("approval-delegations/{id:guid}/end")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> EndApprovalDelegation(
        Guid id,
        [FromBody] EndProcurementDelegationDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated owner is required." });
        var result = await _procurementWorkflow.EndDelegationAsync(
            id, dto.ValidTo, actorId.Value, ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : Conflict(new { error = result.Error });
    }

    [HttpGet("purchase-orders")]
    public async Task<IActionResult> ListPurchaseOrders(
        [FromQuery] Guid? venueId, [FromQuery] Guid? supplierId,
        [FromQuery] string? status, [FromQuery] PageRequest page, CancellationToken ct)
    {
        var query = _db.PurchaseOrders.AsNoTracking()
            .Include(p => p.Supplier)
            .AsQueryable();

        if (venueId is not null)
            query = query.Where(p => p.VenueId == venueId);
        if (supplierId is not null)
            query = query.Where(p => p.SupplierId == supplierId);
        if (!string.IsNullOrWhiteSpace(status) && Enum.TryParse<PurchaseOrderStatus>(status, true, out var parsedStatus))
            query = query.Where(p => p.Status == parsedStatus);

        var result = await query
            .OrderByDescending(p => p.CreatedAt)
            .Select(p => new
            {
                p.Id, p.VenueId, p.SupplierId,
                p.RequisitionId, p.CurrencyCode, p.CurrentVersion,
                SupplierName = p.Supplier!.Name,
                Status = p.Status.ToString(),
                p.TotalCost, p.ExpectedDeliveryDate, p.ReceivedAt, p.CreatedAt
            })
            .ToPagedResultAsync(page, ct);

        return Ok(result);
    }

    [HttpGet("purchase-orders/{id:guid}")]
    public async Task<IActionResult> GetPurchaseOrder(Guid id, CancellationToken ct)
    {
        var po = await _db.PurchaseOrders.AsNoTracking()
            .Include(p => p.Supplier)
            .Include(p => p.Lines).ThenInclude(l => l.InventoryItem)
            .FirstOrDefaultAsync(p => p.Id == id, ct);
        if (po is null) return NotFound();

        return Ok(new
        {
            po.Id, po.VenueId, po.SupplierId, po.RequisitionId, po.CurrencyCode, po.CurrentVersion,
            SupplierName = po.Supplier!.Name,
            Status = po.Status.ToString(),
            po.TotalCost, po.Notes, po.ExpectedDeliveryDate,
            po.ReceivedAt, po.CreatedAt,
            Lines = po.Lines.Select(l => new
            {
                l.Id, l.InventoryItemId,
                ItemName = l.InventoryItem!.Name,
                l.QuantityOrdered, l.QuantityReceived, l.UnitCost, l.LineTotal
            })
        });
    }

    [HttpPost("purchase-orders")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> CreatePurchaseOrder([FromBody] CreatePurchaseOrderDto dto, CancellationToken ct)
    {
        var result = await _service.CreatePurchaseOrderAsync(
            new CreatePurchaseOrderRequest(dto.VenueId, dto.SupplierId, dto.ExpectedDeliveryDate, dto.Notes,
                dto.Lines.Select(l => new PurchaseOrderLineRequest(l.InventoryItemId, l.QuantityOrdered, l.UnitCost)).ToList(),
                dto.RequisitionId),
            CurrentActorId(), ct);
        return result.Success ? Ok(new { id = result.Id }) : Conflict(new { error = result.Error });
    }

    [HttpPost("purchase-orders/{id:guid}/receive")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ReceivePurchaseOrder(Guid id, CancellationToken ct)
    {
        var result = await _goodsReceiptService.ReceiveRemainingAsync(id, ct);
        return result.Success
            ? Ok(new { id = result.Id, journalEntryId = result.JournalEntryId, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Purchase order not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpPost("purchase-orders/{id:guid}/receipts")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> ReceivePurchaseOrderLines(
        Guid id,
        [FromBody] ReceivePurchaseOrderDto dto,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });
        var result = await _goodsReceiptService.ReceiveAsync(
            id,
            new ReceivePurchaseOrderRequest(
                dto.IdempotencyKey,
                dto.ReceiptDate,
                dto.Lines.Select(line => new ReceivePurchaseOrderLineRequest(
                    line.PurchaseOrderLineId,
                    line.QuantityReceived,
                    line.QuantityAccepted,
                    line.RejectionNotes,
                    line.LotCode,
                    line.ExpiresAt)).ToArray(),
                dto.CloseWithShortage,
                actorId.Value,
                dto.FreightCost,
                dto.DutyCost),
            ct);
        return result.Success
            ? Ok(new
            {
                id = result.Id,
                journalEntryId = result.JournalEntryId,
                alreadyApplied = result.AlreadyApplied
            })
            : result.Error == "Purchase order not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    /// <summary>
    /// Draft -> Submitted. Added alongside InventoryService's
    /// auto-reorder feature, which generates Draft purchase orders —
    /// this codebase had Create/Receive/Cancel for purchase orders but
    /// no way at all to move one to Submitted before this.
    /// </summary>
    [HttpPost("purchase-orders/{id:guid}/submit")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> SubmitPurchaseOrder(Guid id, CancellationToken ct)
    {
        var result = await _service.SubmitPurchaseOrderAsync(id, ct);
        return result.Success
            ? Ok(new { id = result.Id, alreadyApplied = result.AlreadyApplied })
            : result.Error == "Purchase order not found."
                ? NotFound(new { error = result.Error })
                : Conflict(new { error = result.Error });
    }

    [HttpPost("purchase-orders/{id:guid}/cancel")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> CancelPurchaseOrder(Guid id, CancellationToken ct)
    {
        var result = await _service.CancelPurchaseOrderAsync(id, ct);
        return result.Success ? Ok() : Conflict(new { error = result.Error });
    }

    /// <summary>Closes "Par levels / auto-reorder" — see InventoryService.GenerateAutoReorderAsync's doc comment.</summary>
    [HttpPost("~/api/v1/inventory/auto-reorder")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> AutoReorder([FromQuery] Guid venueId, [FromServices] Application.Inventory.InventoryService inventoryService, CancellationToken ct)
    {
        var result = await inventoryService.GenerateAutoReorderAsync(venueId, ct);
        return result.Error is null
            ? Ok(result)
            : Conflict(new { error = result.Error, result.SkippedItems });
    }

    [HttpPost("~/api/v1/inventory/purchase-suggestions")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> CreatePurchaseSuggestions(
        [FromQuery] Guid venueId,
        [FromServices] Application.Inventory.InventoryService inventoryService,
        CancellationToken ct)
    {
        var actorId = CurrentActorId();
        if (actorId is null)
            return Unauthorized(new { error = "An authenticated user ID is required." });

        var result = await inventoryService.GeneratePurchaseSuggestionsAsync(venueId, actorId.Value, ct);
        return result.Error is null
            ? Ok(new { id = result.RequisitionId, status = result.RequisitionId is null ? null : "Draft", result.SkippedItems })
            : Conflict(new { error = result.Error, result.SkippedItems });
    }

    private Guid? CurrentActorId()
    {
        var value = User.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var userId) ? userId : null;
    }
}
