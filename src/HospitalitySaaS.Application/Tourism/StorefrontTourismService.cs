using System.Security.Cryptography;
using System.Text.Json;
using HospitalitySaaS.Application.Reservations;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Tourism;

public sealed record StorefrontTourismDepartureDto(
    Guid Id,
    DateOnly StartsOn,
    DateOnly EndsOn,
    int RemainingCapacity,
    string CurrencyCode,
    decimal PricePerTraveler);

public sealed record StorefrontTourismPackageDto(
    Guid Id,
    string Name,
    string? Description,
    int DurationDays,
    string CurrencyCode,
    string DestinationName,
    string? CountryCode,
    decimal DepositPercentage,
    IReadOnlyList<StorefrontTourismDepartureDto> Departures);

public sealed record StorefrontTourismTravelerRequest(
    string FirstName,
    string LastName,
    DateOnly? DateOfBirth,
    string? Email,
    string? Phone);

public sealed record CreateStorefrontTourismBookingRequest(
    Guid IdempotencyKey,
    Guid DepartureId,
    IReadOnlyList<StorefrontTourismTravelerRequest> Travelers,
    BookingCollectionDetails? Collection = null);

public sealed record StorefrontTourismBookingDto(
    Guid Id,
    string BookingReference,
    string Status,
    string PackageName,
    string DestinationName,
    DateOnly StartsOn,
    DateOnly EndsOn,
    int TravelerCount,
    decimal TotalAmount,
    decimal DepositRequiredAmount,
    decimal AmountPaid,
    string CurrencyCode);

public sealed class StorefrontTourismService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;

    public StorefrontTourismService(AppDbContext db, TourismAccessService access)
    {
        _db = db;
        _access = access;
    }

    public async Task<IReadOnlyList<StorefrontTourismPackageDto>> GetCatalogAsync(CancellationToken ct)
    {
        var tenantId = _db.CurrentTenantId;
        if (!await _access.IsEnabledAsync(tenantId, ct))
            return [];

        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var departures = await (
            from departure in _db.TourismDepartures.AsNoTracking()
            join package in _db.TourismPackages.AsNoTracking()
                on departure.PackageId equals package.Id
            join destination in _db.TourismDestinations.AsNoTracking()
                on package.DestinationId equals destination.Id
            where departure.Status == "Open"
                && departure.StartsOn >= today
                && departure.Capacity > departure.ReservedTravelers
                && package.Status == "Published"
                && destination.IsActive
            orderby departure.StartsOn, package.Name
            select new
            {
                PackageId = package.Id,
                package.Name,
                package.Description,
                package.DurationDays,
                package.CurrencyCode,
                DestinationName = destination.Name,
                destination.CountryCode,
                DepartureId = departure.Id,
                departure.StartsOn,
                departure.EndsOn,
                RemainingCapacity = departure.Capacity - departure.ReservedTravelers,
                DepartureCurrencyCode = departure.CurrencyCode,
                departure.PricePerTraveler
            }).ToListAsync(ct);

        if (departures.Count == 0)
            return [];

        var depositPercentage = await _db.TourismTenantSettings.AsNoTracking()
            .Where(settings => settings.TenantId == tenantId)
            .Select(settings => (decimal?)settings.DefaultDepositPercentage)
            .FirstOrDefaultAsync(ct) ?? 30m;

        return departures
            .GroupBy(item => new
            {
                item.PackageId,
                item.Name,
                item.Description,
                item.DurationDays,
                item.CurrencyCode,
                item.DestinationName,
                item.CountryCode
            })
            .Select(group => new StorefrontTourismPackageDto(
                group.Key.PackageId,
                group.Key.Name,
                group.Key.Description,
                group.Key.DurationDays,
                group.Key.CurrencyCode,
                group.Key.DestinationName,
                group.Key.CountryCode,
                depositPercentage,
                group.Select(item => new StorefrontTourismDepartureDto(
                    item.DepartureId,
                    item.StartsOn,
                    item.EndsOn,
                    item.RemainingCapacity,
                    item.DepartureCurrencyCode,
                    item.PricePerTraveler)).ToArray()))
            .ToArray();
    }

    public async Task<IReadOnlyList<StorefrontTourismBookingDto>> ListCustomerBookingsAsync(
        Guid customerAccountId,
        CancellationToken ct)
    {
        var bookings = await (
            from booking in _db.TourismBookings.AsNoTracking()
            join departure in _db.TourismDepartures.AsNoTracking()
                on booking.DepartureId equals departure.Id
            join package in _db.TourismPackages.AsNoTracking()
                on departure.PackageId equals package.Id
            join destination in _db.TourismDestinations.AsNoTracking()
                on package.DestinationId equals destination.Id
            where booking.CustomerAccountId == customerAccountId
            orderby booking.CreatedAt descending
            select new StorefrontTourismBookingDto(
                booking.Id,
                booking.BookingReference,
                booking.Status,
                package.Name,
                destination.Name,
                departure.StartsOn,
                departure.EndsOn,
                booking.TravelerCount,
                booking.TotalAmount,
                booking.DepositRequiredAmount,
                booking.AmountPaid,
                booking.CurrencyCode)).ToListAsync(ct);
        return bookings;
    }

    public async Task<StorefrontTourismBookingDto> CreateBookingAsync(
        Guid customerAccountId,
        CreateStorefrontTourismBookingRequest request,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(request);
        var tenantId = _db.CurrentTenantId;
        if (!await _access.IsEnabledAsync(tenantId, ct))
            throw new UnauthorizedAccessException("Tour bookings are not enabled for this tenant.");
        if (request.IdempotencyKey == Guid.Empty || request.DepartureId == Guid.Empty
            || request.Travelers is null || request.Travelers.Count is < 1 or > 100)
            throw new ArgumentException("A departure, idempotency key, and 1 to 100 travelers are required.", nameof(request));

        var travelers = request.Travelers.Select(NormalizeTraveler).ToArray();
        var account = await _db.CustomerAccounts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == customerAccountId
                && item.TenantId == tenantId
                && item.IsActive
                && item.Status == CustomerAccountStatus.Approved, ct)
            ?? throw new UnauthorizedAccessException("An active, approved customer account is required to book a tour.");
        var requestHash = ComputeRequestHash(customerAccountId, request.DepartureId, travelers);

        var existing = await _db.TourismBookings.AsNoTracking()
            .FirstOrDefaultAsync(booking => booking.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
            return await GetIdempotentBookingAsync(existing, customerAccountId, requestHash, ct);

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {tenantId} AND id = {request.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("The selected departure is no longer available.");
        if (departure.Status != "Open" || departure.StartsOn < DateOnly.FromDateTime(DateTime.UtcNow))
            throw new InvalidOperationException("Only future, open departures can be booked.");
        if (travelers.Length > departure.Capacity - departure.ReservedTravelers)
            throw new InvalidOperationException("There is not enough remaining capacity for this group.");
        if (!await _db.TourismPackages.AnyAsync(package =>
                package.Id == departure.PackageId && package.Status == "Published", ct))
            throw new InvalidOperationException("The selected tour package is no longer published.");

        var ownerUserId = await _db.UserAccounts.AsNoTracking()
            .Where(user => user.TenantId == tenantId && user.IsActive && user.Role == UserRole.Owner)
            .OrderBy(user => user.CreatedAt)
            .Select(user => user.Id)
            .FirstOrDefaultAsync(ct);
        if (ownerUserId == Guid.Empty)
            throw new InvalidOperationException("The tenant needs an active owner account before accepting tour bookings.");

        var settings = await _db.TourismTenantSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == tenantId, ct);
        var total = decimal.Round(
            departure.PricePerTraveler * travelers.Length, 2, MidpointRounding.AwayFromZero);
        var deposit = TourismWorkflow.CalculateDeposit(
            total, settings?.DefaultDepositPercentage ?? 30m);
        var now = DateTimeOffset.UtcNow;
        var booking = new TourismBooking
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            DepartureId = departure.Id,
            OwnerUserId = ownerUserId,
            CustomerAccountId = account.Id,
            BookingReference = $"TR-{Guid.NewGuid():N}".ToUpperInvariant(),
            Status = deposit > 0 ? "Pending" : "Confirmed",
            CurrencyCode = departure.CurrencyCode,
            TotalAmount = total,
            DepositRequiredAmount = deposit,
            TravelerCount = travelers.Length,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CancellationPolicySnapshotJson = settings?.CancellationTiersJson ?? "[]",
            CreatedAt = now,
            UpdatedAt = now
        };
        departure.ReservedTravelers += travelers.Length;
        departure.UpdatedAt = now;
        _db.TourismBookings.Add(booking);
        _db.TourismTravelers.AddRange(travelers.Select(traveler => new TourismTraveler
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BookingId = booking.Id,
            FirstName = traveler.FirstName,
            LastName = traveler.LastName,
            DateOfBirth = traveler.DateOfBirth,
            Email = traveler.Email,
            Phone = traveler.Phone,
            CreatedAt = now
        }));

        try
        {
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
        }
        catch (DbUpdateException exception) when (IsUniqueViolation(exception))
        {
            await transaction.RollbackAsync(ct);
            _db.Entry(booking).State = EntityState.Detached;
            _db.Entry(departure).State = EntityState.Detached;
            var duplicate = await _db.TourismBookings.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (duplicate is null)
                throw;
            return await GetIdempotentBookingAsync(duplicate, customerAccountId, requestHash, ct);
        }

        return await GetBookingDtoAsync(booking.Id, ct);
    }

    private async Task<StorefrontTourismBookingDto> GetIdempotentBookingAsync(
        TourismBooking booking,
        Guid customerAccountId,
        string requestHash,
        CancellationToken ct)
    {
        if (booking.CustomerAccountId != customerAccountId
            || !string.Equals(booking.RequestHash, requestHash, StringComparison.Ordinal))
            throw new InvalidOperationException("This idempotency key was already used for a different tour booking.");
        return await GetBookingDtoAsync(booking.Id, ct);
    }

    private async Task<StorefrontTourismBookingDto> GetBookingDtoAsync(Guid bookingId, CancellationToken ct) =>
        await (
            from booking in _db.TourismBookings.AsNoTracking()
            join departure in _db.TourismDepartures.AsNoTracking()
                on booking.DepartureId equals departure.Id
            join package in _db.TourismPackages.AsNoTracking()
                on departure.PackageId equals package.Id
            join destination in _db.TourismDestinations.AsNoTracking()
                on package.DestinationId equals destination.Id
            where booking.Id == bookingId
            select new StorefrontTourismBookingDto(
                booking.Id,
                booking.BookingReference,
                booking.Status,
                package.Name,
                destination.Name,
                departure.StartsOn,
                departure.EndsOn,
                booking.TravelerCount,
                booking.TotalAmount,
                booking.DepositRequiredAmount,
                booking.AmountPaid,
                booking.CurrencyCode))
            .FirstAsync(ct);

    private static StorefrontTourismTravelerRequest NormalizeTraveler(StorefrontTourismTravelerRequest traveler)
    {
        if (traveler is null)
            throw new ArgumentException("Traveler details are required.", nameof(traveler));
        var firstName = traveler.FirstName?.Trim() ?? string.Empty;
        var lastName = traveler.LastName?.Trim() ?? string.Empty;
        if (firstName.Length is < 1 or > 100 || lastName.Length is < 1 or > 100
            || traveler.DateOfBirth > DateOnly.FromDateTime(DateTime.UtcNow)
            || traveler.Email?.Trim().Length > 254
            || traveler.Phone?.Trim().Length > 50)
            throw new ArgumentException("A traveler name, valid date of birth, email, or phone is invalid.", nameof(traveler));
        return traveler with
        {
            FirstName = firstName,
            LastName = lastName,
            Email = string.IsNullOrWhiteSpace(traveler.Email) ? null : traveler.Email.Trim(),
            Phone = string.IsNullOrWhiteSpace(traveler.Phone) ? null : traveler.Phone.Trim()
        };
    }

    private static string ComputeRequestHash(
        Guid customerAccountId,
        Guid departureId,
        IReadOnlyList<StorefrontTourismTravelerRequest> travelers)
    {
        var payload = JsonSerializer.SerializeToUtf8Bytes(new { customerAccountId, departureId, travelers });
        return Convert.ToHexString(SHA256.HashData(payload));
    }

    private static bool IsUniqueViolation(DbUpdateException exception) =>
        exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };
}
