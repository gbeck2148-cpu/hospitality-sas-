using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Suppliers;

public sealed record ProcurementRequisitionLineRequest(
    Guid InventoryItemId,
    string Description,
    decimal Quantity,
    string? Unit,
    decimal EstimatedUnitCost,
    string? BudgetCode,
    string? CostCenterCode,
    Guid? PreferredSupplierId = null);

public sealed record CreateProcurementRequisitionRequest(
    Guid VenueId,
    string CurrencyCode,
    string Title,
    string? Notes,
    string? DepartmentCode,
    string? CostCenterCode,
    IReadOnlyList<ProcurementRequisitionLineRequest> Lines);

public sealed record CreateProcurementApprovalRuleRequest(
    Guid? VenueId,
    string? DepartmentCode,
    string CurrencyCode,
    decimal MinimumAmount,
    decimal? MaximumAmount,
    int Priority,
    int ApprovalStep,
    string ApproverRole);

public sealed record ProcurementDelegationView(
    Guid Id,
    Guid DelegatorUserId,
    Guid DelegateUserId,
    DateTimeOffset ValidFrom,
    DateTimeOffset? ValidTo,
    Guid CreatedByUserId,
    DateTimeOffset CreatedAt);

public sealed record CreateProcurementDelegationRequest(
    Guid DelegatorUserId,
    Guid DelegateUserId,
    DateTimeOffset ValidFrom,
    DateTimeOffset? ValidTo);

public sealed class ProcurementWorkflowService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public ProcurementWorkflowService(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<SupplierOperationResult> CreateRequisitionAsync(
        CreateProcurementRequisitionRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || request.VenueId == Guid.Empty ||
            string.IsNullOrWhiteSpace(request.Title) || request.Title.Trim().Length > 160 ||
            request.Notes?.Length > 2000 || request.Lines is null ||
            request.Lines.Count == 0 || request.Lines.Count > 500)
            return Failure("A requisition requires an active venue, title, creator, and at least one line.");
        if (request.Lines.Any(line =>
                line.InventoryItemId == Guid.Empty ||
                string.IsNullOrWhiteSpace(line.Description) ||
                line.Description.Trim().Length > 250 ||
                line.Quantity <= 0 ||
                decimal.Round(line.Quantity, 4) != line.Quantity ||
                line.EstimatedUnitCost < 0 ||
                decimal.Round(line.EstimatedUnitCost, 4) != line.EstimatedUnitCost ||
                line.PreferredSupplierId == Guid.Empty ||
                line.BudgetCode?.Length > 80 ||
                line.CostCenterCode?.Length > 80))
            return Failure("Requisition lines contain invalid quantity, cost, description, or coding.");

        var venueExists = await _db.Venues.AnyAsync(
            venue => venue.Id == request.VenueId && venue.IsActive, ct);
        if (!venueExists)
            return Failure("Venue not found or inactive.");
        var currencyCode = request.CurrencyCode.Trim().ToUpperInvariant();
        if (!await _db.IsoCurrencies.AnyAsync(currency => currency.Code == currencyCode, ct))
            return Failure("Requisition currency must be a supported ISO currency.");
        var itemIds = request.Lines.Select(line => line.InventoryItemId).Distinct().ToArray();
        if (itemIds.Length != request.Lines.Count ||
            await _db.InventoryItems.CountAsync(
                item => item.VenueId == request.VenueId && itemIds.Contains(item.Id), ct) != itemIds.Length)
            return Failure("Each requisition inventory item must be unique and belong to the selected venue.");
        var preferredSupplierIds = request.Lines.Where(line => line.PreferredSupplierId.HasValue)
            .Select(line => line.PreferredSupplierId!.Value).Distinct().ToArray();
        if (preferredSupplierIds.Length > 0 &&
            await _db.Suppliers.CountAsync(supplier => preferredSupplierIds.Contains(supplier.Id), ct)
                != preferredSupplierIds.Length)
            return Failure("Each preferred supplier must belong to this tenant.");

        var total = decimal.Round(
            request.Lines.Sum(line => decimal.Round(
                line.Quantity * line.EstimatedUnitCost, 4, MidpointRounding.AwayFromZero)),
            4,
            MidpointRounding.AwayFromZero);
        var requisition = new ProcurementRequisition
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            RequestedByUserId = actorUserId,
            DepartmentCode = Normalize(request.DepartmentCode),
            CostCenterCode = Normalize(request.CostCenterCode),
            CurrencyCode = currencyCode,
            EstimatedTotal = total,
            Title = request.Title.Trim(),
            Notes = Normalize(request.Notes),
            Status = "Draft",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        var lines = request.Lines.Select((line, index) => new ProcurementRequisitionLine
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            RequisitionId = requisition.Id,
            InventoryItemId = line.InventoryItemId,
            PreferredSupplierId = line.PreferredSupplierId,
            Description = line.Description.Trim(),
            Quantity = line.Quantity,
            Unit = Normalize(line.Unit),
            EstimatedUnitCost = line.EstimatedUnitCost,
            EstimatedLineTotal = decimal.Round(
                line.Quantity * line.EstimatedUnitCost, 4, MidpointRounding.AwayFromZero),
            BudgetCode = Normalize(line.BudgetCode),
            CostCenterCode = Normalize(line.CostCenterCode) ?? requisition.CostCenterCode,
            CreatedAt = DateTimeOffset.UtcNow
        }).ToList();
        _db.ProcurementRequisitions.Add(requisition);
        _db.ProcurementRequisitionLines.AddRange(lines);
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, requisition.Id);
    }

    public async Task<SupplierOperationResult> SubmitRequisitionAsync(
        Guid requisitionId,
        Guid idempotencyKey,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return Failure("No tenant resolved for this request.");
        if (idempotencyKey == Guid.Empty || actorUserId == Guid.Empty)
            return Failure("A unique submission key and authenticated requester are required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var requisition = await _db.ProcurementRequisitions
            .FromSqlInterpolated($"SELECT * FROM procurement_requisitions WHERE id = {requisitionId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (requisition is null)
            return Failure("Requisition not found.");
        if (requisition.RequestedByUserId != actorUserId)
            return Failure("Only the requisition creator can submit it.");
        if (requisition.Status == "PendingApproval")
            return new SupplierOperationResult(true, null, requisition.Id, AlreadyApplied: true);
        if (requisition.Status != "Draft")
            return Failure("Only draft requisitions can be submitted.");

        var candidates = await _db.ProcurementApprovalRules.AsNoTracking()
            .Where(rule => rule.IsActive &&
                (rule.VenueId == null || rule.VenueId == requisition.VenueId) &&
                (rule.DepartmentCode == null || rule.DepartmentCode == requisition.DepartmentCode) &&
                rule.CurrencyCode == requisition.CurrencyCode &&
                rule.MinimumAmount <= requisition.EstimatedTotal &&
                (rule.MaximumAmount == null || requisition.EstimatedTotal < rule.MaximumAmount))
            .Select(rule => new ProcurementApprovalRuleCandidate(
                rule.VenueId,
                rule.DepartmentCode,
                rule.CurrencyCode,
                rule.MinimumAmount,
                rule.MaximumAmount,
                rule.Priority,
                rule.ApprovalStep,
                rule.ApproverRole))
            .ToListAsync(ct);
        IReadOnlyList<ProcurementApprovalRuleCandidate> approvalRules;
        try
        {
            approvalRules = ProcurementApprovalResolver.ResolveRules(
                candidates,
                requisition.VenueId,
                requisition.DepartmentCode,
                requisition.CurrencyCode,
                requisition.EstimatedTotal);
        }
        catch (InvalidOperationException exception)
        {
            return Failure(exception.Message);
        }
        if (approvalRules.Count == 0)
            return Failure("No active approval rule matches this requisition amount, venue, department, and currency.");

        var requestedAt = DateTimeOffset.UtcNow;
        foreach (var rule in approvalRules)
        {
            var key = rule.ApprovalStep == approvalRules[0].ApprovalStep
                ? idempotencyKey
                : DeriveIdempotencyKey(idempotencyKey, rule.ApprovalStep);
            _db.ProcurementApprovalRequests.Add(new ProcurementApprovalRequest
            {
                Id = Guid.NewGuid(),
                TenantId = _tenantContext.TenantId!.Value,
                DocumentType = "Requisition",
                DocumentId = requisition.Id,
                ApprovalStep = rule.ApprovalStep,
                ApproverRole = rule.ApproverRole.Trim(),
                RequestedByUserId = actorUserId,
                IdempotencyKey = key,
                RequestedAt = requestedAt
            });
        }
        requisition.Status = "PendingApproval";
        requisition.SubmittedAt = requestedAt;
        requisition.UpdatedAt = requestedAt;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new SupplierOperationResult(true, null, requisition.Id);
    }

    public async Task<IReadOnlyList<object>> GetApprovalInboxAsync(
        Guid actorUserId,
        IReadOnlyCollection<string> actorRoles,
        CancellationToken ct)
    {
        var openRequests = await _db.ProcurementApprovalRequests.AsNoTracking()
            .Where(request => request.DocumentType == "Requisition" &&
                !_db.ProcurementApprovalDecisions.Any(decision =>
                    decision.ApprovalRequestId == request.Id))
            .OrderBy(request => request.RequestedAt)
            .ToListAsync(ct);
        var inbox = new List<object>();
        foreach (var request in openRequests)
        {
            var earlierPending = await _db.ProcurementApprovalRequests.AsNoTracking()
                .AnyAsync(prior => prior.DocumentType == request.DocumentType &&
                    prior.DocumentId == request.DocumentId &&
                    prior.ApprovalStep < request.ApprovalStep &&
                    !_db.ProcurementApprovalDecisions.Any(decision =>
                        decision.ApprovalRequestId == prior.Id &&
                        decision.Decision == "Approved"), ct);
            if (earlierPending || !await IsEligibleApproverAsync(
                    request, actorUserId, actorRoles, ct))
                continue;
            var requisition = await _db.ProcurementRequisitions.AsNoTracking()
                .Where(item => item.Id == request.DocumentId)
                .Select(item => new
                {
                    item.Id,
                    item.VenueId,
                    item.Title,
                    item.CurrencyCode,
                    item.EstimatedTotal,
                    item.DepartmentCode,
                    item.CostCenterCode,
                    item.RequestedByUserId,
                    item.SubmittedAt
                })
                .FirstOrDefaultAsync(ct);
            if (requisition is not null)
                inbox.Add(new { request.Id, request.DocumentType, request.DocumentId, request.ApprovalStep, request.ApproverRole, Requisition = requisition });
        }
        return inbox;
    }

    public async Task<SupplierOperationResult> DecideRequisitionAsync(
        Guid requisitionId,
        Guid actorUserId,
        IReadOnlyCollection<string> actorRoles,
        string decision,
        string? reason,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty)
            return Failure("An authenticated approver is required.");
        var normalizedDecision = decision?.Trim().ToLowerInvariant() switch
        {
            "approved" => "Approved",
            "rejected" => "Rejected",
            _ => null
        };
        var normalizedReason = Normalize(reason);
        if (normalizedDecision is null || normalizedDecision == "Rejected" && normalizedReason is null)
            return Failure("Decision must be Approved or Rejected, and rejection requires a reason.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var requisition = await _db.ProcurementRequisitions
            .FromSqlInterpolated($"SELECT * FROM procurement_requisitions WHERE id = {requisitionId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (requisition is null)
            return Failure("Requisition not found.");
        if (requisition.RequestedByUserId == actorUserId)
            return Failure("The requisition creator cannot approve or reject it.");
        if (requisition.Status != "PendingApproval")
            return Failure("Only a pending requisition can be decided.");

        var requests = await _db.ProcurementApprovalRequests.AsNoTracking()
            .Where(item => item.DocumentType == "Requisition" && item.DocumentId == requisition.Id)
            .OrderBy(item => item.ApprovalStep)
            .ToListAsync(ct);
        var decisions = await _db.ProcurementApprovalDecisions.AsNoTracking()
            .Where(item => requests.Select(request => request.Id).Contains(item.ApprovalRequestId))
            .ToListAsync(ct);
        var activeRequest = requests.FirstOrDefault(request =>
            !decisions.Any(item => item.ApprovalRequestId == request.Id));
        if (activeRequest is null)
            return Failure("The requisition approval chain is already complete.");
        if (!await IsEligibleApproverAsync(activeRequest, actorUserId, actorRoles, ct))
            return Failure("The caller is not an eligible approver for this approval step.");

        _db.ProcurementApprovalDecisions.Add(new ProcurementApprovalDecision
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ApprovalRequestId = activeRequest.Id,
            Decision = normalizedDecision,
            DecidedByUserId = actorUserId,
            Reason = normalizedReason,
            DecidedAt = DateTimeOffset.UtcNow
        });
        if (normalizedDecision == "Rejected")
        {
            requisition.Status = "Rejected";
        }
        else if (requests.All(request =>
                     request.Id == activeRequest.Id ||
                     decisions.Any(existingDecision =>
                         existingDecision.ApprovalRequestId == request.Id &&
                         existingDecision.Decision == "Approved")))
        {
            requisition.Status = "Approved";
        }
        requisition.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new SupplierOperationResult(true, null, requisition.Id);
    }

    public async Task<SupplierOperationResult> CreateApprovalRuleAsync(
        CreateProcurementApprovalRuleRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        var currencyCode = request.CurrencyCode?.Trim().ToUpperInvariant();
        var approverRole = request.ApproverRole?.Trim();
        if (request.MinimumAmount < 0 ||
            request.MaximumAmount is not null && request.MaximumAmount <= request.MinimumAmount ||
            request.ApprovalStep <= 0 ||
            string.IsNullOrWhiteSpace(approverRole) || approverRole.Length > 80 ||
            string.IsNullOrWhiteSpace(currencyCode) || currencyCode.Length != 3 ||
            !await _db.IsoCurrencies.AnyAsync(currency => currency.Code == currencyCode, ct))
            return Failure("Approval rule amount, step, approver role, or currency is invalid.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return Failure("Approval rule venue is not in this tenant.");
        var now = DateTimeOffset.UtcNow;
        var rule = new ProcurementApprovalRule
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            DepartmentCode = Normalize(request.DepartmentCode),
            CurrencyCode = currencyCode,
            MinimumAmount = request.MinimumAmount,
            MaximumAmount = request.MaximumAmount,
            Priority = request.Priority,
            ApprovalStep = request.ApprovalStep,
            ApproverRole = approverRole,
            IsActive = true,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.ProcurementApprovalRules.Add(rule);
        try
        {
            await _db.SaveChangesAsync(ct);
            return new SupplierOperationResult(true, null, rule.Id);
        }
        catch (DbUpdateException exception) when (IsUniqueViolation(exception))
        {
            return Failure("An approval rule with the same scope and priority already exists.");
        }
    }

    public async Task<IReadOnlyList<ProcurementDelegationView>> ListDelegationsAsync(CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return [];
        return await _db.ProcurementApprovalDelegations.AsNoTracking()
            .OrderByDescending(item => item.CreatedAt)
            .Select(item => new ProcurementDelegationView(
                item.Id,
                item.DelegatorUserId,
                item.DelegateUserId,
                item.ValidFrom,
                item.ValidTo,
                item.CreatedByUserId,
                item.CreatedAt))
            .ToListAsync(ct);
    }

    public async Task<SupplierOperationResult> CreateDelegationAsync(
        CreateProcurementDelegationRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        if (actorUserId == Guid.Empty ||
            request.DelegatorUserId == Guid.Empty ||
            request.DelegateUserId == Guid.Empty ||
            request.DelegatorUserId == request.DelegateUserId)
            return Failure("Delegator and delegate identities are required and must be different.");
        if (request.ValidTo is DateTimeOffset validTo && validTo <= request.ValidFrom)
            return Failure("Delegation end time must be after the valid-from time.");

        var userIds = new[] { request.DelegatorUserId, request.DelegateUserId };
        var validUsers = await _db.UserAccounts.AsNoTracking()
            .CountAsync(user => userIds.Contains(user.Id) && user.IsActive, ct);
        if (validUsers != 2)
            return Failure("Both delegator and delegate must be active tenant users.");
        var overlap = await _db.ProcurementApprovalDelegations.AsNoTracking()
            .AnyAsync(item =>
                item.DelegatorUserId == request.DelegatorUserId &&
                item.DelegateUserId == request.DelegateUserId &&
                (item.ValidTo == null || item.ValidTo > request.ValidFrom) &&
                (request.ValidTo == null || request.ValidFrom < item.ValidTo),
                ct);
        if (overlap)
            return Failure("An overlapping delegation already exists for this delegator and delegate.");

        var delegation = new ProcurementApprovalDelegation
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            DelegatorUserId = request.DelegatorUserId,
            DelegateUserId = request.DelegateUserId,
            ValidFrom = request.ValidFrom,
            ValidTo = request.ValidTo,
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.ProcurementApprovalDelegations.Add(delegation);
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, delegation.Id);
    }

    public async Task<SupplierOperationResult> EndDelegationAsync(
        Guid delegationId,
        DateTimeOffset validTo,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (actorUserId == Guid.Empty)
            return Failure("An authenticated owner is required.");
        var delegation = await _db.ProcurementApprovalDelegations
            .FirstOrDefaultAsync(item => item.Id == delegationId, ct);
        if (delegation is null)
            return Failure("Delegation not found.");
        if (validTo <= delegation.ValidFrom)
            return Failure("Delegation end time must be after the valid-from time.");
        if (delegation.ValidTo is DateTimeOffset existingEnd &&
            existingEnd <= DateTimeOffset.UtcNow)
            return new SupplierOperationResult(true, null, delegation.Id, AlreadyApplied: true);
        delegation.ValidTo = validTo;
        await _db.SaveChangesAsync(ct);
        return new SupplierOperationResult(true, null, delegation.Id);
    }

    private async Task<bool> IsEligibleApproverAsync(
        ProcurementApprovalRequest request,
        Guid actorUserId,
        IReadOnlyCollection<string> actorRoles,
        CancellationToken ct)
    {
        if (request.ApproverUserId is Guid assignedUserId)
        {
            if (assignedUserId == actorUserId)
                return true;
            var activeDelegation = await _db.ProcurementApprovalDelegations.AsNoTracking()
                .AnyAsync(item => item.DelegatorUserId == assignedUserId &&
                    item.DelegateUserId == actorUserId &&
                    item.ValidFrom <= DateTimeOffset.UtcNow &&
                    (item.ValidTo == null || item.ValidTo > DateTimeOffset.UtcNow), ct);
            return activeDelegation;
        }
        if (actorRoles.Contains(request.ApproverRole, StringComparer.OrdinalIgnoreCase))
            return true;
        if (!Enum.TryParse<UserRole>(request.ApproverRole, true, out var role))
            return false;
        var roleHolders = await _db.UserAccounts.AsNoTracking()
            .Where(user => user.Role == role && user.IsActive)
            .Select(user => user.Id)
            .ToListAsync(ct);
        var delegations = await _db.ProcurementApprovalDelegations.AsNoTracking()
            .Where(item => roleHolders.Contains(item.DelegatorUserId) &&
                item.DelegateUserId == actorUserId &&
                item.ValidFrom <= DateTimeOffset.UtcNow &&
                (item.ValidTo == null || item.ValidTo > DateTimeOffset.UtcNow))
            .Select(item => new ProcurementDelegationCandidate(
                item.DelegatorUserId, item.DelegateUserId, item.ValidFrom, item.ValidTo))
            .ToListAsync(ct);
        return roleHolders.Any(delegatorId =>
            ProcurementApprovalResolver.ResolveApprover(delegatorId, delegations, DateTimeOffset.UtcNow) == actorUserId);
    }

    private static Guid DeriveIdempotencyKey(Guid root, int step)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes($"{root:N}:{step}"));
        return new Guid(bytes[..16]);
    }

    private static string? Normalize(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static bool IsUniqueViolation(DbUpdateException exception) =>
        exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };

    private static SupplierOperationResult Failure(string error) => new(false, error);
}
