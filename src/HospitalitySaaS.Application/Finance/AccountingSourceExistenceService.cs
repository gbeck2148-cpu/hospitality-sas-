using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Finance;

public sealed record AccountingSourceReference(string SourceType, Guid SourceId);
public sealed record AccountingSourceCheck(
    AccountingSourceReference Source,
    bool IsSupported,
    bool Exists);

public sealed class AccountingSourceExistenceService
{
    private static readonly IReadOnlyDictionary<string, Func<AppDbContext, List<Guid>, IQueryable<Guid>>>
        SourceResolvers = new Dictionary<string, Func<AppDbContext, List<Guid>, IQueryable<Guid>>>(StringComparer.Ordinal)
        {
            ["ar_invoice"] = (db, ids) => db.ArInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ar_receipt"] = (db, ids) => db.ArReceipts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ap_invoice"] = (db, ids) => db.ApInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ap_credit_note"] = (db, ids) => db.ApInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ap_debit_note"] = (db, ids) => db.ApInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["supplier_invoice"] = (db, ids) => db.ApInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ap_payment"] = (db, ids) => db.ApPayments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["ap_advance"] = (db, ids) =>
                db.SupplierPaymentRunItems.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.SupplierAdvances.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["ap_advance_application"] = (db, ids) =>
                db.SupplierAdvanceApplications.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["supplier_advance_application"] = (db, ids) =>
                db.SupplierAdvanceApplications.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["payroll_run"] = (db, ids) => db.PayrollRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["payroll_accrual"] = (db, ids) => db.PayrollRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["payroll_payment"] = (db, ids) => db.PayrollRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["purchase_order_receipt"] = (db, ids) =>
                db.PurchaseOrderReceipts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["goods_receipt"] = (db, ids) =>
                db.PurchaseOrderReceipts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["purchase_order"] = (db, ids) => db.PurchaseOrders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["hotel_deposit"] = (db, ids) =>
                db.HotelReservations.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["hotel_fee"] = (db, ids) =>
                db.HotelReservations.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["hotel_folio_charge"] = (db, ids) =>
                db.GuestFolios.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.FolioCharges.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_folio_payment"] = (db, ids) =>
                db.GuestFolios.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.FolioPayments.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_folio_refund"] = (db, ids) =>
                db.HotelFolioRefunds.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["hotel_deposit_refund"] = (db, ids) =>
                db.HotelFolioRefunds.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["hotel_deposit_application"] = (db, ids) =>
                db.HotelFolioDepositApplications.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.FolioPayments.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_folio_settlement"] = (db, ids) =>
                db.HotelFolioSettlements.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.GuestFolios.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_folio_adjustment"] = (db, ids) =>
                db.HotelFolioAdjustmentRequests.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.GuestFolios.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_folio_void"] = (db, ids) =>
                db.HotelFolioAdjustmentRequests.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.GuestFolios.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["hotel_night_audit"] = (db, ids) =>
                db.HotelNightAudits.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["supplier_advance"] = (db, ids) =>
                db.SupplierAdvances.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
                    .Concat(db.SupplierPaymentRunItems.Where(item => ids.Contains(item.Id)).Select(item => item.Id)),
            ["supplier_payment_run"] = (db, ids) =>
                db.SupplierPaymentRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["supplier_payment_run_item"] = (db, ids) =>
                db.SupplierPaymentRunItems.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["order_payment"] = (db, ids) => db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["order_refund"] = (db, ids) => db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["eganow_collection"] = (db, ids) => db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["eganow_refund"] = (db, ids) => db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["eganow_order_payment"] = (db, ids) => db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["eganow_payout"] = (db, ids) =>
                db.Set<TenantPaymentPayout>().Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["eganow_internal_transfer"] = (db, ids) =>
                db.TenantAccountTransfers.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["table_reservation_completed"] = (db, ids) =>
                db.BookingPaymentAttempts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["table_reservation_deposit"] = (db, ids) =>
                db.BookingPaymentAttempts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["table_reservation_manual_refund"] = (db, ids) =>
                db.BookingPaymentAttempts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["table_reservation_no_show_fee"] = (db, ids) =>
                db.BookingPaymentAttempts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["table_reservation_refund"] = (db, ids) =>
                db.BookingPaymentAttempts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["tourism_booking_payment"] = (db, ids) => db.TourismPayments
                .Where(item => ids.Contains(item.Id) && item.PaymentType == "Collection")
                .Select(item => item.Id),
            ["tourism_booking_refund"] = (db, ids) => db.TourismPayments
                .Where(item => ids.Contains(item.Id) && item.PaymentType == "Refund")
                .Select(item => item.Id),
            ["gift_card_purchase"] = (db, ids) =>
                db.GiftCardTransactions.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["gift_card_redemption"] = (db, ids) =>
                db.GiftCardTransactions.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["gift_card_refund"] = (db, ids) =>
                db.GiftCardTransactions.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["gift_card_adjustment"] = (db, ids) =>
                db.GiftCardTransactions.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["meal_credit_top_up"] = (db, ids) => db.CreditLedger.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["meal_order_service"] = (db, ids) => db.MealOrders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["meal_invoice_payment"] = (db, ids) =>
                db.EntityInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["inventory_waste"] = (db, ids) =>
                db.InventoryWasteDocuments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["inventory_transfer_interentity"] = (db, ids) =>
                db.InventoryTransfers.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["stocktake_adjustment"] = (db, ids) =>
                db.InventoryCounts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["inventory_cogs"] = (db, ids) => db.Orders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["order"] = (db, ids) => db.Orders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["pos_order"] = (db, ids) => db.Orders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            ["reversal"] = (db, ids) =>
                db.JournalEntries.Where(item => ids.Contains(item.Id)).Select(item => item.Id)
        };

    private static readonly IReadOnlySet<string> SupportedTypes =
        new HashSet<string>(SourceResolvers.Keys, StringComparer.Ordinal);

    private readonly AppDbContext _db;

    public AccountingSourceExistenceService(AppDbContext db) => _db = db;

    public static IReadOnlySet<string> SupportedSourceTypes => SupportedTypes;

    public static bool SupportsSourceType(string sourceType) =>
        SupportedTypes.Contains(sourceType.Trim().ToLowerInvariant());

    public async Task<IReadOnlyList<AccountingSourceCheck>> CheckAsync(
        IReadOnlyCollection<AccountingSourceReference> sources,
        CancellationToken ct)
    {
        var checks = new List<AccountingSourceCheck>(sources.Count);
        foreach (var group in sources.GroupBy(
                     item => item.SourceType.Trim().ToLowerInvariant(),
                     StringComparer.Ordinal))
        {
            var ids = group.Select(item => item.SourceId).Distinct().ToList();
            var query = SourceIdsQuery(group.Key, ids);
            if (query is null)
            {
                checks.AddRange(group.Select(source => new AccountingSourceCheck(source, false, false)));
                continue;
            }

            var found = await query.ToHashSetAsync(ct);
            checks.AddRange(group.Select(source =>
                new AccountingSourceCheck(source, true, found.Contains(source.SourceId))));
        }
        return checks;
    }

    private IQueryable<Guid>? SourceIdsQuery(string sourceType, List<Guid> ids) =>
        SourceResolvers.TryGetValue(sourceType, out var resolver) ? resolver(_db, ids) : null;
}
