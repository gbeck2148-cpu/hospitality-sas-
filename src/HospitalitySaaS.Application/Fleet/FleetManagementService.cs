using System.Security.Cryptography;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Fleet;

public sealed record CreateFleetVehicleRequest(
    Guid IdempotencyKey,
    Guid? HomeVenueId,
    string Registration,
    string? Vin,
    string Make,
    string Model,
    short? ModelYear,
    FleetVehicleType Type,
    FleetFuelType FuelType,
    FleetOwnershipType Ownership,
    short? SeatingCapacity,
    decimal? LoadCapacityKg,
    decimal? TankCapacityLitres,
    decimal? AcquisitionCost,
    DateOnly? AcquiredOn,
    Guid? FixedAssetId,
    string? TelematicsDeviceId,
    string? CostCentreCode);

public sealed record CreateFleetDriverRequest(
    Guid IdempotencyKey,
    Guid? StaffMemberId,
    string? ExternalName,
    string? ExternalContractorReference,
    string LicenceClass,
    string LicenceNumber,
    DateOnly LicenceExpiresOn,
    IReadOnlyCollection<string> Endorsements,
    IReadOnlyCollection<FleetVehicleType> VehicleQualifications);

public sealed record CreateFleetDocumentRequest(
    Guid IdempotencyKey,
    Guid? VehicleId,
    Guid? DriverId,
    FleetDocumentType Type,
    string Issuer,
    string DocumentNumber,
    DateOnly EffectiveOn,
    DateOnly ExpiresOn,
    Guid? FileUploadId);

public sealed record CreateFleetReservationRequest(
    Guid IdempotencyKey,
    Guid VehicleId,
    Guid? DriverId,
    Guid? VenueId,
    string Department,
    string Purpose,
    DateTimeOffset StartsAt,
    DateTimeOffset EndsAt);

public sealed record CreateFleetTripRequest(
    Guid IdempotencyKey,
    Guid? VenueId,
    Guid VehicleId,
    Guid DriverId,
    Guid ReservationId,
    FleetTripPurpose Purpose,
    string Origin,
    string Destination,
    DateTimeOffset PlannedStartAt,
    DateTimeOffset? PlannedEndAt,
    decimal? PassengerCount,
    decimal? LoadKg,
    Guid? HotelReservationId,
    Guid? PurchaseOrderId,
    Guid? GoodsReceiptId,
    Guid? ShiftAssignmentId,
    bool IsComplimentary);

public sealed record FleetVehicleSummary(
    Guid Id,
    Guid? HomeVenueId,
    string Registration,
    string? Vin,
    string Make,
    string Model,
    short? ModelYear,
    FleetVehicleType Type,
    FleetFuelType FuelType,
    FleetOwnershipType Ownership,
    FleetVehicleStatus Status,
    decimal OdometerKm,
    decimal EngineHours,
    decimal? AcquisitionCost,
    DateOnly? AcquiredOn,
    short? SeatingCapacity = null);

public sealed record FleetDriverSummary(
    Guid Id,
    Guid? StaffMemberId,
    string? ExternalName,
    string LicenceClass,
    DateOnly LicenceExpiresOn,
    FleetDriverStatus Status,
    string? StaffMemberName = null,
    bool StaffMemberIsActive = false);

public sealed record FleetTripSummary(
    Guid Id,
    Guid VehicleId,
    Guid DriverId,
    Guid ReservationId,
    FleetTripPurpose Purpose,
    string Origin,
    string Destination,
    DateTimeOffset PlannedStartAt,
    FleetTripStatus Status,
    decimal StartOdometerKm,
    decimal? EndOdometerKm);

public sealed record FleetOperationResult<T>(bool Success, string? Error, T? Value = default);

public sealed class FleetManagementService
{
    private static readonly FleetDocumentType[] RequiredVehicleDocuments =
    [
        FleetDocumentType.Insurance,
        FleetDocumentType.Registration,
        FleetDocumentType.Inspection
    ];

    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IDataProtector _licenceProtector;

    public FleetManagementService(
        AppDbContext db,
        ITenantContext tenantContext,
        IDataProtectionProvider dataProtectionProvider)
    {
        _db = db;
        _tenantContext = tenantContext;
        _licenceProtector = dataProtectionProvider.CreateProtector("HospitalitySaaS.Fleet.DriverLicence.v1");
    }

    public async Task<IReadOnlyList<FleetVehicleSummary>> ListVehiclesAsync(CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return [];

        return await _db.FleetVehicles.AsNoTracking()
            .OrderBy(vehicle => vehicle.Registration)
            .Select(vehicle => new FleetVehicleSummary(
                vehicle.Id,
                vehicle.HomeVenueId,
                vehicle.Registration,
                vehicle.Vin,
                vehicle.Make,
                vehicle.Model,
                vehicle.ModelYear,
                vehicle.Type,
                vehicle.FuelType,
                vehicle.Ownership,
                vehicle.Status,
                vehicle.OdometerKm,
                vehicle.EngineHours,
                vehicle.AcquisitionCost,
                vehicle.AcquiredOn,
                vehicle.SeatingCapacity))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<FleetDriverSummary>> ListDriversAsync(CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return [];

        return await _db.FleetDrivers.AsNoTracking()
            .OrderBy(driver => driver.StaffMemberId == null)
            .ThenBy(driver => driver.ExternalName)
            .Select(driver => new FleetDriverSummary(
                driver.Id,
                driver.StaffMemberId,
                driver.ExternalName,
                driver.LicenceClass,
                driver.LicenceExpiresOn,
                driver.Status,
                _db.StaffMembers
                    .Where(staff => staff.Id == driver.StaffMemberId && staff.TenantId == driver.TenantId)
                    .Select(staff => staff.FirstName + " " + staff.LastName)
                    .FirstOrDefault(),
                _db.StaffMembers
                    .Where(staff => staff.Id == driver.StaffMemberId && staff.TenantId == driver.TenantId)
                    .Select(staff => staff.IsActive && staff.EmploymentStatus == EmploymentStatus.Active)
                    .FirstOrDefault()))
            .ToListAsync(ct);
    }

    public async Task<FleetOperationResult<FleetVehicleSummary>> CreateVehicleAsync(
        CreateFleetVehicleRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<FleetVehicleSummary>("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty)
            return Fail<FleetVehicleSummary>("An idempotency key is required.");
        if (string.IsNullOrWhiteSpace(request.Registration))
            return Fail<FleetVehicleSummary>("A vehicle registration is required.");
        if (request.FixedAssetId is not null)
            return Fail<FleetVehicleSummary>("Fixed-asset linking is unavailable until fixed-asset accounting is implemented.");

        var registration = request.Registration.Trim().ToUpperInvariant();
        var normalized = request with { Registration = registration, Vin = NormalizeOptional(request.Vin) };
        var requestHash = Hash(normalized);
        var replay = await _db.FleetVehicles.AsNoTracking()
            .FirstOrDefaultAsync(vehicle => vehicle.IdempotencyKey == request.IdempotencyKey, ct);
        if (replay is not null)
            return replay.RequestHash == requestHash
                ? Ok(ToSummary(replay))
                : Fail<FleetVehicleSummary>("The idempotency key was already used with a different request.");

        if (registration.Length is 0 or > 32
            || string.IsNullOrWhiteSpace(request.Make)
            || string.IsNullOrWhiteSpace(request.Model)
            || !Enum.IsDefined(request.Type)
            || !Enum.IsDefined(request.FuelType)
            || !Enum.IsDefined(request.Ownership)
            || request.ModelYear is < 1886 or > 2200
            || request.SeatingCapacity is < 0
            || request.LoadCapacityKg is < 0
            || request.TankCapacityLitres is <= 0
            || request.AcquisitionCost is < 0)
            return Fail<FleetVehicleSummary>("Vehicle details are invalid.");

        if (request.HomeVenueId is Guid venueId
            && !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return Fail<FleetVehicleSummary>("The selected home venue was not found for this tenant.");

        var now = DateTimeOffset.UtcNow;
        var vehicle = new FleetVehicle
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            HomeVenueId = request.HomeVenueId,
            Registration = registration,
            Vin = normalized.Vin,
            Make = request.Make.Trim(),
            Model = request.Model.Trim(),
            ModelYear = request.ModelYear,
            Type = request.Type,
            FuelType = request.FuelType,
            Ownership = request.Ownership,
            SeatingCapacity = request.SeatingCapacity,
            LoadCapacityKg = request.LoadCapacityKg,
            TankCapacityLitres = request.TankCapacityLitres,
            AcquisitionCost = request.AcquisitionCost,
            AcquiredOn = request.AcquiredOn,
            FixedAssetId = request.FixedAssetId,
            TelematicsDeviceId = NormalizeOptional(request.TelematicsDeviceId),
            CostCentreCode = NormalizeOptional(request.CostCentreCode),
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.FleetVehicles.Add(vehicle);
        AddAudit(tenantId, actorUserId, "Vehicle", vehicle.Id, "Created", null, ToSummary(vehicle));

        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(vehicle).State = EntityState.Detached;
            DetachAudit(vehicle.Id);
            var concurrentReplay = await _db.FleetVehicles.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReplay is not null)
                return concurrentReplay.RequestHash == requestHash
                    ? Ok(ToSummary(concurrentReplay))
                    : Fail<FleetVehicleSummary>("The idempotency key was already used with a different request.");
            return Fail<FleetVehicleSummary>("A vehicle with this registration already exists for the tenant.");
        }

        return Ok(ToSummary(vehicle));
    }

    public async Task<FleetOperationResult<FleetDriverSummary>> CreateDriverAsync(
        CreateFleetDriverRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<FleetDriverSummary>("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty)
            return Fail<FleetDriverSummary>("An idempotency key is required.");
        if (request.Endorsements is null || request.VehicleQualifications is null)
            return Fail<FleetDriverSummary>("Driver endorsements and vehicle qualifications are required.");
        if (string.IsNullOrWhiteSpace(request.LicenceClass)
            || string.IsNullOrWhiteSpace(request.LicenceNumber))
            return Fail<FleetDriverSummary>("A licence class and number are required.");

        var endorsements = request.Endorsements
            .Where(item => !string.IsNullOrWhiteSpace(item))
            .Select(item => item.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Order(StringComparer.OrdinalIgnoreCase)
            .ToArray();
        var qualifications = request.VehicleQualifications.Distinct().Order().ToArray();
        var normalized = request with
        {
            ExternalName = NormalizeOptional(request.ExternalName),
            ExternalContractorReference = NormalizeOptional(request.ExternalContractorReference),
            LicenceClass = request.LicenceClass.Trim(),
            LicenceNumber = request.LicenceNumber.Trim(),
            Endorsements = endorsements,
            VehicleQualifications = qualifications
        };
        var requestHash = Hash(normalized);
        var replay = await _db.FleetDrivers.AsNoTracking()
            .FirstOrDefaultAsync(driver => driver.IdempotencyKey == request.IdempotencyKey, ct);
        if (replay is not null)
            return replay.RequestHash == requestHash
                ? Ok(ToSummary(replay))
                : Fail<FleetDriverSummary>("The idempotency key was already used with a different request.");

        if (string.IsNullOrWhiteSpace(request.LicenceClass)
            || string.IsNullOrWhiteSpace(request.LicenceNumber)
            || request.LicenceExpiresOn < DateOnly.FromDateTime(DateTime.UtcNow)
            || request.VehicleQualifications is null
            || qualifications.Length == 0
            || (request.StaffMemberId is null) == string.IsNullOrWhiteSpace(request.ExternalName))
            return Fail<FleetDriverSummary>("Driver details are invalid or the licence is expired.");

        if (request.StaffMemberId is Guid staffMemberId
            && !await _db.StaffMembers.AnyAsync(staff =>
                staff.Id == staffMemberId && staff.TenantId == tenantId && staff.IsActive, ct))
            return Fail<FleetDriverSummary>("The selected employee was not found or is inactive for this tenant.");

        var driver = new FleetDriver
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            StaffMemberId = request.StaffMemberId,
            ExternalName = normalized.ExternalName,
            ExternalContractorReference = normalized.ExternalContractorReference,
            LicenceClass = normalized.LicenceClass,
            LicenceNumberCiphertext = _licenceProtector.Protect(normalized.LicenceNumber),
            LicenceExpiresOn = normalized.LicenceExpiresOn,
            EndorsementsJson = JsonSerializer.Serialize(endorsements),
            VehicleQualificationsJson = JsonSerializer.Serialize(qualifications),
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FleetDrivers.Add(driver);
        AddAudit(tenantId, actorUserId, "Driver", driver.Id, "Created", null, ToSummary(driver));
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(driver).State = EntityState.Detached;
            DetachAudit(driver.Id);
            var concurrentReplay = await _db.FleetDrivers.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReplay is not null)
                return concurrentReplay.RequestHash == requestHash
                    ? Ok(ToSummary(concurrentReplay))
                    : Fail<FleetDriverSummary>("The idempotency key was already used with a different request.");
            return Fail<FleetDriverSummary>("The employee already has a fleet driver profile.");
        }
        return Ok(ToSummary(driver));
    }

    public async Task<FleetOperationResult<Guid>> CreateDocumentAsync(
        CreateFleetDocumentRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<Guid>("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty
            || (request.VehicleId is null) == (request.DriverId is null)
            || request.EffectiveOn > request.ExpiresOn
            || string.IsNullOrWhiteSpace(request.Issuer)
            || string.IsNullOrWhiteSpace(request.DocumentNumber)
            || !Enum.IsDefined(request.Type))
            return Fail<Guid>("Compliance document details are invalid.");

        var existing = await _db.FleetComplianceDocuments.AsNoTracking()
            .FirstOrDefaultAsync(document => document.IdempotencyKey == request.IdempotencyKey, ct);
        var requestHash = Hash(request);
        if (existing is not null)
            return existing.RequestHash == requestHash
                ? Ok(existing.Id)
                : Fail<Guid>("The idempotency key was already used with a different request.");
        if (request.VehicleId is Guid vehicleId
            && !await _db.FleetVehicles.AnyAsync(vehicle => vehicle.Id == vehicleId, ct))
            return Fail<Guid>("The vehicle was not found for this tenant.");
        if (request.DriverId is Guid driverId
            && !await _db.FleetDrivers.AnyAsync(driver => driver.Id == driverId, ct))
            return Fail<Guid>("The driver was not found for this tenant.");
        if (request.FileUploadId is Guid fileId
            && !await _db.FileUploads.AnyAsync(file => file.Id == fileId, ct))
            return Fail<Guid>("The attachment was not found for this tenant.");

        var document = new FleetComplianceDocument
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VehicleId = request.VehicleId,
            DriverId = request.DriverId,
            Type = request.Type,
            Issuer = request.Issuer.Trim(),
            DocumentNumber = request.DocumentNumber.Trim(),
            EffectiveOn = request.EffectiveOn,
            ExpiresOn = request.ExpiresOn,
            FileUploadId = request.FileUploadId,
            RenewalStatus = request.ExpiresOn < DateOnly.FromDateTime(DateTime.UtcNow) ? "Expired" : "Current",
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FleetComplianceDocuments.Add(document);
        AddAudit(tenantId, actorUserId, "ComplianceDocument", document.Id, "Created", null,
            new { document.Type, document.VehicleId, document.DriverId, document.ExpiresOn, document.FileUploadId });
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(document).State = EntityState.Detached;
            DetachAudit(document.Id);
            var concurrentReplay = await _db.FleetComplianceDocuments.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReplay is not null)
                return concurrentReplay.RequestHash == requestHash
                    ? Ok(concurrentReplay.Id)
                    : Fail<Guid>("The idempotency key was already used with a different request.");
            return Fail<Guid>("The compliance document could not be created.");
        }
        return Ok(document.Id);
    }

    public async Task<FleetOperationResult<Guid>> CreateReservationAsync(
        CreateFleetReservationRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<Guid>("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty
            || request.EndsAt <= request.StartsAt
            || string.IsNullOrWhiteSpace(request.Purpose))
            return Fail<Guid>("Reservation details are invalid.");

        var normalized = request with
        {
            Department = NormalizeOptional(request.Department) ?? string.Empty,
            Purpose = request.Purpose.Trim()
        };
        var requestHash = Hash(normalized);
        var replay = await _db.FleetVehicleReservations.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
        if (replay is not null)
            return replay.RequestHash == requestHash
                ? Ok(replay.Id)
                : Fail<Guid>("The idempotency key was already used with a different request.");

        var vehicle = await _db.FleetVehicles.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.VehicleId, ct);
        if (vehicle is null || vehicle.Status != FleetVehicleStatus.Active)
            return Fail<Guid>("The vehicle was not found or is not active.");

        if (request.DriverId is Guid driverId)
        {
            var driver = await _db.FleetDrivers.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == driverId, ct);
            if (driver is null || driver.Status != FleetDriverStatus.Active
                || !await HasValidDispatchDocumentsAsync(vehicle.Id, driver, ct))
                return Fail<Guid>("The driver or required vehicle/driver compliance documents are invalid.");
            if (!HasVehicleQualification(driver, vehicle.Type))
                return Fail<Guid>("The driver is not qualified to operate this vehicle type.");
        }
        else if (!await HasValidVehicleDocumentsAsync(vehicle.Id, ct))
        {
            return Fail<Guid>("The vehicle is missing current mandatory compliance documents.");
        }

        if (request.VenueId is Guid venueId
            && !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return Fail<Guid>("The selected venue was not found for this tenant.");

        var reservation = new FleetVehicleReservation
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VehicleId = request.VehicleId,
            DriverId = request.DriverId,
            VenueId = request.VenueId,
            Department = normalized.Department,
            Purpose = normalized.Purpose,
            StartsAt = request.StartsAt,
            EndsAt = request.EndsAt,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FleetVehicleReservations.Add(reservation);
        AddAudit(tenantId, actorUserId, "VehicleReservation", reservation.Id, "Created", null,
            new { reservation.VehicleId, reservation.DriverId, reservation.StartsAt, reservation.EndsAt });

        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.ExclusionViolation })
        {
            _db.Entry(reservation).State = EntityState.Detached;
            DetachAudit(reservation.Id);
            return Fail<Guid>("The vehicle or driver is already reserved during this time.");
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(reservation).State = EntityState.Detached;
            DetachAudit(reservation.Id);
            var concurrentReplay = await _db.FleetVehicleReservations.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReplay is not null)
                return concurrentReplay.RequestHash == requestHash
                    ? Ok(concurrentReplay.Id)
                    : Fail<Guid>("The idempotency key was already used with a different request.");
            return Fail<Guid>("The reservation could not be created because it conflicts with another booking.");
        }
        return Ok(reservation.Id);
    }

    public async Task<FleetOperationResult<Guid>> CancelReservationAsync(
        Guid reservationId,
        Guid actorUserId,
        CancellationToken ct)
    {
        return await TransitionReservationAsync(
            reservationId, actorUserId, FleetReservationStatus.Cancelled, ct);
    }

    public async Task<FleetOperationResult<Guid>> CompleteReservationAsync(
        Guid reservationId,
        Guid actorUserId,
        CancellationToken ct)
    {
        return await TransitionReservationAsync(
            reservationId, actorUserId, FleetReservationStatus.Completed, ct);
    }

    private async Task<FleetOperationResult<Guid>> TransitionReservationAsync(
        Guid reservationId,
        Guid actorUserId,
        FleetReservationStatus targetStatus,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<Guid>("No tenant resolved for this request.");

        await using var transaction = _db.Database.CurrentTransaction is null
            ? await _db.Database.BeginTransactionAsync(ct)
            : null;
        var reservation = await _db.FleetVehicleReservations
            .FromSqlInterpolated($"SELECT * FROM fleet_vehicle_reservations WHERE id = {reservationId} AND tenant_id = {tenantId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (reservation is null)
            return Fail<Guid>("Reservation not found.");
        if (reservation.Status == targetStatus)
            return Ok(reservation.Id);
        if (reservation.Status != FleetReservationStatus.Reserved)
            return Fail<Guid>($"Only reserved bookings can be {targetStatus.ToString().ToLowerInvariant()}.");
        if (await _db.FleetTrips.AsNoTracking().AnyAsync(trip =>
                trip.ReservationId == reservation.Id && trip.Status == FleetTripStatus.Dispatched, ct))
            return Fail<Guid>($"An active dispatched trip must be completed before the reservation can be {targetStatus.ToString().ToLowerInvariant()}.");

        var before = new
        {
            reservation.Status,
            reservation.VehicleId,
            reservation.DriverId,
            reservation.StartsAt,
            reservation.EndsAt
        };
        reservation.Status = targetStatus;
        AddAudit(tenantId, actorUserId, "VehicleReservation", reservation.Id, targetStatus.ToString(), before,
            new
            {
                reservation.Status,
                reservation.VehicleId,
                reservation.DriverId,
                reservation.StartsAt,
                reservation.EndsAt
            });
        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return Ok(reservation.Id);
    }

    public async Task<FleetOperationResult<FleetTripSummary>> CreateTripAsync(
        CreateFleetTripRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<FleetTripSummary>("No tenant resolved for this request.");
        if (request.IdempotencyKey == Guid.Empty
            || !Enum.IsDefined(request.Purpose)
            || string.IsNullOrWhiteSpace(request.Origin)
            || string.IsNullOrWhiteSpace(request.Destination)
            || request.PlannedEndAt is DateTimeOffset plannedEnd && plannedEnd <= request.PlannedStartAt
            || request.PassengerCount is < 0
            || request.LoadKg is < 0)
            return Fail<FleetTripSummary>("Trip details are invalid.");
        if (request.Purpose == FleetTripPurpose.GuestTransfer
            && (request.HotelReservationId is null || !request.IsComplimentary))
            return Fail<FleetTripSummary>("A guest trip must link a PMS reservation and remain complimentary until folio charging is integrated.");
        if (request.Purpose is FleetTripPurpose.SupplierPickup or FleetTripPurpose.Delivery
            && request.PurchaseOrderId is null && request.GoodsReceiptId is null)
            return Fail<FleetTripSummary>("Supplier pickup and delivery trips must link a purchase order or goods receipt.");

        var requestHash = Hash(request);
        var replay = await _db.FleetTrips.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
        if (replay is not null)
            return replay.RequestHash == requestHash
                ? Ok(ToSummary(replay))
                : Fail<FleetTripSummary>("The idempotency key was already used with a different request.");

        var reservation = await _db.FleetVehicleReservations.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.ReservationId
                && item.VehicleId == request.VehicleId
                && item.DriverId == request.DriverId
                && item.Status == FleetReservationStatus.Reserved, ct);
        if (reservation is null
            || request.PlannedStartAt < reservation.StartsAt
            || request.PlannedStartAt >= reservation.EndsAt
            || request.PlannedEndAt is DateTimeOffset end && end > reservation.EndsAt)
            return Fail<FleetTripSummary>("A matching reservation covering the planned trip is required.");

        if (request.VenueId is Guid venueId
            && !await _db.Venues.AnyAsync(venue => venue.Id == venueId && venue.TenantId == tenantId, ct))
            return Fail<FleetTripSummary>("The selected venue was not found for this tenant.");
        if (request.HotelReservationId is Guid hotelReservationId
            && !await _db.HotelReservations.AnyAsync(item => item.Id == hotelReservationId, ct))
            return Fail<FleetTripSummary>("The hotel reservation was not found for this tenant.");
        if (request.PurchaseOrderId is Guid purchaseOrderId
            && !await _db.PurchaseOrders.AnyAsync(item => item.Id == purchaseOrderId, ct))
            return Fail<FleetTripSummary>("The purchase order was not found for this tenant.");
        if (request.GoodsReceiptId is Guid receiptId
            && !await _db.PurchaseOrderReceipts.AnyAsync(item => item.Id == receiptId, ct))
            return Fail<FleetTripSummary>("The goods receipt was not found for this tenant.");
        if (request.ShiftAssignmentId is Guid shiftAssignmentId
            && !await _db.ShiftAssignments.AnyAsync(item => item.Id == shiftAssignmentId, ct))
            return Fail<FleetTripSummary>("The shift assignment was not found for this tenant.");

        var vehicle = await _db.FleetVehicles.AsNoTracking().FirstOrDefaultAsync(
            item => item.Id == request.VehicleId && item.Status == FleetVehicleStatus.Active, ct);
        if (vehicle is null)
            return Fail<FleetTripSummary>("The vehicle was not found or is not active.");

        var trip = new FleetTrip
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = request.VenueId,
            VehicleId = request.VehicleId,
            DriverId = request.DriverId,
            ReservationId = request.ReservationId,
            Purpose = request.Purpose,
            Origin = request.Origin.Trim(),
            Destination = request.Destination.Trim(),
            PlannedStartAt = request.PlannedStartAt,
            PlannedEndAt = request.PlannedEndAt,
            StartOdometerKm = vehicle.OdometerKm,
            PassengerCount = request.PassengerCount,
            LoadKg = request.LoadKg,
            HotelReservationId = request.HotelReservationId,
            PurchaseOrderId = request.PurchaseOrderId,
            GoodsReceiptId = request.GoodsReceiptId,
            ShiftAssignmentId = request.ShiftAssignmentId,
            IsComplimentary = request.IsComplimentary,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.FleetTrips.Add(trip);
        AddAudit(tenantId, actorUserId, "Trip", trip.Id, "Planned", null, ToSummary(trip));
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (ex.InnerException is PostgresException
               { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(trip).State = EntityState.Detached;
            DetachAudit(trip.Id);
            var concurrentReplay = await _db.FleetTrips.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (concurrentReplay is not null)
                return concurrentReplay.RequestHash == requestHash
                    ? Ok(ToSummary(concurrentReplay))
                    : Fail<FleetTripSummary>("The idempotency key was already used with a different request.");
            return Fail<FleetTripSummary>("The trip could not be created because it conflicts with another trip.");
        }
        return Ok(ToSummary(trip));
    }

    public async Task<FleetOperationResult<FleetTripSummary>> DispatchTripAsync(
        Guid tripId,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<FleetTripSummary>("No tenant resolved for this request.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var trip = await _db.FleetTrips
            .FromSqlInterpolated($"SELECT * FROM fleet_trips WHERE id = {tripId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (trip is null)
            return Fail<FleetTripSummary>("Trip not found.");
        if (trip.Status != FleetTripStatus.Planned)
            return Fail<FleetTripSummary>("Only planned trips can be dispatched.");

        var vehicle = await _db.FleetVehicles
            .FromSqlInterpolated($"SELECT * FROM fleet_vehicles WHERE id = {trip.VehicleId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        var driver = await _db.FleetDrivers.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == trip.DriverId, ct);
        if (vehicle is null || vehicle.Status != FleetVehicleStatus.Active
            || driver is null || driver.Status != FleetDriverStatus.Active
            || !await HasValidDispatchDocumentsAsync(trip.VehicleId, driver, ct)
            || !HasVehicleQualification(driver, vehicle.Type))
            return Fail<FleetTripSummary>("Dispatch is blocked by vehicle, driver, qualification, or compliance status.");

        var reservation = await _db.FleetVehicleReservations
            .FromSqlInterpolated($"SELECT * FROM fleet_vehicle_reservations WHERE id = {trip.ReservationId} AND tenant_id = {tenantId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        var now = DateTimeOffset.UtcNow;
        if (reservation is null || reservation.Status != FleetReservationStatus.Reserved
            || now < reservation.StartsAt || now >= reservation.EndsAt)
            return Fail<FleetTripSummary>("The reservation is not active at dispatch time.");

        var before = ToSummary(trip);
        trip.Status = FleetTripStatus.Dispatched;
        trip.ActualStartAt = now;
        trip.StartOdometerKm = vehicle.OdometerKm;
        _db.FleetOdometerReadings.Add(new FleetOdometerReading
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VehicleId = vehicle.Id,
            TripId = trip.Id,
            OdometerKm = vehicle.OdometerKm,
            EngineHours = vehicle.EngineHours,
            Source = "TripDispatch",
            RecordedByUserId = actorUserId,
            RecordedAt = now
        });
        AddAudit(tenantId, actorUserId, "Trip", trip.Id, "Dispatched", before,
            new { Status = trip.Status, trip.ActualStartAt, trip.StartOdometerKm });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Ok(ToSummary(trip));
    }

    public async Task<FleetOperationResult<FleetTripSummary>> CompleteTripAsync(
        Guid tripId,
        decimal endOdometerKm,
        decimal engineHours,
        Guid readingIdempotencyKey,
        Guid actorUserId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Fail<FleetTripSummary>("No tenant resolved for this request.");
        if (endOdometerKm < 0 || engineHours < 0 || readingIdempotencyKey == Guid.Empty)
            return Fail<FleetTripSummary>("Odometer, engine hours, and an idempotency key are required.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var trip = await _db.FleetTrips
            .FromSqlInterpolated($"SELECT * FROM fleet_trips WHERE id = {tripId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (trip is null)
            return Fail<FleetTripSummary>("Trip not found.");

        var priorReading = await _db.FleetOdometerReadings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == readingIdempotencyKey, ct);
        if (priorReading is not null)
        {
            if (trip.Status == FleetTripStatus.Completed
                && priorReading.TripId == trip.Id
                && priorReading.OdometerKm == endOdometerKm
                && priorReading.EngineHours == engineHours)
                return Ok(ToSummary(trip));
            return Fail<FleetTripSummary>("The odometer idempotency key has already been used.");
        }
        if (trip.Status != FleetTripStatus.Dispatched)
            return Fail<FleetTripSummary>("Only dispatched trips can be completed.");

        var vehicle = await _db.FleetVehicles
            .FromSqlInterpolated($"SELECT * FROM fleet_vehicles WHERE id = {trip.VehicleId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (vehicle is null || endOdometerKm < vehicle.OdometerKm || engineHours < vehicle.EngineHours)
            return Fail<FleetTripSummary>("Odometer and engine-hour readings must be monotonic.");

        var before = ToSummary(trip);
        var now = DateTimeOffset.UtcNow;
        trip.Status = FleetTripStatus.Completed;
        trip.ActualEndAt = now;
        trip.EndOdometerKm = endOdometerKm;
        vehicle.OdometerKm = endOdometerKm;
        vehicle.EngineHours = engineHours;
        vehicle.UpdatedAt = now;
        _db.FleetOdometerReadings.Add(new FleetOdometerReading
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VehicleId = vehicle.Id,
            TripId = trip.Id,
            OdometerKm = endOdometerKm,
            EngineHours = engineHours,
            Source = "TripCompletion",
            IdempotencyKey = readingIdempotencyKey,
            RecordedByUserId = actorUserId,
            RecordedAt = now
        });
        AddAudit(tenantId, actorUserId, "Trip", trip.Id, "Completed", before, ToSummary(trip));
        AddAudit(tenantId, actorUserId, "Vehicle", vehicle.Id, "OdometerUpdated",
            new { OdometerKm = vehicle.OdometerKm, EngineHours = vehicle.EngineHours },
            new { vehicle.OdometerKm, vehicle.EngineHours, vehicle.UpdatedAt });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return Ok(ToSummary(trip));
    }

    private async Task<bool> HasValidDispatchDocumentsAsync(Guid vehicleId, FleetDriver driver, CancellationToken ct)
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        return driver.LicenceExpiresOn >= today
            && await HasValidVehicleDocumentsAsync(vehicleId, ct)
            && !await _db.FleetComplianceDocuments.AsNoTracking().AnyAsync(document =>
                document.DriverId == driver.Id
                && (document.ExpiresOn < today || document.EffectiveOn > today), ct);
    }

    private void DetachAudit(Guid entityId)
    {
        foreach (var audit in _db.ChangeTracker.Entries<FleetAuditEvent>()
                     .Where(entry => entry.Entity.EntityId == entityId && entry.State == EntityState.Added))
            audit.State = EntityState.Detached;
    }

    private async Task<bool> HasValidVehicleDocumentsAsync(Guid vehicleId, CancellationToken ct)
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        foreach (var requiredType in RequiredVehicleDocuments)
        {
            var validDocumentExists = await _db.FleetComplianceDocuments.AsNoTracking().AnyAsync(document =>
                document.VehicleId == vehicleId
                && document.Type == requiredType
                && document.EffectiveOn <= today
                && document.ExpiresOn >= today
                && document.RenewalStatus != "Expired", ct);
            if (!validDocumentExists)
                return false;
        }
        return true;
    }

    private static bool HasVehicleQualification(FleetDriver driver, FleetVehicleType vehicleType)
    {
        var qualifications = JsonSerializer.Deserialize<FleetVehicleType[]>(driver.VehicleQualificationsJson) ?? [];
        return qualifications.Contains(vehicleType);
    }

    private void AddAudit(
        Guid tenantId,
        Guid actorUserId,
        string entityType,
        Guid entityId,
        string action,
        object? before,
        object? after)
    {
        _db.FleetAuditEvents.Add(new FleetAuditEvent
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ActorUserId = actorUserId,
            EntityType = entityType,
            EntityId = entityId,
            Action = action,
            BeforeValues = before is null ? null : JsonSerializer.Serialize(before),
            AfterValues = after is null ? null : JsonSerializer.Serialize(after),
            CreatedAt = DateTimeOffset.UtcNow
        });
    }

    private static string Hash<T>(T request) =>
        Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(request)));

    private static string? NormalizeOptional(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private static FleetVehicleSummary ToSummary(FleetVehicle vehicle) => new(
        vehicle.Id, vehicle.HomeVenueId, vehicle.Registration, vehicle.Vin, vehicle.Make,
        vehicle.Model, vehicle.ModelYear, vehicle.Type, vehicle.FuelType, vehicle.Ownership,
        vehicle.Status, vehicle.OdometerKm, vehicle.EngineHours, vehicle.AcquisitionCost,
        vehicle.AcquiredOn, vehicle.SeatingCapacity);

    private static FleetDriverSummary ToSummary(FleetDriver driver) => new(
        driver.Id, driver.StaffMemberId, driver.ExternalName, driver.LicenceClass,
        driver.LicenceExpiresOn, driver.Status);

    private static FleetTripSummary ToSummary(FleetTrip trip) => new(
        trip.Id, trip.VehicleId, trip.DriverId, trip.ReservationId!.Value, trip.Purpose,
        trip.Origin, trip.Destination, trip.PlannedStartAt, trip.Status,
        trip.StartOdometerKm, trip.EndOdometerKm);

    private static FleetOperationResult<T> Ok<T>(T value) => new(true, null, value);
    private static FleetOperationResult<T> Fail<T>(string error) => new(false, error);
}
