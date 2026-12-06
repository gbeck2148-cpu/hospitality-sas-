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
    string? FeedbackNotes);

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

public sealed record AutomationImprovementSuggestionDto(
    Guid AutomationAgentId,
    string AgentName,
    string FeedbackCategory,
    int FeedbackCount,
    string Suggestion);

public sealed record AutomationOperationResult(bool Success, string? Error = null, Guid? Id = null);

public sealed class AutomationService
{
    private const int MaxTaskDescriptionLength = 1000;
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly InventoryService _inventory;

    public AutomationService(AppDbContext db, ITenantContext tenantContext, InventoryService inventory)
    {
        _db = db;
        _tenantContext = tenantContext;
        _inventory = inventory;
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
        var agents = await _db.AutomationAgents.AsNoTracking()
            .Include(agent => agent.Recipients)
            .OrderByDescending(agent => agent.CreatedAt)
            .ToListAsync(ct);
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
        return agent is null ? null : ToDto(agent);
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

        _db.AutomationAgents.Add(agent);
        await _db.SaveChangesAsync(ct);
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
        agent.IsEnabled = isEnabled;
        agent.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return new AutomationOperationResult(true);
    }

    public async Task<AutomationOperationResult> DeleteAgentAsync(Guid id, Guid userId, CancellationToken ct)
    {
        var agent = await _db.AutomationAgents
            .FirstOrDefaultAsync(item => item.Id == id, ct);
        if (agent is null)
            return new AutomationOperationResult(false, "Automation not found.");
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

        var run = NewRun(agent, "Manual", userId);
        await ExecuteRunAsync(agent, run, null, ct);
        if (run.Status == "Failed")
            return new AutomationOperationResult(false, run.Error ?? "The automation run failed.", run.Id);
        return new AutomationOperationResult(true, Id: run.Id);
    }

    public async Task<IReadOnlyList<AutomationRunDto>> ListRunsAsync(Guid agentId, Guid userId, CancellationToken ct)
    {
        var exists = await _db.AutomationAgents.AsNoTracking()
            .AnyAsync(agent => agent.Id == agentId, ct);
        if (!exists)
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
            if (item.IsAssignedToCaller || canApprove)
                visibleTasks.Add((item.Task, item.Agent, item.IsAssignedToCaller));
        }

        var visibleTaskIds = visibleTasks.Select(item => item.Task.Id).ToArray();
        var callerFeedback = visibleTaskIds.Length == 0
            ? new Dictionary<Guid, AutomationTaskFeedback>()
            : await _db.AutomationTaskFeedback.AsNoTracking()
                .Where(feedback => visibleTaskIds.Contains(feedback.AutomationTaskId)
                    && feedback.UserAccountId == userId)
                .ToDictionaryAsync(feedback => feedback.AutomationTaskId, ct);

        var results = new List<AutomationTaskDto>();
        foreach (var item in visibleTasks)
        {
            callerFeedback.TryGetValue(item.Task.Id, out var feedback);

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
                feedback?.Notes));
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

    public Task<AutomationOperationResult> ApproveTaskAsync(Guid taskId, Guid userId, CancellationToken ct) =>
        DecideTaskAsync(taskId, userId, approve: true, ct);

    public Task<AutomationOperationResult> RejectTaskAsync(Guid taskId, Guid userId, CancellationToken ct) =>
        DecideTaskAsync(taskId, userId, approve: false, ct);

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
            && !await _db.InventoryItems.AnyAsync(item => item.Id == inventoryItemId && item.TenantId == tenantId, ct))
            return "The selected inventory item is no longer available.";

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
        _db.AutomationRuns.Add(run);
        try
        {
            if (agent.ActionType == AutomationActionType.MonitorOrders)
                await CreateOrderFollowUpsAsync(agent, run, eventPayload, ct);
            else if (agent.ActionType == AutomationActionType.DraftSupplierOrders)
                await CreateSupplierOrderApprovalTaskAsync(agent, run, eventPayload, ct);
            else if (agent.ActionType == AutomationActionType.AdjustInventory)
                await CreateInventoryApprovalTaskAsync(agent, run, ct);
            else
                await CreateAssignedTaskAsync(agent, run, eventPayload, ct);

            if (run.Status != "Failed")
                run.Status = "Completed";
            run.CompletedAt = DateTimeOffset.UtcNow;
            run.Summary ??= "Automation completed.";
            await SaveDeduplicatedRunAsync(ct);
        }
        catch (DbUpdateException ex) when (IsAutomationDeduplicationConflict(ex))
        {
            _db.ChangeTracker.Clear();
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
        Guid taskId, Guid userId, bool approve, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var task = await _db.AutomationTasks
            .FromSqlInterpolated($"SELECT * FROM automation_tasks WHERE id = {taskId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (task is null)
            return new AutomationOperationResult(false, "Automation task not found.");
        if (task.Status != AutomationTaskStatus.AwaitingApproval)
            return new AutomationOperationResult(false, "This approval request has already been resolved.");

        var permission = PermissionForTask(task.TaskType);
        if (permission is null || !await HasActionPermissionAsync(userId, permission.Value, ct))
            return new AutomationOperationResult(false, "Your account is not permitted to approve this action.");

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
                    ct);
                if (!result.Success)
                    return new AutomationOperationResult(false, result.Error);
            }
        }

        task.Status = approve ? AutomationTaskStatus.Completed : AutomationTaskStatus.Rejected;
        task.CompletedByUserId = userId;
        task.CompletedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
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
