namespace HospitalitySaaS.Domain.Entities;

public enum AutomationTriggerType { Event, Scheduled, Manual }
public enum AutomationActionType { MonitorOrders, DraftSupplierOrders, AdjustInventory, AssignTask }
public enum AutomationTaskStatus { Open, AwaitingApproval, Completed, Rejected }
public enum AutomationTaskType { FollowUp, SupplierOrderDraft, InventoryAdjustment }
public enum AutomationFeedbackCategory { Helpful, IncorrectTrigger, Duplicate, MissingContext, NotUseful, Other }

public class AutomationAgent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid CreatedByUserId { get; set; }
    public string Name { get; set; } = string.Empty;
    public AutomationTriggerType TriggerType { get; set; }
    public string? EventType { get; set; }
    public int? ScheduleIntervalMinutes { get; set; }
    public DateTimeOffset? NextRunAt { get; set; }
    public AutomationActionType ActionType { get; set; }
    public Guid? VenueId { get; set; }
    public Guid? InventoryItemId { get; set; }
    public decimal? QuantityDelta { get; set; }
    public string? Notes { get; set; }
    public string TaskTitle { get; set; } = string.Empty;
    public string TaskDescription { get; set; } = string.Empty;
    public bool IsEnabled { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }

    public ICollection<AutomationAgentRecipient> Recipients { get; set; } = new List<AutomationAgentRecipient>();
}

public class AutomationAgentRecipient : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AutomationAgentId { get; set; }
    public Guid UserAccountId { get; set; }
    public AutomationAgent? Agent { get; set; }
}

public class AutomationRun : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AutomationAgentId { get; set; }
    public Guid? SourceOutboxEventId { get; set; }
    public DateTimeOffset? ScheduledFor { get; set; }
    public Guid? TriggeredByUserId { get; set; }
    public string TriggerSource { get; set; } = string.Empty;
    public string Status { get; set; } = "Completed";
    public string DecisionReason { get; set; } = string.Empty;
    public string? Summary { get; set; }
    public string? Error { get; set; }
    public DateTimeOffset StartedAt { get; set; }
    public DateTimeOffset? CompletedAt { get; set; }
}

public class AutomationTask : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AutomationAgentId { get; set; }
    public Guid AutomationRunId { get; set; }
    public Guid? SourceEntityId { get; set; }
    public AutomationTaskType TaskType { get; set; }
    public AutomationTaskStatus Status { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string DecisionReason { get; set; } = string.Empty;
    public string DataJson { get; set; } = "{}";
    public Guid? CompletedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? CompletedAt { get; set; }

    public ICollection<AutomationTaskAssignee> Assignees { get; set; } = new List<AutomationTaskAssignee>();
}

public class AutomationTaskFeedback : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AutomationTaskId { get; set; }
    public Guid UserAccountId { get; set; }
    public AutomationFeedbackCategory Category { get; set; }
    public string? Notes { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class AutomationTaskAssignee : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid AutomationTaskId { get; set; }
    public Guid UserAccountId { get; set; }
    public AutomationTask? Task { get; set; }
}
