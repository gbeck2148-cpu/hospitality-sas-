using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed class TourismAccessService
{
    private readonly AppDbContext _db;
    private readonly PlatformModuleBillingService _billing;

    public TourismAccessService(AppDbContext db, PlatformModuleBillingService billing)
    {
        _db = db;
        _billing = billing;
    }

    public async Task<bool> IsEnabledAsync(Guid tenantId, CancellationToken ct)
    {
        if (tenantId == Guid.Empty)
            return false;

        var featureEnabled = await _db.TenantFeatureFlags.AsNoTracking()
            .Where(flag => flag.TenantId == tenantId && flag.FeatureKey == "tourism_erp")
            .Select(flag => (bool?)flag.Enabled)
            .FirstOrDefaultAsync(ct);
        return featureEnabled != false
            && await _billing.HasModuleAccessAsync(tenantId, "tourism_erp", ct);
    }
}
