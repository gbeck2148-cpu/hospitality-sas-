using System.Security.Claims;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Application.Tourism;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Authorize]
[Route("api/v1/tourism-partner")]
[RequireModuleEntitlement("tourism_erp")]
[RequireTourismAccess]
public sealed class TourismPartnerController : ControllerBase
{
    private readonly TourismPartnerService _partners;

    public TourismPartnerController(TourismPartnerService partners)
    {
        _partners = partners;
    }

    [HttpGet("availability")]
    public async Task<IActionResult> ListAvailability(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _partners.ListAvailabilityAsync(userId, ct));
    }

    [HttpGet("bookings")]
    public async Task<IActionResult> ListMyBookings(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _partners.ListMyBookingsAsync(userId, ct));
    }

    [HttpPost("bookings")]
    public async Task<IActionResult> CreateBooking(
        [FromBody] CreateTourismPartnerBookingRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _partners.CreateBookingAsync(userId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpPost("bookings/{bookingId:guid}/travelers")]
    public async Task<IActionResult> UploadTravelers(
        Guid bookingId,
        [FromBody] IReadOnlyList<CreateTourismTravelerRequest> travelers,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var ids = await _partners.UploadTravelersAsync(userId, bookingId, travelers, ct);
        return StatusCode(StatusCodes.Status201Created, new { ids });
    }

    [HttpGet("vouchers")]
    public async Task<IActionResult> ListVouchers(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _partners.ListVouchersAsync(userId, ct));
    }

    [HttpGet("invoices")]
    public async Task<IActionResult> ListInvoices(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _partners.ListInvoicesAsync(userId, ct));
    }

    [HttpGet("commission-statements")]
    public async Task<IActionResult> ListCommissionStatements(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _partners.ListCommissionStatementsAsync(userId, ct));
    }

    private bool TryGetUserId(out Guid userId) =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}
