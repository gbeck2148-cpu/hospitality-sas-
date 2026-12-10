using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed record CreateTourismDestinationRequest(
    string Name,
    string? CountryCode,
    string? Description,
    Guid? ImageFileId = null);
public sealed record SaveTourismPackageRequest(
    Guid? Id,
    Guid DestinationId,
    string Code,
    string Name,
    string? Description,
    int DurationDays,
    string CurrencyCode);
public sealed record CreateTourismDepartureRequest(
    Guid PackageId,
    DateOnly StartsOn,
    DateOnly EndsOn,
    int MinimumTravelers,
    int Capacity,
    string CurrencyCode,
    decimal PricePerTraveler,
    decimal CostBudget);
public sealed record TourismDepartureSummary(
    Guid Id,
    Guid PackageId,
    string PackageCode,
    string PackageName,
    DateOnly StartsOn,
    DateOnly EndsOn,
    int MinimumTravelers,
    int Capacity,
    int ReservedTravelers,
    string Status,
    string CurrencyCode,
    decimal PricePerTraveler,
    decimal CostBudget,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);
public sealed record CreateTourismLeadRequest(
    Guid? DestinationId,
    string ContactName,
    string? Email,
    string? Phone,
    int TravelerCount,
    DateOnly? PreferredStartDate,
    string? Notes);
public sealed record CreateTourismQuoteRequest(Guid LeadId, Guid DepartureId, decimal GrossAmount, decimal DiscountAmount);
public sealed record SaveTourismItineraryDayRequest(int DayNumber, string Title, string? Description, string? ActivitiesJson);
public sealed record SaveTourismPackageRateRequest(
    string SeasonName,
    DateOnly EffectiveFrom,
    DateOnly EffectiveTo,
    int MinimumTravelers,
    int? MaximumTravelers,
    decimal PricePerTraveler,
    decimal CostPerTraveler,
    string CurrencyCode);
public sealed record CreateTourismSupplierContractRequest(
    Guid SupplierId,
    string Name,
    DateOnly EffectiveFrom,
    DateOnly EffectiveTo,
    string CurrencyCode);
public sealed record SaveTourismAllotmentRequest(
    Guid? Id,
    Guid SupplierContractId,
    Guid? DepartureId,
    string Description,
    DateOnly ServiceDate,
    int AllocatedQuantity,
    DateTimeOffset? ReleaseAt);
public sealed record CreateTourismSupplierLineRequest(Guid SupplierContractId, Guid? AllotmentId);
public sealed record TourismSupplierLineConfirmationRequest(string ConfirmationReference);
public sealed record TourismDashboardSummary(
    int OpenLeads,
    int PendingQuotes,
    int ExpiringQuotes,
    int UpcomingDepartures,
    int LowFillDepartures);
public sealed record CreateTourismTravelerRequest(
    string FirstName,
    string LastName,
    DateOnly? DateOfBirth,
    string? Email,
    string? Phone,
    string? PassportNumber,
    string? IdentityDocumentNumber,
    string? Nationality,
    string? EmergencyContactName,
    string? EmergencyContactPhone);

public sealed class TourismService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;

    public TourismService(AppDbContext db, TourismAccessService access)
    {
        _db = db;
        _access = access;
    }

    public async Task<IReadOnlyList<TourismDestination>> ListDestinationsAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismDestinations.AsNoTracking()
            .OrderBy(destination => destination.Name)
            .ToListAsync(ct);
    }

    public async Task<Guid> CreateDestinationAsync(CreateTourismDestinationRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var name = request.Name.Trim();
        if (name.Length is < 1 or > 160)
            throw new ArgumentException("Destination name must contain 1 to 160 characters.", nameof(request));
        var countryCode = request.CountryCode?.Trim().ToUpperInvariant();
        if (countryCode is not null && (countryCode.Length != 2 || !countryCode.All(char.IsAsciiLetter)))
            throw new ArgumentException("Country code must be a two-letter ISO code.", nameof(request));

        string? imageUrl = null;
        if (request.ImageFileId is Guid imageFileId)
        {
            var upload = await _db.FileUploads.AsNoTracking()
                .FirstOrDefaultAsync(file =>
                    file.Id == imageFileId
                    && file.TenantId == _db.CurrentTenantId,
                    ct);
            if (upload is null
                || upload.ContentType is not ("image/jpeg" or "image/png" or "image/webp" or "image/gif"))
                throw new ArgumentException("Select an image uploaded for this tenant.", nameof(request));
            imageUrl = upload.Url;
        }

        var destination = new TourismDestination
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            Name = name,
            CountryCode = countryCode,
            Description = request.Description?.Trim(),
            ImageUrl = imageUrl,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismDestinations.Add(destination);
        await _db.SaveChangesAsync(ct);
        return destination.Id;
    }

    public async Task<IReadOnlyList<TourismPackage>> ListPackagesAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismPackages.AsNoTracking()
            .OrderBy(package => package.Name)
            .ToListAsync(ct);
    }

    public async Task<Guid> SavePackageAsync(SaveTourismPackageRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.DurationDays <= 0)
            throw new ArgumentOutOfRangeException(nameof(request), "Package duration must be positive.");
        var code = request.Code.Trim().ToUpperInvariant();
        var name = request.Name.Trim();
        var currency = request.CurrencyCode.Trim().ToUpperInvariant();
        if (code.Length is < 1 or > 40 || name.Length is < 1 or > 160 || currency.Length != 3)
            throw new ArgumentException("Package code, name, or currency is invalid.", nameof(request));
        if (!await _db.TourismDestinations.AnyAsync(
                destination => destination.Id == request.DestinationId && destination.IsActive, ct))
            throw new KeyNotFoundException("Active destination was not found.");

        var tenantId = _db.CurrentTenantId;
        TourismPackage package;
        if (request.Id is { } id)
        {
            package = await _db.TourismPackages.FirstOrDefaultAsync(item => item.Id == id, ct)
                ?? throw new KeyNotFoundException("Package was not found.");
            if (package.Status == "Retired")
                throw new InvalidOperationException("Retired packages cannot be edited.");
        }
        else
        {
            package = new TourismPackage
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                CreatedAt = DateTimeOffset.UtcNow
            };
            _db.TourismPackages.Add(package);
        }

        package.DestinationId = request.DestinationId;
        package.Code = code;
        package.Name = name;
        package.Description = request.Description?.Trim();
        package.DurationDays = request.DurationDays;
        package.CurrencyCode = currency;
        package.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return package.Id;
    }

    public async Task PublishPackageAsync(Guid packageId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var package = await _db.TourismPackages.FirstOrDefaultAsync(item => item.Id == packageId, ct)
            ?? throw new KeyNotFoundException("Package was not found.");
        if (package.Status != "Draft")
            throw new InvalidOperationException("Only a draft package can be published.");
        if (!await _db.TourismItineraryDays.AnyAsync(day => day.PackageId == packageId, ct)
            || !await _db.TourismPackageRates.AnyAsync(rate => rate.PackageId == packageId, ct))
            throw new InvalidOperationException("A package requires an itinerary and at least one rate before publication.");
        package.Status = "Published";
        package.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task RetirePackageAsync(Guid packageId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var package = await _db.TourismPackages.FirstOrDefaultAsync(item => item.Id == packageId, ct)
            ?? throw new KeyNotFoundException("Package was not found.");
        if (await _db.TourismDepartures.AnyAsync(departure =>
                departure.PackageId == packageId
                && (departure.Status == "Open" || departure.Status == "Confirmed" || departure.Status == "InOperation"), ct))
            throw new InvalidOperationException("A package with active departures cannot be retired.");
        package.Status = "Retired";
        package.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<Guid> SaveItineraryDayAsync(Guid packageId, SaveTourismItineraryDayRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.DayNumber <= 0 || string.IsNullOrWhiteSpace(request.Title))
            throw new ArgumentException("Itinerary day number and title are required.", nameof(request));
        if (!await _db.TourismPackages.AnyAsync(package => package.Id == packageId && package.Status == "Draft", ct))
            throw new InvalidOperationException("Itinerary can only be changed on a draft package.");
        var day = await _db.TourismItineraryDays.FirstOrDefaultAsync(
            item => item.PackageId == packageId && item.DayNumber == request.DayNumber, ct);
        if (day is null)
        {
            day = new TourismItineraryDay
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                PackageId = packageId,
                DayNumber = request.DayNumber
            };
            _db.TourismItineraryDays.Add(day);
        }
        day.Title = request.Title.Trim();
        day.Description = request.Description?.Trim();
        day.ActivitiesJson = request.ActivitiesJson ?? "[]";
        await _db.SaveChangesAsync(ct);
        return day.Id;
    }

    public async Task<Guid> SavePackageRateAsync(Guid packageId, SaveTourismPackageRateRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.EffectiveTo < request.EffectiveFrom || request.MinimumTravelers <= 0
            || request.MaximumTravelers < request.MinimumTravelers || request.PricePerTraveler < 0
            || request.CostPerTraveler < 0 || request.CurrencyCode.Trim().Length != 3)
            throw new ArgumentException("Package rate values are invalid.", nameof(request));
        if (!await _db.TourismPackages.AnyAsync(package => package.Id == packageId && package.Status == "Draft", ct))
            throw new InvalidOperationException("Rates can only be changed on a draft package.");
        var packageCurrency = await _db.TourismPackages
            .Where(package => package.Id == packageId)
            .Select(package => package.CurrencyCode)
            .FirstAsync(ct);
        var currencyCode = request.CurrencyCode.Trim().ToUpperInvariant();
        if (!string.Equals(currencyCode, packageCurrency, StringComparison.Ordinal))
            throw new ArgumentException("Package rates must use the package currency.", nameof(request));
        if (!await _db.IsoCurrencies.AnyAsync(currency => currency.Code == currencyCode, ct))
            throw new ArgumentException("Currency must be a supported ISO 4217 code.", nameof(request));
        var overlaps = await _db.TourismPackageRates.AnyAsync(rate =>
            rate.PackageId == packageId
            && rate.EffectiveFrom <= request.EffectiveTo
            && rate.EffectiveTo >= request.EffectiveFrom
            && (rate.MaximumTravelers == null || request.MinimumTravelers <= rate.MaximumTravelers)
            && (request.MaximumTravelers == null || rate.MinimumTravelers <= request.MaximumTravelers), ct);
        if (overlaps)
            throw new InvalidOperationException("Seasonal rates cannot overlap for the same traveler-count range.");
        var rate = new TourismPackageRate
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            PackageId = packageId,
            SeasonName = request.SeasonName.Trim(),
            EffectiveFrom = request.EffectiveFrom,
            EffectiveTo = request.EffectiveTo,
            MinimumTravelers = request.MinimumTravelers,
            MaximumTravelers = request.MaximumTravelers,
            PricePerTraveler = request.PricePerTraveler,
            CostPerTraveler = request.CostPerTraveler,
            CurrencyCode = currencyCode
        };
        _db.TourismPackageRates.Add(rate);
        await _db.SaveChangesAsync(ct);
        return rate.Id;
    }

    public async Task<IReadOnlyList<TourismDepartureSummary>> ListDeparturesAsync(
        DateOnly? from,
        DateOnly? to,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismDepartures.AsNoTracking();
        if (from is not null)
            query = query.Where(departure => departure.StartsOn >= from);
        if (to is not null)
            query = query.Where(departure => departure.StartsOn <= to);
        return await query
            .Join(
                _db.TourismPackages.AsNoTracking(),
                departure => departure.PackageId,
                package => package.Id,
                (departure, package) => new TourismDepartureSummary(
                    departure.Id,
                    departure.PackageId,
                    package.Code,
                    package.Name,
                    departure.StartsOn,
                    departure.EndsOn,
                    departure.MinimumTravelers,
                    departure.Capacity,
                    departure.ReservedTravelers,
                    departure.Status,
                    departure.CurrencyCode,
                    departure.PricePerTraveler,
                    departure.CostBudget,
                    departure.CreatedAt,
                    departure.UpdatedAt))
            .OrderBy(departure => departure.StartsOn)
            .ToListAsync(ct);
    }

    public async Task<Guid> CreateDepartureAsync(CreateTourismDepartureRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.EndsOn < request.StartsOn || request.Capacity <= 0
            || request.MinimumTravelers < 0 || request.MinimumTravelers > request.Capacity
            || request.PricePerTraveler < 0 || request.CostBudget < 0)
            throw new ArgumentException("Departure dates, capacity, or pricing are invalid.", nameof(request));
        var package = await _db.TourismPackages.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.PackageId && item.Status == "Published", ct)
            ?? throw new KeyNotFoundException("Published package was not found.");
        var currency = request.CurrencyCode.Trim().ToUpperInvariant();
        if (!await _db.IsoCurrencies.AnyAsync(item => item.Code == currency, ct))
            throw new ArgumentException("Currency must be a supported ISO 4217 code.", nameof(request));
        var departure = new TourismDeparture
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            PackageId = package.Id,
            StartsOn = request.StartsOn,
            EndsOn = request.EndsOn,
            MinimumTravelers = request.MinimumTravelers,
            Capacity = request.Capacity,
            CurrencyCode = currency,
            PricePerTraveler = request.PricePerTraveler,
            CostBudget = request.CostBudget,
            Status = "Draft",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismDepartures.Add(departure);
        await _db.SaveChangesAsync(ct);
        return departure.Id;
    }

    public async Task<Guid> CreateLeadAsync(
        Guid ownerUserId,
        CreateTourismLeadRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var name = request.ContactName.Trim();
        if (name.Length is < 1 or > 160 || request.TravelerCount <= 0)
            throw new ArgumentException("Contact name or traveler count is invalid.", nameof(request));
        var lead = new TourismLead
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            OwnerUserId = ownerUserId,
            DestinationId = request.DestinationId,
            ContactName = name,
            Email = request.Email?.Trim(),
            Phone = request.Phone?.Trim(),
            TravelerCount = request.TravelerCount,
            PreferredStartDate = request.PreferredStartDate,
            Notes = request.Notes?.Trim(),
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismLeads.Add(lead);
        await _db.SaveChangesAsync(ct);
        return lead.Id;
    }

    public async Task<IReadOnlyList<TourismLead>> ListLeadsAsync(
        Guid userId,
        bool canViewAll,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismLeads.AsNoTracking();
        if (!canViewAll)
            query = query.Where(lead => lead.OwnerUserId == userId);
        return await query.OrderByDescending(lead => lead.UpdatedAt).ToListAsync(ct);
    }

    public async Task<Guid> CreateQuoteAsync(
        Guid ownerUserId,
        bool canViewAllLeads,
        CreateTourismQuoteRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (request.GrossAmount < 0 || request.DiscountAmount < 0
            || request.DiscountAmount > request.GrossAmount)
            throw new ArgumentException("Quote amounts are invalid.", nameof(request));
        var lead = await _db.TourismLeads.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.LeadId, ct)
            ?? throw new KeyNotFoundException("Lead was not found.");
        if (!canViewAllLeads && lead.OwnerUserId != ownerUserId)
            throw new UnauthorizedAccessException("The lead is not assigned to this user.");
        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.DepartureId && item.Status == "Open", ct)
            ?? throw new KeyNotFoundException("Open departure was not found.");
        var settings = await _db.TourismTenantSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct);
        var approvalThreshold = settings?.DiscountApprovalPercentage ?? 10m;
        var discountPercentage = request.GrossAmount == 0 ? 0 : request.DiscountAmount / request.GrossAmount * 100m;
        var quote = new TourismQuote
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            LeadId = lead.Id,
            DepartureId = departure.Id,
            OwnerUserId = ownerUserId,
            GrossAmount = decimal.Round(request.GrossAmount, 2, MidpointRounding.AwayFromZero),
            DiscountAmount = decimal.Round(request.DiscountAmount, 2, MidpointRounding.AwayFromZero),
            CurrencyCode = departure.CurrencyCode,
            Status = discountPercentage > approvalThreshold ? "PendingApproval" : "Sent",
            ExpiresAt = DateTimeOffset.UtcNow.AddDays(settings?.QuoteExpiryDays ?? 7),
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismQuotes.Add(quote);
        lead.Stage = "Quoted";
        lead.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return quote.Id;
    }

    public async Task<IReadOnlyList<TourismQuote>> ListQuotesAsync(Guid userId, bool canViewAll, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismQuotes.AsNoTracking();
        if (!canViewAll)
            query = query.Where(quote => quote.OwnerUserId == userId);
        return await query.OrderBy(quote => quote.ExpiresAt).ToListAsync(ct);
    }

    public async Task<TourismDashboardSummary> GetDashboardSummaryAsync(Guid userId, bool canViewAll, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var soon = today.AddDays(30);
        var leads = _db.TourismLeads.AsNoTracking().Where(lead => lead.Stage != "Won" && lead.Stage != "Lost");
        var quotes = _db.TourismQuotes.AsNoTracking().Where(quote =>
            quote.Status == "PendingApproval" || quote.Status == "Sent");
        if (!canViewAll)
        {
            leads = leads.Where(lead => lead.OwnerUserId == userId);
            quotes = quotes.Where(quote => quote.OwnerUserId == userId);
        }
        var departures = _db.TourismDepartures.AsNoTracking()
            .Where(departure => departure.StartsOn >= today && departure.StartsOn <= soon
                && (departure.Status == "Open" || departure.Status == "Confirmed"));
        return new TourismDashboardSummary(
            await leads.CountAsync(ct),
            await quotes.CountAsync(ct),
            await quotes.CountAsync(quote => quote.ExpiresAt <= DateTimeOffset.UtcNow.AddDays(2), ct),
            await departures.CountAsync(ct),
            await departures.CountAsync(departure =>
                departure.ReservedTravelers * 100 < departure.Capacity * 40, ct));
    }

    public async Task AcceptQuoteAsync(Guid quoteId, Guid userId, bool canViewAll, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var quote = await _db.TourismQuotes.FirstOrDefaultAsync(item => item.Id == quoteId, ct)
            ?? throw new KeyNotFoundException("Quote was not found.");
        if (!canViewAll && quote.OwnerUserId != userId)
            throw new UnauthorizedAccessException("The quote is not assigned to this user.");
        if (quote.Status != "Sent" || quote.ExpiresAt <= DateTimeOffset.UtcNow)
            throw new InvalidOperationException("Only a sent, unexpired quote can be accepted.");
        quote.Status = "Accepted";
        quote.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<Guid> ConvertAcceptedQuoteToBookingAsync(
        Guid quoteId,
        Guid userId,
        bool canViewAll,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var quote = await _db.TourismQuotes
            .FromSqlInterpolated($"SELECT * FROM tourism_quotes WHERE tenant_id = {_db.CurrentTenantId} AND id = {quoteId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Quote was not found.");
        if (!canViewAll && quote.OwnerUserId != userId)
            throw new UnauthorizedAccessException("The quote is not assigned to this user.");
        var existingBooking = await _db.TourismBookings
            .FirstOrDefaultAsync(booking => booking.QuoteId == quoteId, ct);
        if (existingBooking is not null)
            return existingBooking.Id;
        if (quote.Status != "Accepted" || quote.ExpiresAt <= DateTimeOffset.UtcNow)
            throw new InvalidOperationException("Only an accepted, unexpired quote can be converted.");

        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {quote.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(item => item.Status == "Open", ct)
            ?? throw new InvalidOperationException("The quote departure is no longer open for booking.");
        var lead = await _db.TourismLeads.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == quote.LeadId, ct)
            ?? throw new KeyNotFoundException("Quote lead was not found.");
        if (lead.TravelerCount > departure.Capacity - departure.ReservedTravelers)
            throw new InvalidOperationException("The departure does not have enough remaining capacity.");

        var settings = await _db.TourismTenantSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct);
        var total = decimal.Round(quote.GrossAmount - quote.DiscountAmount, 2, MidpointRounding.AwayFromZero);
        var deposit = TourismWorkflow.CalculateDeposit(
            total, settings?.DefaultDepositPercentage ?? 30m);
        var booking = new TourismBooking
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            QuoteId = quote.Id,
            DepartureId = departure.Id,
            OwnerUserId = quote.OwnerUserId,
            BookingReference = $"TR-{Guid.NewGuid():N}".ToUpperInvariant(),
            Status = "Confirmed",
            CurrencyCode = quote.CurrencyCode,
            TotalAmount = total,
            DepositRequiredAmount = deposit,
            TravelerCount = lead.TravelerCount,
            CancellationPolicySnapshotJson = settings?.CancellationTiersJson ?? "[]",
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        departure.ReservedTravelers += lead.TravelerCount;
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        lead.Stage = "Won";
        lead.UpdatedAt = DateTimeOffset.UtcNow;
        _db.TourismBookings.Add(booking);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return booking.Id;
    }

    public async Task<IReadOnlyList<TourismBooking>> ListBookingsAsync(
        Guid userId,
        bool canViewAll,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismBookings.AsNoTracking();
        if (!canViewAll)
            query = query.Where(booking => booking.OwnerUserId == userId);
        return await query.OrderByDescending(booking => booking.CreatedAt).ToListAsync(ct);
    }

    public async Task<TourismBooking> GetBookingAsync(
        Guid bookingId,
        Guid userId,
        bool canViewAll,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismBookings.AsNoTracking()
            .FirstOrDefaultAsync(booking => booking.Id == bookingId
                && (canViewAll || booking.OwnerUserId == userId), ct)
            ?? throw new KeyNotFoundException("Booking was not found.");
    }

    public async Task<IReadOnlyList<TourismTraveler>> ListBookingTravelersAsync(
        Guid bookingId,
        Guid userId,
        bool canViewAll,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var bookingExists = await _db.TourismBookings.AsNoTracking().AnyAsync(
            booking => booking.Id == bookingId && (canViewAll || booking.OwnerUserId == userId), ct);
        if (!bookingExists)
            throw new KeyNotFoundException("Booking was not found.");
        return await _db.TourismTravelers.AsNoTracking()
            .Where(traveler => traveler.BookingId == bookingId)
            .OrderBy(traveler => traveler.LastName)
            .ThenBy(traveler => traveler.FirstName)
            .ToListAsync(ct);
    }

    public async Task<Guid> AddBookingTravelerAsync(
        Guid bookingId,
        Guid userId,
        bool canViewAll,
        CreateTourismTravelerRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await _db.TourismBookings
            .FromSqlInterpolated($"SELECT * FROM tourism_bookings WHERE tenant_id = {_db.CurrentTenantId} AND id = {bookingId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Booking was not found.");
        if (!canViewAll && booking.OwnerUserId != userId)
            throw new UnauthorizedAccessException("The booking is not assigned to this user.");
        if (booking.Status is "Cancelled" or "Completed" or "NoShow")
            throw new InvalidOperationException("Traveler details cannot be changed on a closed booking.");

        if (string.IsNullOrWhiteSpace(request.FirstName) || string.IsNullOrWhiteSpace(request.LastName))
            throw new ArgumentException("Traveler first and last names are required.", nameof(request));
        var firstName = request.FirstName.Trim();
        var lastName = request.LastName.Trim();
        if (firstName.Length is < 1 or > 100 || lastName.Length is < 1 or > 100
            || request.DateOfBirth > DateOnly.FromDateTime(DateTime.UtcNow))
            throw new ArgumentException("Traveler name or date of birth is invalid.", nameof(request));
        var currentCount = await _db.TourismTravelers.CountAsync(item => item.BookingId == bookingId, ct);
        if (currentCount >= booking.TravelerCount)
            throw new InvalidOperationException("Traveler details are already complete for this booking.");

        var traveler = new TourismTraveler
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            BookingId = bookingId,
            FirstName = firstName,
            LastName = lastName,
            DateOfBirth = request.DateOfBirth,
            Email = request.Email?.Trim(),
            Phone = request.Phone?.Trim(),
            PassportNumber = request.PassportNumber?.Trim(),
            IdentityDocumentNumber = request.IdentityDocumentNumber?.Trim(),
            Nationality = request.Nationality?.Trim(),
            EmergencyContactName = request.EmergencyContactName?.Trim(),
            EmergencyContactPhone = request.EmergencyContactPhone?.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismTravelers.Add(traveler);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return traveler.Id;
    }

    public async Task ApproveDiscountAsync(Guid quoteId, Guid approverUserId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var quote = await _db.TourismQuotes.FirstOrDefaultAsync(item => item.Id == quoteId, ct)
            ?? throw new KeyNotFoundException("Quote was not found.");
        if (quote.Status != "PendingApproval" || quote.ExpiresAt <= DateTimeOffset.UtcNow)
            throw new InvalidOperationException("Only a pending, unexpired discount request can be approved.");
        quote.Status = "Sent";
        quote.DiscountApprovedByUserId = approverUserId;
        quote.DiscountApprovedAt = DateTimeOffset.UtcNow;
        quote.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task ConfirmDepartureAsync(Guid departureId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {departureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        var assignments = await _db.TourismResourceAssignments.AsNoTracking()
            .Where(item => item.DepartureId == departureId)
            .ToListAsync(ct);
        var supplierLines = await _db.TourismDepartureSupplierLines.AsNoTracking()
            .Where(item => item.DepartureId == departureId)
            .ToListAsync(ct);
        var fleetVehicleAssignment = assignments.FirstOrDefault(item =>
            item.ResourceRole == "Vehicle" && item.FleetVehicleId != null);
        var fleetDriverAssignment = assignments.FirstOrDefault(item =>
            item.ResourceRole == "Driver" && item.FleetDriverId != null);
        var fleetAssignmentReady = await IsFleetAssignmentReadyAsync(
            departure, fleetVehicleAssignment, fleetDriverAssignment, ct);
        var ready = TourismWorkflow.CanConfirmDeparture(
            departure.Status,
            assignments.Any(item => item.ResourceRole == "Guide" && item.StaffMemberId != null),
            assignments.Any(item => item.ResourceRole == "Driver"
                && (item.StaffMemberId != null || item.FleetDriverId != null)),
            assignments.Any(item => item.ResourceRole == "Vehicle"
                && (item.VehicleId != null || item.FleetVehicleId != null)
                && (item.FleetVehicleId == null || item.FleetReservationId != null))
                && fleetAssignmentReady,
            TourismWorkflow.CanConfirmSupplierLines(supplierLines.Select(item => item.Status)),
            departure.MinimumTravelers == 0 || departure.ReservedTravelers >= departure.MinimumTravelers);
        if (!ready)
            throw new InvalidOperationException("Departure is not ready: guide, driver, vehicle, suppliers, or minimum travelers are incomplete.");
        departure.Status = "Confirmed";
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    private async Task<bool> IsFleetAssignmentReadyAsync(
        TourismDeparture departure,
        TourismResourceAssignment? vehicleAssignment,
        TourismResourceAssignment? driverAssignment,
        CancellationToken ct)
    {
        if (vehicleAssignment?.FleetVehicleId is not Guid vehicleId)
            return true;
        if (vehicleAssignment.FleetReservationId is not Guid reservationId
            || driverAssignment?.FleetDriverId is not Guid driverId)
            return false;

        var startsAt = new DateTimeOffset(departure.StartsOn.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        var endsAt = new DateTimeOffset(departure.EndsOn.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc));
        return await _db.FleetVehicleReservations.AsNoTracking().AnyAsync(reservation =>
                reservation.Id == reservationId
                && reservation.Status == FleetReservationStatus.Reserved
                && reservation.VehicleId == vehicleId
                && reservation.DriverId == driverId
                && reservation.StartsAt <= startsAt
                && reservation.EndsAt >= endsAt, ct)
            && await _db.FleetVehicles.AsNoTracking().AnyAsync(vehicle =>
                vehicle.Id == vehicleId && vehicle.Status == FleetVehicleStatus.Active
                    && vehicle.SeatingCapacity >= departure.Capacity, ct)
            && await _db.FleetDrivers.AsNoTracking().AnyAsync(driver =>
                driver.Id == driverId
                && driver.Status == FleetDriverStatus.Active
                && driver.LicenceExpiresOn >= departure.EndsOn, ct);
    }

    public async Task<IReadOnlyList<TourismSupplierContract>> ListSupplierContractsAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismSupplierContracts.AsNoTracking()
            .OrderBy(contract => contract.EffectiveTo)
            .ThenBy(contract => contract.Name)
            .ToListAsync(ct);
    }

    public async Task<Guid> CreateSupplierContractAsync(
        CreateTourismSupplierContractRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var name = request.Name.Trim();
        var currency = request.CurrencyCode.Trim().ToUpperInvariant();
        if (request.SupplierId == Guid.Empty || name.Length is < 1 or > 160
            || request.EffectiveTo < request.EffectiveFrom)
            throw new ArgumentException("Supplier contract details are invalid.", nameof(request));
        if (!await _db.Suppliers.AnyAsync(supplier => supplier.Id == request.SupplierId, ct))
            throw new KeyNotFoundException("Supplier was not found in this tenant.");
        if (!await _db.IsoCurrencies.AnyAsync(item => item.Code == currency, ct))
            throw new ArgumentException("Currency must be a supported ISO 4217 code.", nameof(request));

        var contract = new TourismSupplierContract
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            SupplierId = request.SupplierId,
            Name = name,
            EffectiveFrom = request.EffectiveFrom,
            EffectiveTo = request.EffectiveTo,
            CurrencyCode = currency,
            Status = request.EffectiveTo < DateOnly.FromDateTime(DateTime.UtcNow) ? "Expired" : "Active",
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismSupplierContracts.Add(contract);
        await _db.SaveChangesAsync(ct);
        return contract.Id;
    }

    public async Task<IReadOnlyList<TourismAllotment>> ListAllotmentsAsync(
        Guid? departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismAllotments.AsNoTracking();
        if (departureId is Guid id)
            query = query.Where(allotment => allotment.DepartureId == id);
        return await query.OrderBy(allotment => allotment.ServiceDate)
            .ThenBy(allotment => allotment.Description)
            .ToListAsync(ct);
    }

    public async Task<Guid> SaveAllotmentAsync(SaveTourismAllotmentRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var description = request.Description.Trim();
        if (request.SupplierContractId == Guid.Empty || description.Length is < 1 or > 240
            || request.AllocatedQuantity < 0
            || request.ReleaseAt is not null && request.ReleaseAt <= DateTimeOffset.UtcNow)
            throw new ArgumentException("Allotment details are invalid.", nameof(request));
        var contract = await _db.TourismSupplierContracts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.SupplierContractId && item.Status == "Active"
                && item.EffectiveFrom <= request.ServiceDate && item.EffectiveTo >= request.ServiceDate, ct)
            ?? throw new InvalidOperationException("An active supplier contract must cover the service date.");
        if (request.DepartureId is Guid departureId
            && !await _db.TourismDepartures.AnyAsync(departure =>
                departure.Id == departureId && departure.StartsOn <= request.ServiceDate
                && departure.EndsOn >= request.ServiceDate
                && (departure.Status == "Draft" || departure.Status == "Open"), ct))
            throw new InvalidOperationException("Allotment departure must be open for planning and cover the service date.");

        TourismAllotment allotment;
        if (request.Id is Guid id)
        {
            await using var transaction = await _db.Database.BeginTransactionAsync(ct);
            allotment = await _db.TourismAllotments
                .FromSqlInterpolated($"SELECT * FROM tourism_allotments WHERE tenant_id = {_db.CurrentTenantId} AND id = {id} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Allotment was not found.");
            if (allotment.Status != "Active" || allotment.UsedQuantity > request.AllocatedQuantity
                || allotment.SupplierContractId != contract.Id
                || allotment.ServiceDate != request.ServiceDate
                || allotment.DepartureId != request.DepartureId)
                throw new InvalidOperationException("An allotment with usage cannot change its contract, departure, or service date, and capacity cannot fall below usage.");
            allotment.Description = description;
            allotment.AllocatedQuantity = request.AllocatedQuantity;
            allotment.ReleaseAt = request.ReleaseAt;
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
            return allotment.Id;
        }

        allotment = new TourismAllotment
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            SupplierContractId = contract.Id,
            DepartureId = request.DepartureId,
            Description = description,
            ServiceDate = request.ServiceDate,
            AllocatedQuantity = request.AllocatedQuantity,
            ReleaseAt = request.ReleaseAt,
            Status = "Active"
        };
        _db.TourismAllotments.Add(allotment);
        await _db.SaveChangesAsync(ct);
        return allotment.Id;
    }

    public async Task<IReadOnlyList<TourismDepartureSupplierLine>> ListSupplierLinesAsync(
        Guid? departureId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var query = _db.TourismDepartureSupplierLines.AsNoTracking();
        if (departureId is Guid id)
            query = query.Where(line => line.DepartureId == id);
        return await query.OrderBy(line => line.DepartureId).ThenBy(line => line.Id).ToListAsync(ct);
    }

    public async Task<Guid> AddSupplierLineAsync(
        Guid departureId,
        CreateTourismSupplierLineRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {departureId} FOR UPDATE")
            .FirstOrDefaultAsync(item => item.Status == "Draft" || item.Status == "Open", ct)
            ?? throw new InvalidOperationException("Supplier requirements can only be changed on a draft or open departure.");
        var contract = await _db.TourismSupplierContracts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == request.SupplierContractId
                && item.Status == "Active"
                && item.EffectiveFrom <= departure.StartsOn
                && item.EffectiveTo >= departure.StartsOn, ct)
            ?? throw new InvalidOperationException("An active supplier contract must cover the departure start date.");
        TourismAllotment? allotment = null;
        if (request.AllotmentId is Guid allotmentId)
        {
            allotment = await _db.TourismAllotments.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == allotmentId && item.Status == "Active"
                    && item.SupplierContractId == contract.Id
                    && item.ServiceDate >= departure.StartsOn && item.ServiceDate <= departure.EndsOn
                    && (item.DepartureId == null || item.DepartureId == departureId), ct)
                ?? throw new InvalidOperationException("Allotment is not active or does not match this contract and departure.");
        }
        if (await _db.TourismDepartureSupplierLines.AnyAsync(line =>
                line.DepartureId == departureId && line.SupplierContractId == contract.Id
                && line.Status != "Released", ct))
            throw new InvalidOperationException("This supplier contract already has an active requirement for the departure.");

        var line = new TourismDepartureSupplierLine
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = departureId,
            SupplierContractId = contract.Id,
            AllotmentId = allotment?.Id,
            Status = "Requested"
        };
        _db.TourismDepartureSupplierLines.Add(line);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return line.Id;
    }

    public async Task ConfirmSupplierLineAsync(
        Guid lineId,
        string confirmationReference,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var reference = confirmationReference.Trim();
        if (reference.Length is < 1 or > 120)
            throw new ArgumentException("A supplier confirmation reference is required.", nameof(confirmationReference));
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var line = await _db.TourismDepartureSupplierLines
            .FromSqlInterpolated($"SELECT * FROM tourism_departure_supplier_lines WHERE tenant_id = {_db.CurrentTenantId} AND id = {lineId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Supplier line was not found.");
        if (line.Status == "Confirmed")
        {
            if (line.ConfirmationReference != reference)
                throw new InvalidOperationException("The supplier line was already confirmed with a different reference.");
            return;
        }
        if (line.Status != "Requested")
            throw new InvalidOperationException("Only a requested supplier line can be confirmed.");
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {line.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(item => item.Status == "Draft" || item.Status == "Open", ct)
            ?? throw new InvalidOperationException("Supplier lines cannot be confirmed after departure operations begin.");
        if (line.AllotmentId is Guid allotmentId)
        {
            var allotment = await _db.TourismAllotments
                .FromSqlInterpolated($"SELECT * FROM tourism_allotments WHERE tenant_id = {_db.CurrentTenantId} AND id = {allotmentId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Supplier allotment was not found.");
            if (allotment.Status != "Active"
                || allotment.ReleaseAt <= DateTimeOffset.UtcNow
                || allotment.ServiceDate < departure.StartsOn
                || allotment.ServiceDate > departure.EndsOn
                || allotment.UsedQuantity >= allotment.AllocatedQuantity)
                throw new InvalidOperationException("Supplier allotment has expired, been released, or has no remaining availability.");
            allotment.UsedQuantity++;
        }
        line.Status = "Confirmed";
        line.ConfirmationReference = reference;
        line.ConfirmedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    public async Task ReleaseSupplierLineAsync(Guid lineId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var line = await _db.TourismDepartureSupplierLines
            .FromSqlInterpolated($"SELECT * FROM tourism_departure_supplier_lines WHERE tenant_id = {_db.CurrentTenantId} AND id = {lineId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Supplier line was not found.");
        if (line.Status == "Released")
            return;
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {line.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(item => item.Status == "Draft" || item.Status == "Open", ct)
            ?? throw new InvalidOperationException("Supplier lines cannot be released after departure operations begin.");
        if (line.Status == "Confirmed" && line.AllotmentId is Guid allotmentId)
        {
            var allotment = await _db.TourismAllotments
                .FromSqlInterpolated($"SELECT * FROM tourism_allotments WHERE tenant_id = {_db.CurrentTenantId} AND id = {allotmentId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("Supplier allotment was not found.");
            if (allotment.UsedQuantity <= 0)
                throw new InvalidOperationException("Supplier allotment usage is inconsistent and cannot be released.");
            allotment.UsedQuantity--;
        }
        line.Status = "Released";
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }
}
