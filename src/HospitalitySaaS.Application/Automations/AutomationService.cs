using System.Text.Json;
using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Automations;

public sealed record AutomationAgentRequest(
    string Name,
    string TriggerType,
    string? EventType,
    int? ScheduleIntervalMinutes,
    string ActionType,
    Guid? VenueId,
    Guid? InventoryItemId,
    decimal? QuantityDelta,
    string? Notes,
    string TaskTitle,
    string TaskDescription,
    IReadOnlyCollection<Guid>? RecipientUserIds);

public sealed record AutomationRecipientDto(Guid Id, string Name);

public sealed record AutomationAgentDto(
    Guid Id,
    string Name,
    string TriggerType,
    string? EventType,
    int? ScheduleIntervalMinutes,
    string ActionType,
    Guid? VenueId,
    Guid? InventoryItemId,
    decimal? QuantityDelta,
    string? Notes,
    string TaskTitle,
    string TaskDescription,
    bool IsEnabled,
    IReadOnlyList<Guid> RecipientUserIds,
    DateTimeOffset CreatedAt,
    AutomationRunDto? LastRun = null);

public sealed record AutomationTaskDto(
    Guid Id,
    Guid AutomationAgentId,
    string AgentName,
    string TaskType,
    string Status,
    string Title,
    string Description,
    string DecisionReason,
    string DataJson,
    bool IsAssignedToCaller,
    DateTimeOffset CreatedAt,
    string? FeedbackCategory,
    string? FeedbackNotes,
    Guid? ProposalId = null,
    string? RiskLevel = null,
    string? EvidenceJson = null,
    string? ExplanationJson = null,
    string? ExpectedImpactJson = null,
    DateTimeOffset? ExpiresAt = null);

public sealed record AutomationRunDto(
    Guid Id,
    Guid AutomationAgentId,
    string AgentName,
    string TriggerSource,
    string Status,
    string DecisionReason,
    string? Summary,
    string? Error,
    DateTimeOffset StartedAt,
    DateTimeOffset? CompletedAt);

public sealed record AutomationTaskFeedbackRequest(string Category, string? Notes);
public sealed record AutomationTaskDecisionRequest(string Comment);

public sealed record AutomationImprovementSuggestionDto(
    Guid AutomationAgentId,
    string AgentName,
    string FeedbackCategory,
    int FeedbackCount,
    string Suggestion);

public sealed record AutomationOperationResult(bool Success, string? Error = null, Guid? Id = null);
public sealed record BulkAutomationApprovalResult(bool Success, int ApprovedCount = 0, string? Error = null);
public sealed record BulkAutomationTaskDecisionRequest(IReadOnlyCollection<Guid> TaskIds, string Comment);
public sealed record AutomationAgentControlDto(
    Guid Id, Guid? VenueId, string AgentType, bool IsEnabled, bool DryRun,
    int MaxRunsPerHour, Guid UpdatedByUserId, DateTimeOffset UpdatedAt);
public sealed record SetAutomationAgentControlRequest(
    Guid? VenueId, string AgentType, bool IsEnabled, bool DryRun, int MaxRunsPerHour);
public sealed record TenantActionApprovalPolicyDto(
    Guid Id, Guid? VenueId, string ActionType, string CurrencyCode, decimal ThresholdAmount,
    IReadOnlyCollection<string> ApproverRoles, bool RequireMakerChecker, bool IsActive,
    Guid UpdatedByUserId, DateTimeOffset UpdatedAt);
public sealed record SetTenantActionApprovalPolicyRequest(
    Guid? VenueId, string ActionType, string CurrencyCode, decimal ThresholdAmount,
    IReadOnlyCollection<string>? ApproverRoles, bool RequireMakerChecker, bool IsActive);
public sealed record CreateErpProposalRequest(
    Guid IdempotencyKey,
    string ProposalType,
    string TargetType,
    Guid? TargetId,
    Guid? VenueId,
    string ProposedChangeJson,
    string EvidenceJson,
    string Explanation,
    decimal? Confidence,
    string ExpectedImpactJson,
    string RiskLevel,
    int ExpiryMinutes = 1440);
public sealed record DecideErpProposalRequest(string Comment);
public sealed record ExecuteErpProposalRequest(
    string SourceDocumentType,
    Guid SourceDocumentId,
    Guid? JournalEntryId,
    Guid? PaymentId,
    string ExecutionResultJson);
public sealed record CreateErpIssueRequest(
    Guid? VenueId,
    string IssueType,
    string TargetType,
    Guid? TargetId,
    string RiskLevel,
    string EvidenceJson,
    string Explanation,
    string SuggestedNextStep,
    Guid? ProposalId);
public sealed record ErpIssueDto(
    Guid Id, Guid? VenueId, string IssueType, string TargetType, Guid? TargetId,
    string RiskLevel, string EvidenceJson, string Explanation, string SuggestedNextStep,
    string Status, Guid? ProposalId, DateTimeOffset DetectedAt);
public sealed record ErpProposalDto(
    Guid Id, Guid? VenueId, string ProposalType, string TargetType, Guid? TargetId,
    string ProposedChangeJson, string EvidenceJson, string ExplanationJson,
    decimal? Confidence, string ExpectedImpactJson, string RiskLevel,
    Guid? PreparedByUserId, Guid? PreparedByAgentPrincipalId, ErpProposalStatus Status,
    DateTimeOffset? ExpiresAt, Guid IdempotencyKey, string? ExecutionResultJson,
    DateTimeOffset CreatedAt, DateTimeOffset? ExecutedAt);

public sealed class AutomationService
{
    private const int MaxTaskDescriptionLength = 1000;
    private const string RulesVersion = "automation-v1";
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly InventoryService _inventory;
    private readonly VenueScopeAccessService _venueScopeAccess;

    public AutomationService(
        AppDbContext db,
        ITenantContext tenantContext,
        InventoryService inventory,
        VenueScopeAccessService venueScopeAccess)
    {
        _db = db;
        _tenantContext = tenantContext;
        _inventory = inventory;
        _venueScopeAccess = venueScopeAccess;
    }

    public static IReadOnlyCollection<string> ConsequentialActionTypes { get; } =
    [
        "SupplierPayment",
        "SupplierPaymentRun",
        "PayrollApproval",
        "PayrollPayout",
        "StockWriteOff",
        "PeriodClose",
        "PeriodReopen",
        "SupplierBankChange",
        "ManualJournal",
        "BudgetApproval"
    ];

    public async Task<IReadOnlyList<ErpProposalDto>> ListProposalsAsync(
        Guid userId, string? status, CancellationToken ct)
    {
        var venueScope = await GetVenueScopeAsync(userId, ct);
        var query = _db.ErpProposals.AsNoTracking().AsQueryable();
        if (!string.IsNullOrWhiteSpace(status)
            && Enum.TryParse<ErpProposalStatus>(status, true, out var parsedStatus))
            query = query.Where(proposal => proposal.Status == parsedStatus);
        var proposals = await query
            .OrderByDescending(proposal => proposal.CreatedAt)
            .Take(250)
            .ToListAsync(ct);
        return proposals
            .Where(proposal => IsWithinVenueScope(proposal.VenueId, venueScope))
            .Select(proposal => new ErpProposalDto(
                proposal.Id, proposal.VenueId, proposal.ProposalType, proposal.TargetType,
                proposal.TargetId, proposal.ProposedChangeJson, proposal.EvidenceJson,
                proposal.ExplanationJson, proposal.Confidence, proposal.ExpectedImpactJson,
                proposal.RiskLevel, proposal.PreparedByUserId, proposal.PreparedByAgentPrincipalId,
                proposal.Status, proposal.ExpiresAt, proposal.IdempotencyKey,
                proposal.ExecutionResultJson, proposal.CreatedAt, proposal.ExecutedAt))
            .ToArray();
    }

    public async Task<IReadOnlyList<AutomationRecipientDto>> ListRecipientsAsync(CancellationToken ct)
    {
        var users = await _db.UserAccounts.AsNoTracking()
            .Where(user => user.IsActive)
            .Include(user => user.StaffMember)
            .OrderBy(user => user.Email)
            .Select(user => new
            {
                user.Id,
                user.Email,
                Name = user.StaffMember == null ? null : user.StaffMember.FirstName + " " + user.StaffMember.LastName
            })
            .ToListAsync(ct);

        return users.Select(user => new AutomationRecipientDto(
            user.Id,
            string.IsNullOrWhiteSpace(user.Name) ? user.Email : user.Name.Trim())).ToArray();
    }

    public async Task<IReadOnlyList<AutomationAgentDto>> ListAgentsAsync(Guid userId, CancellationToken ct)
    {
        var venueScope = await GetVenueScopeAsync(userId, ct);
        var agents = await _db.AutomationAgents.AsNoTracking()
            .Include(agent => agent.Recipients)
            .OrderByDescending(agent => agent.CreatedAt)
            .ToListAsync(ct);
        agents = agents.Where(agent => IsWithinVenueScope(agent.VenueId, venueScope)).ToList();
        if (agents.Count == 0)
            return Array.Empty<AutomationAgentDto>();

        var agentIds = agents.Select(agent => agent.Id).ToArray();
        var latestRuns = await _db.AutomationRuns.AsNoTracking()
            .Where(run => agentIds.Contains(run.AutomationAgentId))
            .GroupBy(run => run.AutomationAgentId)
            .Select(group => group.OrderByDescending(run => run.StartedAt).First())
            .ToDictionaryAsync(run => run.AutomationAgentId, ct);

        return agents.Select(agent =>
        {
            var dto = ToDto(agent);
            return latestRuns.TryGetValue(agent.Id, out var run)
                ? dto with { LastRun = ToRunDto(run, agent.Name) }
                : dto;
        }).ToArray();
    }

    public async Task<AutomationAgentDto?> GetAgentAsync(Guid id, Guid userId, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents.AsNoTracking()
            .Where(item => item.Id == id)
            .Include(item => item.Recipients)
            .FirstOrDefaultAsync(ct);
        if (agent is null || !IsWithinVenueScope(
                agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return null;
        return ToDto(agent);
    }

    public async Task<AutomationOperationResult> CreateAgentAsync(
        Guid userId, AutomationAgentRequest request, CancellationToken ct)
    {
        var validation = await ValidateAgentRequestAsync(userId, request, ct);
        if (validation is not null)
            return new AutomationOperationResult(false, validation);
        if (_tenantContext.TenantId is not Guid tenantId)
            return new AutomationOperationResult(false, "No tenant resolved for this request.");

        var trigger = Enum.Parse<AutomationTriggerType>(request.TriggerType, true);
        var action = Enum.Parse<AutomationActionType>(request.ActionType, true);
        var now = DateTimeOffset.UtcNow;
        var agent = new AutomationAgent
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            CreatedByUserId = userId,
            Name = request.Name.Trim(),
            TriggerType = trigger,
            EventType = trigger == AutomationTriggerType.Event ? request.EventType : null,
            ScheduleIntervalMinutes = trigger == AutomationTriggerType.Scheduled ? request.ScheduleIntervalMinutes : null,
            NextRunAt = trigger == AutomationTriggerType.Scheduled
                ? now.AddMinutes(request.ScheduleIntervalMinutes!.Value)
                : null,
            ActionType = action,
            VenueId = request.VenueId,
            InventoryItemId = request.InventoryItemId,
            QuantityDelta = request.QuantityDelta,
            Notes = NormalizeOptionalText(request.Notes, 500),
            TaskTitle = request.TaskTitle.Trim(),
            TaskDescription = request.TaskDescription.Trim(),
            CreatedAt = now,
            UpdatedAt = now
        };

        var recipients = NormalizeRecipients(request.RecipientUserIds, userId);
        foreach (var recipientId in recipients)
            agent.Recipients.Add(new AutomationAgentRecipient
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                AutomationAgentId = agent.Id,
                UserAccountId = recipientId
            });

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        _db.AutomationAgents.Add(agent);
        await _db.SaveChangesAsync(ct);
        _db.AutomationAgentPrincipals.Add(new AutomationAgentPrincipal
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            AutomationAgentId = agent.Id,
            AgentType = action.ToString(),
            CreatedByUserId = userId,
            CreatedAt = now
        });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new AutomationOperationResult(true, Id: agent.Id);
    }

    public async Task<AutomationOperationResult> UpdateAgentAsync(
        Guid id, Guid userId, AutomationAgentRequest request, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents
            .Include(item => item.Recipients)
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (agent is null)
            return new AutomationOperationResult(false, "Automation not found.");
        if (!IsWithinVenueScope(agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This automation is outside your venue scope.");

        var validation = await ValidateAgentRequestAsync(userId, request, ct);
        if (validation is not null)
            return new AutomationOperationResult(false, validation);

        var trigger = Enum.Parse<AutomationTriggerType>(request.TriggerType, true);
        agent.Name = request.Name.Trim();
        agent.TriggerType = trigger;
        agent.EventType = trigger == AutomationTriggerType.Event ? request.EventType : null;
        agent.ScheduleIntervalMinutes = trigger == AutomationTriggerType.Scheduled ? request.ScheduleIntervalMinutes : null;
        agent.NextRunAt = trigger == AutomationTriggerType.Scheduled
            ? DateTimeOffset.UtcNow.AddMinutes(request.ScheduleIntervalMinutes!.Value)
            : null;
        agent.ActionType = Enum.Parse<AutomationActionType>(request.ActionType, true);
        agent.VenueId = request.VenueId;
        agent.InventoryItemId = request.InventoryItemId;
        agent.QuantityDelta = request.QuantityDelta;
        agent.Notes = NormalizeOptionalText(request.Notes, 500);
        agent.TaskTitle = request.TaskTitle.Trim();
        agent.TaskDescription = request.TaskDescription.Trim();
        agent.UpdatedAt = DateTimeOffset.UtcNow;

        _db.AutomationAgentRecipients.RemoveRange(agent.Recipients);
        agent.Recipients.Clear();
        foreach (var recipientId in NormalizeRecipients(request.RecipientUserIds, userId))
            agent.Recipients.Add(new AutomationAgentRecipient
            {
                Id = Guid.NewGuid(),
                TenantId = agent.TenantId,
                AutomationAgentId = agent.Id,
                UserAccountId = recipientId
            });

        var principal = await _db.AutomationAgentPrincipals
            .FirstOrDefaultAsync(item => item.AutomationAgentId == agent.Id, ct);
        if (principal is null)
            return new AutomationOperationResult(false, "The automation service principal is missing.");
        principal.AgentType = agent.ActionType.ToString();
        principal.VenueId = agent.VenueId;
        await _db.SaveChangesAsync(ct);
        return new AutomationOperationResult(true, Id: agent.Id);
    }

    public async Task<AutomationOperationResult> SetEnabledAsync(
        Guid id, Guid userId, bool isEnabled, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (agent is null)
            return new AutomationOperationResult(false, "Automation not found.");
        if (!IsWithinVenueScope(agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This automation is outside your venue scope.");
        var principal = await _db.AutomationAgentPrincipals
            .FirstOrDefaultAsync(item => item.AutomationAgentId == agent.Id, ct);
        if (principal is null)
            return new AutomationOperationResult(false, "The automation service principal is missing.");
        agent.IsEnabled = isEnabled;
        principal.IsEnabled = isEnabled;
        agent.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return new AutomationOperationResult(true);
    }

    public async Task<IReadOnlyList<AutomationAgentControlDto>> ListAgentControlsAsync(CancellationToken ct)
    {
        return await _db.TenantAgentControls.AsNoTracking()
            .OrderBy(control => control.AgentType)
            .ThenBy(control => control.VenueId)
            .Select(control => new AutomationAgentControlDto(
                control.Id, control.VenueId, control.AgentType, control.IsEnabled, control.DryRun,
                control.MaxRunsPerHour, control.UpdatedByUserId, control.UpdatedAt))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<ErpIssueDto>> ListOpenIssuesAsync(
        Guid userId, string? riskLevel, Guid? venueId, CancellationToken ct)
    {
        var venueScope = await GetVenueScopeAsync(userId, ct);
        var issues = _db.ErpIssues.AsNoTracking().Where(issue => issue.Status == "open");
        if (!string.IsNullOrWhiteSpace(riskLevel))
            issues = issues.Where(issue => issue.RiskLevel == riskLevel);
        if (venueId is Guid selectedVenueId)
            issues = issues.Where(issue => issue.VenueId == selectedVenueId);
        if (venueScope.IsRestricted)
        {
            var allowedVenueIds = venueScope.VenueIds.ToArray();
            issues = issues.Where(issue => issue.VenueId == null
                || (issue.VenueId.HasValue && allowedVenueIds.Contains(issue.VenueId.Value)));
        }

        return await issues
            .OrderByDescending(issue => issue.DetectedAt)
            .Take(250)
            .Select(issue => new ErpIssueDto(
                issue.Id, issue.VenueId, issue.IssueType, issue.TargetType, issue.TargetId,
                issue.RiskLevel, issue.EvidenceJson, issue.Explanation, issue.SuggestedNextStep,
                issue.Status, issue.ProposalId, issue.DetectedAt))
            .ToListAsync(ct);
    }

    public async Task<AutomationOperationResult> SetAgentControlAsync(
        Guid userId, SetAutomationAgentControlRequest request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        var owner = await _db.UserAccounts.AsNoTracking()
            .AnyAsync(user => user.Id == userId && user.IsActive && user.Role == UserRole.Owner, ct);
        if (!owner)
            return new(false, "Only an active tenant owner can change agent controls.");
        var agentType = request.AgentType?.Trim();
        if (string.IsNullOrWhiteSpace(agentType) || agentType.Length > 100)
            return new(false, "Agent type must contain 1 to 100 characters.");
        if (request.MaxRunsPerHour is < 1 or > 10000)
            return new(false, "The hourly run limit must be between 1 and 10000.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return new(false, "The selected venue is not available in this tenant.");

        var control = await _db.TenantAgentControls
            .FirstOrDefaultAsync(item => item.VenueId == request.VenueId && item.AgentType == agentType, ct);
        var now = DateTimeOffset.UtcNow;
        if (control is null)
        {
            control = new TenantAgentControl
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                VenueId = request.VenueId,
                AgentType = agentType,
                UpdatedByUserId = userId,
                UpdatedAt = now
            };
            _db.TenantAgentControls.Add(control);
        }
        control.IsEnabled = request.IsEnabled;
        control.DryRun = request.DryRun;
        control.MaxRunsPerHour = request.MaxRunsPerHour;
        control.UpdatedByUserId = userId;
        control.UpdatedAt = now;
        await _db.SaveChangesAsync(ct);
        return new(true, Id: control.Id);
    }

    public async Task<IReadOnlyList<TenantActionApprovalPolicyDto>> ListApprovalPoliciesAsync(
        Guid userId, CancellationToken ct)
    {
        var venueScope = await GetVenueScopeAsync(userId, ct);
        var policies = await _db.TenantActionApprovalPolicies.AsNoTracking()
            .OrderBy(policy => policy.ActionType)
            .ThenBy(policy => policy.VenueId)
            .ToListAsync(ct);
        policies = policies.Where(policy =>
            IsWithinVenueScope(policy.VenueId, venueScope)).ToList();
        return policies.Select(policy => new TenantActionApprovalPolicyDto(
            policy.Id,
            policy.VenueId,
            policy.ActionType,
            policy.CurrencyCode,
            policy.ThresholdAmount,
            ReadApprovalRoles(policy.ApproverRolesJson),
            policy.RequireMakerChecker,
            policy.IsActive,
            policy.UpdatedByUserId,
            policy.UpdatedAt)).ToArray();
    }

    public async Task<AutomationOperationResult> SetApprovalPolicyAsync(
        Guid userId, SetTenantActionApprovalPolicyRequest request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        var owner = await _db.UserAccounts.AsNoTracking()
            .AnyAsync(user => user.Id == userId && user.IsActive && user.Role == UserRole.Owner, ct);
        if (!owner)
            return new(false, "Only an active tenant owner can change approval policies.");

        var actionType = request.ActionType?.Trim();
        var currencyCode = request.CurrencyCode?.Trim().ToUpperInvariant();
        if (string.IsNullOrWhiteSpace(actionType) || actionType.Length > 100)
            return new(false, "Action type must contain 1 to 100 characters.");
        if (string.IsNullOrWhiteSpace(currencyCode) || currencyCode.Length is < 3 or > 12)
            return new(false, "Choose a valid currency code.");
        if (request.ThresholdAmount < 0)
            return new(false, "Approval thresholds cannot be negative.");
        var roles = (request.ApproverRoles ?? Array.Empty<string>())
            .Where(role => !string.IsNullOrWhiteSpace(role))
            .Select(role => role.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(20)
            .ToArray();
        if (roles.Length == 0)
            return new(false, "At least one approver role is required.");

        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return new(false, "The selected venue is not available in this tenant.");

        var policy = await _db.TenantActionApprovalPolicies.FirstOrDefaultAsync(item =>
            item.VenueId == request.VenueId
            && item.ActionType == actionType
            && item.CurrencyCode == currencyCode, ct);
        var now = DateTimeOffset.UtcNow;
        if (policy is null)
        {
            policy = new TenantActionApprovalPolicy
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                VenueId = request.VenueId,
                ActionType = actionType,
                CurrencyCode = currencyCode,
                CreatedAt = now,
                UpdatedByUserId = userId
            };
            _db.TenantActionApprovalPolicies.Add(policy);
        }
        policy.ThresholdAmount = decimal.Round(request.ThresholdAmount, 2, MidpointRounding.AwayFromZero);
        policy.ApproverRolesJson = JsonSerializer.Serialize(roles);
        policy.RequireMakerChecker = request.RequireMakerChecker;
        policy.IsActive = request.IsActive;
        policy.UpdatedByUserId = userId;
        policy.UpdatedAt = now;
        await _db.SaveChangesAsync(ct);
        return new(true, Id: policy.Id);
    }

    public async Task<AutomationOperationResult> RunDetectionSweepAsync(
        Guid principalId,
        Guid? venueId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new(false, "No tenant resolved for this request.");
        var principal = await _db.AutomationAgentPrincipals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == principalId && item.IsEnabled, ct);
        if (principal is null)
            return new(false, "The agent principal is missing or disabled.");
        if (venueId is Guid requestedVenue &&
            !await _db.Venues.AnyAsync(venue => venue.Id == requestedVenue, ct))
            return new(false, "The detection venue is outside this tenant.");

        var detected = 0;
        var now = DateOnly.FromDateTime(DateTime.UtcNow);
        var duplicateInvoices = await _db.ApInvoices.AsNoTracking()
            .Where(invoice => !string.IsNullOrEmpty(invoice.InvoiceNumber))
            .Where(invoice => venueId == null || invoice.VenueId == venueId)
            .GroupBy(invoice => new { invoice.SupplierId, invoice.InvoiceNumber })
            .Where(group => group.Count() > 1)
            .Select(group => new { InvoiceNumber = group.Key.InvoiceNumber!, SupplierId = group.Key.SupplierId, Count = group.Count() })
            .Take(100)
            .ToListAsync(ct);
        foreach (var duplicate in duplicateInvoices)
        {
            var evidence = JsonSerializer.Serialize(new
            {
                duplicate.SupplierId,
                duplicate.InvoiceNumber,
                invoiceCount = duplicate.Count
            });
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(), TenantId = principal.TenantId, VenueId = venueId,
                IssueType = "DuplicateInvoice", TargetType = "Supplier",
                TargetId = duplicate.SupplierId, RiskLevel = duplicate.Count > 2 ? "High" : "Medium",
                EvidenceJson = evidence,
                Explanation = $"Supplier {duplicate.SupplierId} has {duplicate.Count} invoices numbered {duplicate.InvoiceNumber}.",
                SuggestedNextStep = "Review supplier invoices for duplicates before approval.",
                RulesVersion = RulesVersion, Status = "open",
                DetectedAt = DateTimeOffset.UtcNow
            });
            detected++;
        }

        var unresolvedMatches = await _db.ApInvoiceMatchExceptions.AsNoTracking()
            .Where(exception => exception.Status != "Resolved")
            .Take(100)
            .ToListAsync(ct);
        foreach (var exception in unresolvedMatches)
        {
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(), TenantId = principal.TenantId, VenueId = venueId,
                IssueType = "ThreeWayMatchException", TargetType = "ApInvoiceMatchException",
                TargetId = exception.Id, RiskLevel = "High",
                EvidenceJson = JsonSerializer.Serialize(new
                {
                    exception.Id,
                    exception.InvoiceId,
                    exception.ExceptionType,
                    exception.Details,
                    exception.Status
                }),
                Explanation = "Invoice, receipt, or purchase-order quantities and prices do not match.",
                SuggestedNextStep = "Resolve the three-way-match exception before payment.",
                RulesVersion = RulesVersion, Status = "open",
                DetectedAt = DateTimeOffset.UtcNow
            });
            detected++;
        }

        var lowStock = await _db.InventoryItems.AsNoTracking()
            .Where(item => item.CurrentQuantity <= item.ReorderThreshold)
            .Where(item => venueId == null || item.VenueId == venueId)
            .Take(100)
            .ToListAsync(ct);
        foreach (var item in lowStock)
        {
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(), TenantId = principal.TenantId, VenueId = item.VenueId,
                IssueType = "StockReorderRisk", TargetType = "InventoryItem",
                TargetId = item.Id, RiskLevel = item.CurrentQuantity <= 0 ? "High" : "Medium",
                EvidenceJson = JsonSerializer.Serialize(new
                {
                    item.CurrentQuantity,
                    item.ReorderThreshold
                }),
                Explanation = $"Current quantity {item.CurrentQuantity} is at or below reorder threshold {item.ReorderThreshold}.",
                SuggestedNextStep = "Prepare a supplier requisition or reorder proposal.",
                RulesVersion = RulesVersion, Status = "open",
                DetectedAt = DateTimeOffset.UtcNow
            });
            detected++;
        }

        var expiringLots = await _db.InventoryLots.AsNoTracking()
            .Where(lot => lot.RemainingQuantity > 0
                && lot.ExpiresAt != null
                && lot.ExpiresAt <= now.AddDays(30))
            .Take(100)
            .ToListAsync(ct);
        foreach (var lot in expiringLots)
        {
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(), TenantId = principal.TenantId,
                IssueType = "StockExpiryRisk", TargetType = "InventoryLot",
                TargetId = lot.Id, RiskLevel = "High",
                EvidenceJson = JsonSerializer.Serialize(new
                {
                    lot.LotCode,
                    lot.ExpiresAt,
                    lot.RemainingQuantity
                }),
                Explanation = $"Lot {lot.LotCode} expires soon or has already expired.",
                SuggestedNextStep = "Use, relocate, or approve write-off of the expiring stock.",
                RulesVersion = RulesVersion, Status = "open",
                DetectedAt = DateTimeOffset.UtcNow
            });
            detected++;
        }

        var payrollAnomalies = await _db.PayrollLineItems.AsNoTracking()
            .Where(line => (line.NetPay ?? 0m) < 0m
                || line.OpenEntryCount > 0
                || line.UnapprovedEntryCount > 0)
            .Take(100)
            .ToListAsync(ct);
        foreach (var line in payrollAnomalies)
        {
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(), TenantId = principal.TenantId, VenueId = venueId,
                IssueType = "PayrollAnomaly", TargetType = "PayrollLineItem",
                TargetId = line.Id, RiskLevel = "Critical",
                EvidenceJson = JsonSerializer.Serialize(new
                {
                    line.StaffMemberId,
                    line.NetPay,
                    line.OpenEntryCount,
                    line.UnapprovedEntryCount
                }),
                Explanation = "Payroll contains negative net pay or unresolved time entries.",
                SuggestedNextStep = "Resolve time entries and recalculate the payroll run before approval.",
                RulesVersion = RulesVersion, Status = "open",
                DetectedAt = DateTimeOffset.UtcNow
            });
            detected++;
        }

        await _db.SaveChangesAsync(ct);
        return new(true, Id: principalId);
    }

    public async Task<AutomationOperationResult> CreateIssueAsync(
        Guid? preparedByAgentPrincipalId,
        CreateErpIssueRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (preparedByAgentPrincipalId is not Guid principalId)
            return new(false, "Issues must be prepared by an enabled agent principal.");
        var principal = await _db.AutomationAgentPrincipals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == principalId && item.IsEnabled, ct);
        if (principal is null)
            return new(false, "The agent principal is missing or disabled.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return new(false, "The issue venue is outside this tenant.");
        if (request.RiskLevel is not ("Low" or "Medium" or "High" or "Critical"))
            return new(false, "Choose a supported issue risk level.");
        if (string.IsNullOrWhiteSpace(request.IssueType) ||
            string.IsNullOrWhiteSpace(request.TargetType) ||
            string.IsNullOrWhiteSpace(request.Explanation) ||
            string.IsNullOrWhiteSpace(request.SuggestedNextStep))
            return new(false, "Issue type, target, explanation, and next step are required.");
        JsonDocument.Parse(request.EvidenceJson);
        var now = DateTimeOffset.UtcNow;
        var issue = new ErpIssue
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            IssueType = request.IssueType,
            TargetType = request.TargetType,
            TargetId = request.TargetId,
            RiskLevel = request.RiskLevel,
            EvidenceJson = request.EvidenceJson,
            Explanation = request.Explanation,
            SuggestedNextStep = request.SuggestedNextStep,
            RulesVersion = RulesVersion,
            Status = "open",
            ProposalId = request.ProposalId,
            DetectedAt = now
        };
        _db.ErpIssues.Add(issue);
        await _db.SaveChangesAsync(ct);
        return new(true, Id: issue.Id);
    }

    public async Task<AutomationOperationResult> CreateProposalAsync(
        Guid actorUserId,
        CreateErpProposalRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty)
            return new(false, "A proposal idempotency key is required.");
        if (await _db.AutomationAgentPrincipals.AsNoTracking()
            .AnyAsync(principal => principal.Id == actorUserId, ct))
            return new(false, "Agent principals cannot approve or execute consequential actions.");

        var existing = await _db.ErpProposals.AsNoTracking()
            .FirstOrDefaultAsync(proposal => proposal.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return new(true, Id: existing.Id);

        if (!ConsequentialActionTypes.Contains(request.ProposalType, StringComparer.OrdinalIgnoreCase))
            return new(false, "Unsupported consequential proposal type.");
        if (string.IsNullOrWhiteSpace(request.TargetType) ||
            string.IsNullOrWhiteSpace(request.ProposedChangeJson) ||
            string.IsNullOrWhiteSpace(request.Explanation))
            return new(false, "Proposal target, proposed change, and explanation are required.");
        if (request.RiskLevel is not ("Low" or "Medium" or "High" or "Critical"))
            return new(false, "Choose a supported proposal risk level.");
        if (request.ExpiryMinutes is < 5 or > 10080)
            return new(false, "Proposal expiry must be between 5 minutes and 7 days.");
        if (request.VenueId is Guid venueId &&
            !await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return new(false, "The selected venue is outside this tenant.");

        JsonDocument.Parse(request.ProposedChangeJson);
        JsonDocument.Parse(request.EvidenceJson);
        JsonDocument.Parse(request.ExpectedImpactJson);
        var human = await _db.UserAccounts.AsNoTracking()
            .AnyAsync(account => account.Id == actorUserId && account.IsActive, ct);
        if (!human)
            return new(false, "A proposal must be prepared by an active human user.");

        var now = DateTimeOffset.UtcNow;
        var proposal = new ErpProposal
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            ProposalType = request.ProposalType,
            TargetType = request.TargetType,
            TargetId = request.TargetId,
            ProposedChangeJson = request.ProposedChangeJson,
            EvidenceJson = request.EvidenceJson,
            ExplanationJson = JsonSerializer.Serialize(new
            {
                explanation = request.Explanation,
                rulesVersion = RulesVersion
            }),
            Confidence = request.Confidence,
            ExpectedImpactJson = request.ExpectedImpactJson,
            RiskLevel = request.RiskLevel,
            PreparedByUserId = actorUserId,
            Status = ErpProposalStatus.PendingApproval,
            ExpiresAt = now.AddMinutes(request.ExpiryMinutes),
            IdempotencyKey = request.IdempotencyKey,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.ErpProposals.Add(proposal);
        await _db.SaveChangesAsync(ct);
        return new(true, Id: proposal.Id);
    }

    public async Task<AutomationOperationResult> RejectProposalAsync(
        Guid proposalId,
        Guid approverUserId,
        string comment,
        CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var proposal = await _db.ErpProposals
            .FromSqlInterpolated($"SELECT * FROM erp_proposals WHERE id = {proposalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (proposal is null)
            return new(false, "Proposal not found.");
        if (proposal.Status != ErpProposalStatus.PendingApproval)
            return new(false, "The proposal is no longer awaiting approval.");
        if (proposal.PreparedByUserId == approverUserId)
            return new(false, "The preparer cannot reject their own proposal.");
        if (string.IsNullOrWhiteSpace(comment) || comment.Trim().Length > 500)
            return new(false, "A rejection reason of 1 to 500 characters is required.");
        if (!await _db.UserAccounts.AsNoTracking()
            .AnyAsync(account => account.Id == approverUserId && account.IsActive, ct))
            return new(false, "The rejecting user must be active.");
        if (!IsWithinVenueScope(proposal.VenueId, await GetVenueScopeAsync(approverUserId, ct)))
            return new(false, "The proposal is outside the rejecting user's venue scope.");

        _db.ErpProposalApprovals.Add(new ErpProposalApproval
        {
            Id = Guid.NewGuid(),
            TenantId = proposal.TenantId,
            ProposalId = proposal.Id,
            ApproverUserId = approverUserId,
            Decision = "rejected",
            Comment = comment.Trim(),
            DecidedAt = DateTimeOffset.UtcNow
        });
        proposal.Status = ErpProposalStatus.Rejected;
        proposal.FailureReason = comment.Trim();
        proposal.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new(true, Id: proposal.Id);
    }

    public async Task<AutomationOperationResult> ApproveProposalAsync(
        Guid proposalId,
        Guid approverUserId,
        string comment,
        CancellationToken ct)
    {
        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var proposal = await _db.ErpProposals
            .FromSqlInterpolated($"SELECT * FROM erp_proposals WHERE id = {proposalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (proposal is null)
            return new(false, "Proposal not found.");
        if (proposal.Status != ErpProposalStatus.PendingApproval)
            return new(false, "The proposal is no longer awaiting approval.");
        if (proposal.PreparedByUserId == approverUserId)
            return new(false, "The preparer cannot approve their own proposal.");
        if (proposal.ExpiresAt is DateTimeOffset expiry && expiry <= DateTimeOffset.UtcNow)
        {
            proposal.Status = ErpProposalStatus.Expired;
            proposal.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
            if (transaction is not null)
                await transaction.CommitAsync(ct);
            return new(false, "The proposal has expired.");
        }
        if (string.IsNullOrWhiteSpace(comment) || comment.Trim().Length > 500)
            return new(false, "An approval comment of 1 to 500 characters is required.");
        var approver = await _db.UserAccounts.AsNoTracking()
            .Include(account => account.JobRoleAssignments)
            .FirstOrDefaultAsync(account => account.Id == approverUserId && account.IsActive, ct);
        if (approver is null)
            return new(false, "The approver must be an active human user.");
        if (!IsWithinVenueScope(proposal.VenueId, await GetVenueScopeAsync(approverUserId, ct)))
            return new(false, "The proposal is outside the approver's venue scope.");

        _db.ErpProposalApprovals.Add(new ErpProposalApproval
        {
            Id = Guid.NewGuid(),
            TenantId = proposal.TenantId,
            ProposalId = proposal.Id,
            ApproverUserId = approverUserId,
            Decision = "approved",
            Comment = comment.Trim(),
            DecidedAt = DateTimeOffset.UtcNow
        });
        proposal.Status = ErpProposalStatus.Approved;
        proposal.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new(true, Id: proposal.Id);
    }

    public async Task<AutomationOperationResult> ExecuteApprovedProposalAsync(
        Guid proposalId,
        Guid executorUserId,
        ExecuteErpProposalRequest request,
        CancellationToken ct)
    {
        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var proposal = await _db.ErpProposals
            .FromSqlInterpolated($"SELECT * FROM erp_proposals WHERE id = {proposalId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (proposal is null)
            return new(false, "Proposal not found.");
        if (proposal.Status != ErpProposalStatus.Approved)
            return new(false, "Only an approved proposal can be executed.");
        var gate = await ValidateHumanApprovalGateAsync(
            proposal.Id, executorUserId, proposal.ProposalType, proposal.VenueId, null, null, ct);
        if (!gate.Success)
            return gate;
        if (string.IsNullOrWhiteSpace(request.SourceDocumentType) ||
            request.SourceDocumentId == Guid.Empty)
            return new(false, "Source document type and ID are required.");
        if (string.IsNullOrWhiteSpace(request.ExecutionResultJson))
            return new(false, "Execution result evidence is required.");
        JsonDocument.Parse(request.ExecutionResultJson);

        proposal.Status = ErpProposalStatus.Executed;
        proposal.ExecutedAt = DateTimeOffset.UtcNow;
        proposal.ExecutionResultJson = request.ExecutionResultJson;
        proposal.UpdatedAt = DateTimeOffset.UtcNow;
        _db.ErpProposalExecutionLinks.Add(new ErpProposalExecutionLink
        {
            Id = Guid.NewGuid(),
            TenantId = proposal.TenantId,
            ProposalId = proposal.Id,
            SourceDocumentType = request.SourceDocumentType,
            SourceDocumentId = request.SourceDocumentId,
            JournalEntryId = request.JournalEntryId,
            PaymentId = request.PaymentId,
            CreatedAt = DateTimeOffset.UtcNow
        });
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new(true, Id: proposal.Id);
    }

    public async Task<AutomationOperationResult> ValidateHumanApprovalGateAsync(
        Guid actionProposalId,
        Guid executorUserId,
        string actionType,
        Guid? venueId,
        decimal? amount,
        string? currencyCode,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (await _db.AutomationAgentPrincipals.AsNoTracking()
            .AnyAsync(principal => principal.Id == executorUserId, ct))
            return new(false, "An agent principal cannot execute consequential actions directly; a human user is required.");
        var executor = await _db.UserAccounts.AsNoTracking()
            .Include(account => account.JobRoleAssignments)
            .FirstOrDefaultAsync(account => account.Id == executorUserId && account.IsActive, ct);
        if (executor is null)
            return new(false, "An active human user is required to execute consequential actions.");

        var proposal = await _db.ErpProposals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == actionProposalId, ct);
        if (proposal is null)
            return new(false, "A valid proposal is required for this consequential action.");
        if (proposal.Status != ErpProposalStatus.Approved)
            return new(false, "The proposal must be approved before the consequential action is executed.");
        if (proposal.ProposalType != actionType)
            return new(false, "The proposal type does not match the consequential action.");
        if (proposal.VenueId != venueId)
            return new(false, "The proposal is outside the requested venue scope.");
        if (proposal.ExpiresAt is DateTimeOffset expiresAt && expiresAt <= DateTimeOffset.UtcNow)
            return new(false, "The proposal approval has expired.");
        if (proposal.PreparedByUserId == executorUserId)
            return new(false, "The preparer cannot execute their own proposal.");
        if (proposal.PreparedByAgentPrincipalId is Guid agentPrincipalId &&
            await _db.AutomationAgentPrincipals.AsNoTracking()
                .AnyAsync(principal => principal.Id == agentPrincipalId && !principal.IsEnabled, ct))
            return new(false, "The proposal's agent principal is disabled.");

        var approval = await _db.ErpProposalApprovals.AsNoTracking()
            .FirstOrDefaultAsync(item =>
                item.ProposalId == proposal.Id && item.Decision == "approved", ct);
        if (approval is null)
            return new(false, "The proposal has no valid approval record.");
        if (approval.ApproverUserId == executorUserId)
            return new(false, "The approver cannot execute the same consequential action.");
        if (approval.ApproverUserId == proposal.PreparedByUserId)
            return new(false, "The preparer cannot also approve the proposal.");

        var normalizedCurrency = string.IsNullOrWhiteSpace(currencyCode)
            ? "USD"
            : currencyCode.Trim().ToUpperInvariant();
        var policy = await _db.TenantActionApprovalPolicies.AsNoTracking()
            .Where(item => item.IsActive
                && item.ActionType == actionType
                && item.CurrencyCode == normalizedCurrency
                && (item.VenueId == venueId || item.VenueId == null))
            .OrderByDescending(item => item.VenueId.HasValue)
            .FirstOrDefaultAsync(ct);
        if (policy is not null)
        {
            if (amount is decimal actionAmount
                && actionAmount >= policy.ThresholdAmount)
            {
                var allowedRoles = ReadApprovalRoles(policy.ApproverRolesJson);
                var approver = await _db.UserAccounts.AsNoTracking()
                    .Include(account => account.JobRoleAssignments)
                    .FirstOrDefaultAsync(account => account.Id == approval.ApproverUserId, ct);
                if (approver is null)
                    return new(false, "The approval record does not reference an active approver.");
                var roles = approver.JobRoleAssignments
                    .Select(assignment => assignment.JobRole)
                    .Append(approver.Role.ToString())
                    .ToArray();
                if (!allowedRoles.Any(allowed =>
                    roles.Contains(allowed, StringComparer.OrdinalIgnoreCase)))
                    return new(false, "The approver role is not authorized for this action threshold.");
            }
        }

        if (!IsWithinVenueScope(proposal.VenueId, await GetVenueScopeAsync(executorUserId, ct)))
            return new(false, "The proposal is outside the executor's venue scope.");
        return new(true, Id: proposal.Id);
    }

    private static IReadOnlyCollection<string> ReadApprovalRoles(string json)
    {
        try
        {
            return JsonSerializer.Deserialize<string[]>(json) ?? ["Owner", "Manager"];
        }
        catch
        {
            return ["Owner", "Manager"];
        }
    }

    public async Task<AutomationOperationResult> DeleteAgentAsync(Guid id, Guid userId, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (agent is null)
            return new AutomationOperationResult(false, "Automation not found.");
        if (!IsWithinVenueScope(agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This automation is outside your venue scope.");
        var principal = await _db.AutomationAgentPrincipals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.AutomationAgentId == agent.Id, ct);
        if (principal is not null &&
            (await _db.AutomationAgentRunLogs.AnyAsync(log => log.PrincipalId == principal.Id, ct)
             || await _db.ErpProposals.AnyAsync(proposal =>
                 proposal.PreparedByAgentPrincipalId == principal.Id, ct)))
            return new AutomationOperationResult(
                false, "Automation with immutable run or proposal history cannot be deleted; disable it instead.");
        _db.AutomationAgents.Remove(agent);
        await _db.SaveChangesAsync(ct);
        return new AutomationOperationResult(true);
    }

    public async Task<AutomationOperationResult> RunAgentAsync(Guid id, Guid userId, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents
            .Include(item => item.Recipients)
            .FirstOrDefaultAsync(item => item.Id == id && item.IsEnabled, ct);
        if (agent is null)
            return new AutomationOperationResult(false, "Enabled automation not found.");
        if (!IsWithinVenueScope(agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This automation is outside your venue scope.");

        var run = NewRun(agent, "Manual", userId);
        try
        {
            await ExecuteRunAsync(agent, run, null, ct);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            // ExecuteRunAsync persists failed runs before rethrowing. Keep manual
            // runs on the normal operation-result path so callers receive the
            // failure details instead of an opaque HTTP 500.
            if (run.Status != "Failed")
            {
                run.Status = "Failed";
                run.Error = exception.Message;
                run.CompletedAt = DateTimeOffset.UtcNow;
                _db.AutomationRuns.Add(run);
                try
                {
                    await _db.SaveChangesAsync(CancellationToken.None);
                }
                catch (Exception persistenceException) when (persistenceException is not OperationCanceledException)
                {
                    return new AutomationOperationResult(false,
                        $"The automation failed and its run record could not be saved: {persistenceException.Message}", run.Id);
                }
            }
            return new AutomationOperationResult(false, exception.Message, run.Id);
        }
        if (run.Status == "Failed")
            return new AutomationOperationResult(false, run.Error ?? "The automation run failed.", run.Id);
        return new AutomationOperationResult(true, Id: run.Id);
    }

    public async Task<IReadOnlyList<AutomationRunDto>> ListRunsAsync(Guid agentId, Guid userId, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == agentId, ct);
        if (agent is null || !IsWithinVenueScope(
                agent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return [];

        return await _db.AutomationRuns.AsNoTracking()
            .Where(run => run.AutomationAgentId == agentId)
            .Join(_db.AutomationAgents,
                run => run.AutomationAgentId,
                agent => agent.Id,
                (run, agent) => new AutomationRunDto(
                    run.Id, agent.Id, agent.Name, run.TriggerSource, run.Status,
                    run.DecisionReason, run.Summary, run.Error, run.StartedAt, run.CompletedAt))
            .OrderByDescending(run => run.StartedAt)
            .Take(50)
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<AutomationTaskDto>> ListTasksAsync(Guid userId, CancellationToken ct)
    {
        var venueScope = await GetVenueScopeAsync(userId, ct);
        var tasks = await _db.AutomationTasks.AsNoTracking()
            .Where(task => task.Status == AutomationTaskStatus.AwaitingApproval
                || _db.AutomationTaskAssignees.Any(assignee =>
                    assignee.AutomationTaskId == task.Id && assignee.UserAccountId == userId))
            .Join(_db.AutomationAgents,
                task => task.AutomationAgentId,
                agent => agent.Id,
                (task, agent) => new
                {
                    Task = task,
                    Agent = agent,
                    IsAssignedToCaller = _db.AutomationTaskAssignees.Any(assignee =>
                        assignee.AutomationTaskId == task.Id && assignee.UserAccountId == userId)
                })
            .OrderByDescending(item => item.Task.CreatedAt)
            .Take(250)
            .ToListAsync(ct);

        var visibleTasks = new List<(AutomationTask Task, AutomationAgent Agent, bool IsAssignedToCaller)>();
        foreach (var item in tasks)
        {
            var canApprove = item.Task.Status == AutomationTaskStatus.AwaitingApproval
                && await HasActionPermissionAsync(
                    userId, PermissionForTask(item.Task.TaskType), ct);
            if (IsWithinVenueScope(item.Agent.VenueId, venueScope)
                && (item.IsAssignedToCaller || canApprove))
                visibleTasks.Add((item.Task, item.Agent, item.IsAssignedToCaller));
        }

        var visibleTaskIds = visibleTasks.Select(item => item.Task.Id).ToArray();
        var callerFeedback = visibleTaskIds.Length == 0
            ? new Dictionary<Guid, AutomationTaskFeedback>()
            : await _db.AutomationTaskFeedback.AsNoTracking()
                .Where(feedback => visibleTaskIds.Contains(feedback.AutomationTaskId)
                    && feedback.UserAccountId == userId)
                .ToDictionaryAsync(feedback => feedback.AutomationTaskId, ct);
        var visibleProposalIds = visibleTasks
            .Select(item => item.Task.ErpProposalId)
            .Where(id => id.HasValue)
            .Select(id => id!.Value)
            .Distinct()
            .ToArray();
        var proposals = visibleProposalIds.Length == 0
            ? new Dictionary<Guid, ErpProposal>()
            : await _db.ErpProposals.AsNoTracking()
                .Where(proposal => visibleProposalIds.Contains(proposal.Id))
                .ToDictionaryAsync(proposal => proposal.Id, ct);

        var results = new List<AutomationTaskDto>();
        foreach (var item in visibleTasks)
        {
            callerFeedback.TryGetValue(item.Task.Id, out var feedback);
            ErpProposal? proposal = item.Task.ErpProposalId is Guid proposalId
                && proposals.TryGetValue(proposalId, out var foundProposal)
                ? foundProposal
                : null;

            results.Add(new AutomationTaskDto(
                item.Task.Id,
                item.Task.AutomationAgentId,
                item.Agent.Name,
                item.Task.TaskType.ToString(),
                item.Task.Status.ToString(),
                item.Task.Title,
                item.Task.Description,
                item.Task.DecisionReason,
                item.Task.DataJson,
                item.IsAssignedToCaller,
                item.Task.CreatedAt,
                feedback?.Category.ToString(),
                feedback?.Notes,
                proposal?.Id,
                proposal?.RiskLevel,
                proposal?.EvidenceJson,
                proposal?.ExplanationJson,
                proposal?.ExpectedImpactJson,
                proposal?.ExpiresAt));
        }

        return results;
    }

    public async Task<IReadOnlyList<AutomationImprovementSuggestionDto>> ListImprovementSuggestionsAsync(
        CancellationToken ct)
    {
        var since = DateTimeOffset.UtcNow.AddDays(-90);
        var patterns = await _db.AutomationTaskFeedback.AsNoTracking()
            .Where(feedback => feedback.UpdatedAt >= since
                && feedback.Category != AutomationFeedbackCategory.Helpful
                && feedback.Category != AutomationFeedbackCategory.Other)
            .Join(_db.AutomationTasks,
                feedback => feedback.AutomationTaskId,
                task => task.Id,
                (feedback, task) => new
                {
                    task.AutomationAgentId,
                    feedback.Category,
                    task.Id
                })
            .GroupBy(item => new { item.AutomationAgentId, item.Category })
            .Select(group => new
            {
                group.Key.AutomationAgentId,
                group.Key.Category,
                FeedbackCount = group.Select(item => item.Id).Distinct().Count()
            })
            .Where(pattern => pattern.FeedbackCount >= 3)
            .OrderByDescending(pattern => pattern.FeedbackCount)
            .Take(20)
            .ToListAsync(ct);

        if (patterns.Count == 0)
            return [];

        var agentIds = patterns.Select(pattern => pattern.AutomationAgentId).Distinct().ToArray();
        var agentNames = await _db.AutomationAgents.AsNoTracking()
            .Where(agent => agentIds.Contains(agent.Id))
            .ToDictionaryAsync(agent => agent.Id, agent => agent.Name, ct);

        return patterns
            .Where(pattern => agentNames.ContainsKey(pattern.AutomationAgentId))
            .Select(pattern => new AutomationImprovementSuggestionDto(
                pattern.AutomationAgentId,
                agentNames[pattern.AutomationAgentId],
                pattern.Category.ToString(),
                pattern.FeedbackCount,
                SuggestionForFeedback(pattern.Category)))
            .ToArray();
    }

    public async Task<AutomationOperationResult> SubmitTaskFeedbackAsync(
        Guid taskId, Guid userId, AutomationTaskFeedbackRequest request, CancellationToken ct)
    {
        if (!Enum.TryParse<AutomationFeedbackCategory>(request.Category, true, out var category)
            || !Enum.IsDefined(category))
            return new AutomationOperationResult(false, "Choose a supported feedback category.");
        if (request.Notes?.Trim().Length > 500)
            return new AutomationOperationResult(false, "Feedback notes cannot exceed 500 characters.");

        var task = await _db.AutomationTasks
            .Include(item => item.Assignees)
            .FirstOrDefaultAsync(item => item.Id == taskId, ct);
        if (task is null)
            return new AutomationOperationResult(false, "Automation task not found.");
        var taskAgent = await _db.AutomationAgents.AsNoTracking()
            .FirstOrDefaultAsync(agent => agent.Id == task.AutomationAgentId, ct);
        if (taskAgent is null || !IsWithinVenueScope(
                taskAgent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This task is outside your venue scope.");

        var isAssigned = task.Assignees.Any(assignee => assignee.UserAccountId == userId);
        var canApprove = task.Status == AutomationTaskStatus.AwaitingApproval
            && await HasActionPermissionAsync(userId, PermissionForTask(task.TaskType), ct);
        if (!isAssigned && !canApprove)
            return new AutomationOperationResult(false, "You are not allowed to provide feedback on this task.");

        if (_tenantContext.TenantId is not Guid tenantId)
            return new AutomationOperationResult(false, "No tenant resolved for this request.");
        if (!await _db.UserAccounts.AnyAsync(
                user => user.Id == userId && user.TenantId == tenantId && user.IsActive, ct))
            return new AutomationOperationResult(false, "Your account must be active in this tenant to submit feedback.");

        var now = DateTimeOffset.UtcNow;
        var notes = NormalizeOptionalText(request.Notes, 500);
        await _db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO automation_task_feedback
                (id, tenant_id, automation_task_id, user_account_id, category, notes, created_at, updated_at)
            VALUES
                ({Guid.NewGuid()}, {tenantId}, {task.Id}, {userId}, {category.ToString()}, {notes}, {now}, {now})
            ON CONFLICT (automation_task_id, user_account_id)
            DO UPDATE SET
                category = EXCLUDED.category,
                notes = EXCLUDED.notes,
                updated_at = EXCLUDED.updated_at
            """, ct);
        return new AutomationOperationResult(true);
    }

    public async Task<AutomationOperationResult> CompleteTaskAsync(Guid taskId, Guid userId, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var task = await _db.AutomationTasks.Include(item => item.Assignees)
            .FirstOrDefaultAsync(item => item.Id == taskId, ct);
        if (task is null)
            return new AutomationOperationResult(false, "Automation task not found.");
        var taskAgent = await _db.AutomationAgents.AsNoTracking()
            .FirstOrDefaultAsync(agent => agent.Id == task.AutomationAgentId, ct);
        if (taskAgent is null || !IsWithinVenueScope(
                taskAgent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This task is outside your venue scope.");
        if (!task.Assignees.Any(assignee => assignee.UserAccountId == userId))
            return new AutomationOperationResult(false, "Only an assigned user can complete this task.");
        if (task.Status != AutomationTaskStatus.Open || task.TaskType != AutomationTaskType.FollowUp)
            return new AutomationOperationResult(false, "This task is not awaiting completion.");

        task.Status = AutomationTaskStatus.Completed;
        task.CompletedByUserId = userId;
        task.CompletedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new AutomationOperationResult(true);
    }

    public Task<AutomationOperationResult> ApproveTaskAsync(
        Guid taskId, Guid userId, string comment, CancellationToken ct) =>
        DecideTaskAsync(taskId, userId, approve: true, comment, ct);

    public Task<AutomationOperationResult> RejectTaskAsync(
        Guid taskId, Guid userId, string comment, CancellationToken ct) =>
        DecideTaskAsync(taskId, userId, approve: false, comment, ct);

    public async Task<BulkAutomationApprovalResult> BulkApproveLowRiskTasksAsync(
        IReadOnlyCollection<Guid>? taskIds, Guid userId, string? comment, CancellationToken ct)
    {
        if (taskIds is null || taskIds.Count is < 1 or > 20 || taskIds.Any(id => id == Guid.Empty)
            || taskIds.Distinct().Count() != taskIds.Count)
            return new(false, Error: "Choose between 1 and 20 unique approval requests.");
        if (string.IsNullOrWhiteSpace(comment) || comment.Trim().Length > 500)
            return new(false, Error: "A decision comment of 1 to 500 characters is required.");

        var tasks = await _db.AutomationTasks.AsNoTracking()
            .Where(task => taskIds.Contains(task.Id))
            .ToListAsync(ct);
        if (tasks.Count != taskIds.Count)
            return new(false, Error: "One or more approval requests were not found in your tenant.");
        if (tasks.Any(task => task.Status != AutomationTaskStatus.AwaitingApproval
                || task.ErpProposalId is null))
            return new(false, Error: "Every selected request must have a pending proposal.");

        var proposalIds = tasks.Select(task => task.ErpProposalId!.Value).ToArray();
        var proposals = await _db.ErpProposals.AsNoTracking()
            .Where(proposal => proposalIds.Contains(proposal.Id))
            .ToDictionaryAsync(proposal => proposal.Id, ct);
        if (proposals.Count != proposalIds.Length)
            return new(false, Error: "One or more selected proposals are no longer available.");
        var now = DateTimeOffset.UtcNow;
        if (tasks.Any(task =>
            {
                var proposal = proposals[task.ErpProposalId!.Value];
                return proposal.Status != ErpProposalStatus.PendingApproval
                    || proposal.RiskLevel != "Low"
                    || proposal.PreparedByUserId == userId
                    || proposal.ExpiresAt is DateTimeOffset expiresAt && expiresAt <= now;
            }))
            return new(false, Error: "Bulk approval is limited to unexpired, low-risk proposals prepared by another user.");

        var taskAgentIds = tasks.Select(task => task.AutomationAgentId).Distinct().ToArray();
        var agents = await _db.AutomationAgents.AsNoTracking()
            .Where(agent => taskAgentIds.Contains(agent.Id))
            .ToDictionaryAsync(agent => agent.Id, ct);
        var venueScope = await GetVenueScopeAsync(userId, ct);
        foreach (var task in tasks)
        {
            if (!agents.TryGetValue(task.AutomationAgentId, out var agent)
                || !IsWithinVenueScope(agent.VenueId, venueScope)
                || !IsWithinVenueScope(proposals[task.ErpProposalId!.Value].VenueId, venueScope))
                return new(false, Error: "One or more selected requests are outside your venue scope.");

            var permission = PermissionForTask(task.TaskType);
            if (permission is null || !await HasActionPermissionAsync(userId, permission.Value, ct))
                return new(false, Error: "Your account is not permitted to approve every selected action.");
        }

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        foreach (var task in tasks)
        {
            var result = await DecideTaskAsync(task.Id, userId, approve: true, comment.Trim(), ct, transactionAlreadyOpen: true);
            if (!result.Success)
            {
                await transaction.RollbackAsync(ct);
                return new(false, Error: $"No requests were approved. {result.Error}");
            }
        }

        await transaction.CommitAsync(ct);
        return new(true, tasks.Count);
    }

    public async Task ProcessEventAsync(OutboxEvent evt, CancellationToken ct)
    {
        if (evt.EventType is not ("Order.Placed" or "Inventory.LowStock"))
            return;

        SetWorkerTenant(evt.TenantId);
        var agents = await _db.AutomationAgents
            .Where(agent => agent.IsEnabled
                && agent.TriggerType == AutomationTriggerType.Event
                && agent.EventType == evt.EventType)
            .Include(agent => agent.Recipients)
            .ToListAsync(ct);
        foreach (var agent in agents)
        {
            var run = NewRun(agent, "Event", null);
            run.SourceOutboxEventId = evt.Id;
            await ExecuteRunAsync(agent, run, evt.Payload, ct);
        }
    }

    public async Task ProcessScheduledAsync(Guid agentId, Guid tenantId, DateTimeOffset scheduledFor, CancellationToken ct)
    {
        SetWorkerTenant(tenantId);
        var agent = await _db.AutomationAgents
            .Where(item => item.Id == agentId && item.IsEnabled && item.TriggerType == AutomationTriggerType.Scheduled)
            .Include(item => item.Recipients)
            .FirstOrDefaultAsync(ct);
        if (agent is null)
            return;
        if (await _db.AutomationRuns.AnyAsync(
                run => run.AutomationAgentId == agentId && run.ScheduledFor == scheduledFor, ct))
            return;

        var run = NewRun(agent, "Scheduled", null);
        run.ScheduledFor = scheduledFor;
        await ExecuteRunAsync(agent, run, null, ct);
    }

    private async Task<string?> ValidateAgentRequestAsync(
        Guid userId, AutomationAgentRequest request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return "No tenant resolved for this request.";
        if (string.IsNullOrWhiteSpace(request.Name) || request.Name.Trim().Length > 100)
            return "Automation name must contain 1 to 100 characters.";
        if (!Enum.TryParse<AutomationTriggerType>(request.TriggerType, true, out var trigger)
            || !Enum.IsDefined(trigger))
            return "Choose a supported automation trigger.";
        if (!Enum.TryParse<AutomationActionType>(request.ActionType, true, out var action)
            || !Enum.IsDefined(action))
            return "Choose a supported automation action.";
        if (request.TaskTitle?.Trim().Length > 160 || request.TaskDescription?.Trim().Length > MaxTaskDescriptionLength)
            return "Task title or description exceeds the allowed length.";
        if (request.Notes?.Trim().Length > 500)
            return "Automation notes cannot exceed 500 characters.";
        if (trigger == AutomationTriggerType.Event
            && request.EventType is not ("Order.Placed" or "Inventory.LowStock"))
            return "Choose a supported event trigger.";
        if (trigger != AutomationTriggerType.Event && !string.IsNullOrWhiteSpace(request.EventType))
            return "Event type can only be set for event-triggered automations.";
        if (trigger == AutomationTriggerType.Scheduled
            && request.ScheduleIntervalMinutes is not (>= 15 and <= 10080))
            return "Scheduled checks must be between 15 minutes and 7 days apart.";
        if (trigger != AutomationTriggerType.Scheduled && request.ScheduleIntervalMinutes is not null)
            return "A schedule interval can only be set for scheduled automations.";
        if (trigger == AutomationTriggerType.Event
            && action == AutomationActionType.MonitorOrders && request.EventType != "Order.Placed")
            return "Order monitoring must use the Order.Placed event.";
        if (trigger == AutomationTriggerType.Event
            && action == AutomationActionType.DraftSupplierOrders && request.EventType != "Inventory.LowStock")
            return "Supplier reorder drafts must use the Inventory.LowStock event.";
        if (action == AutomationActionType.AdjustInventory && trigger != AutomationTriggerType.Manual)
            return "Inventory adjustments must be started manually and approved before they are applied.";
        if (action == AutomationActionType.AdjustInventory && request.VenueId is null)
            return "Select the venue for this inventory adjustment.";
        if (action == AutomationActionType.AdjustInventory
            && (request.InventoryItemId is null || request.QuantityDelta is null or 0))
            return "Select an inventory item and enter a non-zero quantity change.";
        if (action == AutomationActionType.DraftSupplierOrders && request.VenueId is null)
            return "Select the venue for supplier reorder suggestions.";
        if (action == AutomationActionType.AssignTask
            && (string.IsNullOrWhiteSpace(request.TaskTitle) || string.IsNullOrWhiteSpace(request.TaskDescription)))
            return "Enter a title and description for assigned tasks.";
        if (request.VenueId is Guid venueId
            && !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return "The selected venue is no longer available.";
        if (request.InventoryItemId is Guid inventoryItemId
            && !await _db.InventoryItems.AnyAsync(item =>
                item.Id == inventoryItemId && item.TenantId == tenantId && item.VenueId == request.VenueId, ct))
            return "The selected inventory item is no longer available in this venue.";
        if (!IsWithinVenueScope(request.VenueId, await GetVenueScopeAsync(userId, ct)))
            return "The selected venue is outside your venue scope.";

        var recipientIds = NormalizeRecipients(request.RecipientUserIds, userId);
        if (recipientIds.Length == 0
            || await _db.UserAccounts.CountAsync(
                user => user.TenantId == tenantId && user.IsActive && recipientIds.Contains(user.Id), ct) != recipientIds.Length)
            return "One or more task recipients are no longer active in this tenant.";

        return null;
    }

    private async Task ExecuteRunAsync(
        AutomationAgent agent, AutomationRun run, string? eventPayload, CancellationToken ct)
    {
        var principal = await _db.AutomationAgentPrincipals.AsNoTracking()
            .FirstOrDefaultAsync(item => item.AutomationAgentId == agent.Id, ct)
            ?? throw new InvalidOperationException("The automation service principal is missing.");
        var controls = await _db.TenantAgentControls.AsNoTracking()
            .Where(control => control.TenantId == agent.TenantId
                && control.AgentType == agent.ActionType.ToString()
                && (control.VenueId == null || control.VenueId == agent.VenueId))
            .ToListAsync(ct);
        var startedAt = run.StartedAt;
        var now = DateTimeOffset.UtcNow;
        var blockedReason = !principal.IsEnabled || !agent.IsEnabled || controls.Any(control => !control.IsEnabled)
            ? "Agent execution is disabled by the agent or tenant kill switch."
            : null;
        var hourlyLimit = controls.Count == 0 ? 60 : controls.Min(control => control.MaxRunsPerHour);
        if (blockedReason is null &&
            await _db.AutomationAgentRunLogs.CountAsync(
                log => log.PrincipalId == principal.Id && log.StartedAt >= now.AddHours(-1), ct) >= hourlyLimit)
            blockedReason = "The configured hourly run limit has been reached.";

        _db.AutomationRuns.Add(run);
        var log = new AutomationAgentRunLog
        {
            Id = Guid.NewGuid(),
            TenantId = agent.TenantId,
            PrincipalId = principal.Id,
            AutomationAgentId = agent.Id,
            VenueId = agent.VenueId,
            TriggerSource = run.TriggerSource,
            Status = "Completed",
            InputsJson = JsonSerializer.Serialize(new { action = agent.ActionType.ToString(), eventPayload }),
            RulesVersion = RulesVersion,
            StartedAt = startedAt,
            CreatedAt = now
        };
        try
        {
            if (blockedReason is not null)
            {
                run.Status = "Blocked";
                run.Summary = blockedReason;
                log.Status = "Blocked";
                log.Error = blockedReason;
            }
            else if (controls.Any(control => control.DryRun))
            {
                run.Summary = "Dry run completed; no tasks or business changes were created.";
                log.Status = "DryRun";
            }
            else if (agent.ActionType == AutomationActionType.MonitorOrders)
                await CreateOrderFollowUpsAsync(agent, run, eventPayload, ct);
            else if (agent.ActionType == AutomationActionType.DraftSupplierOrders)
                await CreateSupplierOrderApprovalTaskAsync(agent, run, eventPayload, ct);
            else if (agent.ActionType == AutomationActionType.AdjustInventory)
                await CreateInventoryApprovalTaskAsync(agent, run, ct);
            else
                await CreateAssignedTaskAsync(agent, run, eventPayload, ct);

            if (run.Status is not ("Failed" or "Blocked"))
                run.Status = "Completed";
            run.CompletedAt = DateTimeOffset.UtcNow;
            run.Summary ??= "Automation completed.";
            log.CompletedAt = run.CompletedAt.Value;
            log.DurationMs = Math.Max(0, (long)(log.CompletedAt - log.StartedAt).TotalMilliseconds);
            log.OutputsJson = JsonSerializer.Serialize(new
            {
                run.Status,
                run.Summary,
                run.Error
            });
            _db.AutomationAgentRunLogs.Add(log);
            await SaveDeduplicatedRunAsync(ct);
        }
        catch (DbUpdateException ex) when (IsAutomationDeduplicationConflict(ex))
        {
            _db.ChangeTracker.Clear();
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            run.Status = "Failed";
            run.Error = exception.Message;
            log.Status = "Failed";
            log.Error = exception.Message;
            log.CompletedAt = DateTimeOffset.UtcNow;
            log.DurationMs = Math.Max(0, (long)(log.CompletedAt - log.StartedAt).TotalMilliseconds);
            log.OutputsJson = JsonSerializer.Serialize(new { status = run.Status, run.Error });
            _db.ChangeTracker.Clear();
            _db.AutomationAgentRunLogs.Add(log);
            await _db.SaveChangesAsync(CancellationToken.None);
            throw;
        }
    }

    private async Task CreateOrderFollowUpsAsync(
        AutomationAgent agent, AutomationRun run, string? eventPayload, CancellationToken ct)
    {
        if (eventPayload is not null)
        {
            using var payload = JsonDocument.Parse(eventPayload);
            var root = payload.RootElement;
            var orderId = GuidValue(root, "OrderId");
            if (orderId is null)
            {
                run.Summary = "Order event did not contain an order id.";
                return;
            }
            if (agent.VenueId is Guid venueId && GuidValue(root, "VenueId") != venueId)
            {
                run.Summary = "Event ignored because it belongs to a different venue.";
                return;
            }

            var orderNumber = StringValue(root, "OrderNumber") ?? orderId.Value.ToString("N")[..8];
            var title = $"Check new order #{orderNumber}";
            await CreateFollowUpTaskAsync(agent, run, title,
                $"Review the newly placed order #{orderNumber} and take any required action.",
                $"The Order.Placed event was received for order #{orderNumber}; this agent is configured to create a follow-up for new orders.",
                orderId,
                JsonSerializer.Serialize(new { orderId, orderNumber }), ct);
            return;
        }

        var query = _db.Orders.AsNoTracking()
            .Where(order => order.Status == OrderStatus.Placed || order.Status == OrderStatus.Confirmed);
        if (agent.VenueId is Guid targetVenue)
            query = query.Where(order => order.VenueId == targetVenue);
        var orders = await query.OrderBy(order => order.PlacedAt).Take(100)
            .Select(order => new { order.Id, order.OrderNumber, order.VenueId })
            .ToListAsync(ct);

        foreach (var order in orders)
            await CreateFollowUpTaskAsync(agent, run, $"Check open order #{order.OrderNumber}",
                $"Review order #{order.OrderNumber}, which is still placed or confirmed.",
                $"Order #{order.OrderNumber} was still in Placed or Confirmed status during this scheduled check.",
                order.Id, JsonSerializer.Serialize(new { order.Id, order.OrderNumber, order.VenueId }), ct);
        run.Summary = $"Checked open orders; created {orders.Count} follow-up task(s) where needed.";
    }

    private async Task CreateSupplierOrderApprovalTaskAsync(
        AutomationAgent agent, AutomationRun run, string? eventPayload, CancellationToken ct)
    {
        var venueId = agent.VenueId;
        if (eventPayload is not null)
        {
            using var payload = JsonDocument.Parse(eventPayload);
            var root = payload.RootElement;
            var eventVenueId = GuidValue(root, "VenueId");
            if (venueId is not null && eventVenueId != venueId)
            {
                run.Summary = "Low-stock event ignored because it belongs to a different venue.";
                return;
            }
            venueId ??= eventVenueId;
        }
        if (venueId is null)
        {
            run.Status = "Failed";
            run.Error = "No venue was available for the reorder check.";
            return;
        }

        var pendingExists = await _db.AutomationTasks.AnyAsync(task =>
            task.AutomationAgentId == agent.Id
            && task.TaskType == AutomationTaskType.SupplierOrderDraft
            && task.Status == AutomationTaskStatus.AwaitingApproval, ct);
        if (pendingExists)
        {
            run.Summary = "A supplier-order review is already awaiting approval.";
            return;
        }

        await CreateTaskAsync(agent, run, AutomationTaskType.SupplierOrderDraft,
            AutomationTaskStatus.AwaitingApproval, "Review low-stock supplier orders",
            "Approve to create draft purchase orders for items below their reorder thresholds. Drafts are not sent to suppliers.",
            eventPayload is null
                ? $"The scheduled low-stock check was due for venue {venueId}. Approval rechecks current stock before preparing any purchase-order drafts."
                : $"An Inventory.LowStock event was received for venue {venueId}. Approval rechecks current stock before preparing any purchase-order drafts.",
            null, JsonSerializer.Serialize(new { venueId }), ct);
        run.Summary = "Created a supplier-order draft approval request.";
    }

    private async Task CreateInventoryApprovalTaskAsync(AutomationAgent agent, AutomationRun run, CancellationToken ct)
    {
        if (agent.InventoryItemId is not Guid inventoryItemId || agent.QuantityDelta is not decimal quantityDelta)
        {
            run.Status = "Failed";
            run.Error = "Inventory adjustment details are incomplete.";
            return;
        }

        await CreateTaskAsync(agent, run, AutomationTaskType.InventoryAdjustment,
            AutomationTaskStatus.AwaitingApproval, "Review inventory adjustment",
            $"Approve to change stock by {quantityDelta}. {agent.Notes}".Trim(),
            $"A manual run requested a stock change of {quantityDelta}. Stock remains unchanged until an authorized person approves this request.",
            inventoryItemId,
            JsonSerializer.Serialize(new { inventoryItemId, quantityDelta, notes = agent.Notes }), ct);
        run.Summary = "Created an inventory-adjustment approval request.";
    }

    private async Task CreateFollowUpTaskAsync(
        AutomationAgent agent, AutomationRun run, string title, string description, string decisionReason,
        Guid? sourceEntityId, string dataJson, CancellationToken ct)
    {
        if (sourceEntityId is Guid entityId && await _db.AutomationTasks.AnyAsync(task =>
                task.AutomationAgentId == agent.Id && task.SourceEntityId == entityId, ct))
        {
            run.Summary = "A follow-up task already exists for this item.";
            return;
        }

        if (sourceEntityId is null && await _db.AutomationTasks.AnyAsync(task =>
                task.AutomationAgentId == agent.Id
                && task.Status == AutomationTaskStatus.Open
                && task.SourceEntityId == null, ct))
        {
            run.Summary = "A follow-up task is already open for this automation.";
            return;
        }

        await CreateTaskAsync(agent, run, AutomationTaskType.FollowUp, AutomationTaskStatus.Open,
            title, description, decisionReason, sourceEntityId, dataJson, ct);
    }

    private async Task CreateAssignedTaskAsync(
        AutomationAgent agent, AutomationRun run, string? eventPayload, CancellationToken ct)
    {
        if (eventPayload is null)
        {
            await CreateFollowUpTaskAsync(
                agent, run, agent.TaskTitle, agent.TaskDescription,
                $"This {run.TriggerSource.ToLowerInvariant()} run reached the agent's configured conditions and created the assigned task.",
                null, "{}", ct);
            return;
        }

        using var payload = JsonDocument.Parse(eventPayload);
        var root = payload.RootElement;
        var sourceEntityId = agent.EventType == "Order.Placed"
            ? GuidValue(root, "OrderId")
            : GuidValue(root, "InventoryItemId");
        var reference = agent.EventType == "Order.Placed"
            ? $"order #{StringValue(root, "OrderNumber") ?? "new"}"
            : $"low-stock item {StringValue(root, "Name") ?? "requiring review"}";
        var title = string.IsNullOrWhiteSpace(agent.TaskTitle)
            ? $"Follow up: {reference}"
            : $"{agent.TaskTitle.Trim()} — {reference}";
        var description = string.IsNullOrWhiteSpace(agent.TaskDescription)
            ? $"Review {reference} and take the required action."
            : agent.TaskDescription;

        await CreateFollowUpTaskAsync(
            agent, run, title, description,
            $"The {agent.EventType} event was received for {reference}; this agent is configured to assign a follow-up for that event.",
            sourceEntityId, eventPayload, ct);
    }

    private async Task CreateTaskAsync(
        AutomationAgent agent, AutomationRun run, AutomationTaskType taskType, AutomationTaskStatus status,
        string title, string description, string decisionReason,
        Guid? sourceEntityId, string dataJson, CancellationToken ct)
    {
        var task = new AutomationTask
        {
            Id = Guid.NewGuid(),
            TenantId = agent.TenantId,
            AutomationAgentId = agent.Id,
            AutomationRunId = run.Id,
            SourceEntityId = sourceEntityId,
            TaskType = taskType,
            Status = status,
            Title = title,
            Description = description,
            DecisionReason = decisionReason,
            DataJson = dataJson,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.AutomationTasks.Add(task);

        if (taskType is AutomationTaskType.SupplierOrderDraft or AutomationTaskType.InventoryAdjustment)
        {
            var principal = await _db.AutomationAgentPrincipals.AsNoTracking()
                .FirstOrDefaultAsync(item => item.AutomationAgentId == agent.Id, ct);
            if (principal is null)
                throw new InvalidOperationException("The automation service principal is missing.");

            var now = DateTimeOffset.UtcNow;
            var proposal = new ErpProposal
            {
                Id = Guid.NewGuid(),
                TenantId = agent.TenantId,
                VenueId = agent.VenueId,
                ProposalType = taskType.ToString(),
                TargetType = "AutomationTask",
                TargetId = task.Id,
                ProposedChangeJson = dataJson,
                EvidenceJson = JsonSerializer.Serialize(new { sourceEntityId, run.Id }),
                ExplanationJson = JsonSerializer.Serialize(new { decisionReason, rulesVersion = RulesVersion }),
                ExpectedImpactJson = dataJson,
                RiskLevel = taskType == AutomationTaskType.InventoryAdjustment ? "High" : "Medium",
                PreparedByAgentPrincipalId = principal.Id,
                Status = ErpProposalStatus.PendingApproval,
                ExpiresAt = now.AddDays(7),
                IdempotencyKey = task.Id,
                CreatedAt = now,
                UpdatedAt = now
            };
            task.ErpProposalId = proposal.Id;
            _db.ErpProposals.Add(proposal);
            _db.ErpIssues.Add(new ErpIssue
            {
                Id = Guid.NewGuid(),
                TenantId = agent.TenantId,
                VenueId = agent.VenueId,
                IssueType = taskType.ToString(),
                TargetType = "AutomationTask",
                TargetId = task.Id,
                RiskLevel = proposal.RiskLevel,
                EvidenceJson = dataJson,
                Explanation = decisionReason,
                SuggestedNextStep = description,
                RulesVersion = RulesVersion,
                Status = "open",
                ProposalId = proposal.Id,
                DetectedAt = now
            });
        }

        var recipients = agent.Recipients.Select(recipient => recipient.UserAccountId).Distinct().ToArray();
        if (recipients.Length == 0)
            recipients = [agent.CreatedByUserId];
        foreach (var recipientId in recipients)
        {
            _db.AutomationTaskAssignees.Add(new AutomationTaskAssignee
            {
                Id = Guid.NewGuid(),
                TenantId = agent.TenantId,
                AutomationTaskId = task.Id,
                UserAccountId = recipientId
            });

            var notification = new InAppNotification
            {
                Id = Guid.NewGuid(),
                TenantId = agent.TenantId,
                UserAccountId = recipientId,
                Category = "Automation",
                Title = title,
                Body = description,
                DataJson = JsonSerializer.Serialize(new { taskId = task.Id, taskType = taskType.ToString() }),
                IsRead = false,
                CreatedAt = DateTimeOffset.UtcNow
            };
            _db.InAppNotifications.Add(notification);
            _db.PublishOutboxEvent(agent.TenantId, "InAppNotification.Created", new
            {
                InAppNotificationId = notification.Id,
                UserAccountId = recipientId,
                notification.Category,
                notification.Title,
                notification.Body,
                CreatedAt = notification.CreatedAt
            });
        }
    }

    private async Task<AutomationOperationResult> DecideTaskAsync(
        Guid taskId, Guid userId, bool approve, string comment, CancellationToken ct,
        bool transactionAlreadyOpen = false)
    {
        await using var transaction = transactionAlreadyOpen
            ? null
            : await _db.Database.BeginTransactionAsync(ct);
        var task = await _db.AutomationTasks
            .FromSqlInterpolated($"SELECT * FROM automation_tasks WHERE id = {taskId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (task is null)
            return new AutomationOperationResult(false, "Automation task not found.");
        if (task.Status != AutomationTaskStatus.AwaitingApproval)
            return new AutomationOperationResult(false, "This approval request has already been resolved.");
        var taskAgent = await _db.AutomationAgents.AsNoTracking()
            .FirstOrDefaultAsync(agent => agent.Id == task.AutomationAgentId, ct);
        if (taskAgent is null || !IsWithinVenueScope(
                taskAgent.VenueId, await GetVenueScopeAsync(userId, ct)))
            return new AutomationOperationResult(false, "This approval request is outside your venue scope.");
        if ((task.TaskType is AutomationTaskType.SupplierOrderDraft or AutomationTaskType.InventoryAdjustment)
            && task.ErpProposalId is null)
            return new AutomationOperationResult(false, "This consequential action has no approved proposal.");

        var permission = PermissionForTask(task.TaskType);
        if (permission is null || !await HasActionPermissionAsync(userId, permission.Value, ct))
            return new AutomationOperationResult(false, "Your account is not permitted to approve this action.");

        ErpProposal? proposal = null;
        if (task.ErpProposalId is Guid proposalId)
        {
            proposal = await _db.ErpProposals
                .FromSqlInterpolated($"SELECT * FROM erp_proposals WHERE id = {proposalId} FOR UPDATE")
                .FirstOrDefaultAsync(ct);
            if (proposal is null || proposal.Status != ErpProposalStatus.PendingApproval)
                return new AutomationOperationResult(false, "The linked proposal is no longer awaiting approval.");
            if (proposal.PreparedByUserId == userId)
                return new AutomationOperationResult(false, "The preparer cannot approve their own proposal.");
            if (proposal.ExpiresAt is DateTimeOffset expiresAt && expiresAt <= DateTimeOffset.UtcNow)
            {
                proposal.Status = ErpProposalStatus.Expired;
                proposal.UpdatedAt = DateTimeOffset.UtcNow;
                var expiredIssues = await _db.ErpIssues
                    .Where(issue => issue.ProposalId == proposal.Id && issue.Status == "open")
                    .ToListAsync(ct);
                foreach (var issue in expiredIssues)
                {
                    issue.Status = "resolved";
                    issue.ResolvedAt = DateTimeOffset.UtcNow;
                }
                await _db.SaveChangesAsync(ct);
                if (transaction is not null)
                    await transaction.CommitAsync(ct);
                return new AutomationOperationResult(false, "The proposal has expired.");
            }
            if (string.IsNullOrWhiteSpace(comment))
                return new AutomationOperationResult(false, "A decision comment is required.");

            var decisionTime = DateTimeOffset.UtcNow;
            _db.ErpProposalApprovals.Add(new ErpProposalApproval
            {
                Id = Guid.NewGuid(),
                TenantId = proposal.TenantId,
                ProposalId = proposal.Id,
                ApproverUserId = userId,
                Decision = approve ? "approved" : "rejected",
                Comment = comment.Trim(),
                DecidedAt = decisionTime
            });
            await _db.SaveChangesAsync(ct);
        }

        var executionLinks = new List<ErpProposalExecutionLink>();
        object? executionResult = null;
        if (approve)
        {
            using var payload = JsonDocument.Parse(task.DataJson);
            var root = payload.RootElement;
            if (task.TaskType == AutomationTaskType.SupplierOrderDraft)
            {
                var venueId = GuidValue(root, "venueId");
                if (venueId is null)
                    return new AutomationOperationResult(false, "The reorder approval is missing its venue.");
                var result = await _inventory.GenerateAutoReorderAsync(venueId.Value, ct);
                var skippedItems = result.SkippedItems.Count == 0
                    ? "none"
                    : string.Join("; ", result.SkippedItems.Select(item => $"{item.Name}: {item.Reason}"));
                task.Description += $" Draft purchase orders created: {result.CreatedPurchaseOrderIds.Count}; skipped items: {skippedItems}.";
                executionResult = new
                {
                    purchaseOrderIds = result.CreatedPurchaseOrderIds,
                    skippedItems = result.SkippedItems,
                    result.Error
                };
                executionLinks.AddRange(result.CreatedPurchaseOrderIds.Select(orderId =>
                    new ErpProposalExecutionLink
                    {
                        Id = Guid.NewGuid(),
                        TenantId = task.TenantId,
                        ProposalId = proposal?.Id ?? task.Id,
                        SourceDocumentType = "PurchaseOrder",
                        SourceDocumentId = orderId,
                        CreatedAt = DateTimeOffset.UtcNow
                    }));
            }
            else if (task.TaskType == AutomationTaskType.InventoryAdjustment)
            {
                var itemId = GuidValue(root, "inventoryItemId");
                var delta = DecimalValue(root, "quantityDelta");
                var notes = StringValue(root, "notes");
                if (itemId is null || delta is null)
                    return new AutomationOperationResult(false, "The inventory approval is missing its item or quantity.");
                var result = await _inventory.AdjustAsync(
                    itemId.Value, StockMovementType.Adjusted, delta.Value,
                    string.IsNullOrWhiteSpace(notes) ? "Approved automation inventory adjustment." : notes,
                    ct, sourceDocumentId: proposal?.Id);
                if (!result.Success)
                    return new AutomationOperationResult(false, result.Error);
                if (result.StockMovementId is not Guid stockMovementId)
                    throw new InvalidOperationException("The approved adjustment did not return its stock movement.");
                executionResult = new { stockMovementId, itemId, quantityDelta = delta.Value };
                executionLinks.Add(new ErpProposalExecutionLink
                {
                    Id = Guid.NewGuid(),
                    TenantId = task.TenantId,
                    ProposalId = proposal?.Id ?? task.Id,
                    SourceDocumentType = "StockMovement",
                    SourceDocumentId = stockMovementId,
                    CreatedAt = DateTimeOffset.UtcNow
                });
            }
        }

        if (proposal is not null)
        {
            if (approve)
            {
                proposal.Status = ErpProposalStatus.Executed;
                proposal.ExecutedAt = DateTimeOffset.UtcNow;
                proposal.ExecutionResultJson = JsonSerializer.Serialize(executionResult);
                foreach (var link in executionLinks)
                    _db.ErpProposalExecutionLinks.Add(link);
                if (executionLinks.Count == 0)
                    _db.ErpProposalExecutionLinks.Add(new ErpProposalExecutionLink
                    {
                        Id = Guid.NewGuid(),
                        TenantId = task.TenantId,
                        ProposalId = proposal.Id,
                        SourceDocumentType = "AutomationTask",
                        SourceDocumentId = task.Id,
                        CreatedAt = DateTimeOffset.UtcNow
                    });
            }
            else
            {
                proposal.Status = ErpProposalStatus.Rejected;
                proposal.FailureReason = comment.Trim();
            }
            proposal.UpdatedAt = DateTimeOffset.UtcNow;
            var relatedIssues = await _db.ErpIssues
                .Where(issue => issue.ProposalId == proposal.Id && issue.Status == "open")
                .ToListAsync(ct);
            foreach (var issue in relatedIssues)
            {
                issue.Status = approve ? "resolved" : "dismissed";
                issue.ResolvedAt = DateTimeOffset.UtcNow;
            }
        }

        task.Status = approve ? AutomationTaskStatus.Completed : AutomationTaskStatus.Rejected;
        task.CompletedByUserId = userId;
        task.CompletedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new AutomationOperationResult(true);
    }

    private async Task<bool> HasActionPermissionAsync(
        Guid userId, (string Controller, string Action, string Method)? permission, CancellationToken ct)
    {
        if (permission is null)
            return true;

        var user = await _db.UserAccounts.AsNoTracking()
            .Include(account => account.JobRoleAssignments)
            .FirstOrDefaultAsync(account => account.Id == userId && account.IsActive, ct);
        if (user is null)
            return false;
        if (user.Role == UserRole.Owner)
            return true;

        var roles = user.JobRoleAssignments.Select(assignment => assignment.JobRole).ToList();
        if (user.Role == UserRole.Manager)
            roles.Add("Manager");
        if (roles.Count == 0)
            return false;

        var overrides = await _db.TenantJobRolePermissions.AsNoTracking()
            .Where(item => item.TenantId == user.TenantId
                && roles.Contains(item.RoleKey)
                && item.Controller == permission.Value.Controller
                && item.Action == permission.Value.Action
                && item.HttpMethod == permission.Value.Method)
            .ToDictionaryAsync(item => item.RoleKey, item => item.Allowed, ct);
        if (overrides.Values.Any(allowed => !allowed))
            return false;

        if (roles.Contains("Manager", StringComparer.Ordinal)
            && (overrides.TryGetValue("Manager", out var managerAllowed)
                ? managerAllowed
                : TenantJobRolePermissions.IsManagerAllowed(
                    permission.Value.Controller, permission.Value.Action, permission.Value.Method)))
            return true;

        return roles.Where(role => role != "Manager").Any(role =>
            overrides.TryGetValue(role, out var allowed)
                ? allowed
                : Enum.TryParse<TenantJobRole>(role, false, out var builtIn)
                    && Enum.IsDefined(builtIn)
                    && TenantJobRolePermissions.IsAllowed(
                        builtIn, permission.Value.Controller, permission.Value.Action, permission.Value.Method));
    }

    private static AutomationRun NewRun(AutomationAgent agent, string source, Guid? userId) => new()
    {
        Id = Guid.NewGuid(),
        TenantId = agent.TenantId,
        AutomationAgentId = agent.Id,
        TriggerSource = source,
        DecisionReason = BuildRunReason(agent, source),
        TriggeredByUserId = userId,
        Status = "Completed",
        StartedAt = DateTimeOffset.UtcNow
    };

    private async Task SaveDeduplicatedRunAsync(CancellationToken ct)
    {
        await _db.SaveChangesAsync(ct);
    }

    private static bool IsAutomationDeduplicationConflict(DbUpdateException exception) =>
        exception.InnerException is PostgresException
        {
            SqlState: "23505",
            ConstraintName: "idx_automation_runs_event_dedupe"
                or "idx_automation_runs_schedule_dedupe"
                or "idx_automation_tasks_agent_source_entity"
                or "idx_automation_tasks_one_open_reorder_approval"
        };

    private void SetWorkerTenant(Guid tenantId)
    {
        if (_tenantContext.TenantId != tenantId)
            _tenantContext.Set(tenantId, "automation-worker");
    }

    private async Task<VenueScopeAccess> GetVenueScopeAsync(Guid userId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new VenueScopeAccess(true, new HashSet<Guid>());
        var isOwner = await _db.UserAccounts.AsNoTracking()
            .AnyAsync(user => user.Id == userId && user.IsActive && user.Role == UserRole.Owner, ct);
        return await _venueScopeAccess.ResolveAsync(tenantId, userId, isOwner, ct);
    }

    private static bool IsWithinVenueScope(Guid? venueId, VenueScopeAccess scope) =>
        !scope.IsRestricted || (venueId is Guid id && scope.Allows(id));

    private static AutomationAgentDto ToDto(AutomationAgent agent) => new(
        agent.Id, agent.Name, agent.TriggerType.ToString(), agent.EventType,
        agent.ScheduleIntervalMinutes, agent.ActionType.ToString(), agent.VenueId,
        agent.InventoryItemId, agent.QuantityDelta, agent.Notes, agent.TaskTitle,
        agent.TaskDescription, agent.IsEnabled,
        agent.Recipients.Select(recipient => recipient.UserAccountId).ToArray(),
        agent.CreatedAt);

    private static AutomationRunDto ToRunDto(AutomationRun run, string agentName) => new(
        run.Id, run.AutomationAgentId, agentName, run.TriggerSource, run.Status,
        run.DecisionReason, run.Summary, run.Error, run.StartedAt, run.CompletedAt);

    private static string BuildRunReason(AutomationAgent agent, string source) =>
        source switch
        {
            "Event" => $"The {agent.EventType} event triggered this run, matching the agent's configured event trigger.",
            "Scheduled" => $"The scheduled check was due at its configured {agent.ScheduleIntervalMinutes}-minute interval.",
            _ => $"A tenant user manually started the configured {agent.ActionType} action."
        };

    private static string SuggestionForFeedback(AutomationFeedbackCategory category) =>
        category switch
        {
            AutomationFeedbackCategory.IncorrectTrigger =>
                "Review the trigger and venue conditions; staff repeatedly reported that this agent ran in the wrong situations.",
            AutomationFeedbackCategory.Duplicate =>
                "Review duplicate prevention and outstanding-work checks before relying on this agent again.",
            AutomationFeedbackCategory.MissingContext =>
                "Add the details staff need to verify the proposed work before acting.",
            AutomationFeedbackCategory.NotUseful =>
                "Review whether this action and its task wording still fit the team's workflow.",
            _ => "Review recent feedback and decide whether this agent's configuration should change."
        };

    private static Guid[] NormalizeRecipients(IReadOnlyCollection<Guid>? ids, Guid creatorId) =>
        ids?.Where(id => id != Guid.Empty).Distinct().ToArray() is { Length: > 0 } recipients
            ? recipients
            : [creatorId];

    private static string? NormalizeOptionalText(string? value, int maxLength)
    {
        var normalized = value?.Trim();
        if (string.IsNullOrEmpty(normalized))
            return null;
        return normalized.Length > maxLength ? normalized[..maxLength] : normalized;
    }

    private static (string Controller, string Action, string Method)? PermissionForTask(AutomationTaskType taskType) =>
        taskType switch
        {
            AutomationTaskType.SupplierOrderDraft => ("Suppliers", "AutoReorder", "POST"),
            AutomationTaskType.InventoryAdjustment => ("Inventory", "Adjust", "POST"),
            _ => null
        };

    private static Guid? GuidValue(JsonElement element, string propertyName) =>
        element.TryGetProperty(propertyName, out var property)
        && property.ValueKind == JsonValueKind.String
        && property.TryGetGuid(out var value)
            ? value
            : null;

    private static string? StringValue(JsonElement element, string propertyName) =>
        element.TryGetProperty(propertyName, out var property)
        && property.ValueKind == JsonValueKind.String
            ? property.GetString()
            : null;

    private static decimal? DecimalValue(JsonElement element, string propertyName) =>
        element.TryGetProperty(propertyName, out var property)
        && property.TryGetDecimal(out var value)
            ? value
            : null;
}
