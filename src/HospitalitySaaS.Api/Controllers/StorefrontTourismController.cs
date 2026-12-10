using System.Security.Claims;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Application.Reservations;
using HospitalitySaaS.Application.Tourism;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/storefront/tours")]
[RequireModuleEntitlement("tourism_erp")]
public sealed class StorefrontTourismController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly StorefrontTourismService _tourism;
    private readonly BookingPaymentService _bookingPayments;

    public StorefrontTourismController(
        AppDbContext db,
        ITenantContext tenantContext,
        StorefrontTourismService tourism,
        BookingPaymentService bookingPayments)
    {
        _db = db;
        _tenantContext = tenantContext;
        _tourism = tourism;
        _bookingPayments = bookingPayments;
    }

    [HttpGet]
    [AllowAnonymous]
    public async Task<IActionResult> Catalog(CancellationToken ct) =>
        Ok(await _tourism.GetCatalogAsync(ct));

    [HttpGet("payment-options")]
    [Authorize(Roles = "Customer")]
    public async Task<IActionResult> PaymentOptions(CancellationToken ct)
    {
        var options = await _bookingPayments.GetCollectionOptionsAsync(ct);
        return options is null
            ? BadRequest(new { error = "No tenant was resolved for this request." })
            : Ok(options);
    }

    [HttpGet("bookings")]
    [Authorize(Roles = "Customer")]
    public async Task<IActionResult> ListBookings(CancellationToken ct)
    {
        if (!TryGetCustomerAccountId(out var customerAccountId))
            return Unauthorized();
        return Ok(await _tourism.ListCustomerBookingsAsync(customerAccountId, ct));
    }

    [HttpPost("bookings")]
    [Authorize(Roles = "Customer")]
    public async Task<IActionResult> CreateBooking(
        [FromBody] CreateStorefrontTourismBookingRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (!TryGetCustomerAccountId(out var customerAccountId))
            return Unauthorized();

        var account = await _db.CustomerAccounts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == customerAccountId
                && item.TenantId == tenantId
                && item.IsActive
                && item.Status == CustomerAccountStatus.Approved, ct);
        if (account is null)
            return Forbid();

        try
        {
            var booking = await _tourism.CreateBookingAsync(customerAccountId, request, ct);
            var collection = request.Collection is null
                ? null
                : request.Collection with { Email = request.Collection.Email ?? account.Email };
            var payment = await _bookingPayments.StartTourismDepositPaymentAsync(
                booking.Id, collection, ct);
            if (!payment.Success)
                return Conflict(new
                {
                    error = payment.Error,
                    id = booking.Id,
                    bookingStatus = booking.Status,
                    paymentStatus = payment.Status
                });

            var currentBooking = await _db.TourismBookings.AsNoTracking()
                .Where(item => item.Id == booking.Id && item.CustomerAccountId == customerAccountId)
                .Select(item => new { item.Status, item.AmountPaid })
                .FirstAsync(ct);
            return Ok(new
            {
                id = booking.Id,
                bookingReference = booking.BookingReference,
                status = payment.Status ?? currentBooking.Status,
                bookingStatus = currentBooking.Status,
                depositAmount = payment.Amount,
                currency = payment.Currency ?? booking.CurrencyCode,
                paymentAttemptId = payment.PaymentAttemptId,
                clientSecret = payment.ClientSecret,
                redirectHtml = payment.RedirectHtml
            });
        }
        catch (UnauthorizedAccessException)
        {
            return Forbid();
        }
        catch (KeyNotFoundException exception)
        {
            return NotFound(new { error = exception.Message });
        }
        catch (ArgumentException exception)
        {
            return BadRequest(new { error = exception.Message });
        }
        catch (InvalidOperationException exception)
        {
            return Conflict(new { error = exception.Message });
        }
    }

    [HttpPost("payment-attempts/{attemptId:guid}/refresh")]
    [Authorize(Roles = "Customer")]
    public async Task<IActionResult> RefreshPaymentAttempt(Guid attemptId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId
            || !TryGetCustomerAccountId(out var customerAccountId))
            return NotFound();

        var attempt = await _db.BookingPaymentAttempts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == attemptId
                && item.TenantId == tenantId
                && item.BookingType == BookingPaymentType.TourismBooking
                && item.TourismBookingId != null, ct);
        if (attempt?.TourismBookingId is not Guid tourismBookingId
            || !await _db.TourismBookings.AsNoTracking()
                .AnyAsync(booking => booking.Id == tourismBookingId
                    && booking.TenantId == tenantId
                    && booking.CustomerAccountId == customerAccountId, ct))
            return NotFound();

        var result = await _bookingPayments.RefreshPaymentAttemptStatusAsync(attemptId, ct);
        if (!result.Success)
            return Conflict(new { error = result.Error });

        var bookingStatus = await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.Id == tourismBookingId)
            .Select(booking => booking.Status)
            .FirstAsync(ct);
        return Ok(new { status = result.Status, bookingId = result.BookingId, bookingStatus });
    }

    private bool TryGetCustomerAccountId(out Guid customerAccountId) =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out customerAccountId);
}
