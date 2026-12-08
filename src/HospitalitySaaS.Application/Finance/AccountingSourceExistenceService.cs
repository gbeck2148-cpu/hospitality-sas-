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
    private readonly AppDbContext _db;

    public AccountingSourceExistenceService(AppDbContext db) => _db = db;

    public async Task<IReadOnlyList<AccountingSourceCheck>> CheckAsync(
        IReadOnlyCollection<AccountingSourceReference> sources,
        CancellationToken ct)
    {
        var checks = new List<AccountingSourceCheck>(sources.Count);
        foreach (var group in sources.GroupBy(
                     item => item.SourceType.Trim().ToLowerInvariant(),
                     StringComparer.Ordinal))
        {
            var ids = group.Select(item => item.SourceId).Distinct().ToArray();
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

    private IQueryable<Guid>? SourceIdsQuery(string sourceType, Guid[] ids) =>
        sourceType switch
        {
            "ar_invoice" => _db.ArInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "ar_receipt" => _db.ArReceipts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "ap_invoice" or "ap_credit_note" or "ap_debit_note" =>
                _db.ApInvoices.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "ap_payment" => _db.ApPayments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "payroll_run" or "payroll_accrual" or "payroll_payment" =>
                _db.PayrollRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "purchase_order_receipt" =>
                _db.PurchaseOrderReceipts.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "purchase_order" => _db.PurchaseOrders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_deposit" => _db.HotelReservations.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_folio_charge" => _db.FolioCharges.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_folio_payment" => _db.FolioPayments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_folio_refund" => _db.HotelFolioRefunds.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_deposit_application" =>
                _db.HotelFolioDepositApplications.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "hotel_folio_settlement" =>
                _db.HotelFolioSettlements.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "supplier_advance" => _db.SupplierAdvances.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "supplier_advance_application" =>
                _db.SupplierAdvanceApplications.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "supplier_payment_run" =>
                _db.SupplierPaymentRuns.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "supplier_payment_run_item" =>
                _db.SupplierPaymentRunItems.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "order_payment" or "eganow_collection" or "eganow_refund" or
                "eganow_payout" or "eganow_internal_transfer" =>
                _db.Payments.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "order" or "pos_order" => _db.Orders.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            "reversal" => _db.JournalEntries.Where(item => ids.Contains(item.Id)).Select(item => item.Id),
            _ => null
        };
}
