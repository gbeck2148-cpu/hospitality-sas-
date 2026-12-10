using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Tourism;

public sealed record TourismPartnerAvailabilityItem(
    Guid DepartureId,
    string PackageCode,
    string PackageName,
    string DestinationName,
    DateOnly StartsOn,
    DateOnly EndsOn,
    int RemainingCapacity,
    string CurrencyCode,
    decimal? NetRatePerTraveler);

public sealed record CreateTourismPartnerBookingRequest(
    Guid IdempotencyKey,
    Guid DepartureId,
    int TravelerCount);

public sealed record SaveTourismPartnerRequest(
    Guid? Id,
    Guid SupplierId,
    string Name,
    string? ContactEmail,
    string? ContactPhone,
    decimal CommissionPercentage,
    bool MayViewNetRates,
    bool IsActive,
    IReadOnlyList<Guid>? UserAccountIds = null);

public sealed record TourismPartnerUserOption(
    Guid UserAccountId,
    string Email,
    Guid? PartnerId,
    string? PartnerName,
    bool HasExternalPartnerRole);

public sealed record TourismPartnerSupplierOption(Guid Id, string Name);

public sealed record TourismPartnerSummary(
    Guid Id,
    Guid? SupplierId,
    string Name,
    string? ContactEmail,
    string? ContactPhone,
    decimal CommissionPercentage,
    bool MayViewNetRates,
    bool IsActive,
    int ActiveUsers,
    IReadOnlyList<Guid> UserAccountIds);

public sealed record TourismPartnerBookingSummary(
    Guid Id,
    Guid DepartureId,
    string BookingReference,
    string Status,
    int TravelerCount,
    string CurrencyCode,
    decimal TotalAmount,
    decimal AmountPaid,
    decimal Balance,
    DateOnly DepartureStartsOn,
    DateOnly DepartureEndsOn,
    string PackageName);

public sealed record TourismPartnerProFormaInvoice(
    string DocumentType,
    Guid BookingId,
    string InvoiceNumber,
    string BookingReference,
    string PackageName,
    DateOnly InvoiceDate,
    DateOnly DepartureDate,
    int TravelerCount,
    string CurrencyCode,
    decimal Subtotal,
    decimal AmountPaid,
    decimal Balance,
    string Status);

public sealed record TourismPartnerCommissionStatement(
    Guid Id,
    Guid DepartureId,
    Guid ApInvoiceId,
    string CurrencyCode,
    decimal CommissionableAmount,
    decimal CommissionAmount,
    decimal InvoiceBalance,
    string InvoiceStatus,
    DateTimeOffset CreatedAt);

public sealed class TourismPartnerService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;

    public TourismPartnerService(AppDbContext db, TourismAccessService access)
    {
        _db = db;
        _access = access;
    }

    public async Task<IReadOnlyList<TourismPartnerSummary>> ListPartnersAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var partners = await _db.TourismPartners.AsNoTracking()
            .OrderBy(partner => partner.Name)
            .Select(partner => new
            {
                partner.Id,
                SupplierId = partner.SupplierId,
                partner.Name,
                partner.ContactEmail,
                partner.ContactPhone,
                partner.CommissionPercentage,
                partner.MayViewNetRates,
                partner.IsActive
            })
            .ToListAsync(ct);
        var partnerIds = partners.Select(partner => partner.Id).ToArray();
        var activeBindings = await _db.TourismPartnerUsers.AsNoTracking()
            .Where(user => partnerIds.Contains(user.PartnerId) && user.RevokedAt == null)
            .Select(user => new { user.PartnerId, user.UserAccountId })
            .ToListAsync(ct);

        return partners.Select(partner => new TourismPartnerSummary(
            partner.Id,
            partner.SupplierId,
            partner.Name,
            partner.ContactEmail,
            partner.ContactPhone,
            partner.CommissionPercentage,
            partner.MayViewNetRates,
            partner.IsActive,
            activeBindings.Count(binding => binding.PartnerId == partner.Id),
            activeBindings.Where(binding => binding.PartnerId == partner.Id)
                .Select(binding => binding.UserAccountId).ToArray())).ToArray();
    }

    public async Task<IReadOnlyList<TourismPartnerUserOption>> ListPortalUsersAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var users = await _db.UserAccounts.AsNoTracking()
            .Where(account => account.IsActive && (account.JobRoleAssignments.Any(assignment =>
                    assignment.JobRole == nameof(TenantJobRole.TourismExternalPartner))
                || _db.TourismPartnerUsers.Any(binding =>
                    binding.UserAccountId == account.Id && binding.RevokedAt == null)))
            .Select(account => new
            {
                UserAccountId = account.Id,
                account.Email,
                HasExternalPartnerRole = account.JobRoleAssignments.Any(assignment =>
                    assignment.JobRole == nameof(TenantJobRole.TourismExternalPartner)),
                PartnerId = _db.TourismPartnerUsers
                    .Where(binding => binding.UserAccountId == account.Id && binding.RevokedAt == null)
                    .Select(binding => (Guid?)binding.PartnerId)
                    .FirstOrDefault()
            })
            .OrderBy(account => account.Email)
            .ToListAsync(ct);
        var partnerIds = users.Where(user => user.PartnerId.HasValue)
            .Select(user => user.PartnerId!.Value).Distinct().ToArray();
        var partnerNames = await _db.TourismPartners.AsNoTracking()
            .Where(partner => partnerIds.Contains(partner.Id))
            .ToDictionaryAsync(partner => partner.Id, partner => partner.Name, ct);

        return users.Select(user => new TourismPartnerUserOption(
            user.UserAccountId,
            user.Email,
            user.PartnerId,
            user.PartnerId is Guid partnerId ? partnerNames.GetValueOrDefault(partnerId) : null,
            user.HasExternalPartnerRole)).ToArray();
    }

    public async Task<IReadOnlyList<TourismPartnerSupplierOption>> ListPartnerSuppliersAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.Suppliers.AsNoTracking()
            .Where(supplier => supplier.IsActive)
            .OrderBy(supplier => supplier.Name)
            .Select(supplier => new TourismPartnerSupplierOption(supplier.Id, supplier.Name))
            .ToListAsync(ct);
    }

    public async Task<Guid> SavePartnerAsync(
        SaveTourismPartnerRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        if (actorUserId == Guid.Empty)
            throw new ArgumentException("An acting user is required.", nameof(actorUserId));
        var name = request.Name.Trim();
        if (name.Length is < 1 or > 160)
            throw new ArgumentException("Partner name must contain 1 to 160 characters.", nameof(request));
        if (request.SupplierId == Guid.Empty
            || request.CommissionPercentage is < 0 or > 100)
            throw new ArgumentException("A supplier and a commission percentage from 0 to 100 are required.", nameof(request));
        if (!await _db.Suppliers.AnyAsync(supplier => supplier.Id == request.SupplierId, ct))
            throw new KeyNotFoundException("The selected partner supplier was not found.");

        var selectedUserIds = request.UserAccountIds?
            .Distinct()
            .ToArray();
        if (selectedUserIds?.Any(id => id == Guid.Empty) == true)
            throw new ArgumentException("Partner user account identifiers cannot be empty.", nameof(request));
        if (!request.IsActive && selectedUserIds is { Length: > 0 })
            throw new InvalidOperationException("Inactive partners cannot retain active portal users.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        TourismPartner partner;
        if (request.Id is Guid partnerId)
        {
            partner = await _db.TourismPartners.FirstOrDefaultAsync(item => item.Id == partnerId, ct)
                ?? throw new KeyNotFoundException("Tourism partner was not found.");
        }
        else
        {
            partner = new TourismPartner
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                CreatedAt = DateTimeOffset.UtcNow
            };
            _db.TourismPartners.Add(partner);
        }

        partner.SupplierId = request.SupplierId;
        partner.Name = name;
        partner.ContactEmail = NormalizeOptional(request.ContactEmail, 254);
        partner.ContactPhone = NormalizeOptional(request.ContactPhone, 40);
        partner.CommissionPercentage = request.CommissionPercentage;
        partner.MayViewNetRates = request.MayViewNetRates;
        partner.IsActive = request.IsActive;

        if (selectedUserIds is not null)
            await SynchronizePartnerUsersAsync(partner.Id, selectedUserIds, actorUserId, ct);
        else if (!partner.IsActive)
            await SynchronizePartnerUsersAsync(partner.Id, [], actorUserId, ct);

        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return partner.Id;
    }

    private async Task SynchronizePartnerUsersAsync(
        Guid partnerId,
        IReadOnlyCollection<Guid> selectedUserIds,
        Guid actorUserId,
        CancellationToken ct)
    {
        var accounts = await _db.UserAccounts.AsNoTracking()
            .Where(account => selectedUserIds.Contains(account.Id) && account.IsActive)
            .Select(account => account.Id)
            .ToListAsync(ct);
        if (accounts.Count != selectedUserIds.Count)
            throw new KeyNotFoundException("One or more selected partner user accounts are inactive or not in this tenant.");
        if (selectedUserIds.Count > 0
            && await _db.Set<UserAccountJobRole>().CountAsync(assignment =>
                selectedUserIds.Contains(assignment.UserAccountId)
                && assignment.JobRole == nameof(TenantJobRole.TourismExternalPartner), ct) != selectedUserIds.Count)
            throw new InvalidOperationException("Each partner account must first be assigned the Tourism External Partner role.");

        var activeBindings = await _db.TourismPartnerUsers
            .Where(binding => binding.RevokedAt == null
                && (binding.PartnerId == partnerId || selectedUserIds.Contains(binding.UserAccountId)))
            .ToListAsync(ct);
        if (activeBindings.Any(binding => selectedUserIds.Contains(binding.UserAccountId)
                && binding.PartnerId != partnerId))
            throw new InvalidOperationException("A selected user account is already assigned to another tourism partner.");

        var now = DateTimeOffset.UtcNow;
        foreach (var binding in activeBindings.Where(binding =>
                     binding.PartnerId == partnerId && !selectedUserIds.Contains(binding.UserAccountId)))
            binding.RevokedAt = now;

        var alreadyBoundIds = activeBindings
            .Where(binding => binding.PartnerId == partnerId)
            .Select(binding => binding.UserAccountId)
            .ToHashSet();
        foreach (var userAccountId in selectedUserIds.Where(id => !alreadyBoundIds.Contains(id)))
        {
            _db.TourismPartnerUsers.Add(new TourismPartnerUser
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                PartnerId = partnerId,
                UserAccountId = userAccountId,
                CreatedByUserId = actorUserId,
                CreatedAt = now
            });
        }
    }

    public async Task<IReadOnlyList<TourismPartnerAvailabilityItem>> ListAvailabilityAsync(
        Guid userId,
        CancellationToken ct)
    {
        var partner = await GetPartnerForUserAsync(userId, ct);
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var departures = await _db.TourismDepartures.AsNoTracking()
            .Where(departure => departure.Status == "Open"
                && departure.StartsOn >= today
                && departure.ReservedTravelers < departure.Capacity)
            .Join(_db.TourismPackages.AsNoTracking()
                    .Where(package => package.Status == "Published"),
                departure => departure.PackageId,
                package => package.Id,
                (departure, package) => new { departure, package })
            .Join(_db.TourismDestinations.AsNoTracking()
                    .Where(destination => destination.IsActive),
                item => item.package.DestinationId,
                destination => destination.Id,
                (item, destination) => new
                {
                    Departure = item.departure,
                    Package = item.package,
                    Destination = destination
                })
            .OrderBy(item => item.Departure.StartsOn)
            .ToListAsync(ct);

        return departures.Select(item => new TourismPartnerAvailabilityItem(
            item.Departure.Id,
            item.Package.Code,
            item.Package.Name,
            item.Destination.Name,
            item.Departure.StartsOn,
            item.Departure.EndsOn,
            item.Departure.Capacity - item.Departure.ReservedTravelers,
            item.Departure.CurrencyCode,
            partner.MayViewNetRates
                ? decimal.Round(item.Departure.PricePerTraveler
                    * (1m - partner.CommissionPercentage / 100m), 2, MidpointRounding.AwayFromZero)
                : null)).ToArray();
    }

    public async Task<Guid> CreateBookingAsync(
        Guid userId,
        CreateTourismPartnerBookingRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        if (request.IdempotencyKey == Guid.Empty || request.DepartureId == Guid.Empty
            || request.TravelerCount is < 1 or > 100)
            throw new ArgumentException("A valid idempotency key, departure, and traveler count are required.", nameof(request));

        var partner = await GetPartnerForUserAsync(userId, ct);
        var requestHash = ComputeBookingRequestHash(request, partner.Id);
        var existing = await _db.TourismBookings.AsNoTracking()
            .FirstOrDefaultAsync(booking => booking.IdempotencyKey == request.IdempotencyKey, ct);
        if (existing is not null)
        {
            EnsureIdempotentBooking(existing, partner.Id, requestHash);
            return existing.Id;
        }

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        if (departure.Status != "Open" || departure.StartsOn < DateOnly.FromDateTime(DateTime.UtcNow))
            throw new InvalidOperationException("Partner bookings require a future, open departure.");
        if (request.TravelerCount > departure.Capacity - departure.ReservedTravelers)
            throw new InvalidOperationException("The departure does not have enough remaining capacity.");
        if (!await _db.TourismPackages.AnyAsync(package =>
                package.Id == departure.PackageId && package.Status == "Published", ct))
            throw new InvalidOperationException("Partner bookings require a published package.");

        var settings = await _db.TourismTenantSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct);
        var total = decimal.Round(
            departure.PricePerTraveler * request.TravelerCount,
            2,
            MidpointRounding.AwayFromZero);
        var booking = new TourismBooking
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = departure.Id,
            OwnerUserId = userId,
            PartnerId = partner.Id,
            BookingReference = $"TR-{Guid.NewGuid():N}".ToUpperInvariant(),
            Status = "Confirmed",
            CurrencyCode = departure.CurrencyCode,
            TotalAmount = total,
            DepositRequiredAmount = TourismWorkflow.CalculateDeposit(
                total, settings?.DefaultDepositPercentage ?? 30m),
            TravelerCount = request.TravelerCount,
            PartnerCommissionPercentageSnapshot = partner.CommissionPercentage,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = requestHash,
            CancellationPolicySnapshotJson = settings?.CancellationTiersJson ?? "[]",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        departure.ReservedTravelers += request.TravelerCount;
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        _db.TourismBookings.Add(booking);
        try
        {
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
            return booking.Id;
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
            EnsureIdempotentBooking(duplicate, partner.Id, requestHash);
            return duplicate.Id;
        }
    }

    public async Task<IReadOnlyList<TourismPartnerBookingSummary>> ListMyBookingsAsync(
        Guid userId,
        CancellationToken ct)
    {
        var partner = await GetPartnerForUserAsync(userId, ct);
        return await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.PartnerId == partner.Id)
            .Join(_db.TourismDepartures.AsNoTracking(),
                booking => booking.DepartureId,
                departure => departure.Id,
                (booking, departure) => new { booking, departure })
            .Join(_db.TourismPackages.AsNoTracking(),
                item => item.departure.PackageId,
                package => package.Id,
                (item, package) => new TourismPartnerBookingSummary(
                    item.booking.Id,
                    item.booking.DepartureId,
                    item.booking.BookingReference,
                    item.booking.Status,
                    item.booking.TravelerCount,
                    item.booking.CurrencyCode,
                    item.booking.TotalAmount,
                    item.booking.AmountPaid,
                    item.booking.TotalAmount - item.booking.AmountPaid,
                    item.departure.StartsOn,
                    item.departure.EndsOn,
                    package.Name))
            .OrderByDescending(booking => booking.DepartureStartsOn)
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<Guid>> UploadTravelersAsync(
        Guid userId,
        Guid bookingId,
        IReadOnlyList<CreateTourismTravelerRequest> travelers,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(travelers);
        if (travelers.Count == 0)
            throw new ArgumentException("At least one traveler is required.", nameof(travelers));

        var partner = await GetPartnerForUserAsync(userId, ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await _db.TourismBookings
            .FromSqlInterpolated($"SELECT * FROM tourism_bookings WHERE tenant_id = {_db.CurrentTenantId} AND id = {bookingId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Booking was not found.");
        if (booking.PartnerId != partner.Id)
            throw new KeyNotFoundException("Booking was not found.");
        if (booking.Status is "Cancelled" or "CancellationRequested" or "Completed" or "NoShow")
            throw new InvalidOperationException("Traveler details cannot be changed on a closed booking.");

        var existingCount = await _db.TourismTravelers.CountAsync(item => item.BookingId == bookingId, ct);
        if (existingCount != 0)
            throw new InvalidOperationException("Traveler details have already been submitted for this booking.");
        if (travelers.Count != booking.TravelerCount)
            throw new ArgumentException("The traveler list must match the booking's reserved traveler count.", nameof(travelers));

        var now = DateTimeOffset.UtcNow;
        var entities = travelers
            .Select(request => CreateTraveler(_db.CurrentTenantId, bookingId, request, now))
            .ToArray();
        _db.TourismTravelers.AddRange(entities);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return entities.Select(traveler => traveler.Id).ToArray();
    }

    public async Task<IReadOnlyList<TourismVoucher>> ListVouchersAsync(Guid userId, CancellationToken ct)
    {
        var partner = await GetPartnerForUserAsync(userId, ct);
        return await _db.TourismVouchers.AsNoTracking()
            .Where(voucher => _db.TourismBookings.Any(booking =>
                booking.Id == voucher.BookingId && booking.PartnerId == partner.Id))
            .OrderByDescending(voucher => voucher.IssuedAt)
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<TourismPartnerProFormaInvoice>> ListInvoicesAsync(
        Guid userId,
        CancellationToken ct)
    {
        var partner = await GetPartnerForUserAsync(userId, ct);
        return await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.PartnerId == partner.Id)
            .Join(_db.TourismDepartures.AsNoTracking(),
                booking => booking.DepartureId,
                departure => departure.Id,
                (booking, departure) => new { booking, departure })
            .Join(_db.TourismPackages.AsNoTracking(),
                item => item.departure.PackageId,
                package => package.Id,
                (item, package) => new TourismPartnerProFormaInvoice(
                    "ProForma",
                    item.booking.Id,
                    $"PF-{item.booking.BookingReference}",
                    item.booking.BookingReference,
                    package.Name,
                    DateOnly.FromDateTime(item.booking.CreatedAt.UtcDateTime),
                    item.departure.StartsOn,
                    item.booking.TravelerCount,
                    item.booking.CurrencyCode,
                    item.booking.TotalAmount,
                    item.booking.AmountPaid,
                    item.booking.TotalAmount - item.booking.AmountPaid,
                    item.booking.Status))
            .OrderByDescending(invoice => invoice.InvoiceDate)
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<TourismPartnerCommissionStatement>> ListCommissionStatementsAsync(
        Guid userId,
        CancellationToken ct)
    {
        var partner = await GetPartnerForUserAsync(userId, ct);
        return await _db.TourismCommissionStatements.AsNoTracking()
            .Where(statement => statement.PartnerId == partner.Id)
            .Join(_db.ApInvoices.AsNoTracking(),
                statement => statement.ApInvoiceId,
                invoice => invoice.Id,
                (statement, invoice) => new TourismPartnerCommissionStatement(
                    statement.Id,
                    statement.DepartureId,
                    statement.ApInvoiceId,
                    statement.CurrencyCode,
                    statement.CommissionableAmount,
                    statement.CommissionAmount,
                    invoice.Balance,
                    invoice.Status,
                    statement.CreatedAt))
            .OrderByDescending(statement => statement.CreatedAt)
            .ToListAsync(ct);
    }

    private async Task<TourismPartner> GetPartnerForUserAsync(Guid userId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismPartnerUsers.AsNoTracking()
            .Where(binding => binding.UserAccountId == userId && binding.RevokedAt == null)
            .Join(_db.TourismPartners.AsNoTracking().Where(partner => partner.IsActive),
                binding => binding.PartnerId,
                partner => partner.Id,
                (_, partner) => partner)
            .FirstOrDefaultAsync(ct)
            ?? throw new UnauthorizedAccessException("No active tourism partner account is linked to this user.");
    }

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }

    private static TourismTraveler CreateTraveler(
        Guid tenantId,
        Guid bookingId,
        CreateTourismTravelerRequest request,
        DateTimeOffset createdAt)
    {
        if (string.IsNullOrWhiteSpace(request.FirstName) || string.IsNullOrWhiteSpace(request.LastName))
            throw new ArgumentException("Traveler first and last names are required.", nameof(request));
        var firstName = request.FirstName.Trim();
        var lastName = request.LastName.Trim();
        if (firstName.Length > 100 || lastName.Length > 100
            || request.DateOfBirth > DateOnly.FromDateTime(DateTime.UtcNow))
            throw new ArgumentException("Traveler name or date of birth is invalid.", nameof(request));

        return new TourismTraveler
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            BookingId = bookingId,
            FirstName = firstName,
            LastName = lastName,
            DateOfBirth = request.DateOfBirth,
            Email = NormalizeOptional(request.Email, 254),
            Phone = NormalizeOptional(request.Phone, 40),
            PassportNumber = NormalizeOptional(request.PassportNumber, 80),
            IdentityDocumentNumber = NormalizeOptional(request.IdentityDocumentNumber, 80),
            Nationality = NormalizeOptional(request.Nationality, 80),
            EmergencyContactName = NormalizeOptional(request.EmergencyContactName, 160),
            EmergencyContactPhone = NormalizeOptional(request.EmergencyContactPhone, 40),
            CreatedAt = createdAt
        };
    }

    private static void EnsureIdempotentBooking(TourismBooking booking, Guid partnerId, string requestHash)
    {
        if (booking.PartnerId != partnerId || !string.Equals(booking.RequestHash, requestHash, StringComparison.Ordinal))
            throw new InvalidOperationException("The idempotency key was already used for a different booking request.");
    }

    private static string ComputeBookingRequestHash(CreateTourismPartnerBookingRequest request, Guid partnerId)
    {
        var input = $"{partnerId:D}|{request.DepartureId:D}|{request.TravelerCount}";
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(input)));
    }

    private static string? NormalizeOptional(string? value, int maximumLength)
    {
        var normalized = value?.Trim();
        if (string.IsNullOrEmpty(normalized))
            return null;
        if (normalized.Length > maximumLength)
            throw new ArgumentException($"Text values must not exceed {maximumLength} characters.");
        return normalized;
    }

    private static bool IsUniqueViolation(DbUpdateException exception) =>
        exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };
}
