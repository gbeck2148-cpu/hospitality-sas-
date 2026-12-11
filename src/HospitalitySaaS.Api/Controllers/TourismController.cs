using System.Security.Claims;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Application.Tourism;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Authorize]
[Route("api/v1/tourism")]
[RequireModuleEntitlement("tourism_erp")]
[RequireTourismAccess]
public sealed class TourismController : ControllerBase
{
    private readonly TourismService _tourism;
    private readonly TourismFinanceService _tourismFinance;
    private readonly TourismBookingLifecycleService _bookingLifecycle;
    private readonly TourismOperationsService _tourismOperations;
    private readonly TourismPartnerService _tourismPartners;
    private readonly TourismFinanceOperationsService _tourismFinanceOperations;
    private readonly AppDbContext _db;

    public TourismController(
        TourismService tourism,
        TourismFinanceService tourismFinance,
        TourismBookingLifecycleService bookingLifecycle,
        TourismOperationsService tourismOperations,
        TourismPartnerService tourismPartners,
        TourismFinanceOperationsService tourismFinanceOperations,
        AppDbContext db)
    {
        _tourism = tourism;
        _tourismFinance = tourismFinance;
        _bookingLifecycle = bookingLifecycle;
        _tourismOperations = tourismOperations;
        _tourismPartners = tourismPartners;
        _tourismFinanceOperations = tourismFinanceOperations;
        _db = db;
    }

    [HttpGet("settings")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> GetSettings(CancellationToken ct) =>
        Ok(await _bookingLifecycle.GetSettingsAsync(ct));

    [HttpPut("settings")]
    [Authorize(Roles = "Owner,Manager")]
    public async Task<IActionResult> SaveSettings(
        [FromBody] TourismTenantSettingsRequest request,
        CancellationToken ct)
    {
        await _bookingLifecycle.SaveSettingsAsync(request, ct);
        return NoContent();
    }

    [HttpGet("dashboard")]
    public async Task<IActionResult> Dashboard(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourism.GetDashboardSummaryAsync(userId, await CanViewSalesPipelineAsync(userId, ct), ct));
    }

    [HttpGet("partners")]
    public async Task<IActionResult> ListPartners(CancellationToken ct) =>
        Ok(await _tourismPartners.ListPartnersAsync(ct));

    [HttpGet("partner-users")]
    public async Task<IActionResult> ListPartnerUsers(CancellationToken ct) =>
        Ok(await _tourismPartners.ListPortalUsersAsync(ct));

    [HttpGet("partner-suppliers")]
    public async Task<IActionResult> ListPartnerSuppliers(CancellationToken ct) =>
        Ok(await _tourismPartners.ListPartnerSuppliersAsync(ct));

    [HttpGet("fleet-driver-staff")]
    public async Task<IActionResult> ListFleetDriverStaff(CancellationToken ct) =>
        Ok(await _db.StaffMembers.AsNoTracking()
            .Where(staff => staff.IsActive && staff.EmploymentStatus == EmploymentStatus.Active)
            .OrderBy(staff => staff.FirstName).ThenBy(staff => staff.LastName)
            .Select(staff => new { staff.Id, Name = staff.FirstName + " " + staff.LastName })
            .ToListAsync(ct));

    [HttpPost("partners")]
    public async Task<IActionResult> SavePartner(
        [FromBody] SaveTourismPartnerRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismPartners.SavePartnerAsync(request, userId, ct);
        return StatusCode(request.Id is null
            ? StatusCodes.Status201Created
            : StatusCodes.Status200OK, new { id });
    }

    [HttpGet("finance/accounting-settings")]
    public async Task<IActionResult> GetTourismAccountingSettings(CancellationToken ct) =>
        Ok(await _tourismFinanceOperations.GetAccountingSettingsAsync(ct));

    [HttpPut("finance/accounting-settings")]
    public async Task<IActionResult> SaveTourismAccountingSettings(
        [FromBody] TourismAccountingSettingsRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        await _tourismFinanceOperations.SaveAccountingSettingsAsync(request, userId, ct);
        return NoContent();
    }

    [HttpPost("supplier-lines/{supplierLineId:guid}/invoices")]
    public async Task<IActionResult> RecordSupplierInvoice(
        Guid supplierLineId,
        [FromBody] RecordTourismSupplierInvoiceRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        var id = await _tourismFinanceOperations.RecordSupplierInvoiceAsync(
            supplierLineId, request, userId, ct);
        return StatusCode(StatusCodes.Status201Created, new { apInvoiceId = id });
    }

    [HttpPost("on-trip-expenses/{expenseId:guid}/approve")]
    public async Task<IActionResult> ApproveOnTripExpense(
        Guid expenseId,
        [FromBody] TourismFinanceDecisionRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        await _tourismFinanceOperations.ReviewOnTripExpenseAsync(
            expenseId, true, request.Note, userId, ct);
        return NoContent();
    }

    [HttpPost("on-trip-expenses/{expenseId:guid}/reject")]
    public async Task<IActionResult> RejectOnTripExpense(
        Guid expenseId,
        [FromBody] TourismFinanceDecisionRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        await _tourismFinanceOperations.ReviewOnTripExpenseAsync(
            expenseId, false, request.Note, userId, ct);
        return NoContent();
    }

    [HttpGet("departures/{departureId:guid}/pnl")]
    public async Task<IActionResult> GetDeparturePnl(Guid departureId, CancellationToken ct) =>
        Ok(await _tourismFinanceOperations.GetDeparturePnlAsync(departureId, ct));

    [HttpPost("departures/{departureId:guid}/close")]
    public async Task<IActionResult> CloseDeparture(
        Guid departureId,
        [FromBody] TourismDepartureCloseRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        return Ok(await _tourismFinanceOperations.CloseDepartureAsync(
            departureId, request.IdempotencyKey, userId, ct));
    }

    [HttpGet("destinations")]
    public async Task<IActionResult> ListDestinations(CancellationToken ct) =>
        Ok(await _tourism.ListDestinationsAsync(ct));

    [HttpPost("destinations")]
    public async Task<IActionResult> CreateDestination(
        [FromBody] CreateTourismDestinationRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.CreateDestinationAsync(request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpGet("packages")]
    public async Task<IActionResult> ListPackages(CancellationToken ct) =>
        Ok(await _tourism.ListPackagesAsync(ct));

    [HttpPost("packages")]
    public async Task<IActionResult> SavePackage(
        [FromBody] SaveTourismPackageRequest request,
        CancellationToken ct)
    {
        try
        {
            var id = await _tourism.SavePackageAsync(request, ct);
            return Ok(new { id });
        }
        catch (DbUpdateException exception) when (exception.InnerException is PostgresException
        {
            SqlState: PostgresErrorCodes.UniqueViolation,
            ConstraintName: "tourism_packages_tenant_id_code_key"
        })
        {
            return Conflict(new { error = "A tourism package with this code already exists." });
        }
    }

    [HttpPost("packages/{packageId:guid}/itinerary")]
    public async Task<IActionResult> SaveItineraryDay(
        Guid packageId,
        [FromBody] SaveTourismItineraryDayRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.SaveItineraryDayAsync(packageId, request, ct);
        return Ok(new { id });
    }

    [HttpPost("packages/{packageId:guid}/rates")]
    public async Task<IActionResult> SavePackageRate(
        Guid packageId,
        [FromBody] SaveTourismPackageRateRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.SavePackageRateAsync(packageId, request, ct);
        return Ok(new { id });
    }

    [HttpPost("packages/{packageId:guid}/publish")]
    public async Task<IActionResult> PublishPackage(Guid packageId, CancellationToken ct)
    {
        await _tourism.PublishPackageAsync(packageId, ct);
        return NoContent();
    }

    [HttpPost("packages/{packageId:guid}/retire")]
    public async Task<IActionResult> RetirePackage(Guid packageId, CancellationToken ct)
    {
        await _tourism.RetirePackageAsync(packageId, ct);
        return NoContent();
    }

    [HttpGet("departures")]
    public async Task<IActionResult> ListDepartures(
        [FromQuery] DateOnly? from,
        [FromQuery] DateOnly? to,
        CancellationToken ct) =>
        Ok(await _tourism.ListDeparturesAsync(from, to, ct));

    [HttpPost("departures")]
    public async Task<IActionResult> CreateDeparture(
        [FromBody] CreateTourismDepartureRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.CreateDepartureAsync(request, ct);
        return Ok(new { id });
    }

    [HttpPost("departures/{departureId:guid}/confirm")]
    public async Task<IActionResult> ConfirmDeparture(Guid departureId, CancellationToken ct)
    {
        await _tourism.ConfirmDepartureAsync(departureId, ct);
        return NoContent();
    }

    [HttpPost("departures/{departureId:guid}/start")]
    public async Task<IActionResult> StartDeparture(Guid departureId, CancellationToken ct)
    {
        await _tourismOperations.StartDepartureAsync(departureId, ct);
        return NoContent();
    }

    [HttpPost("departures/{departureId:guid}/complete")]
    public async Task<IActionResult> CompleteDeparture(Guid departureId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        await _tourismOperations.CompleteDepartureAsync(departureId, userId, ct);
        return NoContent();
    }

    [HttpGet("departures/{departureId:guid}/resources")]
    public async Task<IActionResult> ListResourceAssignments(Guid departureId, CancellationToken ct) =>
        Ok(await _tourismOperations.ListResourceAssignmentsAsync(departureId, ct));

    [HttpPost("departures/{departureId:guid}/resources")]
    public async Task<IActionResult> AssignResource(
        Guid departureId,
        [FromBody] TourismResourceAssignmentRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.AssignResourceAsync(departureId, request, userId, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpPost("departures/{departureId:guid}/swap-vehicle")]
    public async Task<IActionResult> SwapVehicle(
        Guid departureId,
        [FromBody] TourismResourceAssignmentRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.AssignResourceAsync(
            departureId,
            request with { ResourceRole = "Vehicle", StaffMemberId = null, FleetDriverId = null },
            userId,
            ct);
        return Ok(new { id });
    }

    [HttpGet("vehicles")]
    public async Task<IActionResult> ListVehicles(CancellationToken ct) =>
        Ok(await _tourismOperations.ListVehiclesAsync(ct));

    [HttpGet("drivers")]
    public async Task<IActionResult> ListDrivers(CancellationToken ct) =>
        Ok(await _tourismOperations.ListDriversAsync(ct));

    [HttpGet("my-departures")]
    public async Task<IActionResult> ListAssignedDepartures(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourismOperations.ListAssignedDeparturesAsync(userId, ct));
    }

    [HttpGet("my-departures/{departureId:guid}")]
    public async Task<IActionResult> GetAssignedDeparture(Guid departureId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourismOperations.GetAssignedDepartureAsync(userId, departureId, ct));
    }

    [HttpGet("departures/{departureId:guid}/manifest")]
    public async Task<IActionResult> CreateManifest(Guid departureId, CancellationToken ct) =>
        Ok(await _tourismOperations.CreateManifestAsync(departureId, ct));

    [HttpPost("travelers/{travelerId:guid}/check-in")]
    public async Task<IActionResult> CheckInTraveler(Guid travelerId, CancellationToken ct) =>
        await RecordTravelerCheckIn(travelerId, "CheckedIn", ct);

    [HttpPost("travelers/{travelerId:guid}/no-show")]
    public async Task<IActionResult> ReportNoShow(Guid travelerId, CancellationToken ct) =>
        await RecordTravelerCheckIn(travelerId, "NoShow", ct);

    [HttpPost("departures/{departureId:guid}/stops/{dayNumber:int}/{activityIndex:int}/complete")]
    public async Task<IActionResult> CompleteStop(
        Guid departureId,
        int dayNumber,
        int activityIndex,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        await _tourismOperations.CompleteStopAsync(userId, departureId, dayNumber, activityIndex, ct);
        return NoContent();
    }

    [HttpPost("incidents")]
    public async Task<IActionResult> CreateIncident(
        [FromBody] TourismIncidentRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.CreateIncidentAsync(userId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpGet("incidents")]
    public async Task<IActionResult> ListIncidents([FromQuery] Guid? departureId, CancellationToken ct) =>
        Ok(await _tourismOperations.ListIncidentsAsync(departureId, ct));

    [HttpPost("incidents/{incidentId:guid}/resolve")]
    public async Task<IActionResult> ResolveIncident(Guid incidentId, CancellationToken ct)
    {
        await _tourismOperations.ResolveIncidentAsync(incidentId, ct);
        return NoContent();
    }

    [HttpPost("on-trip-expenses")]
    public async Task<IActionResult> CreateOnTripExpense(
        [FromBody] TourismOnTripExpenseRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.CreateOnTripExpenseAsync(userId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpPost("feedback")]
    public async Task<IActionResult> CreateFeedback(
        [FromBody] TourismFeedbackRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.CreateFeedbackAsync(userId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpGet("vouchers")]
    public async Task<IActionResult> ListVouchers([FromQuery] Guid? bookingId, CancellationToken ct) =>
        Ok(await _tourismOperations.ListVouchersAsync(bookingId, ct));

    [HttpPost("bookings/{bookingId:guid}/vouchers")]
    public async Task<IActionResult> CreateVoucher(Guid bookingId, CancellationToken ct)
    {
        var id = await _tourismOperations.CreateVoucherAsync(bookingId, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    private async Task<IActionResult> RecordTravelerCheckIn(
        Guid travelerId,
        string status,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourismOperations.RecordCheckInAsync(userId, travelerId, status, ct);
        return Ok(new { id, status });
    }

    [HttpGet("supplier-contracts")]
    public async Task<IActionResult> ListSupplierContracts(CancellationToken ct) =>
        Ok(await _tourism.ListSupplierContractsAsync(ct));

    [HttpPost("supplier-contracts")]
    public async Task<IActionResult> CreateSupplierContract(
        [FromBody] CreateTourismSupplierContractRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.CreateSupplierContractAsync(request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpGet("allotments")]
    public async Task<IActionResult> ListAllotments([FromQuery] Guid? departureId, CancellationToken ct) =>
        Ok(await _tourism.ListAllotmentsAsync(departureId, ct));

    [HttpPost("allotments")]
    public async Task<IActionResult> SaveAllotment(
        [FromBody] SaveTourismAllotmentRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.SaveAllotmentAsync(request, ct);
        return Ok(new { id });
    }

    [HttpGet("departures/{departureId:guid}/supplier-lines")]
    public async Task<IActionResult> ListSupplierLines(Guid departureId, CancellationToken ct) =>
        Ok(await _tourism.ListSupplierLinesAsync(departureId, ct));

    [HttpPost("departures/{departureId:guid}/supplier-lines")]
    public async Task<IActionResult> AddSupplierLine(
        Guid departureId,
        [FromBody] CreateTourismSupplierLineRequest request,
        CancellationToken ct)
    {
        var id = await _tourism.AddSupplierLineAsync(departureId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id });
    }

    [HttpPost("supplier-lines/{lineId:guid}/confirm")]
    public async Task<IActionResult> ConfirmSupplierLine(
        Guid lineId,
        [FromBody] TourismSupplierLineConfirmationRequest request,
        CancellationToken ct)
    {
        await _tourism.ConfirmSupplierLineAsync(lineId, request.ConfirmationReference, ct);
        return NoContent();
    }

    [HttpPost("supplier-lines/{lineId:guid}/release")]
    public async Task<IActionResult> ReleaseSupplierLine(Guid lineId, CancellationToken ct)
    {
        await _tourism.ReleaseSupplierLineAsync(lineId, ct);
        return NoContent();
    }

    [HttpGet("leads")]
    public async Task<IActionResult> ListLeads(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewSalesPipelineAsync(userId, ct);
        return Ok(await _tourism.ListLeadsAsync(userId, canViewAll, ct));
    }

    [HttpGet("my-leads")]
    public async Task<IActionResult> ListMyLeads(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourism.ListLeadsAsync(userId, canViewAll: false, ct));
    }

    [HttpPost("leads")]
    public async Task<IActionResult> CreateLead(
        [FromBody] CreateTourismLeadRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourism.CreateLeadAsync(userId, request, ct);
        return Ok(new { id });
    }

    [HttpGet("quotes")]
    public async Task<IActionResult> ListQuotes(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourism.ListQuotesAsync(userId, await CanViewSalesPipelineAsync(userId, ct), ct));
    }

    [HttpGet("my-quotes")]
    public async Task<IActionResult> ListMyQuotes(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourism.ListQuotesAsync(userId, canViewAll: false, ct));
    }

    [HttpPost("quotes")]
    public async Task<IActionResult> CreateQuote(
        [FromBody] CreateTourismQuoteRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var id = await _tourism.CreateQuoteAsync(
            userId, await CanViewSalesPipelineAsync(userId, ct), request, ct);
        return Ok(new { id });
    }

    [HttpPost("quotes/{quoteId:guid}/approve-discount")]
    public async Task<IActionResult> ApproveDiscount(Guid quoteId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        await _tourism.ApproveDiscountAsync(quoteId, userId, ct);
        return NoContent();
    }

    [HttpPost("quotes/{quoteId:guid}/accept")]
    public async Task<IActionResult> AcceptQuote(Guid quoteId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        await _tourism.AcceptQuoteAsync(
            quoteId, userId, await CanViewSalesPipelineAsync(userId, ct), ct);
        return NoContent();
    }

    [HttpPost("quotes/{quoteId:guid}/convert-to-booking")]
    public async Task<IActionResult> ConvertQuote(Guid quoteId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var bookingId = await _tourism.ConvertAcceptedQuoteToBookingAsync(
            quoteId, userId, await CanViewSalesPipelineAsync(userId, ct), ct);
        return StatusCode(StatusCodes.Status201Created, new { id = bookingId });
    }

    [HttpGet("my-bookings")]
    public async Task<IActionResult> ListMyBookings(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        return Ok(await _tourism.ListBookingsAsync(userId, canViewAll: false, ct));
    }

    [HttpGet("bookings")]
    public async Task<IActionResult> ListBookings(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        return Ok(await _tourism.ListBookingsAsync(userId, canViewAll, ct));
    }

    [HttpGet("bookings/{bookingId:guid}")]
    public async Task<IActionResult> GetBooking(Guid bookingId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        return Ok(await _tourism.GetBookingAsync(bookingId, userId, canViewAll, ct));
    }

    [HttpGet("bookings/{bookingId:guid}/travelers")]
    public async Task<IActionResult> ListBookingTravelers(Guid bookingId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        return Ok(await _tourism.ListBookingTravelersAsync(bookingId, userId, canViewAll, ct));
    }

    [HttpPost("bookings/{bookingId:guid}/travelers")]
    public async Task<IActionResult> AddTraveler(
        Guid bookingId,
        [FromBody] CreateTourismTravelerRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        var travelerId = await _tourism.AddBookingTravelerAsync(
            bookingId, userId, canViewAll, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id = travelerId });
    }

    [HttpGet("bookings/{bookingId:guid}/payments")]
    public async Task<IActionResult> ListBookingPayments(Guid bookingId, CancellationToken ct) =>
        Ok(await _tourismFinance.ListBookingPaymentsAsync(bookingId, ct));

    [HttpGet("finance/pending-payments")]
    public async Task<IActionResult> ListPendingPayments(CancellationToken ct)
    {
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        return Ok(await _tourismFinance.ListPendingPaymentsAsync(ct));
    }

    [HttpGet("finance/pending-cancellations")]
    public async Task<IActionResult> ListPendingCancellations(CancellationToken ct)
    {
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        return Ok(await _bookingLifecycle.ListPendingCancellationsAsync(ct));
    }

    [HttpPost("bookings/{bookingId:guid}/payments")]
    public async Task<IActionResult> RecordPayment(
        Guid bookingId,
        [FromBody] RecordTourismPaymentRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var result = await _tourismFinance.RecordPaymentAsync(
            bookingId, request, userId, await HasFinanceJobRoleAsync(ct), ct);
        return result.Status == "Recorded"
            ? StatusCode(StatusCodes.Status201Created, result)
            : Accepted(result);
    }

    [HttpPost("bookings/{bookingId:guid}/refunds")]
    public async Task<IActionResult> RecordRefund(
        Guid bookingId,
        [FromBody] RecordTourismRefundRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        var result = await _tourismFinance.RecordRefundAsync(bookingId, request, userId, ct);
        return result.Status == "Recorded"
            ? StatusCode(StatusCodes.Status201Created, result)
            : Accepted(result);
    }

    [HttpPost("payments/{paymentId:guid}/reconcile")]
    public async Task<IActionResult> ReconcilePayment(Guid paymentId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        var result = await _tourismFinance.ReconcilePaymentAsync(paymentId, userId, true, ct);
        return result.Status == "Recorded" ? Ok(result) : Accepted(result);
    }

    [HttpGet("bookings/{bookingId:guid}/cancellation-requests")]
    public async Task<IActionResult> ListCancellations(Guid bookingId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        if (!canViewAll)
            await _tourism.GetBookingAsync(bookingId, userId, canViewAll: false, ct);
        return Ok(await _bookingLifecycle.ListCancellationsAsync(bookingId, ct));
    }

    [HttpPost("bookings/{bookingId:guid}/cancellation-requests")]
    public async Task<IActionResult> RequestCancellation(
        Guid bookingId,
        [FromBody] RequestTourismCancellationRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var booking = await _tourism.GetBookingAsync(bookingId, userId, await CanViewAllBookingsAsync(userId, ct), ct);
        var result = await _bookingLifecycle.RequestCancellationAsync(
            booking.Id, userId, request.Reason, ct);
        return StatusCode(StatusCodes.Status201Created, result);
    }

    [HttpPost("cancellations/{cancellationRequestId:guid}/reject")]
    public async Task<IActionResult> RejectCancellation(
        Guid cancellationRequestId,
        [FromBody] TourismCancellationRejection request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        return Ok(await _bookingLifecycle.RejectCancellationAsync(
            cancellationRequestId, userId, request.Reason, ct));
    }

    [HttpPost("bookings/{bookingId:guid}/amendments")]
    public async Task<IActionResult> AmendBooking(
        Guid bookingId,
        [FromBody] AmendTourismBookingRequest request,
        CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        await _tourism.GetBookingAsync(bookingId, userId, canViewAll, ct);
        var amendmentId = await _bookingLifecycle.AmendBookingAsync(bookingId, userId, request, ct);
        return StatusCode(StatusCodes.Status201Created, new { id = amendmentId });
    }

    [HttpGet("bookings/{bookingId:guid}/amendments")]
    public async Task<IActionResult> ListAmendments(Guid bookingId, CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return Unauthorized();
        var canViewAll = await CanViewAllBookingsAsync(userId, ct);
        await _tourism.GetBookingAsync(bookingId, userId, canViewAll, ct);
        return Ok(await _bookingLifecycle.ListAmendmentsAsync(bookingId, ct));
    }

    [HttpPost("bookings/{bookingId:guid}/settle")]
    public async Task<IActionResult> SettleBooking(Guid bookingId, CancellationToken ct)
    {
        if (!await HasFinanceJobRoleAsync(ct))
            return Forbid();
        await _bookingLifecycle.SettleBookingAsync(bookingId, ct);
        return NoContent();
    }

    private bool TryGetUserId(out Guid userId) =>
        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out userId);

    private async Task<bool> CanViewSalesPipelineAsync(Guid userId, CancellationToken ct)
    {
        if (User.IsInRole(nameof(UserRole.Owner)) || User.IsInRole(nameof(UserRole.Manager)))
            return true;
        return await _db.UserAccounts.AsNoTracking()
            .Where(account => account.Id == userId)
            .SelectMany(account => account.JobRoleAssignments)
            .AnyAsync(assignment => assignment.JobRole == nameof(TenantJobRole.TourismSalesManager), ct);
    }

    private async Task<bool> CanViewAllBookingsAsync(Guid userId, CancellationToken ct)
    {
        if (User.IsInRole(nameof(UserRole.Owner)) || User.IsInRole(nameof(UserRole.Manager)))
            return true;
        return await _db.UserAccounts.AsNoTracking()
            .Where(account => account.Id == userId)
            .SelectMany(account => account.JobRoleAssignments)
            .AnyAsync(assignment =>
                assignment.JobRole == nameof(TenantJobRole.TourismSalesManager)
                || assignment.JobRole == nameof(TenantJobRole.TourismCustomerService)
                || assignment.JobRole == nameof(TenantJobRole.Finance), ct);
    }

    private async Task<bool> HasFinanceJobRoleAsync(CancellationToken ct)
    {
        if (!TryGetUserId(out var userId))
            return false;
        return await _db.UserAccounts.AsNoTracking()
            .Where(account => account.Id == userId)
            .SelectMany(account => account.JobRoleAssignments)
            .AnyAsync(assignment => assignment.JobRole == nameof(TenantJobRole.Finance), ct);
    }
}
