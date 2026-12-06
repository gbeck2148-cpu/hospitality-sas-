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
    public async Task<IActionResult> ApproveTask(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.ApproveTaskAsync(id, userId, ct));
    }

    [HttpPost("tasks/{id:guid}/reject")]
    public async Task<IActionResult> RejectTask(Guid id, CancellationToken ct)
    {
        if (!TryGetCaller(out var userId))
            return Unauthorized();
        return OperationResponse(await _automations.RejectTaskAsync(id, userId, ct));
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
