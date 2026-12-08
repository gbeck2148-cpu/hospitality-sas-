using System.Globalization;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record ControlSubledgerBalancePreviewLine(
    Guid AccountId,
    decimal Balance,
    string SourceReference);

public sealed record ControlSubledgerBalancePreview(
    string ReconciliationType,
    DateOnly AsOfDate,
    Guid? VenueId,
    string CurrencyCode,
    bool IsComplete,
    IReadOnlyList<ControlSubledgerBalancePreviewLine> Lines,
    IReadOnlyList<string> Issues);

public sealed class ControlSubledgerBalanceService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public ControlSubledgerBalanceService(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    public async Task<ControlSubledgerBalancePreview> BuildAsync(
        string reconciliationType,
        DateOnly asOfDate,
        Guid? venueId,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            throw new InvalidOperationException("No tenant resolved for control-account reconciliation.");
        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct)
            ?? throw new InvalidOperationException("Finance settings were not initialized for this tenant.");
        if (venueId is Guid scopedVenue &&
            !await _db.Venues.AnyAsync(venue => venue.Id == scopedVenue, ct))
            throw new InvalidOperationException("Venue not found in this tenant.");

        var issues = new List<string>();
        var balances = reconciliationType switch
        {
            "AR" => await BuildArBalancesAsync(asOfDate, venueId, settings.BaseCurrencyCode, issues, ct),
            "Inventory" => await BuildInventoryBalancesAsync(asOfDate, venueId, issues, ct),
            "PayrollLiability" => await BuildPayrollBalancesAsync(asOfDate, settings.BaseCurrencyCode, issues, ct),
            "Deposits" => await BuildDepositBalancesAsync(asOfDate, venueId, settings.BaseCurrencyCode, issues, ct),
            "ProviderSettlement" => await BuildProviderSettlementBalancesAsync(asOfDate, venueId, settings.BaseCurrencyCode, issues, ct),
            _ => throw new ArgumentException("Unsupported reconciliation type.", nameof(reconciliationType))
        };

        if (balances.Count == 0 && issues.Count == 0)
            issues.Add($"No {reconciliationType} control-account data or mapping exists for the selected scope.");

        var sourceReference = $"Computed from tenant subledger records through {asOfDate:yyyy-MM-dd}";
        var lines = balances
            .Where(item => item.Value != 0m || issues.Count == 0)
            .OrderBy(item => item.Key)
            .Select(item => new ControlSubledgerBalancePreviewLine(
                item.Key,
                decimal.Round(item.Value, 4, MidpointRounding.AwayFromZero),
                sourceReference))
            .ToArray();
        return new ControlSubledgerBalancePreview(
            reconciliationType,
            asOfDate,
            venueId,
            settings.BaseCurrencyCode,
            issues.Count == 0,
            lines,
            issues);
    }

    private async Task<Dictionary<Guid, decimal>> BuildArBalancesAsync(
        DateOnly asOfDate,
        Guid? venueId,
        string baseCurrency,
        List<string> issues,
        CancellationToken ct)
    {
        var invoices = await _db.ArInvoices.AsNoTracking()
            .Where(invoice => invoice.InvoiceDate <= asOfDate &&
                invoice.Status != "Draft" && invoice.Status != "Cancelled" &&
                (venueId == null || invoice.VenueId == venueId))
            .Select(invoice => new
            {
                invoice.Id,
                invoice.ReceivableAccountId,
                invoice.CurrencyCode,
                invoice.Total,
                invoice.BaseTotal
            })
            .ToListAsync(ct);
        var byInvoice = new Dictionary<Guid, (Guid AccountId, string Currency)>();
        var balances = new Dictionary<Guid, decimal>();
        foreach (var invoice in invoices)
        {
            if (invoice.ReceivableAccountId is not Guid accountId)
            {
                issues.Add($"AR invoice {invoice.Id} has no receivable control account.");
                continue;
            }
            if (invoice.BaseTotal is null &&
                !string.Equals(invoice.CurrencyCode, baseCurrency, StringComparison.OrdinalIgnoreCase))
            {
                issues.Add($"AR invoice {invoice.Id} has no base-currency amount for {baseCurrency} reporting.");
                continue;
            }
            byInvoice[invoice.Id] = (accountId, invoice.CurrencyCode);
            Add(balances, accountId, invoice.BaseTotal ?? invoice.Total);
        }

        var endExclusive = EndExclusive(asOfDate);
        var receipts = await _db.ArReceipts.AsNoTracking()
            .Where(receipt => receipt.ReceivedAt < endExclusive)
            .Select(receipt => new
            {
                receipt.InvoiceId,
                receipt.CurrencyCode,
                receipt.Amount,
                receipt.BaseAmount,
                receipt.CarryingBaseAmount
            })
            .ToListAsync(ct);
        foreach (var receipt in receipts)
        {
            if (!byInvoice.TryGetValue(receipt.InvoiceId, out var invoice))
                continue;
            var amount = receipt.CarryingBaseAmount ?? receipt.BaseAmount;
            if (amount is null &&
                !string.Equals(receipt.CurrencyCode, baseCurrency, StringComparison.OrdinalIgnoreCase))
            {
                issues.Add($"AR receipt for invoice {receipt.InvoiceId} has no base-currency carrying amount.");
                continue;
            }
            Add(balances, invoice.AccountId, -(amount ?? receipt.Amount));
        }
        return balances;
    }

    private async Task<Dictionary<Guid, decimal>> BuildInventoryBalancesAsync(
        DateOnly asOfDate,
        Guid? venueId,
        List<string> issues,
        CancellationToken ct)
    {
        var items = await _db.InventoryItems.AsNoTracking()
            .Where(item => item.CreatedAt < EndExclusive(asOfDate) &&
                (venueId == null || item.VenueId == venueId))
            .Select(item => new
            {
                item.Id,
                item.VenueId,
                item.CreatedAt,
                item.CurrentQuantity,
                item.UnitCost
            })
            .ToListAsync(ct);
        var itemIds = items.Select(item => item.Id).ToArray();
        if (itemIds.Length == 0)
            return [];

        var openingBalances = await _db.InventoryValuationOpeningBalances.AsNoTracking()
            .Where(balance => itemIds.Contains(balance.InventoryItemId))
            .ToDictionaryAsync(balance => balance.InventoryItemId, ct);
        var histories = await _db.InventoryStandardCostHistories.AsNoTracking()
            .Where(history => itemIds.Contains(history.InventoryItemId) &&
                history.EffectiveFrom <= asOfDate)
            .OrderBy(history => history.EffectiveFrom)
            .ThenBy(history => history.CreatedAt)
            .ToListAsync(ct);
        var costByItem = histories
            .GroupBy(history => history.InventoryItemId)
            .ToDictionary(group => group.Key, group => group.Last().StandardCost);
        var movements = await _db.StockMovements.AsNoTracking()
            .Where(movement => itemIds.Contains(movement.InventoryItemId) &&
                movement.CreatedAt < EndExclusive(asOfDate))
            .GroupBy(movement => movement.InventoryItemId)
            .Select(group => new
            {
                InventoryItemId = group.Key,
                Quantity = group.Sum(movement => movement.QuantityDelta)
            })
            .ToDictionaryAsync(item => item.InventoryItemId, item => item.Quantity, ct);
        var movementAfterOpenings = await (
                from movement in _db.StockMovements.AsNoTracking()
                join opening in _db.InventoryValuationOpeningBalances.AsNoTracking()
                    on movement.InventoryItemId equals opening.InventoryItemId
                where itemIds.Contains(movement.InventoryItemId) &&
                    movement.CreatedAt > opening.EffectiveAt &&
                    movement.CreatedAt < EndExclusive(asOfDate)
                select new
                {
                    movement.InventoryItemId,
                    movement.QuantityDelta
                })
                .GroupBy(item => item.InventoryItemId)
                .Select(grouping => new
                {
                    InventoryItemId = grouping.Key,
                    Quantity = grouping.Sum(item => item.QuantityDelta)
                })
            .ToDictionaryAsync(item => item.InventoryItemId, item => item.Quantity, ct);
        var mappings = await _db.ProcurementAccountMappings.AsNoTracking().ToListAsync(ct);
        var mappingByVenue = new Dictionary<Guid, Guid>();
        foreach (var itemVenueId in items.Select(item => item.VenueId).Distinct())
        {
            var mapping = mappings
                .Where(candidate => candidate.VenueId == itemVenueId || candidate.VenueId is null)
                .OrderByDescending(candidate => candidate.VenueId == itemVenueId)
                .FirstOrDefault();
            if (mapping is null)
                issues.Add($"Venue {itemVenueId} has no procurement inventory-asset account mapping.");
            else
                mappingByVenue[itemVenueId] = mapping.InventoryAssetAccountId;
        }

        var result = new Dictionary<Guid, decimal>();
        foreach (var item in items)
        {
            if (!mappingByVenue.TryGetValue(item.VenueId, out var accountId))
                continue;
            if (!costByItem.TryGetValue(item.Id, out var standardCost))
            {
                issues.Add($"Inventory item {item.Id} has no standard cost effective on {asOfDate:yyyy-MM-dd}.");
                continue;
            }

            decimal quantity;
            if (openingBalances.TryGetValue(item.Id, out var opening))
            {
                if (opening.EffectiveAt >= EndExclusive(asOfDate))
                {
                    issues.Add($"Inventory item {item.Id} has no opening quantity balance as of {asOfDate:yyyy-MM-dd}.");
                    continue;
                }
                quantity = opening.Quantity + movementAfterOpenings.GetValueOrDefault(item.Id);
            }
            else if (item.CreatedAt >= EndExclusive(asOfDate))
            {
                continue;
            }
            else
            {
                quantity = movements.GetValueOrDefault(item.Id);
            }

            if (quantity < 0)
            {
                issues.Add($"Inventory item {item.Id} has a negative derived quantity {quantity}.");
                continue;
            }
            Add(result, accountId, decimal.Round(quantity * standardCost, 4, MidpointRounding.AwayFromZero));
        }

        return result;
    }

    private async Task<Dictionary<Guid, decimal>> BuildPayrollBalancesAsync(
        DateOnly asOfDate,
        string baseCurrency,
        List<string> issues,
        CancellationToken ct)
    {
        var mapping = await _db.PayrollAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (mapping is null)
        {
            issues.Add("Payroll account mappings are not configured.");
            return [];
        }

        var runs = await _db.PayrollRuns.AsNoTracking()
            .Where(run => run.Status != PayrollRunStatus.Draft &&
                run.Status != PayrollRunStatus.Voided &&
                run.FinalizedAt != null &&
                run.FinalizedAt.Value < EndExclusive(asOfDate))
            .ToListAsync(ct);
        if (runs.Count == 0)
            return [];
        var runIds = runs.Select(run => run.Id).ToArray();
        var lineRows = await _db.PayrollLineItems.AsNoTracking()
            .Where(line => runIds.Contains(line.PayrollRunId))
            .GroupBy(line => line.PayrollRunId)
            .Select(group => new
            {
                PayrollRunId = group.Key,
                EmployeeTaxes = group.Sum(line => line.EmployeeTaxes),
                EmployeeDeductions = group.Sum(line => line.EmployeeDeductions)
            })
            .ToDictionaryAsync(item => item.PayrollRunId, ct);
        var scaleValue = await _db.IsoCurrencies.AsNoTracking()
            .Where(currency => currency.Code == baseCurrency)
            .Select(currency => currency.MinorUnits)
            .FirstOrDefaultAsync(ct);
        if (!int.TryParse(scaleValue, NumberStyles.None, CultureInfo.InvariantCulture, out var scale) ||
            scale is < 0 or > 4)
        {
            issues.Add($"Base currency {baseCurrency} has an unsupported minor-unit scale.");
            return [];
        }

        var result = new Dictionary<Guid, decimal>();
        foreach (var run in runs)
        {
            if (run.AccrualFxRate is not decimal fxRate || run.BaseCurrencyCode != baseCurrency ||
                run.AccruedNetPayableBaseAmount is not decimal accruedNet)
            {
                issues.Add($"Payroll run {run.Id} is missing the base-currency accrual snapshot.");
                continue;
            }
            if (!lineRows.TryGetValue(run.Id, out var totals))
            {
                issues.Add($"Finalized payroll run {run.Id} has no line-item subledger detail.");
                continue;
            }
            Add(result, mapping.EmployeeTaxPayableAccountId, ToBase(totals.EmployeeTaxes, fxRate, scale));
            Add(result, mapping.EmployeeDeductionPayableAccountId, ToBase(totals.EmployeeDeductions, fxRate, scale));
            var unpaidNet = run.Status == PayrollRunStatus.Paid &&
                            run.PaymentDate is DateOnly paymentDate && paymentDate <= asOfDate
                ? 0m
                : accruedNet;
            Add(result, mapping.NetPayableAccountId, unpaidNet);
        }
        return result;
    }

    private async Task<Dictionary<Guid, decimal>> BuildDepositBalancesAsync(
        DateOnly asOfDate,
        Guid? venueId,
        string baseCurrency,
        List<string> issues,
        CancellationToken ct)
    {
        var mappings = await (
                from mapping in _db.HotelDepositAccountingMappings.AsNoTracking()
                join chargeCode in _db.HotelChargeCodes.AsNoTracking()
                    on mapping.DepositLiabilityChargeCodeId equals chargeCode.Id
                where venueId == null || mapping.VenueId == venueId
                select new { mapping.VenueId, AccountId = chargeCode.GlAccountId })
            .ToDictionaryAsync(item => item.VenueId, item => item.AccountId, ct);
        var endExclusive = EndExclusive(asOfDate);
        var deposits = await (
                from payment in _db.FolioPayments.AsNoTracking()
                join folio in _db.GuestFolios.AsNoTracking() on payment.FolioId equals folio.Id
                join reservation in _db.HotelReservations.AsNoTracking()
                    on folio.ReservationId equals reservation.Id
                where payment.IsDeposit &&
                    payment.Status == "Posted" &&
                    payment.CreatedAt < endExclusive &&
                    (payment.VoidedAt == null || payment.VoidedAt >= endExclusive) &&
                    (venueId == null || reservation.VenueId == venueId)
                select new
                {
                    payment.Id,
                    reservation.VenueId,
                    payment.Amount,
                    payment.CurrencyCode
                })
            .ToListAsync(ct);
        var depositByPayment = new Dictionary<Guid, (Guid AccountId, decimal Amount)>();
        var result = new Dictionary<Guid, decimal>();
        foreach (var deposit in deposits)
        {
            if (!mappings.TryGetValue(deposit.VenueId, out var accountId))
            {
                issues.Add($"Venue {deposit.VenueId} has no hotel deposit liability account mapping.");
                continue;
            }
            if (!string.Equals(deposit.CurrencyCode, baseCurrency, StringComparison.OrdinalIgnoreCase))
            {
                issues.Add($"Hotel deposit {deposit.Id} is in {deposit.CurrencyCode}; only {baseCurrency} deposits can be reconciled.");
                continue;
            }
            depositByPayment[deposit.Id] = (accountId, deposit.Amount);
            Add(result, accountId, deposit.Amount);
        }

        var applications = await _db.HotelFolioDepositApplications.AsNoTracking()
            .Where(application => application.AppliedAt < endExclusive &&
                depositByPayment.Keys.Contains(application.PaymentId))
            .Select(application => new { application.PaymentId, application.Amount })
            .ToListAsync(ct);
        foreach (var application in applications)
        {
            if (depositByPayment.TryGetValue(application.PaymentId, out var deposit))
                Add(result, deposit.AccountId, -application.Amount);
        }
        var refunds = await _db.HotelFolioRefunds.AsNoTracking()
            .Where(refund => refund.CreatedAt < endExclusive &&
                depositByPayment.Keys.Contains(refund.PaymentId))
            .Select(refund => new { refund.PaymentId, refund.Amount })
            .ToListAsync(ct);
        foreach (var refund in refunds)
        {
            if (depositByPayment.TryGetValue(refund.PaymentId, out var deposit))
                Add(result, deposit.AccountId, -refund.Amount);
        }
        return result;
    }

    private async Task<Dictionary<Guid, decimal>> BuildProviderSettlementBalancesAsync(
        DateOnly asOfDate,
        Guid? venueId,
        string baseCurrency,
        List<string> issues,
        CancellationToken ct)
    {
        var mapping = await _db.TenantPaymentAccountMappings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (mapping is null)
        {
            issues.Add("Tenant payment accounting mappings are not configured.");
            return [];
        }
        var endExclusive = EndExclusive(asOfDate);
        var payments = await (
                from payment in _db.Payments.AsNoTracking()
                join order in _db.Orders.AsNoTracking() on payment.OrderId equals order.Id
                where (payment.Status == PaymentRecordStatus.Succeeded ||
                    payment.Status == PaymentRecordStatus.Refunded) &&
                    payment.SucceededAt != null &&
                    payment.SucceededAt.Value < endExclusive &&
                    (venueId == null || order.VenueId == venueId)
                select new { payment.Id, payment.Amount, payment.Currency })
            .ToListAsync(ct);
        var refunds = await _db.Payments.AsNoTracking()
            .Where(payment => payment.Status == PaymentRecordStatus.Refunded &&
                payment.SucceededAt != null && payment.SucceededAt.Value < endExclusive &&
                payment.RefundedAt != null && payment.RefundedAt.Value < endExclusive)
            .Join(_db.Orders.AsNoTracking(),
                payment => payment.OrderId,
                order => order.Id,
                (payment, order) => new { payment.Amount, payment.Currency, order.VenueId })
            .Where(item => venueId == null || item.VenueId == venueId)
            .ToListAsync(ct);
        var settlements = await _db.TenantPaymentSettlements.AsNoTracking()
            .Where(settlement => settlement.Status == "completed" &&
                settlement.UpdatedAt < endExclusive)
            .Join(_db.Payments.AsNoTracking(),
                settlement => settlement.PaymentId,
                payment => payment.Id,
                (settlement, payment) => new { settlement.Amount, settlement.Currency, payment.OrderId })
            .Join(_db.Orders.AsNoTracking(),
                item => item.OrderId,
                order => order.Id,
                (item, order) => new { item.Amount, item.Currency, order.VenueId })
            .Where(item => venueId == null || item.VenueId == venueId)
            .ToListAsync(ct);

        var balance = 0m;
        foreach (var payment in payments)
        {
            if (!string.Equals(payment.Currency, baseCurrency, StringComparison.OrdinalIgnoreCase))
                issues.Add($"Provider payment {payment.Id} is in {payment.Currency}; only {baseCurrency} payments can be reconciled.");
            else
                balance += payment.Amount;
        }
        foreach (var refund in refunds)
        {
            if (!string.Equals(refund.Currency, baseCurrency, StringComparison.OrdinalIgnoreCase))
                issues.Add($"Provider refund is in {refund.Currency}; only {baseCurrency} payments can be reconciled.");
            else
                balance -= refund.Amount;
        }
        foreach (var settlement in settlements)
        {
            if (!string.Equals(settlement.Currency, baseCurrency, StringComparison.OrdinalIgnoreCase))
                issues.Add($"Provider settlement is in {settlement.Currency}; only {baseCurrency} settlements can be reconciled.");
            else
                balance -= settlement.Amount;
        }
        return new Dictionary<Guid, decimal>
        {
            [mapping.CollectionAssetAccountId] = decimal.Round(balance, 4, MidpointRounding.AwayFromZero)
        };
    }

    private static DateTimeOffset EndExclusive(DateOnly date) =>
        new(date.AddDays(1).ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc), TimeSpan.Zero);

    private static decimal ToBase(decimal amount, decimal rate, int scale) =>
        decimal.Round(amount * rate, scale, MidpointRounding.AwayFromZero);

    private static void Add(Dictionary<Guid, decimal> balances, Guid accountId, decimal amount) =>
        balances[accountId] = balances.GetValueOrDefault(accountId) + amount;
}
