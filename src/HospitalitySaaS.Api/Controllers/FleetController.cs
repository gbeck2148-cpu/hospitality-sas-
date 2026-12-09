using System.Security.Claims;
using HospitalitySaaS.Application.Fleet;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/fleet")]
[Authorize]
public sealed class FleetController : ControllerBase
{
    private readonly FleetManagementService _service;

    public FleetController(FleetManagementService service) => _service = service;

    [HttpGet("vehicles")]
    public async Task<IActionResult> ListVehicles(CancellationToken ct) =>
        Ok(await _service.ListVehiclesAsync(ct));

    [HttpGet("drivers")]
    public async Task<IActionResult> ListDrivers(CancellationToken ct) =>
        Ok(await _service.ListDriversAsync(ct));

    [HttpPost("vehicles")]
    public async Task<IActionResult> CreateVehicle(
        [FromBody] CreateFleetVehicleRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CreateVehicleAsync(request, actorId, ct);
        return result.Success
            ? StatusCode(StatusCodes.Status201Created, result.Value)
            : Conflict(new { error = result.Error });
    }

    [HttpPost("drivers")]
    public async Task<IActionResult> CreateDriver(
        [FromBody] CreateFleetDriverRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CreateDriverAsync(request, actorId, ct);
        return result.Success
            ? StatusCode(StatusCodes.Status201Created, result.Value)
            : Conflict(new { error = result.Error });
    }

    [HttpPost("documents")]
    public async Task<IActionResult> CreateDocument(
        [FromBody] CreateFleetDocumentRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CreateDocumentAsync(request, actorId, ct);
        return result.Success
            ? StatusCode(StatusCodes.Status201Created, new { id = result.Value })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("reservations")]
    public async Task<IActionResult> CreateReservation(
        [FromBody] CreateFleetReservationRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CreateReservationAsync(request, actorId, ct);
        return result.Success
            ? StatusCode(StatusCodes.Status201Created, new { id = result.Value })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("reservations/{reservationId:guid}/cancel")]
    public async Task<IActionResult> CancelReservation(Guid reservationId, CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CancelReservationAsync(reservationId, actorId, ct);
        return result.Success
            ? Ok(new { id = result.Value })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("reservations/{reservationId:guid}/complete")]
    public async Task<IActionResult> CompleteReservation(Guid reservationId, CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CompleteReservationAsync(reservationId, actorId, ct);
        return result.Success
            ? Ok(new { id = result.Value })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("trips")]
    public async Task<IActionResult> CreateTrip(
        [FromBody] CreateFleetTripRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CreateTripAsync(request, actorId, ct);
        return result.Success
            ? StatusCode(StatusCodes.Status201Created, result.Value)
            : Conflict(new { error = result.Error });
    }

    [HttpPost("trips/{tripId:guid}/dispatch")]
    public async Task<IActionResult> DispatchTrip(Guid tripId, CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.DispatchTripAsync(tripId, actorId, ct);
        return result.Success ? Ok(result.Value) : Conflict(new { error = result.Error });
    }

    [HttpPost("trips/{tripId:guid}/complete")]
    public async Task<IActionResult> CompleteTrip(
        Guid tripId,
        [FromBody] CompleteFleetTripRequest request,
        CancellationToken ct)
    {
        if (!TryGetActorId(out var actorId))
            return Unauthorized();
        var result = await _service.CompleteTripAsync(
            tripId,
            request.EndOdometerKm,
            request.EngineHours,
            request.IdempotencyKey,
            actorId,
            ct);
        return result.Success ? Ok(result.Value) : Conflict(new { error = result.Error });
    }

    private bool TryGetActorId(out Guid actorId) =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier) ?? User.FindFirstValue("sub"), out actorId);
}

public sealed record CompleteFleetTripRequest(
    decimal EndOdometerKm,
    decimal EngineHours,
    Guid IdempotencyKey);
