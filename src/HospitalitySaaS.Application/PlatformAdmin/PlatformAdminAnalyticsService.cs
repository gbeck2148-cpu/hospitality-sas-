using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.PlatformAdmin;

public sealed record PlatformDailyGrowthPoint(
    DateOnly Date, int NewTenants, int NewVenues, int ActiveLoginAccountsCreated);

public sealed record PlatformFeatureAdoptionPoint(string FeatureKey, int EnabledTenantCount);

public sealed record PlatformSubscriptionSalesPoint(
    DateOnly Date, string CurrencyCode, decimal PaidAmount, int InvoiceCount);

public sealed record PlatformAnalyticsOverview(
    DateOnly From, DateOnly To,
    int TenantCount, int ActiveTenantCount, int VenueCount, int ActiveLoginAccountCount,
    IReadOnlyList<PlatformDailyGrowthPoint> Growth,
    IReadOnlyList<PlatformFeatureAdoptionPoint> FeatureAdoption,
    IReadOnlyList<PlatformSubscriptionSalesPoint> SubscriptionSales);

public sealed class PlatformAdminAnalyticsService
{
    private readonly AppDbContext _db;
    private readonly OutboxDbContext _workerDb;

    public PlatformAdminAnalyticsService(AppDbContext db, OutboxDbContext workerDb)
    {
        _db = db;
        _workerDb = workerDb;
    }

    public async Task<PlatformAnalyticsOverview> GetOverviewAsync(
        DateOnly from, DateOnly to, CancellationToken ct)
    {
        var fromUtc = new DateTimeOffset(from.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
        var toUtc = new DateTimeOffset(to.ToDateTime(TimeOnly.MaxValue), TimeSpan.Zero);

        var tenantRows = await _db.Database.SqlQuery<DailyCountRow>($"""
            SELECT 'total' AS "Kind", NULL::date AS "Date", COUNT(*)::int AS "Count"
            FROM tenants
            UNION ALL
            SELECT 'active', NULL::date, COUNT(*)::int
            FROM tenants
            WHERE status = 'active'
            UNION ALL
            SELECT 'growth', (created_at AT TIME ZONE 'UTC')::date, COUNT(*)::int
            FROM tenants
            WHERE created_at >= {fromUtc} AND created_at <= {toUtc}
            GROUP BY 2
            """).ToListAsync(ct);

        var crossTenantRows = await _workerDb.Database.SqlQuery<DailyCountRow>($"""
            SELECT 'venueTotal' AS "Kind", NULL::date AS "Date", COUNT(*)::int AS "Count"
            FROM venues
            UNION ALL
            SELECT 'activeAccounts', NULL::date, COUNT(*)::int
            FROM user_accounts
            WHERE is_active
            UNION ALL
            SELECT 'venueGrowth', (created_at AT TIME ZONE 'UTC')::date, COUNT(*)::int
            FROM venues
            WHERE created_at >= {fromUtc} AND created_at <= {toUtc}
            GROUP BY 2
            UNION ALL
            SELECT 'accountGrowth', (created_at AT TIME ZONE 'UTC')::date, COUNT(*)::int
            FROM user_accounts
            WHERE is_active AND created_at >= {fromUtc} AND created_at <= {toUtc}
            GROUP BY 2
            """).ToListAsync(ct);

        var featureAdoption = await (
                from flag in _db.TenantFeatureFlags.AsNoTracking()
                join tenant in _db.Tenants.AsNoTracking() on flag.TenantId equals tenant.Id
                where tenant.Status == "active" && flag.Enabled
                group flag by flag.FeatureKey into featureGroup
                orderby featureGroup.Count() descending, featureGroup.Key
                select new PlatformFeatureAdoptionPoint(featureGroup.Key, featureGroup.Count()))
            .ToListAsync(ct);

        var subscriptionSales = await _db.Database.SqlQuery<SubscriptionSalesRow>($"""
            SELECT (paid_at AT TIME ZONE 'UTC')::date AS "Date",
                   currency AS "CurrencyCode",
                   SUM(amount) AS "PaidAmount",
                   COUNT(*)::int AS "InvoiceCount"
            FROM platform_subscription_invoices
            WHERE status = 'paid'
              AND paid_at IS NOT NULL
              AND paid_at >= {fromUtc}
              AND paid_at <= {toUtc}
            GROUP BY 1, 2
            ORDER BY 1, 2
            """).ToListAsync(ct);

        var dayCount = to.DayNumber - from.DayNumber + 1;
        var tenantGrowth = tenantRows
            .Where(row => row.Kind == "growth" && row.Date.HasValue)
            .ToDictionary(row => row.Date!.Value, row => row.Count);
        var venueGrowth = crossTenantRows
            .Where(row => row.Kind == "venueGrowth" && row.Date.HasValue)
            .ToDictionary(row => row.Date!.Value, row => row.Count);
        var accountGrowth = crossTenantRows
            .Where(row => row.Kind == "accountGrowth" && row.Date.HasValue)
            .ToDictionary(row => row.Date!.Value, row => row.Count);
        var growth = new List<PlatformDailyGrowthPoint>(dayCount);
        for (var dayOffset = 0; dayOffset < dayCount; dayOffset++)
        {
            var date = from.AddDays(dayOffset);
            growth.Add(new PlatformDailyGrowthPoint(
                date,
                tenantGrowth.GetValueOrDefault(date),
                venueGrowth.GetValueOrDefault(date),
                accountGrowth.GetValueOrDefault(date)));
        }

        return new PlatformAnalyticsOverview(
            from,
            to,
            tenantRows.Single(row => row.Kind == "total").Count,
            tenantRows.Single(row => row.Kind == "active").Count,
            crossTenantRows.Single(row => row.Kind == "venueTotal").Count,
            crossTenantRows.Single(row => row.Kind == "activeAccounts").Count,
            growth,
            featureAdoption,
            subscriptionSales.Select(row => new PlatformSubscriptionSalesPoint(
                row.Date, row.CurrencyCode, row.PaidAmount, row.InvoiceCount)).ToList());
    }

    private sealed class DailyCountRow
    {
        public string Kind { get; set; } = string.Empty;
        public DateOnly? Date { get; set; }
        public int Count { get; set; }
    }

    private sealed class SubscriptionSalesRow
    {
        public DateOnly Date { get; set; }
        public string CurrencyCode { get; set; } = string.Empty;
        public decimal PaidAmount { get; set; }
        public int InvoiceCount { get; set; }
    }
}
