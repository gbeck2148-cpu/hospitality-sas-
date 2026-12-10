using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Application.Tourism;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

public sealed record StorefrontServiceCategoriesDto(
    bool FoodAndDrink,
    bool DiningReservations,
    bool HotelReservations,
    bool TourPackages);

[ApiController]
[Route("api/v1/storefront/services")]
[AllowAnonymous]
public sealed class StorefrontServicesController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly PlatformModuleBillingService _billing;
    private readonly TourismAccessService _tourismAccess;

    public StorefrontServicesController(
        AppDbContext db,
        ITenantContext tenantContext,
        PlatformModuleBillingService billing,
        TourismAccessService tourismAccess)
    {
        _db = db;
        _tenantContext = tenantContext;
        _billing = billing;
        _tourismAccess = tourismAccess;
    }

    [HttpGet]
    public async Task<IActionResult> Get(CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId
            || !await _db.Tenants.AsNoTracking().AnyAsync(
                tenant => tenant.Id == tenantId && tenant.Status == "active", ct))
            return NotFound();

        var result = new StorefrontServiceCategoriesDto(
            await _billing.HasModuleAccessAsync(tenantId, "storefront_online_ordering", ct),
            await _billing.HasModuleAccessAsync(tenantId, "tables_reservations", ct),
            await _billing.HasModuleAccessAsync(tenantId, "hotel_pms", ct),
            await _tourismAccess.IsEnabledAsync(tenantId, ct));
        return Ok(result);
    }
}
