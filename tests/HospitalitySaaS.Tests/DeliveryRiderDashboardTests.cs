using HospitalitySaaS.Application.Deliveries;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class DeliveryRiderDashboardTests
{
    [Fact]
    public void TenantIdArrayPredicateTranslatesForDashboardQuery()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .Options;
        using var db = new AppDbContext(options, new TenantContext());
        var tenantIds = new[] { Guid.NewGuid(), Guid.NewGuid() };

        var sql = DeliveryRiderService.FilterTenantsByIds(
                db.Tenants.AsNoTracking(), tenantIds)
            .ToQueryString();

        Assert.Contains("tenants", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("WHERE", sql, StringComparison.OrdinalIgnoreCase);
    }
}
