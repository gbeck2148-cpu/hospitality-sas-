using HospitalitySaaS.Application.Payments;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed record RecordTourismPaymentRequest(
    Guid IdempotencyKey,
    decimal Amount,
    string PaymentMethod,
    string? Reference);

public sealed record RecordTourismRefundRequest(
    Guid IdempotencyKey,
    Guid CancellationRequestId,
    Guid OriginalPaymentId,
    decimal Amount,
    string PaymentMethod,
    string Reference);

public sealed record TourismPaymentDto(
    Guid Id,
    Guid BookingId,
    Guid? OriginalPaymentId,
    Guid? CancellationRequestId,
    string PaymentType,
    decimal Amount,
    string CurrencyCode,
    string PaymentMethod,
    string? Reference,
    string Status,
    Guid? JournalEntryId,
    DateTimeOffset CreatedAt,
    DateTimeOffset? RecordedAt);

public sealed record TourismFinanceOperationResult(
    Guid PaymentId,
    string Status,
    Guid? JournalEntryId,
    decimal AmountPaid,
    string? Message);

public sealed class TourismFinanceService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;
    private readonly PaymentAccountingService _paymentAccounting;
    private readonly TourismBookingLifecycleService _bookingLifecycle;

    public TourismFinanceService(
        AppDbContext db,
        TourismAccessService access,
        PaymentAccountingService paymentAccounting,
        TourismBookingLifecycleService bookingLifecycle)
    {
        _db = db;
        _access = access;
        _paymentAccounting = paymentAccounting;
        _bookingLifecycle = bookingLifecycle;
    }

    public async Task<TourismFinanceOperationResult> RecordPaymentAsync(
        Guid bookingId,
        RecordTourismPaymentRequest request,
        Guid actorUserId,
        bool canMarkFullyPaid,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        ValidateRequest(request.IdempotencyKey, request.Amount, request.PaymentMethod, request.Reference);
        var method = NormalizeMethod(request.PaymentMethod);
        return await RecordCollectionAsync(
            bookingId, request.IdempotencyKey, request.Amount, method, request.Reference,
            actorUserId, canMarkFullyPaid, allowClosedBooking: false, ct);
    }

    public async Task<TourismFinanceOperationResult> RecordGatewayPaymentAsync(
        Guid bookingId,
        Guid idempotencyKey,
        decimal amount,
        string paymentMethod,
        string reference,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (idempotencyKey == Guid.Empty || amount <= 0 || decimal.Round(amount, 2) != amount)
            throw new ArgumentException("A verified payment requires an idempotency key and positive, two-decimal amount.");
        var method = paymentMethod.Trim().ToLowerInvariant();
        if (method is not ("card" or "mobile_money"))
            throw new ArgumentException("Verified gateway payment method is invalid.", nameof(paymentMethod));
        if (string.IsNullOrWhiteSpace(reference) || reference.Trim().Length > 120)
            throw new ArgumentException("A valid gateway payment reference is required.", nameof(reference));

        return await RecordCollectionAsync(
            bookingId, idempotencyKey, amount, method, reference,
            actorUserId, canMarkFullyPaid: true, allowClosedBooking: true, ct);
    }

    private async Task<TourismFinanceOperationResult> RecordCollectionAsync(
        Guid bookingId,
        Guid idempotencyKey,
        decimal amount,
        string method,
        string? reference,
        Guid actorUserId,
        bool canMarkFullyPaid,
        bool allowClosedBooking,
        CancellationToken ct)
    {
        Guid paymentId;
        await using (var transaction = await _db.Database.BeginTransactionAsync(ct))
        {
            var booking = await LockBookingAsync(bookingId, ct);
            var existing = await _db.TourismPayments.FirstOrDefaultAsync(
                payment => payment.IdempotencyKey == idempotencyKey, ct);
            if (existing is not null)
            {
                EnsureSameRequest(existing, bookingId, null, null, "Collection", amount, method, reference);
                paymentId = existing.Id;
            }
            else
            {
                if (!allowClosedBooking
                    && booking.Status is ("Cancelled" or "CancellationRequested" or "Completed" or "NoShow"))
                    throw new InvalidOperationException("Payments cannot be recorded for a closed or cancelling booking.");
                var pendingCollections = await _db.TourismPayments
                    .Where(payment => payment.BookingId == bookingId
                        && payment.PaymentType == "Collection"
                        && payment.Status == "PendingAccounting")
                    .SumAsync(payment => (decimal?)payment.Amount, ct) ?? 0m;
                var outstanding = booking.TotalAmount - booking.AmountPaid - pendingCollections;
                if (amount > outstanding)
                    throw new InvalidOperationException("Payment exceeds the booking's outstanding balance.");

                var payment = new TourismPayment
                {
                    Id = Guid.NewGuid(),
                    TenantId = _db.CurrentTenantId,
                    BookingId = bookingId,
                    IdempotencyKey = idempotencyKey,
                    Amount = amount,
                    CurrencyCode = booking.CurrencyCode,
                    PaymentType = "Collection",
                    PaymentMethod = method,
                    Reference = reference?.Trim(),
                    Status = "PendingAccounting",
                    CreatedAt = DateTimeOffset.UtcNow
                };
                _db.TourismPayments.Add(payment);
                await _db.SaveChangesAsync(ct);
                paymentId = payment.Id;
            }
            await transaction.CommitAsync(ct);
        }
        return await ReconcilePaymentAsync(paymentId, actorUserId, canMarkFullyPaid, ct);
    }

    public async Task<TourismFinanceOperationResult> RecordRefundAsync(
        Guid bookingId,
        RecordTourismRefundRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        ValidateRequest(request.IdempotencyKey, request.Amount, request.PaymentMethod, request.Reference);
        if (request.OriginalPaymentId == Guid.Empty || request.CancellationRequestId == Guid.Empty)
            throw new ArgumentException("Original payment and cancellation request are required.", nameof(request));
        if (string.IsNullOrWhiteSpace(request.Reference))
            throw new ArgumentException("A refund reference is required.", nameof(request));
        var method = NormalizeMethod(request.PaymentMethod);
        var reference = request.Reference.Trim();
        Guid refundId;

        await using (var transaction = await _db.Database.BeginTransactionAsync(ct))
        {
            var booking = await LockBookingAsync(bookingId, ct);
            var existing = await _db.TourismPayments.FirstOrDefaultAsync(
                payment => payment.IdempotencyKey == request.IdempotencyKey, ct);
            if (existing is not null)
            {
                EnsureSameRequest(
                    existing, bookingId, request.OriginalPaymentId, request.CancellationRequestId, "Refund",
                    request.Amount, method, reference);
                refundId = existing.Id;
            }
            else
            {
                if (booking.Status != "CancellationRequested")
                    throw new InvalidOperationException("Tourism refunds can only be processed for a cancellation request.");
                var cancellation = await _db.TourismCancellationRequests
                    .FromSqlInterpolated($"SELECT * FROM tourism_booking_cancellation_requests WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.CancellationRequestId} FOR UPDATE")
                    .FirstOrDefaultAsync(ct)
                    ?? throw new KeyNotFoundException("Cancellation request was not found.");
                if (cancellation.BookingId != bookingId
                    || cancellation.Status is not ("PendingFinance" or "Processing"))
                    throw new InvalidOperationException("Cancellation request is not eligible for a refund.");
                var original = await _db.TourismPayments
                    .FromSqlInterpolated($"SELECT * FROM tourism_payments WHERE tenant_id = {_db.CurrentTenantId} AND id = {request.OriginalPaymentId} FOR UPDATE")
                    .FirstOrDefaultAsync(ct)
                    ?? throw new KeyNotFoundException("Original payment was not found.");
                if (original.BookingId != bookingId || original.PaymentType != "Collection"
                    || original.Status != "Recorded")
                    throw new InvalidOperationException("Refunds require a recorded collection belonging to this booking.");

                var existingRefunds = await _db.TourismPayments
                    .Where(payment => payment.OriginalPaymentId == original.Id
                        && payment.PaymentType == "Refund")
                    .SumAsync(payment => (decimal?)payment.Amount, ct) ?? 0m;
                var pendingRefunds = await _db.TourismPayments
                    .Where(payment => payment.BookingId == bookingId
                        && payment.PaymentType == "Refund"
                        && payment.Status == "PendingAccounting")
                    .SumAsync(payment => (decimal?)payment.Amount, ct) ?? 0m;
                var cancellationRefunds = await _db.TourismPayments
                    .Where(payment => payment.CancellationRequestId == cancellation.Id
                        && payment.PaymentType == "Refund")
                    .SumAsync(payment => (decimal?)payment.Amount, ct) ?? 0m;
                if (request.Amount > original.Amount - existingRefunds
                    || request.Amount > booking.AmountPaid - pendingRefunds
                    || request.Amount > cancellation.RefundAmount - cancellationRefunds)
                    throw new InvalidOperationException("Refund exceeds the unrefunded amount received for this booking.");

                var refund = new TourismPayment
                {
                    Id = Guid.NewGuid(),
                    TenantId = _db.CurrentTenantId,
                    BookingId = bookingId,
                    OriginalPaymentId = original.Id,
                    CancellationRequestId = cancellation.Id,
                    IdempotencyKey = request.IdempotencyKey,
                    Amount = request.Amount,
                    CurrencyCode = booking.CurrencyCode,
                    PaymentType = "Refund",
                    PaymentMethod = method,
                    Reference = reference,
                    Status = "PendingAccounting",
                    CreatedAt = DateTimeOffset.UtcNow
                };
                _db.TourismPayments.Add(refund);
                await _db.SaveChangesAsync(ct);
                refundId = refund.Id;
            }

            await transaction.CommitAsync(ct);
        }

        return await ReconcilePaymentAsync(refundId, actorUserId, canMarkFullyPaid: true, ct);
    }

    public async Task<TourismFinanceOperationResult> ReconcilePaymentAsync(
        Guid paymentId,
        Guid actorUserId,
        bool canMarkFullyPaid,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var payment = await _db.TourismPayments.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == paymentId, ct)
            ?? throw new KeyNotFoundException("Tourism payment was not found.");
        if (payment.Status == "Recorded")
        {
            var paid = await _db.TourismBookings.AsNoTracking()
                .Where(booking => booking.Id == payment.BookingId)
                .Select(booking => booking.AmountPaid)
                .FirstAsync(ct);
            return new TourismFinanceOperationResult(
                payment.Id, payment.Status, payment.JournalEntryId, paid, null);
        }

        var accounting = await _paymentAccounting.CreateTourismBookingPaymentJournalAsync(paymentId, ct);
        if (!accounting.Success || accounting.Id is not Guid journalId)
            return await GetPendingResultAsync(payment, accounting.Error, ct);
        var journalStatus = await _db.JournalEntries.AsNoTracking()
            .Where(journal => journal.Id == journalId)
            .Select(journal => journal.Status)
            .FirstOrDefaultAsync(ct);
        if (journalStatus != "Posted")
            return await GetPendingResultAsync(
                payment, "The Finance journal is still awaiting posting.", ct);

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var lockedPayment = await _db.TourismPayments
            .FromSqlInterpolated($"SELECT * FROM tourism_payments WHERE tenant_id = {_db.CurrentTenantId} AND id = {paymentId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Tourism payment was not found.");
        var booking = await LockBookingAsync(lockedPayment.BookingId, ct);
        if (lockedPayment.Status != "Recorded")
        {
            if (lockedPayment.PaymentType == "Refund")
            {
                if (booking.Status != "CancellationRequested"
                    || lockedPayment.CancellationRequestId is not Guid cancellationId)
                    throw new InvalidOperationException("Refund can only be reconciled while its cancellation request is active.");
                var cancellation = await _db.TourismCancellationRequests
                    .FromSqlInterpolated($"SELECT * FROM tourism_booking_cancellation_requests WHERE tenant_id = {_db.CurrentTenantId} AND id = {cancellationId} FOR UPDATE")
                    .FirstOrDefaultAsync(ct)
                    ?? throw new KeyNotFoundException("Cancellation request was not found.");
                if (cancellation.BookingId != booking.Id
                    || cancellation.Status is not ("PendingFinance" or "Processing"))
                    throw new InvalidOperationException("Cancellation request is no longer eligible for refund reconciliation.");
                booking.AmountPaid -= lockedPayment.Amount;
                if (booking.AmountPaid < 0)
                    throw new InvalidOperationException("Refund would make the booking's paid balance negative.");
                cancellation.Status = "Processing";
                lockedPayment.Status = "Recorded";
                lockedPayment.JournalEntryId = journalId;
                lockedPayment.RecordedAt = DateTimeOffset.UtcNow;
                booking.UpdatedAt = DateTimeOffset.UtcNow;
                await _db.SaveChangesAsync(ct);
                var cancellationRefunds = await _db.TourismPayments
                    .Where(payment => payment.CancellationRequestId == cancellation.Id
                        && payment.PaymentType == "Refund"
                        && payment.Status == "Recorded")
                    .SumAsync(payment => (decimal?)payment.Amount, ct) ?? 0m;
                if (cancellationRefunds >= cancellation.RefundAmount)
                {
                    await _bookingLifecycle.CompleteCancellationWithinTransactionAsync(
                        cancellation, booking, actorUserId, ct);
                    await _db.SaveChangesAsync(ct);
                }
            }
            else
            {
                booking.AmountPaid += lockedPayment.Amount;
                if (booking.AmountPaid > booking.TotalAmount)
                    throw new InvalidOperationException("Recorded payments exceed the booking total.");
                if (booking.Status == "Pending" && booking.AmountPaid >= booking.DepositRequiredAmount)
                    booking.Status = booking.AmountPaid == booking.TotalAmount ? "FullyPaid" : "Confirmed";
                else if (canMarkFullyPaid && booking.AmountPaid == booking.TotalAmount)
                    booking.Status = "FullyPaid";
            }
            if (lockedPayment.PaymentType != "Refund")
            {
                lockedPayment.Status = "Recorded";
                lockedPayment.JournalEntryId = journalId;
                lockedPayment.RecordedAt = DateTimeOffset.UtcNow;
                booking.UpdatedAt = DateTimeOffset.UtcNow;
                await _db.SaveChangesAsync(ct);
            }
        }
        await transaction.CommitAsync(ct);
        return new TourismFinanceOperationResult(
            lockedPayment.Id, lockedPayment.Status, lockedPayment.JournalEntryId,
            booking.AmountPaid, null);
    }

    public async Task<IReadOnlyList<TourismPaymentDto>> ListBookingPaymentsAsync(
        Guid bookingId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (!await _db.TourismBookings.AnyAsync(booking => booking.Id == bookingId, ct))
            throw new KeyNotFoundException("Booking was not found.");
        return await _db.TourismPayments.AsNoTracking()
            .Where(payment => payment.BookingId == bookingId)
            .OrderByDescending(payment => payment.CreatedAt)
            .Select(payment => new TourismPaymentDto(
                payment.Id,
                payment.BookingId,
                payment.OriginalPaymentId,
                payment.CancellationRequestId,
                payment.PaymentType,
                payment.Amount,
                payment.CurrencyCode,
                payment.PaymentMethod,
                payment.Reference,
                payment.Status,
                payment.JournalEntryId,
                payment.CreatedAt,
                payment.RecordedAt))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyList<TourismPaymentDto>> ListPendingPaymentsAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        return await _db.TourismPayments.AsNoTracking()
            .Where(payment => payment.Status == "PendingAccounting")
            .OrderBy(payment => payment.CreatedAt)
            .Take(100)
            .Select(payment => new TourismPaymentDto(
                payment.Id,
                payment.BookingId,
                payment.OriginalPaymentId,
                payment.CancellationRequestId,
                payment.PaymentType,
                payment.Amount,
                payment.CurrencyCode,
                payment.PaymentMethod,
                payment.Reference,
                payment.Status,
                payment.JournalEntryId,
                payment.CreatedAt,
                payment.RecordedAt))
            .ToListAsync(ct);
    }

    private async Task<TourismBooking> LockBookingAsync(Guid bookingId, CancellationToken ct) =>
        await _db.TourismBookings
            .FromSqlInterpolated($"SELECT * FROM tourism_bookings WHERE tenant_id = {_db.CurrentTenantId} AND id = {bookingId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
        ?? throw new KeyNotFoundException("Booking was not found.");

    private async Task<TourismFinanceOperationResult> GetPendingResultAsync(
        TourismPayment payment,
        string? message,
        CancellationToken ct)
    {
        var amountPaid = await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.Id == payment.BookingId)
            .Select(booking => booking.AmountPaid)
            .FirstAsync(ct);
        return new TourismFinanceOperationResult(
            payment.Id, "PendingAccounting", payment.JournalEntryId, amountPaid,
            message ?? "Finance posting is pending. Reconcile this payment after resolving the accounting issue.");
    }

    private static void ValidateRequest(
        Guid idempotencyKey,
        decimal amount,
        string paymentMethod,
        string? reference)
    {
        if (idempotencyKey == Guid.Empty)
            throw new ArgumentException("A non-empty idempotency key is required.", nameof(idempotencyKey));
        if (amount <= 0 || decimal.Round(amount, 2) != amount)
            throw new ArgumentOutOfRangeException(nameof(amount), "Amount must be positive and use no more than two decimal places.");
        if (NormalizeMethod(paymentMethod) == "bank_transfer"
            && string.IsNullOrWhiteSpace(reference))
            throw new ArgumentException("A bank transfer reference is required.", nameof(reference));
        if (reference?.Trim().Length > 120)
            throw new ArgumentException("Reference must be at most 120 characters.", nameof(reference));
    }

    private static string NormalizeMethod(string? method)
    {
        if (string.IsNullOrWhiteSpace(method))
            throw new ArgumentException("Payment method is required.", nameof(method));
        var normalized = method.Trim().ToLowerInvariant();
        if (normalized is not ("cash" or "bank_transfer"))
            throw new ArgumentException("Payment method must be cash or a verified bank transfer.", nameof(method));
        return normalized;
    }

    private static void EnsureSameRequest(
        TourismPayment existing,
        Guid bookingId,
        Guid? originalPaymentId,
        Guid? cancellationRequestId,
        string paymentType,
        decimal amount,
        string paymentMethod,
        string? reference)
    {
        if (existing.BookingId != bookingId
            || existing.OriginalPaymentId != originalPaymentId
            || existing.CancellationRequestId != cancellationRequestId
            || existing.PaymentType != paymentType
            || existing.Amount != amount
            || existing.PaymentMethod != paymentMethod
            || !string.Equals(existing.Reference, reference?.Trim(), StringComparison.Ordinal))
            throw new InvalidOperationException("This idempotency key was already used for a different payment request.");
    }

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }
}
