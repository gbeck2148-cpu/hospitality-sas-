using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed record TourismTenantSettingsRequest(
    string BaseCurrencyCode,
    IReadOnlyList<string> SupportedCurrencies,
    decimal DefaultDepositPercentage,
    int QuoteExpiryDays,
    IReadOnlyList<TourismCancellationTier> CancellationTiers,
    decimal DiscountApprovalPercentage,
    decimal? GmDiscountApprovalPercentage);

public sealed record TourismTenantSettingsDto(
    string BaseCurrencyCode,
    IReadOnlyList<string> SupportedCurrencies,
    decimal DefaultDepositPercentage,
    int QuoteExpiryDays,
    IReadOnlyList<TourismCancellationTier> CancellationTiers,
    decimal DiscountApprovalPercentage,
    decimal? GmDiscountApprovalPercentage);

public sealed record TourismCancellationRequestDto(
    Guid Id,
    Guid BookingId,
    string Status,
    string Reason,
    decimal RefundAmount,
    decimal RefundPercentage,
    DateTimeOffset RequestedAt,
    DateTimeOffset? CompletedAt);

public sealed record AmendTourismBookingRequest(Guid DepartureId, string Reason);
public sealed record RequestTourismCancellationRequest(string Reason);
public sealed record TourismCancellationRejection(string Reason);

public sealed class TourismBookingLifecycleService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;

    public TourismBookingLifecycleService(AppDbContext db, TourismAccessService access)
    {
        _db = db;
        _access = access;
    }

    public async Task<TourismTenantSettingsDto?> GetSettingsAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var settings = await _db.TourismTenantSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct);
        return settings is null ? null : ToDto(settings);
    }

    public async Task SaveSettingsAsync(TourismTenantSettingsRequest request, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        if (request.SupportedCurrencies is null || request.CancellationTiers is null)
            throw new ArgumentException("Supported currencies and cancellation tiers are required.", nameof(request));
        var baseCurrency = NormalizeCurrency(request.BaseCurrencyCode);
        var currencies = request.SupportedCurrencies
            .Select(NormalizeCurrency)
            .Distinct(StringComparer.Ordinal)
            .Order(StringComparer.Ordinal)
            .ToArray();
        if (currencies.Length == 0 || !currencies.Contains(baseCurrency, StringComparer.Ordinal))
            throw new ArgumentException("Supported currencies must include the base currency.", nameof(request));
        if (request.DefaultDepositPercentage is < 0 or > 100
            || request.DiscountApprovalPercentage is < 0 or > 100
            || request.GmDiscountApprovalPercentage is < 0 or > 100
            || request.QuoteExpiryDays is < 1 or > 365)
            throw new ArgumentException("Tourism deposit, discount, or quote-expiry settings are outside allowed limits.", nameof(request));
        if (request.DefaultDepositPercentage != decimal.Round(request.DefaultDepositPercentage, 2)
            || request.DiscountApprovalPercentage != decimal.Round(request.DiscountApprovalPercentage, 2)
            || request.GmDiscountApprovalPercentage is decimal gmThreshold
                && gmThreshold != decimal.Round(gmThreshold, 2))
            throw new ArgumentException("Tourism percentages may have no more than two decimal places.", nameof(request));
        var knownCurrencies = await _db.IsoCurrencies.AsNoTracking()
            .Where(currency => currencies.Contains(currency.Code))
            .Select(currency => currency.Code)
            .ToListAsync(ct);
        if (currencies.Any(currency => currency.Length != 3)
            || knownCurrencies.Count != currencies.Length)
            throw new ArgumentException("All tourism currencies must be supported ISO 4217 codes.", nameof(request));

        var tiers = ValidateCancellationTiers(request.CancellationTiers);
        var settings = await _db.TourismTenantSettings.FirstOrDefaultAsync(ct);
        if (settings is null)
        {
            settings = new TourismTenantSettings { TenantId = _db.CurrentTenantId };
            _db.TourismTenantSettings.Add(settings);
        }
        settings.BaseCurrencyCode = baseCurrency;
        settings.SupportedCurrenciesJson = JsonSerializer.Serialize(currencies);
        settings.DefaultDepositPercentage = request.DefaultDepositPercentage;
        settings.QuoteExpiryDays = request.QuoteExpiryDays;
        settings.CancellationTiersJson = JsonSerializer.Serialize(tiers);
        settings.DiscountApprovalPercentage = request.DiscountApprovalPercentage;
        settings.GmDiscountApprovalPercentage = request.GmDiscountApprovalPercentage;
        settings.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<TourismCancellationRequestDto> RequestCancellationAsync(
        Guid bookingId,
        Guid actorUserId,
        string reason,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        reason = reason?.Trim() ?? string.Empty;
        if (reason.Length is < 1 or > 1000)
            throw new ArgumentException("Cancellation reason must contain 1 to 1000 characters.", nameof(reason));

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await LockBookingAsync(bookingId, ct);
        if (booking.Status is not ("Confirmed" or "FullyPaid" or "Amended"))
            throw new InvalidOperationException("Only a confirmed, paid, or amended booking can be cancelled.");
        if (await _db.TourismPayments.AnyAsync(payment =>
                payment.BookingId == bookingId && payment.Status == "PendingAccounting", ct))
            throw new InvalidOperationException("Resolve pending Finance payments before requesting cancellation.");
        if (await _db.TourismCancellationRequests.AnyAsync(request =>
                request.BookingId == bookingId
                && (request.Status == "PendingFinance" || request.Status == "Processing"), ct))
            throw new InvalidOperationException("This booking already has a cancellation request in progress.");

        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == booking.DepartureId, ct)
            ?? throw new KeyNotFoundException("Booking departure was not found.");
        var daysBeforeDeparture = departure.StartsOn.DayNumber
            - DateOnly.FromDateTime(DateTime.UtcNow).DayNumber;
        if (daysBeforeDeparture < 0)
            throw new InvalidOperationException("A booking cannot be cancelled after its departure has started.");
        var tiers = DeserializeCancellationTiers(booking.CancellationPolicySnapshotJson);
        var selectedTier = tiers
            .Where(tier => tier.MinimumDaysBeforeDeparture <= daysBeforeDeparture)
            .OrderByDescending(tier => tier.MinimumDaysBeforeDeparture)
            .FirstOrDefault()
            ?? throw new InvalidOperationException("The booking has no cancellation tier for its departure date.");
        var refundAmount = TourismWorkflow.CalculateCancellationRefund(
            booking.AmountPaid, daysBeforeDeparture, tiers);
        var cancellation = new TourismCancellationRequest
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            BookingId = bookingId,
            RequestedByUserId = actorUserId,
            Reason = reason,
            RefundAmount = refundAmount,
            RefundPercentage = selectedTier.RefundPercentage,
            PolicySnapshotJson = JsonSerializer.Serialize(new
            {
                daysBeforeDeparture,
                selectedTier.MinimumDaysBeforeDeparture,
                selectedTier.RefundPercentage
            }),
            PriorBookingStatus = booking.Status,
            Status = refundAmount == 0 ? "Completed" : "PendingFinance",
            RequestedAt = DateTimeOffset.UtcNow,
            CompletedByUserId = refundAmount == 0 ? actorUserId : null,
            CompletedAt = refundAmount == 0 ? DateTimeOffset.UtcNow : null
        };
        booking.Status = "CancellationRequested";
        booking.CancellationReason = reason;
        booking.UpdatedAt = DateTimeOffset.UtcNow;
        _db.TourismCancellationRequests.Add(cancellation);
        await _db.SaveChangesAsync(ct);
        if (refundAmount == 0)
        {
            await CompleteCancellationAsync(cancellation, booking, actorUserId, ct);
            await _db.SaveChangesAsync(ct);
        }
        await transaction.CommitAsync(ct);
        return ToDto(cancellation);
    }

    public async Task<TourismCancellationRequestDto> RejectCancellationAsync(
        Guid cancellationRequestId,
        Guid financeUserId,
        string reason,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        reason = reason?.Trim() ?? string.Empty;
        if (reason.Length is < 1 or > 1000)
            throw new ArgumentException("A rejection reason is required.", nameof(reason));
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var cancellation = await _db.TourismCancellationRequests
            .FromSqlInterpolated($"SELECT * FROM tourism_booking_cancellation_requests WHERE tenant_id = {_db.CurrentTenantId} AND id = {cancellationRequestId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Cancellation request was not found.");
        if (cancellation.Status is not ("PendingFinance" or "Processing"))
            throw new InvalidOperationException("Only an active cancellation request can be rejected.");
        var booking = await LockBookingAsync(cancellation.BookingId, ct);
        if (await _db.TourismPayments.AnyAsync(payment =>
                payment.CancellationRequestId == cancellationRequestId, ct))
            throw new InvalidOperationException("A cancellation with an initiated refund cannot be rejected.");
        cancellation.Status = "Rejected";
        cancellation.FinanceNote = reason;
        cancellation.CompletedByUserId = financeUserId;
        cancellation.CompletedAt = DateTimeOffset.UtcNow;
        booking.Status = cancellation.PriorBookingStatus;
        booking.CancellationReason = null;
        booking.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return ToDto(cancellation);
    }

    public async Task<IReadOnlyList<TourismCancellationRequestDto>> ListCancellationsAsync(
        Guid bookingId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (!await _db.TourismBookings.AnyAsync(booking => booking.Id == bookingId, ct))
            throw new KeyNotFoundException("Booking was not found.");
        return await _db.TourismCancellationRequests.AsNoTracking()
            .Where(request => request.BookingId == bookingId)
            .OrderByDescending(request => request.RequestedAt)
            .Select(request => new TourismCancellationRequestDto(
                request.Id, request.BookingId, request.Status, request.Reason,
                request.RefundAmount, request.RefundPercentage,
                request.RequestedAt, request.CompletedAt))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<TourismCancellationRequestDto>> ListPendingCancellationsAsync(
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismCancellationRequests.AsNoTracking()
            .Where(request => request.Status == "PendingFinance" || request.Status == "Processing")
            .OrderBy(request => request.RequestedAt)
            .Take(100)
            .Select(request => new TourismCancellationRequestDto(
                request.Id, request.BookingId, request.Status, request.Reason,
                request.RefundAmount, request.RefundPercentage,
                request.RequestedAt, request.CompletedAt))
            .ToListAsync(ct);
    }

    public async Task<Guid> AmendBookingAsync(
        Guid bookingId,
        Guid actorUserId,
        AmendTourismBookingRequest request,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        var reason = request.Reason?.Trim() ?? string.Empty;
        if (reason.Length is < 1 or > 1000 || request.DepartureId == Guid.Empty)
            throw new ArgumentException("A target departure and amendment reason are required.", nameof(request));
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await LockBookingAsync(bookingId, ct);
        if (booking.Status is not ("Confirmed" or "FullyPaid" or "Amended"))
            throw new InvalidOperationException("Only an active booking can be amended.");
        if (booking.DepartureId == request.DepartureId)
            throw new InvalidOperationException("The booking already uses the requested departure.");
        if (await _db.TourismPayments.AnyAsync(payment =>
                payment.BookingId == bookingId && payment.Status == "PendingAccounting", ct))
            throw new InvalidOperationException("Resolve pending Finance payments before amending the booking.");

        var departureIds = new[] { booking.DepartureId, request.DepartureId }.Order().ToArray();
        var lockedDepartures = new Dictionary<Guid, TourismDeparture>();
        foreach (var departureId in departureIds)
        {
            var departure = await _db.TourismDepartures
                .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {departureId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("A booking departure was not found.");
            lockedDepartures.Add(departure.Id, departure);
        }
        var oldDeparture = lockedDepartures[booking.DepartureId];
        var newDeparture = lockedDepartures[request.DepartureId];
        if (newDeparture.Status != "Open"
            || newDeparture.StartsOn <= DateOnly.FromDateTime(DateTime.UtcNow)
            || newDeparture.CurrencyCode != booking.CurrencyCode)
            throw new InvalidOperationException("The new departure must be open, in the same currency, and in the future.");
        var travelerCount = await GetTravelerCountAsync(booking, ct);
        if (newDeparture.ReservedTravelers + travelerCount > newDeparture.Capacity)
            throw new InvalidOperationException("The new departure does not have enough remaining capacity.");

        var discountPercentage = 0m;
        if (booking.QuoteId is Guid quoteId)
        {
            var quote = await _db.TourismQuotes.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == quoteId, ct)
                ?? throw new KeyNotFoundException("Booking quote was not found.");
            if (quote.GrossAmount > 0)
                discountPercentage = quote.DiscountAmount / quote.GrossAmount;
        }
        var grossAmount = decimal.Round(
            newDeparture.PricePerTraveler * travelerCount, 2, MidpointRounding.AwayFromZero);
        var totalAmount = decimal.Round(
            grossAmount * (1m - discountPercentage), 2, MidpointRounding.AwayFromZero);
        if (totalAmount < booking.AmountPaid)
            throw new InvalidOperationException("The amendment total cannot be lower than payments already recorded.");
        if (!TourismWorkflow.CanTransitionBooking(booking.Status, "Amended"))
            throw new InvalidOperationException("The booking cannot transition to Amended from its current status.");

        var previousTotal = booking.TotalAmount;
        if (oldDeparture.ReservedTravelers < travelerCount)
            throw new InvalidOperationException("The original departure capacity reservation is inconsistent.");
        oldDeparture.ReservedTravelers -= travelerCount;
        newDeparture.ReservedTravelers += travelerCount;
        oldDeparture.UpdatedAt = DateTimeOffset.UtcNow;
        newDeparture.UpdatedAt = DateTimeOffset.UtcNow;
        booking.DepartureId = newDeparture.Id;
        booking.TotalAmount = totalAmount;
        booking.DepositRequiredAmount = decimal.Round(
            totalAmount == 0 ? 0 : totalAmount * booking.DepositRequiredAmount / Math.Max(previousTotal, 0.01m),
            2,
            MidpointRounding.AwayFromZero);
        booking.Status = "Amended";
        booking.UpdatedAt = DateTimeOffset.UtcNow;
        var amendment = new TourismBookingAmendment
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            BookingId = bookingId,
            ChangedByUserId = actorUserId,
            PreviousDepartureId = oldDeparture.Id,
            NewDepartureId = newDeparture.Id,
            PreviousTotalAmount = previousTotal,
            NewTotalAmount = totalAmount,
            TravelerCount = travelerCount,
            Reason = reason,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismBookingAmendments.Add(amendment);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return amendment.Id;
    }

    public async Task<IReadOnlyList<TourismBookingAmendment>> ListAmendmentsAsync(
        Guid bookingId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (!await _db.TourismBookings.AnyAsync(booking => booking.Id == bookingId, ct))
            throw new KeyNotFoundException("Booking was not found.");
        return await _db.TourismBookingAmendments.AsNoTracking()
            .Where(amendment => amendment.BookingId == bookingId)
            .OrderByDescending(amendment => amendment.CreatedAt)
            .ToListAsync(ct);
    }

    public async Task SettleBookingAsync(Guid bookingId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var booking = await LockBookingAsync(bookingId, ct);
        if (booking.Status == "FullyPaid")
        {
            await transaction.CommitAsync(ct);
            return;
        }
        if (booking.Status is not ("Confirmed" or "Amended")
            || booking.AmountPaid != booking.TotalAmount)
            throw new InvalidOperationException("A booking can be marked fully paid only when recorded payments equal its total.");
        if (await _db.TourismPayments.AnyAsync(payment =>
                payment.BookingId == bookingId && payment.Status == "PendingAccounting", ct))
            throw new InvalidOperationException("Resolve pending Finance payments before settling the booking.");
        booking.Status = "FullyPaid";
        booking.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }

    public async Task CompleteCancellationWithinTransactionAsync(
        TourismCancellationRequest cancellation,
        TourismBooking booking,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (cancellation.Status is not ("PendingFinance" or "Processing")
            || booking.Status != "CancellationRequested"
            || cancellation.BookingId != booking.Id)
            throw new InvalidOperationException("Cancellation is no longer eligible for completion.");
        await CompleteCancellationAsync(cancellation, booking, actorUserId, ct);
    }

    private async Task CompleteCancellationAsync(
        TourismCancellationRequest cancellation,
        TourismBooking booking,
        Guid actorUserId,
        CancellationToken ct)
    {
        var travelerCount = await GetTravelerCountAsync(booking, ct);
        var departure = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {booking.DepartureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Booking departure was not found.");
        if (departure.ReservedTravelers < travelerCount)
            throw new InvalidOperationException("Departure capacity reservation is inconsistent and cannot be released.");
        departure.ReservedTravelers -= travelerCount;
        departure.UpdatedAt = DateTimeOffset.UtcNow;
        booking.Status = "Cancelled";
        booking.UpdatedAt = DateTimeOffset.UtcNow;
        cancellation.Status = "Completed";
        cancellation.CompletedByUserId = actorUserId;
        cancellation.CompletedAt = DateTimeOffset.UtcNow;
    }

    private async Task<int> GetTravelerCountAsync(TourismBooking booking, CancellationToken ct)
    {
        if (booking.QuoteId is Guid quoteId)
        {
            var leadCount = await _db.TourismQuotes
                .Where(quote => quote.Id == quoteId)
                .Join(_db.TourismLeads, quote => quote.LeadId, lead => lead.Id,
                    (_, lead) => lead.TravelerCount)
                .FirstOrDefaultAsync(ct);
            if (leadCount > 0)
                return leadCount;
        }
        return Math.Max(1, await _db.TourismTravelers.CountAsync(
            traveler => traveler.BookingId == booking.Id, ct));
    }

    private async Task<TourismBooking> LockBookingAsync(Guid bookingId, CancellationToken ct) =>
        await _db.TourismBookings
            .FromSqlInterpolated($"SELECT * FROM tourism_bookings WHERE tenant_id = {_db.CurrentTenantId} AND id = {bookingId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
        ?? throw new KeyNotFoundException("Booking was not found.");

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }

    private static TourismTenantSettingsDto ToDto(TourismTenantSettings settings) =>
        new(
            settings.BaseCurrencyCode,
            JsonSerializer.Deserialize<string[]>(settings.SupportedCurrenciesJson) ?? [],
            settings.DefaultDepositPercentage,
            settings.QuoteExpiryDays,
            DeserializeCancellationTiers(settings.CancellationTiersJson),
            settings.DiscountApprovalPercentage,
            settings.GmDiscountApprovalPercentage);

    private static TourismCancellationRequestDto ToDto(TourismCancellationRequest request) =>
        new(request.Id, request.BookingId, request.Status, request.Reason,
            request.RefundAmount, request.RefundPercentage, request.RequestedAt, request.CompletedAt);

    private static string NormalizeCurrency(string? currencyCode)
    {
        var normalized = currencyCode?.Trim().ToUpperInvariant() ?? string.Empty;
        if (normalized.Length != 3 || !normalized.All(char.IsAsciiLetter))
            throw new ArgumentException("Currency must be an ISO 4217 code.", nameof(currencyCode));
        return normalized;
    }

    private static TourismCancellationTier[] ValidateCancellationTiers(
        IReadOnlyList<TourismCancellationTier>? tiers)
    {
        if (tiers is null)
            throw new ArgumentException("Cancellation tiers are required.", nameof(tiers));
        if (tiers.Count == 0
            || tiers.Any(tier => tier.MinimumDaysBeforeDeparture < 0
                || tier.RefundPercentage is < 0 or > 100
                || tier.RefundPercentage != decimal.Round(tier.RefundPercentage, 2))
            || tiers.Select(tier => tier.MinimumDaysBeforeDeparture).Distinct().Count() != tiers.Count
            || tiers.Count > 20
            || tiers.All(tier => tier.MinimumDaysBeforeDeparture != 0))
            throw new ArgumentException("Cancellation tiers must include a zero-day threshold and use unique non-negative days with refund percentages from 0 to 100.");
        return tiers.OrderByDescending(tier => tier.MinimumDaysBeforeDeparture).ToArray();
    }

    private static TourismCancellationTier[] DeserializeCancellationTiers(string json)
    {
        try
        {
            var tiers = JsonSerializer.Deserialize<TourismCancellationTier[]>(json) ?? [];
            return ValidateCancellationTiers(tiers);
        }
        catch (JsonException exception)
        {
            throw new InvalidOperationException("The booking's cancellation-policy snapshot is invalid.", exception);
        }
    }
}
