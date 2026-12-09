using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Tourism;

public sealed record TourismAccountingSettingsRequest(
    Guid RevenueAccountId,
    Guid DepositLiabilityAccountId,
    Guid SupplierExpenseAccountId,
    Guid CommissionExpenseAccountId,
    Guid PayableAccountId,
    Guid OnTripExpenseAccountId,
    Guid OnTripExpensePayableAccountId);

public sealed record TourismAccountingSettingsDto(
    Guid RevenueAccountId,
    Guid DepositLiabilityAccountId,
    Guid SupplierExpenseAccountId,
    Guid CommissionExpenseAccountId,
    Guid PayableAccountId,
    Guid OnTripExpenseAccountId,
    Guid OnTripExpensePayableAccountId,
    string BaseCurrencyCode);

public sealed record RecordTourismSupplierInvoiceRequest(
    Guid IdempotencyKey,
    string InvoiceNumber,
    string CurrencyCode,
    DateOnly InvoiceDate,
    decimal Subtotal,
    decimal Tax,
    Guid? TaxAccountId,
    DateOnly? DueDate,
    string? Memo);

public sealed record TourismDepartureCloseRequest(Guid IdempotencyKey);
public sealed record TourismFinanceDecisionRequest(string? Note);

public sealed record TourismDeparturePnl(
    Guid DepartureId,
    string PackageName,
    string Status,
    string CurrencyCode,
    decimal RevenueCollected,
    decimal RevenueRecognized,
    decimal SupplierCosts,
    decimal CommissionCosts,
    decimal OnTripExpenses,
    decimal NetMargin,
    bool IsClosed);

public sealed class TourismFinanceOperationsService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;
    private readonly FinanceService _finance;

    public TourismFinanceOperationsService(
        AppDbContext db,
        TourismAccessService access,
        FinanceService finance)
    {
        _db = db;
        _access = access;
        _finance = finance;
    }

    public async Task<TourismAccountingSettingsDto?> GetAccountingSettingsAsync(CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var settings = await _db.TourismAccountingSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct);
        if (settings is null)
            return null;
        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct)
            ?? throw new InvalidOperationException("Configure tenant finance settings before tourism accounting.");
        return ToSettingsDto(settings, financeSettings.BaseCurrencyCode);
    }

    public async Task SaveAccountingSettingsAsync(
        TourismAccountingSettingsRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        if (actorUserId == Guid.Empty)
            throw new ArgumentException("An acting user is required.", nameof(actorUserId));
        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct)
            ?? throw new InvalidOperationException("Configure tenant finance settings before tourism accounting.");

        var accountIds = new[]
        {
            request.RevenueAccountId,
            request.DepositLiabilityAccountId,
            request.SupplierExpenseAccountId,
            request.CommissionExpenseAccountId,
            request.PayableAccountId,
            request.OnTripExpenseAccountId,
            request.OnTripExpensePayableAccountId
        };
        if (accountIds.Any(id => id == Guid.Empty))
            throw new ArgumentException("Select all required tourism ledger accounts.", nameof(request));

        var accounts = await _db.ChartOfAccounts.AsNoTracking()
            .Where(account => accountIds.Contains(account.Id) && account.IsActive && account.VenueId == null)
            .ToDictionaryAsync(account => account.Id, ct);
        if (accounts.Count != accountIds.Length)
            throw new KeyNotFoundException("One or more selected accounts are inactive, venue-specific, or not in this tenant.");
        RequireAccount(accounts, request.RevenueAccountId, "Revenue", "Credit");
        RequireAccount(accounts, request.DepositLiabilityAccountId, "Liability", "Credit");
        RequireAccount(accounts, request.SupplierExpenseAccountId, "Expense", "Debit");
        RequireAccount(accounts, request.CommissionExpenseAccountId, "Expense", "Debit");
        RequireAccount(accounts, request.PayableAccountId, "Liability", "Credit");
        RequireAccount(accounts, request.OnTripExpenseAccountId, "Expense", "Debit");
        RequireAccount(accounts, request.OnTripExpensePayableAccountId, "Liability", "Credit");

        var paymentMapping = await _db.TenantPaymentAccountMappings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct);
        if (paymentMapping?.ReservationDepositLiabilityAccountId != request.DepositLiabilityAccountId)
            throw new InvalidOperationException(
                "The tourism deposit liability account must match the configured payment-account mapping.");

        var settings = await _db.TourismAccountingSettings.FirstOrDefaultAsync(ct);
        if (settings is null)
        {
            settings = new TourismAccountingSettings
            {
                TenantId = _db.CurrentTenantId
            };
            _db.TourismAccountingSettings.Add(settings);
        }
        settings.RevenueAccountId = request.RevenueAccountId;
        settings.DepositLiabilityAccountId = request.DepositLiabilityAccountId;
        settings.SupplierExpenseAccountId = request.SupplierExpenseAccountId;
        settings.CommissionExpenseAccountId = request.CommissionExpenseAccountId;
        settings.PayableAccountId = request.PayableAccountId;
        settings.OnTripExpenseAccountId = request.OnTripExpenseAccountId;
        settings.OnTripExpensePayableAccountId = request.OnTripExpensePayableAccountId;
        settings.UpdatedByUserId = actorUserId;
        settings.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<Guid> RecordSupplierInvoiceAsync(
        Guid supplierLineId,
        RecordTourismSupplierInvoiceRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        ValidateInvoiceRequest(request, actorUserId);
        var hash = ComputeSupplierInvoiceHash(supplierLineId, request);
        var existingPayable = await _db.TourismSupplierPayables.AsNoTracking()
            .FirstOrDefaultAsync(payable => payable.IdempotencyKey == request.IdempotencyKey, ct);
        if (existingPayable is not null)
        {
            EnsureSameRequest(existingPayable.RequestHash, hash);
            return existingPayable.ApInvoiceId;
        }

        var supplierLine = await _db.TourismDepartureSupplierLines.AsNoTracking()
            .FirstOrDefaultAsync(line => line.Id == supplierLineId, ct)
            ?? throw new KeyNotFoundException("Tourism supplier line was not found.");
        if (supplierLine.Status != "Confirmed")
            throw new InvalidOperationException("Actual supplier invoices can only be recorded for confirmed supplier services.");
        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == supplierLine.DepartureId, ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        if (departure.Status is not ("InOperation" or "Completed"))
            throw new InvalidOperationException("Supplier invoices can be captured only after departure operations begin and before close.");

        var contract = await _db.TourismSupplierContracts.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == supplierLine.SupplierContractId, ct)
            ?? throw new KeyNotFoundException("Supplier contract was not found.");
        var currency = NormalizeCurrency(request.CurrencyCode);
        if (!string.Equals(currency, contract.CurrencyCode, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Supplier invoice currency must match the contracted supplier currency.");

        var tourismSettings = await _db.TourismAccountingSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct)
            ?? throw new InvalidOperationException("Configure tourism accounting before recording supplier invoices.");
        var result = await _finance.CreateApInvoiceAsync(
            new CreateApInvoiceRequest(
                request.IdempotencyKey,
                contract.SupplierId,
                null,
                request.InvoiceNumber.Trim(),
                currency,
                request.InvoiceDate,
                request.Subtotal,
                request.Tax,
                tourismSettings.PayableAccountId,
                tourismSettings.SupplierExpenseAccountId,
                request.TaxAccountId,
                request.DueDate,
                request.Memo?.Trim(),
                CreatedByUserId: actorUserId),
            ct);
        if (!result.Success || result.Id is not Guid invoiceId)
            throw new InvalidOperationException(result.Error ?? "The supplier AP invoice could not be recorded.");

        var payable = new TourismSupplierPayable
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            SupplierLineId = supplierLineId,
            ApInvoiceId = invoiceId,
            IdempotencyKey = request.IdempotencyKey,
            RequestHash = hash,
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismSupplierPayables.Add(payable);
        try
        {
            await _db.SaveChangesAsync(ct);
            return invoiceId;
        }
        catch (DbUpdateException exception) when (IsUniqueViolation(exception))
        {
            _db.Entry(payable).State = EntityState.Detached;
            var duplicate = await _db.TourismSupplierPayables.AsNoTracking()
                .FirstOrDefaultAsync(item => item.IdempotencyKey == request.IdempotencyKey, ct);
            if (duplicate is null)
                throw;
            EnsureSameRequest(duplicate.RequestHash, hash);
            return duplicate.ApInvoiceId;
        }
    }

    public async Task ReviewOnTripExpenseAsync(
        Guid expenseId,
        bool approve,
        string? financeNote,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (actorUserId == Guid.Empty)
            throw new ArgumentException("An acting user is required.", nameof(actorUserId));
        var note = financeNote?.Trim();
        if (note?.Length > 500)
            throw new ArgumentException("Finance note must not exceed 500 characters.", nameof(financeNote));

        TourismOnTripExpense expense;
        await using (var transaction = await _db.Database.BeginTransactionAsync(ct))
        {
            expense = await _db.TourismOnTripExpenses
                .FromSqlInterpolated($"SELECT * FROM tourism_on_trip_expenses WHERE tenant_id = {_db.CurrentTenantId} AND id = {expenseId} FOR UPDATE")
                .FirstOrDefaultAsync(ct)
                ?? throw new KeyNotFoundException("On-trip expense was not found.");
            if (expense.Status == "Approved" && approve)
                return;
            if (expense.Status == "Rejected" && !approve)
                return;
            if (expense.Status == "Submitted")
            {
                expense.ReviewedByUserId = actorUserId;
                expense.ReviewedAt = DateTimeOffset.UtcNow;
                expense.FinanceNote = note;
                expense.Status = approve ? "Reviewing" : "Rejected";
                await _db.SaveChangesAsync(ct);
            }
            else if (expense.Status != "Reviewing" || !approve)
            {
                throw new InvalidOperationException("Only a submitted expense can be reviewed.");
            }
            await transaction.CommitAsync(ct);
        }

        if (!approve)
            return;

        var settings = await _db.TourismAccountingSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct)
            ?? throw new InvalidOperationException("Configure tourism accounting before approving on-trip expenses.");
        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct)
            ?? throw new InvalidOperationException("Tenant finance settings were not found.");
        var journalDate = DateOnly.FromDateTime(DateTime.UtcNow);
        var baseAmount = await ConvertToBaseAsync(
            expense.Amount,
            expense.CurrencyCode,
            financeSettings.BaseCurrencyCode,
            journalDate,
            ct);
        var idempotencyKey = StableId(expense.Id, "tourism-on-trip-expense");
        var draft = await _finance.CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                idempotencyKey,
                journalDate,
                null,
                $"Tourism on-trip expense {expense.Id}",
                [
                    new JournalLineRequest(
                        settings.OnTripExpenseAccountId,
                        baseAmount,
                        0m,
                        expense.Description,
                        expense.CurrencyCode,
                        expense.Amount),
                    new JournalLineRequest(
                        settings.OnTripExpensePayableAccountId,
                        0m,
                        baseAmount,
                        "On-trip expense payable",
                        expense.CurrencyCode,
                        -expense.Amount)
                ]),
            ct);
        if (!draft.Success || draft.Id is not Guid journalId)
            throw new InvalidOperationException(draft.Error ?? "Could not create the on-trip expense journal.");
        var posted = await _finance.PostJournalAsync(journalId, ct);
        if (!posted.Success)
            throw new InvalidOperationException(posted.Error ?? "Could not post the on-trip expense journal.");

        var current = await _db.TourismOnTripExpenses
            .FirstOrDefaultAsync(item => item.Id == expenseId, ct)
            ?? throw new KeyNotFoundException("On-trip expense was not found.");
        if (current.Status == "Approved")
            return;
        if (current.Status != "Reviewing")
            throw new InvalidOperationException("The on-trip expense changed while its journal was being posted.");
        current.Status = "Approved";
        current.BaseAmount = baseAmount;
        current.JournalEntryId = posted.Id ?? journalId;
        current.ReviewedByUserId = actorUserId;
        current.ReviewedAt = DateTimeOffset.UtcNow;
        current.FinanceNote = note;
        await _db.SaveChangesAsync(ct);
    }

    public async Task<TourismDeparturePnl> GetDeparturePnlAsync(Guid departureId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == departureId, ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        var packageName = await _db.TourismPackages.AsNoTracking()
            .Where(package => package.Id == departure.PackageId)
            .Select(package => package.Name)
            .FirstAsync(ct);
        var close = await _db.TourismDepartureCloses.AsNoTracking()
            .FirstOrDefaultAsync(item => item.DepartureId == departureId, ct);
        if (close is not null)
            return ToPnl(departure, packageName, close);

        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct)
            ?? throw new InvalidOperationException("Tenant finance settings were not found.");
        var tourismSettings = await _db.TourismAccountingSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct);
        var revenue = tourismSettings is null
            ? 0m
            : await GetNetDepositLiabilityAsync(departureId, tourismSettings.DepositLiabilityAccountId, ct);
        var supplierCosts = await _db.TourismSupplierPayables.AsNoTracking()
            .Where(payable => _db.TourismDepartureSupplierLines.Any(line =>
                line.Id == payable.SupplierLineId && line.DepartureId == departureId))
            .Join(_db.ApInvoices.AsNoTracking(),
                payable => payable.ApInvoiceId,
                invoice => invoice.Id,
                (_, invoice) => invoice.BaseTotal ?? 0m)
            .SumAsync(ct);
        var commissionCosts = await _db.TourismCommissionStatements.AsNoTracking()
            .Where(statement => statement.DepartureId == departureId)
            .Join(_db.ApInvoices.AsNoTracking(),
                statement => statement.ApInvoiceId,
                invoice => invoice.Id,
                (_, invoice) => invoice.BaseTotal ?? 0m)
            .SumAsync(ct);
        var onTripExpenses = await _db.TourismOnTripExpenses.AsNoTracking()
            .Where(expense => expense.DepartureId == departureId && expense.Status == "Approved")
            .SumAsync(expense => expense.BaseAmount ?? 0m, ct);
        return new TourismDeparturePnl(
            departure.Id,
            packageName,
            departure.Status,
            financeSettings.BaseCurrencyCode,
            revenue,
            0m,
            supplierCosts,
            commissionCosts,
            onTripExpenses,
            revenue - supplierCosts - commissionCosts - onTripExpenses,
            false);
    }

    public async Task<TourismDeparturePnl> CloseDepartureAsync(
        Guid departureId,
        Guid idempotencyKey,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (idempotencyKey == Guid.Empty || actorUserId == Guid.Empty)
            throw new ArgumentException("A valid idempotency key and acting user are required.");
        var existingClose = await _db.TourismDepartureCloses.AsNoTracking()
            .FirstOrDefaultAsync(item => item.DepartureId == departureId, ct);
        if (existingClose is not null)
        {
            if (existingClose.IdempotencyKey != idempotencyKey)
                throw new InvalidOperationException("This departure has already been closed with a different idempotency key.");
            return await GetDeparturePnlAsync(departureId, ct);
        }

        var departure = await _db.TourismDepartures.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == departureId, ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        if (departure.Status != "Completed")
            throw new InvalidOperationException("Only a completed departure can be financially closed.");
        var settings = await _db.TourismAccountingSettings.AsNoTracking()
            .FirstOrDefaultAsync(ct)
            ?? throw new InvalidOperationException("Configure tourism accounting before closing departures.");
        var financeSettings = await _db.TenantFinanceSettings.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == _db.CurrentTenantId, ct)
            ?? throw new InvalidOperationException("Tenant finance settings were not found.");
        var bookings = await _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.DepartureId == departureId)
            .ToListAsync(ct);
        var activeBookings = bookings.Where(booking =>
            booking.Status is not ("Cancelled" or "NoShow")).ToArray();
        if (activeBookings.Any(booking => booking.AmountPaid < booking.TotalAmount))
            throw new InvalidOperationException("All active bookings must be fully paid before departure close.");
        var bookingIds = bookings.Select(booking => booking.Id).ToArray();
        if (await _db.TourismPayments.AnyAsync(payment =>
                bookingIds.Contains(payment.BookingId) && payment.Status != "Recorded", ct))
            throw new InvalidOperationException("All booking collections and refunds must be reconciled before departure close.");
        if (await _db.TourismIncidents.AnyAsync(incident =>
                incident.DepartureId == departureId && incident.Status == "Open", ct))
            throw new InvalidOperationException("Resolve all open departure incidents before financial close.");
        if (await _db.TourismOnTripExpenses.AnyAsync(expense =>
                expense.DepartureId == departureId
                && (expense.Status == "Submitted" || expense.Status == "Reviewing"), ct))
            throw new InvalidOperationException("Review all submitted on-trip expenses before financial close.");

        var supplierLines = await _db.TourismDepartureSupplierLines.AsNoTracking()
            .Where(line => line.DepartureId == departureId && line.Status == "Confirmed")
            .Select(line => line.Id)
            .ToListAsync(ct);
        var invoicedSupplierLineIds = await _db.TourismSupplierPayables.AsNoTracking()
            .Where(payable => supplierLines.Contains(payable.SupplierLineId))
            .Select(payable => payable.SupplierLineId)
            .Distinct()
            .ToListAsync(ct);
        if (supplierLines.Except(invoicedSupplierLineIds).Any())
            throw new InvalidOperationException("Capture an actual Finance AP invoice for each confirmed supplier service before close.");

        await CreateCommissionStatementsAsync(
            departure,
            bookings,
            settings,
            actorUserId,
            ct);

        var revenue = await GetNetDepositLiabilityAsync(
            departureId, settings.DepositLiabilityAccountId, ct);
        if (revenue <= 0m)
            throw new InvalidOperationException("No reconciled booking collections are available to recognize as departure revenue.");

        var journalKey = StableId(departureId, "tourism-departure-revenue-close");
        var draft = await _finance.CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                journalKey,
                DateOnly.FromDateTime(DateTime.UtcNow),
                null,
                $"Tourism departure revenue recognition {departureId}",
                [
                    new JournalLineRequest(
                        settings.DepositLiabilityAccountId,
                        revenue,
                        0m,
                        "Release collected tourism booking deposits",
                        financeSettings.BaseCurrencyCode,
                        revenue),
                    new JournalLineRequest(
                        settings.RevenueAccountId,
                        0m,
                        revenue,
                        "Recognize completed tourism departure revenue",
                        financeSettings.BaseCurrencyCode,
                        -revenue)
                ]),
            ct);
        if (!draft.Success || draft.Id is not Guid journalId)
            throw new InvalidOperationException(draft.Error ?? "Could not create the departure revenue journal.");
        var posted = await _finance.PostJournalAsync(journalId, ct);
        if (!posted.Success)
            throw new InvalidOperationException(posted.Error ?? "Could not post the departure revenue journal.");

        var packageName = await _db.TourismPackages.AsNoTracking()
            .Where(package => package.Id == departure.PackageId)
            .Select(package => package.Name)
            .FirstAsync(ct);
        var supplierCosts = await GetSupplierCostsAsync(departureId, ct);
        var commissionCosts = await GetCommissionCostsAsync(departureId, ct);
        var onTripExpenses = await _db.TourismOnTripExpenses.AsNoTracking()
            .Where(expense => expense.DepartureId == departureId && expense.Status == "Approved")
            .SumAsync(expense => expense.BaseAmount ?? 0m, ct);
        var close = new TourismDepartureClose
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            DepartureId = departureId,
            JournalEntryId = posted.Id ?? journalId,
            IdempotencyKey = idempotencyKey,
            RequestHash = HashText($"departure:{departureId:D}|key:{idempotencyKey:D}"),
            CurrencyCode = financeSettings.BaseCurrencyCode,
            RevenueRecognized = revenue,
            SupplierCosts = supplierCosts,
            CommissionCosts = commissionCosts,
            OnTripExpenses = onTripExpenses,
            NetMargin = revenue - supplierCosts - commissionCosts - onTripExpenses,
            ClosedByUserId = actorUserId,
            ClosedAt = DateTimeOffset.UtcNow
        };

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var lockedDeparture = await _db.TourismDepartures
            .FromSqlInterpolated($"SELECT * FROM tourism_departures WHERE tenant_id = {_db.CurrentTenantId} AND id = {departureId} FOR UPDATE")
            .FirstOrDefaultAsync(ct)
            ?? throw new KeyNotFoundException("Departure was not found.");
        var concurrentClose = await _db.TourismDepartureCloses
            .FirstOrDefaultAsync(item => item.DepartureId == departureId, ct);
        if (concurrentClose is not null)
        {
            await transaction.RollbackAsync(ct);
            if (concurrentClose.IdempotencyKey != idempotencyKey)
                throw new InvalidOperationException("This departure has already been closed with a different idempotency key.");
            return await GetDeparturePnlAsync(departureId, ct);
        }
        if (lockedDeparture.Status != "Completed")
            throw new InvalidOperationException("Departure status changed before financial close.");
        lockedDeparture.Status = "Closed";
        lockedDeparture.UpdatedAt = DateTimeOffset.UtcNow;
        _db.TourismDepartureCloses.Add(close);
        try
        {
            await _db.SaveChangesAsync(ct);
            await transaction.CommitAsync(ct);
        }
        catch (DbUpdateException exception) when (IsUniqueViolation(exception))
        {
            await transaction.RollbackAsync(ct);
            _db.Entry(close).State = EntityState.Detached;
            var concurrent = await _db.TourismDepartureCloses.AsNoTracking()
                .FirstOrDefaultAsync(item => item.DepartureId == departureId, ct);
            if (concurrent is null)
                throw;
            if (concurrent.IdempotencyKey != idempotencyKey)
                throw new InvalidOperationException("This departure has already been closed with a different idempotency key.");
            return await GetDeparturePnlAsync(departureId, ct);
        }

        return ToPnl(lockedDeparture, packageName, close);
    }

    private async Task CreateCommissionStatementsAsync(
        TourismDeparture departure,
        IReadOnlyCollection<TourismBooking> bookings,
        TourismAccountingSettings settings,
        Guid actorUserId,
        CancellationToken ct)
    {
        var partnerGroups = bookings
            .Where(booking => booking.PartnerId is not null
                && booking.AmountPaid > 0m
                && booking.PartnerCommissionPercentageSnapshot is > 0m)
            .GroupBy(booking => booking.PartnerId!.Value)
            .ToArray();
        foreach (var group in partnerGroups)
        {
            var partnerId = group.Key;
            var existing = await _db.TourismCommissionStatements.AsNoTracking()
                .FirstOrDefaultAsync(statement =>
                    statement.DepartureId == departure.Id && statement.PartnerId == partnerId, ct);
            if (existing is not null)
                continue;
            var partner = await _db.TourismPartners.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == partnerId, ct)
                ?? throw new InvalidOperationException("A partner booking references a missing partner.");
            if (partner.SupplierId is not Guid supplierId)
                throw new InvalidOperationException($"Partner '{partner.Name}' must be linked to a Finance supplier before departure close.");
            var lines = group.Select(booking =>
            {
                var rate = booking.PartnerCommissionPercentageSnapshot!.Value;
                var amount = decimal.Round(
                    booking.AmountPaid * rate / 100m, 2, MidpointRounding.AwayFromZero);
                return new
                {
                    Booking = booking,
                    Commissionable = booking.AmountPaid,
                    Rate = rate,
                    Amount = amount
                };
            }).Where(line => line.Amount > 0m).ToArray();
            if (lines.Length == 0)
                continue;
            var commissionable = lines.Sum(line => line.Commissionable);
            var commission = lines.Sum(line => line.Amount);
            var invoiceKey = StableId(departure.Id, $"tourism-commission:{partnerId:D}");
            var invoiceNumber = $"TC-{departure.Id.ToString("N")[..12]}-{partnerId.ToString("N")[..8]}";
            var invoice = await _finance.CreateApInvoiceAsync(
                new CreateApInvoiceRequest(
                    invoiceKey,
                    supplierId,
                    null,
                    invoiceNumber,
                    departure.CurrencyCode,
                    DateOnly.FromDateTime(DateTime.UtcNow),
                    commission,
                    0m,
                    settings.PayableAccountId,
                    settings.CommissionExpenseAccountId,
                    null,
                    null,
                    $"Tourism commission for departure {departure.Id}",
                    CreatedByUserId: actorUserId),
                ct);
            if (!invoice.Success || invoice.Id is not Guid apInvoiceId)
                throw new InvalidOperationException(invoice.Error ?? "Could not create the partner commission AP invoice.");

            var statement = new TourismCommissionStatement
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                PartnerId = partnerId,
                DepartureId = departure.Id,
                ApInvoiceId = apInvoiceId,
                CurrencyCode = departure.CurrencyCode,
                CommissionableAmount = commissionable,
                CommissionAmount = commission,
                CreatedAt = DateTimeOffset.UtcNow
            };
            _db.TourismCommissionStatements.Add(statement);
            _db.TourismCommissionLines.AddRange(lines.Select(line => new TourismCommissionLine
            {
                Id = Guid.NewGuid(),
                TenantId = _db.CurrentTenantId,
                StatementId = statement.Id,
                BookingId = line.Booking.Id,
                CommissionableAmount = line.Commissionable,
                CommissionPercentage = line.Rate,
                CommissionAmount = line.Amount,
                CreatedAt = DateTimeOffset.UtcNow
            }));
            try
            {
                await _db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException exception) when (IsUniqueViolation(exception))
            {
                _db.Entry(statement).State = EntityState.Detached;
                foreach (var line in _db.ChangeTracker.Entries<TourismCommissionLine>()
                             .Where(entry => entry.Entity.StatementId == statement.Id))
                    line.State = EntityState.Detached;
                if (!await _db.TourismCommissionStatements.AnyAsync(item =>
                        item.DepartureId == departure.Id && item.PartnerId == partnerId, ct))
                    throw;
            }
        }
    }

    private async Task<decimal> GetNetDepositLiabilityAsync(
        Guid departureId,
        Guid depositLiabilityAccountId,
        CancellationToken ct)
    {
        var bookingIds = _db.TourismBookings.AsNoTracking()
            .Where(booking => booking.DepartureId == departureId)
            .Select(booking => booking.Id);
        var journalIds = _db.TourismPayments.AsNoTracking()
            .Where(payment => bookingIds.Contains(payment.BookingId)
                && payment.Status == "Recorded"
                && payment.JournalEntryId != null)
            .Select(payment => payment.JournalEntryId!.Value);
        return await _db.JournalLines.AsNoTracking()
            .Where(line => journalIds.Contains(line.JournalEntryId)
                && line.AccountId == depositLiabilityAccountId)
            .SumAsync(line => line.Credit - line.Debit, ct);
    }

    private async Task<decimal> GetSupplierCostsAsync(Guid departureId, CancellationToken ct) =>
        await _db.TourismSupplierPayables.AsNoTracking()
            .Where(payable => _db.TourismDepartureSupplierLines.Any(line =>
                line.Id == payable.SupplierLineId && line.DepartureId == departureId))
            .Join(_db.ApInvoices.AsNoTracking(),
                payable => payable.ApInvoiceId,
                invoice => invoice.Id,
                (_, invoice) => invoice.BaseTotal ?? 0m)
            .SumAsync(ct);

    private async Task<decimal> GetCommissionCostsAsync(Guid departureId, CancellationToken ct) =>
        await _db.TourismCommissionStatements.AsNoTracking()
            .Where(statement => statement.DepartureId == departureId)
            .Join(_db.ApInvoices.AsNoTracking(),
                statement => statement.ApInvoiceId,
                invoice => invoice.Id,
                (_, invoice) => invoice.BaseTotal ?? 0m)
            .SumAsync(ct);

    private async Task<decimal> ConvertToBaseAsync(
        decimal amount,
        string sourceCurrency,
        string baseCurrency,
        DateOnly date,
        CancellationToken ct)
    {
        if (string.Equals(sourceCurrency, baseCurrency, StringComparison.OrdinalIgnoreCase))
            return amount;
        var rate = await _db.TenantExchangeRates.AsNoTracking()
            .Where(item => item.SourceCurrencyCode == sourceCurrency
                && item.TargetCurrencyCode == baseCurrency
                && item.Status == "Approved"
                && item.EffectiveFrom <= date)
            .OrderByDescending(item => item.EffectiveFrom)
            .Select(item => (decimal?)item.Rate)
            .FirstOrDefaultAsync(ct);
        if (rate is null or <= 0m)
            throw new InvalidOperationException($"No approved {sourceCurrency} to {baseCurrency} exchange rate is effective on {date:yyyy-MM-dd}.");
        return decimal.Round(amount * rate.Value, 2, MidpointRounding.AwayFromZero);
    }

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }

    private static void ValidateInvoiceRequest(RecordTourismSupplierInvoiceRequest request, Guid actorUserId)
    {
        if (actorUserId == Guid.Empty || request.IdempotencyKey == Guid.Empty)
            throw new ArgumentException("An idempotency key and acting user are required.", nameof(request));
        var invoiceNumber = request.InvoiceNumber.Trim();
        if (invoiceNumber.Length is < 1 or > 100)
            throw new ArgumentException("Supplier invoice number must contain 1 to 100 characters.", nameof(request));
        _ = NormalizeCurrency(request.CurrencyCode);
        if (request.Subtotal <= 0m || request.Tax < 0m
            || request.DueDate is DateOnly dueDate && dueDate < request.InvoiceDate)
            throw new ArgumentException("Supplier invoice amounts or due date are invalid.", nameof(request));
    }

    private static void RequireAccount(
        IReadOnlyDictionary<Guid, ChartOfAccount> accounts,
        Guid accountId,
        string accountType,
        string normalBalance)
    {
        var account = accounts[accountId];
        if (!string.Equals(account.AccountType, accountType, StringComparison.OrdinalIgnoreCase)
            || !string.Equals(account.NormalBalance, normalBalance, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException(
                $"Account {account.Code} must be a {accountType} account with a {normalBalance.ToLowerInvariant()} normal balance.");
    }

    private static TourismAccountingSettingsDto ToSettingsDto(
        TourismAccountingSettings settings,
        string baseCurrencyCode) =>
        new(
            settings.RevenueAccountId,
            settings.DepositLiabilityAccountId,
            settings.SupplierExpenseAccountId,
            settings.CommissionExpenseAccountId,
            settings.PayableAccountId,
            settings.OnTripExpenseAccountId,
            settings.OnTripExpensePayableAccountId,
            baseCurrencyCode);

    private static TourismDeparturePnl ToPnl(
        TourismDeparture departure,
        string packageName,
        TourismDepartureClose close) =>
        new(
            departure.Id,
            packageName,
            "Closed",
            close.CurrencyCode,
            close.RevenueRecognized,
            close.RevenueRecognized,
            close.SupplierCosts,
            close.CommissionCosts,
            close.OnTripExpenses,
            close.NetMargin,
            true);

    private static string NormalizeCurrency(string currencyCode)
    {
        var currency = currencyCode.Trim().ToUpperInvariant();
        if (currency.Length != 3 || !currency.All(char.IsAsciiLetter))
            throw new ArgumentException("Currency code must be a three-letter ISO code.", nameof(currencyCode));
        return currency;
    }

    private static string ComputeSupplierInvoiceHash(
        Guid supplierLineId,
        RecordTourismSupplierInvoiceRequest request) =>
        HashText(string.Join('|',
            supplierLineId.ToString("D"),
            request.InvoiceNumber.Trim(),
            NormalizeCurrency(request.CurrencyCode),
            request.InvoiceDate.ToString("yyyy-MM-dd"),
            request.Subtotal.ToString("G29", System.Globalization.CultureInfo.InvariantCulture),
            request.Tax.ToString("G29", System.Globalization.CultureInfo.InvariantCulture),
            request.TaxAccountId?.ToString("D") ?? string.Empty,
            request.DueDate?.ToString("yyyy-MM-dd") ?? string.Empty,
            request.Memo?.Trim() ?? string.Empty));

    private static void EnsureSameRequest(string existingHash, string requestedHash)
    {
        if (!string.Equals(existingHash, requestedHash, StringComparison.Ordinal))
            throw new InvalidOperationException("The idempotency key was already used for a different supplier invoice.");
    }

    private static string HashText(string text) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text)));

    private static Guid StableId(Guid sourceId, string purpose)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes($"{sourceId:D}|{purpose}"));
        return new Guid(bytes.AsSpan(0, 16));
    }

    private static bool IsUniqueViolation(DbUpdateException exception) =>
        exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };
}
