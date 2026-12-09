using System.Text.Json;
using HospitalitySaaS.Application.Fleet;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed record TourismResourceAssignmentRequest(
    string ResourceRole,
    Guid? StaffMemberId,
    Guid? FleetDriverId,
    Guid? FleetVehicleId);

public sealed record TourismGuideTraveler(
    Guid TravelerId,
    Guid BookingId,
    string BookingReference,
    string FirstName,
    string LastName,
    string? Phone,
    string? EmergencyContactName,
    string? EmergencyContactPhone,
    string CheckInStatus);

public sealed record TourismManifestItem(
    Guid BookingId,
    string BookingReference,
    string BookingStatus,
    IReadOnlyList<TourismGuideTraveler> Travelers);

public sealed record TourismAssignedDeparture(
    TourismDeparture Departure,
    string PackageName,
    IReadOnlyList<TourismItineraryDay> Itinerary,
    IReadOnlyList<TourismGuideTraveler> Manifest);

public sealed record TourismIncidentRequest(
    Guid DepartureId,
    Guid? BookingId,
    string Severity,
    string Description);

public sealed record TourismOnTripExpenseRequest(
    Guid DepartureId,
    decimal Amount,
    string CurrencyCode,
    string Description);

public sealed record TourismFeedbackRequest(
    Guid BookingId,
    Guid? TravelerId,
    int Rating,
    string? Comment);

public sealed class TourismOperationsService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;
    private readonly FleetManagementService _fleet;

    public TourismOperationsService(
        AppDbContext db,
        TourismAccessService access,
        FleetManagementService fleet)
    {
        _db = db;
        _access = access;
        _fleet = fleet;
    }

    public async Task<Guid> AssignResourceAsync(
        Guid departureId,
        TourismResourceAssignmentRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var role = request.ResourceRole.Trim();
        if (role is not ("Guide" or "Driver" or "Vehicle"))
            throw new ArgumentException("Resource role must be Guide, Driver, or Vehicle.", nameof(request));
        var validRequest = role switch
        {
            "Guide" => request.StaffMemberId is not null
                && request.FleetDriverId is null && request.FleetVehicleId is null,
            "Driver" => request.StaffMemberId is null
                && request.FleetDriverId is not null && request.FleetVehicleId is null,
            "Vehicle" => request.StaffMemberId is null && request.FleetDriverId is null
                && request.FleetVehicleId is not null,
            _ => false
        };
        if (!validRequest)
            throw new ArgumentException("Assignment resource must match the selected role.", nameof(request));

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await LockDepartureAsync(departureId, ct);
        if (departure.Status is not ("Draft" or "Open"))
            throw new InvalidOperationException("Resources can only be assigned before departure confirmation.");
        if (role == "Guide")
        {
            var staff = await _db.StaffMembers
                .FromSqlInterpolated($"SELECT * FROM staff_members WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.StaffMemberId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Staff member was not found.");
            if (!staff.IsActive || staff.EmploymentStatus != EmploymentStatus.Active)
                throw new InvalidOperationException("Only active staff can be assigned to a departure.");
            if (await HasStaffConflictAsync(staff.Id, role, departure, ct))
                throw new InvalidOperationException("Staff member is already assigned to an overlapping departure.");
        }
        else if (role == "Driver")
        {
            var driver = await _db.FleetDrivers
                .FromSqlInterpolated($"SELECT * FROM fleet_drivers WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.FleetDriverId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Fleet driver was not found.");
            if (driver.Status != FleetDriverStatus.Active
                || driver.LicenceExpiresOn < departure.EndsOn
                || driver.StaffMemberId is not Guid staffId
                || !await _db.StaffMembers.AnyAsync(staff =>
                    staff.Id == staffId && staff.IsActive && staff.EmploymentStatus == EmploymentStatus.Active, ct))
                throw new InvalidOperationException("Driver must be active, linked to active staff, and licensed through the departure.");
            if (await HasStaffConflictAsync(staffId, "Driver", departure, ct))
                throw new InvalidOperationException("Driver is already assigned to an overlapping departure.");
        }
        else
        {
            var vehicle = await _db.FleetVehicles
                .FromSqlInterpolated($"SELECT * FROM fleet_vehicles WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.FleetVehicleId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Fleet vehicle was not found.");
            if (vehicle.Status != FleetVehicleStatus.Active
                || vehicle.SeatingCapacity is not short seatingCapacity
                || seatingCapacity < departure.Capacity)
                throw new InvalidOperationException("Vehicle must be active and have sufficient seating capacity.");
        }

        var existing = await _db.TourismResourceAssignments
            .FirstOrDefaultAsync(item => item.DepartureId == departureId && item.ResourceRole == role, ct);
        if (existing is null)
        {
            existing = new TourismResourceAssignment
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                DepartureId = departureId,
                ResourceRole = role,
                AssignedAt = DateTimeOffset.UtcNow
            };
            _db.TourismResourceAssignments.Add(existing);
        }
        existing.StaffMemberId = request.StaffMemberId;
        existing.VehicleId = null;
        existing.FleetDriverId = request.FleetDriverId;
        existing.FleetVehicleId = request.FleetVehicleId;
        existing.AssignedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        if (role is "Driver" or "Vehicle")
        {
            var vehicleAssignment = role == "Vehicle"
                ? existing
                : await _db.TourismResourceAssignments.FirstOrDefaultAsync(item =>
                    item.DepartureId == departureId && item.ResourceRole == "Vehicle", ct);
            var driverAssignment = role == "Driver"
                ? existing
                : await _db.TourismResourceAssignments.FirstOrDefaultAsync(item =>
                    item.DepartureId == departureId && item.ResourceRole == "Driver", ct);
            await SyncFleetReservationAsync(departure, vehicleAssignment, driverAssignment, actorUserId, ct);
        }
        await transaction.CommitAsync(ct);
        return existing.Id;
    }

    public async Task<IReadOnlyList<TourismResourceAssignment>> ListResourceAssignmentsAsync(
        Guid? departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismResourceAssignments.AsNoTracking();
        if (departureId is Guid id)
            query = query.Where(assignment => assignment.DepartureId == id);
        return await query.OrderBy(assignment => assignment.DepartureId)
            .ThenBy(assignment => assignment.ResourceRole)
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<FleetVehicleSummary>> ListVehiclesAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _fleet.ListVehiclesAsync(ct);
    }

    public async Task<IReadOnlyList<FleetDriverSummary>> ListDriversAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _fleet.ListDriversAsync(ct);
    }

    public async Task<IReadOnlyList<TourismDeparture>> ListAssignedDeparturesAsync(
        Guid userId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var staffMemberId = await GetStaffMemberIdAsync(userId, ct);
        if (staffMemberId is null)
            return [];
        var departureIds = await _db.TourismResourceAssignments.AsNoTracking()
            .Where(assignment => assignment.StaffMemberId == staffMemberId
                || (assignment.FleetDriverId != null && _db.FleetDrivers.Any(driver =>
                    driver.Id == assignment.FleetDriverId && driver.StaffMemberId == staffMemberId)))
            .Select(assignment => assignment.DepartureId)
            .Distinct()
            .ToArrayAsync(ct);
        return await _db.TourismDepartures.AsNoTracking()
            .Where(departure => departureIds.Contains(departure.Id))
            .Where(departure => departure.Status != "Cancelled" && departure.Status != "Closed")
            .OrderBy(departure => departure.StartsOn)
            .ToListAsync(ct);
    }

    public async Task<TourismAssignedDeparture> GetAssignedDepartureAsync(
        Guid userId,
        Guid departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var staffMemberId = await GetStaffMemberIdAsync(userId, ct);
        if (staffMemberId is null || !await IsAssignedStaffAsync(staffMemberId.Value, departureId, ct))
            throw new KeyNotFoundException("Assigned departure was not found.");
        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == departureId, ct)
            ?? throw new KeyNotFoundException("Assigned departure was not found.");
        var package = await _db.TourismPackages.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == departure.PackageId, ct)
            ?? throw new KeyNotFoundException("Departure package was not found.");
        var itinerary = await _db.TourismItineraryDays.AsNoTracking()
            .Where(day => day.PackageId == package.Id)
            .OrderBy(day => day.DayNumber)
            .ToListAsync(ct);
        var bookings = await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.DepartureId == departureId && booking.Status != "Cancelled")
            .Select(booking => new { booking.Id, booking.BookingReference })
            .ToListAsync(ct);
        var bookingIds = bookings.Select(booking => booking.Id).ToArray();
        var travelers = await _db.TourismTravelers.AsNoTracking()
            .Where(traveler => bookingIds.Contains(traveler.BookingId))
            .Select(traveler => new
            {
                traveler.Id,
                traveler.BookingId,
                traveler.FirstName,
                traveler.LastName,
                traveler.Phone,
                traveler.EmergencyContactName,
                traveler.EmergencyContactPhone
            })
            .ToListAsync(ct);
        var travelerIds = travelers.Select(traveler => traveler.Id).ToArray();
        var checkIns = await _db.TourismTravelerCheckIns.AsNoTracking()
            .Where(checkIn => travelerIds.Contains(checkIn.TravelerId))
            .ToDictionaryAsync(checkIn => checkIn.TravelerId, checkIn => checkIn.Status, ct);
        var bookingReferences = bookings.ToDictionary(booking => booking.Id, booking => booking.BookingReference);
        var manifest = travelers
            .Select(traveler => new TourismGuideTraveler(
                traveler.Id,
                traveler.BookingId,
                bookingReferences[traveler.BookingId],
                traveler.FirstName,
                traveler.LastName,
                traveler.Phone,
                traveler.EmergencyContactName,
                traveler.EmergencyContactPhone,
                checkIns.TryGetValue(traveler.Id, out var status) ? status : "Pending"))
            .OrderBy(traveler => traveler.LastName)
            .ThenBy(traveler => traveler.FirstName)
            .ToArray();
        return new TourismAssignedDeparture(departure, package.Name, itinerary, manifest);
    }

    public async Task<Guid> RecordCheckInAsync(
        Guid userId,
        Guid travelerId,
        string status,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (status is not ("CheckedIn" or "NoShow"))
            throw new ArgumentException("Check-in status must be CheckedIn or NoShow.", nameof(status));
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var traveler = await _db.TourismTravelers
            .FromSqlInterpolated($"SELECT * FROM tourism_travelers WHERE tenant_id = {_db.CurrentTenantId} AND id = {travelerId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Traveler was not found.");
        var booking = await _db.TourismBookings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == traveler.BookingId, ct)
            ?? throw new KeyNotFoundException("Traveler booking was not found.");
        await EnsureAssignedAsync(userId, booking.DepartureId, ct);
        if (booking.Status is "Cancelled" or "CancellationRequested"
            || !await _db.TourismDepartures.AnyAsync(departure =>
                departure.Id == booking.DepartureId && departure.Status == "InOperation", ct))
            throw new InvalidOperationException("Traveler check-in is only available for active bookings during operation.");
        var existing = await _db.TourismTravelerCheckIns
            .FirstOrDefaultAsync(item => item.TravelerId == travelerId, ct);
        if (existing is not null)
        {
            if (existing.Status != status)
                throw new InvalidOperationException("Traveler already has a different check-in status.");
            return existing.Id;
        }
        var checkIn = new TourismTravelerCheckIn
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            TravelerId = travelerId,
            DepartureId = booking.DepartureId,
            RecordedByUserId = userId,
            Status = status,
            RecordedAt = DateTimeOffset.UtcNow
        };
        _db.TourismTravelerCheckIns.Add(checkIn);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return checkIn.Id;
    }

    public async Task CompleteStopAsync(
        Guid userId,
        Guid departureId,
        int dayNumber,
        int activityIndex,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (dayNumber < 1 || activityIndex < 0)
            throw new ArgumentOutOfRangeException(nameof(dayNumber));
        await EnsureAssignedAsync(userId, departureId, ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await LockDepartureAsync(departureId, ct);
        if (departure.Status != "InOperation")
            throw new InvalidOperationException("Stops can only be completed while the departure is in operation.");
        var day = await _db.TourismItineraryDays.AsNoTracking()
            .FirstOrDefaultAsync(item => item.PackageId == departure.PackageId
                && item.DayNumber == dayNumber, ct)
            ?? throw new KeyNotFoundException("Itinerary day was not found.");
        using var activities = JsonDocument.Parse(day.ActivitiesJson ?? "[]");
        if (activities.RootElement.ValueKind != JsonValueKind.Array
            || activityIndex >= activities.RootElement.GetArrayLength())
            throw new ArgumentOutOfRangeException(nameof(activityIndex), "Activity index is outside the itinerary day.");
        if (await _db.TourismStopCompletions.AnyAsync(item =>
                item.DepartureId == departureId
                && item.DayNumber == dayNumber
                && item.ActivityIndex == activityIndex, ct))
            return;
        _db.TourismStopCompletions.Add(new TourismStopCompletion
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = departureId,
            DayNumber = dayNumber,
            ActivityIndex = activityIndex,
            CompletedByUserId = userId,
            CompletedAt = DateTimeOffset.UtcNow
        });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    public async Task<Guid> CreateIncidentAsync(
        Guid userId,
        TourismIncidentRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await EnsureAssignedAsync(userId, request.DepartureId, ct);
        if (request.Severity is not ("Low" or "Medium" or "High" or "Critical"))
            throw new ArgumentException("Incident severity is invalid.", nameof(request));
        var description = request.Description.Trim();
        if (description.Length is < 1 or > 4000)
            throw new ArgumentException("Incident description must contain 1 to 4000 characters.", nameof(request));
        if (request.BookingId is Guid bookingId
            && !await _db.TourismBookings.AnyAsync(booking =>
                booking.Id == bookingId && booking.DepartureId == request.DepartureId, ct))
            throw new KeyNotFoundException("Booking does not belong to this departure.");
        var incident = new TourismIncident
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = request.DepartureId,
            BookingId = request.BookingId,
            ReportedByUserId = userId,
            Severity = request.Severity,
            Description = description,
            ReportedAt = DateTimeOffset.UtcNow
        };
        _db.TourismIncidents.Add(incident);
        await _db.SaveChangesAsync(ct);
        return incident.Id;
    }

    public async Task<IReadOnlyList<TourismIncident>> ListIncidentsAsync(
        Guid? departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismIncidents.AsNoTracking();
        if (departureId is Guid id)
            query = query.Where(incident => incident.DepartureId == id);
        return await query.Where(incident => incident.Status != "Resolved" && incident.Status != "Closed")
            .OrderByDescending(incident => incident.ReportedAt)
            .ToListAsync(ct);
    }

    public async Task ResolveIncidentAsync(Guid incidentId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var incident = await _db.TourismIncidents.FirstOrDefaultAsync(
            item => item.Id == incidentId, ct)
            ?? throw new KeyNotFoundException("Incident was not found.");
        if (incident.Status is "Resolved" or "Closed")
            return;
        incident.Status = "Resolved";
        incident.ResolvedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<Guid> CreateOnTripExpenseAsync(
        Guid userId,
        TourismOnTripExpenseRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await EnsureAssignedAsync(userId, request.DepartureId, ct);
        var currency = request.CurrencyCode.Trim().ToUpperInvariant();
        var description = request.Description.Trim();
        if (request.Amount <= 0 || decimal.Round(request.Amount, 2) != request.Amount
            || currency.Length != 3 || description.Length is < 1 or > 500)
            throw new ArgumentException("On-trip expense details are invalid.", nameof(request));
        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.DepartureId, ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        if (departure.Status != "InOperation")
            throw new InvalidOperationException("On-trip expenses can only be recorded during an active departure.");
        if (currency != departure.CurrencyCode)
            throw new InvalidOperationException("On-trip expenses must use the departure currency.");
        var expense = new TourismOnTripExpense
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = request.DepartureId,
            ReportedByUserId = userId,
            Amount = request.Amount,
            CurrencyCode = currency,
            Description = description,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismOnTripExpenses.Add(expense);
        await _db.SaveChangesAsync(ct);
        return expense.Id;
    }

    public async Task<Guid> CreateFeedbackAsync(
        Guid userId,
        TourismFeedbackRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.Rating is < 1 or > 5)
            throw new ArgumentOutOfRangeException(nameof(request), "Feedback rating must be from 1 to 5.");
        var booking = await _db.TourismBookings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.BookingId, ct)
            ?? throw new KeyNotFoundException("Booking was not found.");
        await EnsureAssignedAsync(userId, booking.DepartureId, ct);
        if (booking.Status is not ("Completed" or "NoShow"))
            throw new InvalidOperationException("Feedback can only be recorded after a departure is completed.");
        if (request.TravelerId is Guid travelerId
            && !await _db.TourismTravelers.AnyAsync(item =>
                item.Id == travelerId && item.BookingId == booking.Id, ct))
            throw new KeyNotFoundException("Traveler does not belong to this booking.");
        var feedback = new TourismFeedback
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            BookingId = booking.Id,
            TravelerId = request.TravelerId,
            Rating = request.Rating,
            Comment = request.Comment?.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismFeedback.Add(feedback);
        await _db.SaveChangesAsync(ct);
        return feedback.Id;
    }

    public async Task<Guid> CreateVoucherAsync(Guid bookingId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await _db.TourismBookings
            .FromSqlInterpolated($"SELECT * FROM tourism_bookings WHERE tenant_id = {_db.CurrentTenantId} AND id = {bookingId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Booking was not found.");
        if (booking.Status is "Cancelled" or "CancellationRequested" or "NoShow")
            throw new InvalidOperationException("Vouchers cannot be issued for a cancelled or cancelling booking.");
        var existing = await _db.TourismVouchers.FirstOrDefaultAsync(
            voucher => voucher.BookingId == bookingId && voucher.Status == "Issued", ct);
        if (existing is not null)
            return existing.Id;
        var voucher = new TourismVoucher
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            BookingId = bookingId,
            VoucherNumber = $"TV-{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}"[..20].ToUpperInvariant(),
            Status = "Issued",
            IssuedAt = DateTimeOffset.UtcNow
        };
        _db.TourismVouchers.Add(voucher);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return voucher.Id;
    }

    public async Task<IReadOnlyList<TourismVoucher>> ListVouchersAsync(
        Guid? bookingId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismVouchers.AsNoTracking();
        if (bookingId is Guid id)
            query = query.Where(voucher => voucher.BookingId == id);
        return await query.OrderByDescending(voucher => voucher.IssuedAt).ToListAsync(ct);
    }

    public async Task<IReadOnlyList<TourismManifestItem>> CreateManifestAsync(
        Guid departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (!await _db.TourismDepartures.AnyAsync(departure => departure.Id == departureId, ct))
            throw new KeyNotFoundException("Departure was not found.");
        var bookings = await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.DepartureId == departureId
                && booking.Status != "Cancelled"
                && booking.Status != "CancellationRequested")
            .Select(booking => new { booking.Id, booking.BookingReference, booking.Status })
            .OrderBy(booking => booking.BookingReference)
            .ToListAsync(ct);
        var bookingIds = bookings.Select(booking => booking.Id).ToArray();
        var travelers = await _db.TourismTravelers.AsNoTracking()
            .Where(traveler => bookingIds.Contains(traveler.BookingId))
            .Select(traveler => new
            {
                traveler.Id,
                traveler.BookingId,
                traveler.FirstName,
                traveler.LastName,
                traveler.Phone,
                traveler.EmergencyContactName,
                traveler.EmergencyContactPhone
            })
            .ToListAsync(ct);
        var travelerIds = travelers.Select(traveler => traveler.Id).ToArray();
        var checkIns = await _db.TourismTravelerCheckIns.AsNoTracking()
            .Where(checkIn => travelerIds.Contains(checkIn.TravelerId))
            .ToDictionaryAsync(checkIn => checkIn.TravelerId, checkIn => checkIn.Status, ct);
        return bookings.Select(booking => new TourismManifestItem(
                booking.Id,
                booking.BookingReference,
                booking.Status,
                travelers.Where(traveler => traveler.BookingId == booking.Id)
                    .OrderBy(traveler => traveler.LastName)
                    .ThenBy(traveler => traveler.FirstName)
                    .Select(traveler => new TourismGuideTraveler(
                        traveler.Id,
                        booking.Id,
                        booking.BookingReference,
                        traveler.FirstName,
                        traveler.LastName,
                        traveler.Phone,
                        traveler.EmergencyContactName,
                        traveler.EmergencyContactPhone,
                        checkIns.TryGetValue(traveler.Id, out var status) ? status : "Pending"))
                    .ToArray()))
            .ToArray();
    }

    public async Task StartDepartureAsync(Guid departureId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await LockDepartureAsync(departureId, ct);
        if (departure.Status != "Confirmed"
            || departure.StartsOn > DateOnly.FromDateTime(DateTime.UtcNow)
            || departure.EndsOn < DateOnly.FromDateTime(DateTime.UtcNow))
            throw new InvalidOperationException("Only a confirmed departure operating today can be started.");
        departure.Status = "InOperation";
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    public async Task CompleteDepartureAsync(
        Guid departureId,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await LockDepartureAsync(departureId, ct);
        if (departure.Status != "InOperation")
            throw new InvalidOperationException("Only an in-operation departure can be completed.");
        if (await _db.TourismIncidents.AnyAsync(incident =>
                incident.DepartureId == departureId && incident.Status != "Resolved" && incident.Status != "Closed", ct))
            throw new InvalidOperationException("Resolve open incidents before completing the departure.");
        var reservationId = await _db.TourismResourceAssignments
            .Where(assignment => assignment.DepartureId == departureId
                && assignment.ResourceRole == "Vehicle")
            .Select(assignment => assignment.FleetReservationId)
            .FirstOrDefaultAsync(ct);
        if (reservationId is Guid fleetReservationId)
        {
            var result = await _fleet.CompleteReservationAsync(fleetReservationId, actorUserId, ct);
            if (!result.Success)
                throw new InvalidOperationException(
                    result.Error ?? "The linked Fleet reservation could not be completed.");
        }
        departure.Status = "Completed";
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    private async Task<bool> HasStaffConflictAsync(
        Guid staffMemberId,
        string role,
        TourismDeparture departure,
        CancellationToken ct) =>
        await (from assignment in _db.TourismResourceAssignments.AsNoTracking()
               join other in _db.TourismDepartures.AsNoTracking()
                   on assignment.DepartureId equals other.Id
               where (assignment.StaffMemberId == staffMemberId
                    || (role == "Driver" && assignment.FleetDriverId != null
                        && _db.FleetDrivers.Any(driver =>
                            driver.Id == assignment.FleetDriverId
                            && driver.StaffMemberId == staffMemberId)))
                   && assignment.ResourceRole == role
                   && other.Id != departure.Id
                   && other.Status != "Cancelled"
                   && other.Status != "Closed"
                   && other.StartsOn <= departure.EndsOn
                   && other.EndsOn >= departure.StartsOn
               select assignment.Id).AnyAsync(ct);

    private async Task SyncFleetReservationAsync(
        TourismDeparture departure,
        TourismResourceAssignment? vehicleAssignment,
        TourismResourceAssignment? driverAssignment,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (vehicleAssignment?.FleetVehicleId is not Guid vehicleId)
            return;

        var driverId = driverAssignment?.FleetDriverId;
        if (driverId is null)
            return;
        FleetVehicleReservation? currentReservation = null;
        if (vehicleAssignment.FleetReservationId is Guid reservationId)
        {
            currentReservation = await _db.FleetVehicleReservations
                .FromSqlInterpolated($"SELECT * FROM fleet_vehicle_reservations WHERE tenant_id = {_db.CurrentTenantId} AND id = {reservationId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new InvalidOperationException("The linked fleet reservation was not found.");
            if (currentReservation.Status == FleetReservationStatus.Reserved
                && currentReservation.VehicleId == vehicleId
                && currentReservation.DriverId == driverId)
                return;
            if (currentReservation.Status == FleetReservationStatus.Completed)
                throw new InvalidOperationException("A completed fleet reservation cannot be changed.");
            if (currentReservation.Status == FleetReservationStatus.Reserved)
            {
                var cancellation = await _fleet.CancelReservationAsync(
                    currentReservation.Id, actorUserId, ct);
                if (!cancellation.Success)
                    throw new InvalidOperationException(
                        cancellation.Error ?? "The linked Fleet reservation could not be cancelled.");
            }
        }

        var startsAt = new DateTimeOffset(departure.StartsOn.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var endsAt = new DateTimeOffset(departure.EndsOn.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var result = await _fleet.CreateReservationAsync(
            new CreateFleetReservationRequest(
                Guid.NewGuid(),
                vehicleId,
                driverId,
                null,
                "Tourism",
                $"Tour departure {departure.Id}",
                startsAt,
                endsAt),
            actorUserId,
            ct);
        if (!result.Success || result.Value == Guid.Empty)
            throw new InvalidOperationException(result.Error ?? "Fleet reservation could not be created.");
        vehicleAssignment.FleetReservationId = result.Value;
        await _db.SaveChangesAsync(ct);
    }

    private async Task<Guid?> GetStaffMemberIdAsync(Guid userId, CancellationToken ct) =>
        await _db.UserAccounts.AsNoTracking()
            .Where(account => account.Id == userId)
            .Select(account => account.StaffMemberId)
            .FirstOrDefaultAsync(ct);

    private async Task EnsureAssignedAsync(Guid userId, Guid departureId, CancellationToken ct)
    {
        var staffMemberId = await GetStaffMemberIdAsync(userId, ct);
        if (staffMemberId is null || !await IsAssignedStaffAsync(staffMemberId.Value, departureId, ct))
            throw new UnauthorizedAccessException("Guide or driver is not assigned to this departure.");
    }

    private Task<bool> IsAssignedStaffAsync(Guid staffMemberId, Guid departureId, CancellationToken ct) =>
        _db.TourismResourceAssignments.AnyAsync(assignment =>
            assignment.DepartureId == departureId
            && (assignment.StaffMemberId == staffMemberId
                || (assignment.FleetDriverId != null && _db.FleetDrivers.Any(driver =>
                    driver.Id == assignment.FleetDriverId.Value && driver.StaffMemberId == staffMemberId))), ct);

    private async Task<TourismDeparture> LockDepartureAsync(Guid departureId, CancellationToken ct) =>
        await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {departureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
        ?? throw new KeyNotFoundException("Departure was not found.");

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }
}
