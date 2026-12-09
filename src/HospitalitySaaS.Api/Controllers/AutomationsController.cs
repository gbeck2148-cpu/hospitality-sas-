using System.Security.Claims;
using HospitalitySaaS.Application.Automations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/automations")]
[Authorize]
public sealed class AutomationsController : ControllerBase
{
    private readonly AutomationService _automations;

    public AutomationsController(AutomationService automations) => _automations = automations;

    [HttpGet]
    public async Task<IActionResult> ListAgents(CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return Ok(await _automations.ListAgentsAsync(userId, ct));
    }

    [HttpGet("recipients")]
    public async Task<IActionResult> ListRecipients(CancellationToken ct) =>
        Ok(await _automations.ListRecipientsAsync(ct));

    [HttpGet("tasks")]
    public async Task<IActionResult> ListTasks(CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return Ok(await _automations.ListTasksAsync(userId, ct));
    }

    [HttpGet("suggestions")]
    public async Task<IActionResult> ListImprovementSuggestions(CancellationToken ct) =>
        Ok(await _automations.ListImprovementSuggestionsAsync(ct));

    [HttpGet("controls")]
    public async Task<IActionResult> ListAgentControls(CancellationToken ct) =>
        Ok(await _automations.ListAgentControlsAsync(ct));

    [HttpGet("proposals")]
    public async Task<IActionResult> ListProposals(
        [FromQuery] string? status, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return Ok(await _automations.ListProposalsAsync(userId, status, ct));
    }

    [HttpPost("detection-sweep")]
    public async Task<IActionResult> RunDetectionSweep(
        [FromQuery] Guid principalId,
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        if (principalId == Guid.Empty)
            return Unauthorized();
        return OperationResponse(await _automations.RunDetectionSweepAsync(
            principalId, venueId, ct));
    }

    [HttpPost("issues")]
    public async Task<IActionResult> CreateIssue(
        [FromBody] CreateErpIssueRequest request,
        [FromQuery] Guid? principalId,
        CancellationToken ct)
    {
        if (principalId is null)
            return Unauthorized();
        return OperationResponse(await _automations.CreateIssueAsync(principalId, request, ct));
    }

    [HttpGet("approval-policies")]
    public async Task<IActionResult> ListApprovalPolicies(CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return Ok(await _automations.ListApprovalPoliciesAsync(userId, ct));
    }

    [HttpPut("approval-policies")]
    public async Task<IActionResult> SetApprovalPolicy(
        [FromBody] SetTenantActionApprovalPolicyRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.SetApprovalPolicyAsync(userId, request, ct));
    }

    [HttpPost("approval-gate/validate")]
    public async Task<IActionResult> ValidateApprovalGate(
        [FromBody] ValidateAutomationApprovalGateRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.ValidateHumanApprovalGateAsync(
            request.ProposalId,
            userId,
            request.ActionType,
            request.VenueId,
            request.Amount,
            request.CurrencyCode,
            ct));
    }

    [HttpPost("proposals")]
    public async Task<IActionResult> CreateProposal(
        [FromBody] CreateErpProposalRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.CreateProposalAsync(userId, request, ct));
    }

    [HttpPost("proposals/{id:guid}/approve")]
    public async Task<IActionResult> ApproveProposal(
        Guid id, [FromBody] DecideErpProposalRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.ApproveProposalAsync(
            id, userId, request.Comment, ct));
    }

    [HttpPost("proposals/{id:guid}/reject")]
    public async Task<IActionResult> RejectProposal(
        Guid id, [FromBody] DecideErpProposalRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.RejectProposalAsync(
            id, userId, request.Comment, ct));
    }

    [HttpPost("proposals/{id:guid}/execute")]
    public async Task<IActionResult> ExecuteProposal(
        Guid id, [FromBody] ExecuteErpProposalRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.ExecuteApprovedProposalAsync(
            id, userId, request, ct));
    }

    [HttpGet("issues")]
    public async Task<IActionResult> ListOpenIssues(
        [FromQuery] string? riskLevel, [FromQuery] Guid? venueId, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        string? normalizedRiskLevel = null;
        if (!string.IsNullOrWhiteSpace(riskLevel))
        {
            normalizedRiskLevel = new[] { "Low", "Medium", "High", "Critical" }
                .FirstOrDefault(value => string.Equals(value, riskLevel, StringComparison.OrdinalIgnoreCase));
            if (normalizedRiskLevel is null)
                return BadRequest(new { error = "Choose a supported issue risk level." });
        }
        return Ok(await _automations.ListOpenIssuesAsync(userId, normalizedRiskLevel, venueId, ct));
    }

    [HttpPut("controls")]
    public async Task<IActionResult> SetAgentControl(
        [FromBody] SetAutomationAgentControlRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.SetAgentControlAsync(userId, request, ct));
    }

    [HttpGet("{id:guid}")]
    public async Task<IActionResult> GetAgent(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        var agent = await _automations.GetAgentAsync(id, userId, ct);
        return agent is null ? NotFound() : Ok(agent);
    }

    [HttpGet("{id:guid}/runs")]
    public async Task<IActionResult> ListRuns(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return Ok(await _automations.ListRunsAsync(id, userId, ct));
    }

    [HttpPost]
    public async Task<IActionResult> CreateAgent([FromBody] AutomationAgentRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        var result = await _automations.CreateAgentAsync(userId, request, ct);
        if (!result.Success)
            return BadRequest(new { error = result.Error });
        return CreatedAtAction(nameof(GetAgent), new { id = result.Id }, new { id = result.Id });
    }

    [HttpPut("{id:guid}")]
    public async Task<IActionResult> UpdateAgent(
        Guid id, [FromBody] AutomationAgentRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        var result = await _automations.UpdateAgentAsync(id, userId, request, ct);
        return OperationResponse(result);
    }

    [HttpPatch("{id:guid}/enabled")]
    public async Task<IActionResult> SetEnabled(Guid id, [FromBody] SetAutomationEnabledRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.SetEnabledAsync(id, userId, request.IsEnabled, ct));
    }

    [HttpDelete("{id:guid}")]
    public async Task<IActionResult> DeleteAgent(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.DeleteAgentAsync(id, userId, ct));
    }

    [HttpPost("{id:guid}/run")]
    public async Task<IActionResult> RunAgent(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        var result = await _automations.RunAgentAsync(id, userId, ct);
        return result.Success
            ? Ok(new { runId = result.Id })
            : BadRequest(new { error = result.Error });
    }

    [HttpPost("tasks/{id:guid}/complete")]
    public async Task<IActionResult> CompleteTask(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.CompleteTaskAsync(id, userId, ct));
    }

    [HttpPost("tasks/{id:guid}/feedback")]
    public async Task<IActionResult> SubmitTaskFeedback(
        Guid id, [FromBody] AutomationTaskFeedbackRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.SubmitTaskFeedbackAsync(id, userId, request, ct));
    }

    [HttpPost("tasks/{id:guid}/approve")]
    public async Task<IActionResult> ApproveTask(
        Guid id, [FromBody] AutomationTaskDecisionRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.ApproveTaskAsync(id, userId, request.Comment, ct));
    }

    [HttpPost("tasks/bulk-approve")]
    public async Task<IActionResult> BulkApproveTasks(
        [FromBody] BulkAutomationTaskDecisionRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        var result = await _automations.BulkApproveLowRiskTasksAsync(
            request.TaskIds, userId, request.Comment, ct);
        return result.Success
            ? Ok(new { approvedCount = result.ApprovedCount })
            : BadRequest(new { error = result.Error });
    }

    [HttpPost("tasks/{id:guid}/reject")]
    public async Task<IActionResult> RejectTask(
        Guid id, [FromBody] AutomationTaskDecisionRequest request, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.RejectTaskAsync(id, userId, request.Comment, ct));
    }

    private bool TryGetCaller(out Guid userId) =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out userId);

    private IActionResult OperationResponse(AutomationOperationResult result)
    {
        if (result.Success)
            return Ok(new { id = result.Id });
        return result.Error == "Automation not found." ? NotFound(new { error = result.Error }) :
            BadRequest(new { error = result.Error });
    }
}

public sealed record SetAutomationEnabledRequest(bool IsEnabled);
public sealed record ValidateAutomationApprovalGateRequest(
    Guid ProposalId,
    string ActionType,
    Guid? VenueId,
    decimal? Amount,
    string? CurrencyCode);
