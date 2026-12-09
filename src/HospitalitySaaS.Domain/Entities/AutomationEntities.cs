namespace HospitalitySaaS.Domain.Entities;

public enum AutomationTriggerType { Event, Scheduled, Manual }
public enum AutomationActionType { MonitorOrders, DraftSupplierOrders, AdjustInventory, AssignTask }
public enum AutomationTaskStatus { Open, AwaitingApproval, Completed, Rejected }
public enum AutomationTaskType { FollowUp, SupplierOrderDraft, InventoryAdjustment }
public enum AutomationFeedbackCategory { Helpful, IncorrectTrigger, Duplicate, MissingContext, NotUseful, Other }
public enum ErpProposalStatus { Draft, PendingApproval, Approved, Rejected, Expired, Executed, Failed }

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
    public Guid? ErpProposalId { get; set; }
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

public class AutomationAgentPrincipal : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public Guid AutomationAgentId { get; set; }
    public string AgentType { get; set; } = string.Empty;
    public Guid CreatedByUserId { get; set; }
    public bool IsEnabled { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
}

public class TenantAgentControl : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public string AgentType { get; set; } = string.Empty;
    public bool IsEnabled { get; set; } = true;
    public bool DryRun { get; set; }
    public int MaxRunsPerHour { get; set; } = 60;
    public Guid UpdatedByUserId { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class TenantActionApprovalPolicy : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public string ActionType { get; set; } = string.Empty;
    public string CurrencyCode { get; set; } = "USD";
    public decimal ThresholdAmount { get; set; }
    public string ApproverRolesJson { get; set; } = "[]";
    public bool RequireMakerChecker { get; set; } = true;
    public bool IsActive { get; set; } = true;
    public Guid UpdatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class AutomationAgentRunLog : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PrincipalId { get; set; }
    public Guid AutomationAgentId { get; set; }
    public Guid? VenueId { get; set; }
    public string TriggerSource { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public string InputsJson { get; set; } = "{}";
    public string OutputsJson { get; set; } = "{}";
    public string RulesVersion { get; set; } = string.Empty;
    public DateTimeOffset StartedAt { get; set; }
    public DateTimeOffset CompletedAt { get; set; }
    public long DurationMs { get; set; }
    public string? Error { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class ErpIssue : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public string IssueType { get; set; } = string.Empty;
    public string TargetType { get; set; } = string.Empty;
    public Guid? TargetId { get; set; }
    public string RiskLevel { get; set; } = "Low";
    public string EvidenceJson { get; set; } = "{}";
    public string Explanation { get; set; } = string.Empty;
    public string SuggestedNextStep { get; set; } = string.Empty;
    public string RulesVersion { get; set; } = string.Empty;
    public string Status { get; set; } = "open";
    public Guid? ProposalId { get; set; }
    public DateTimeOffset DetectedAt { get; set; }
    public DateTimeOffset? ResolvedAt { get; set; }
}

public class ErpProposal : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public string ProposalType { get; set; } = string.Empty;
    public string TargetType { get; set; } = string.Empty;
    public Guid? TargetId { get; set; }
    public string ProposedChangeJson { get; set; } = "{}";
    public string EvidenceJson { get; set; } = "{}";
    public string ExplanationJson { get; set; } = "{}";
    public decimal? Confidence { get; set; }
    public string ExpectedImpactJson { get; set; } = "{}";
    public string RiskLevel { get; set; } = "Low";
    public Guid? PreparedByUserId { get; set; }
    public Guid? PreparedByAgentPrincipalId { get; set; }
    public ErpProposalStatus Status { get; set; } = ErpProposalStatus.Draft;
    public DateTimeOffset? ExpiresAt { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string? ExecutionResultJson { get; set; }
    public string? FailureReason { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
    public DateTimeOffset? ExecutedAt { get; set; }
}

public class ErpProposalApproval : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ProposalId { get; set; }
    public Guid ApproverUserId { get; set; }
    public string Decision { get; set; } = string.Empty;
    public string Comment { get; set; } = string.Empty;
    public DateTimeOffset DecidedAt { get; set; }
}

public class ErpProposalExecutionLink : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ProposalId { get; set; }
    public string SourceDocumentType { get; set; } = string.Empty;
    public Guid SourceDocumentId { get; set; }
    public Guid? JournalEntryId { get; set; }
    public Guid? PaymentId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
