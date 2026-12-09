using EFCore.NamingConventions;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class InventoryTenantFilterTests
{
    [Fact]
    public void EveryCostControlEntityHasTenantQueryFilter()
    {
        var tenantId = Guid.NewGuid();
        var context = CreateContext(tenantId);
        var protectedTypes = new[]
        {
            typeof(Domain.Entities.LegalEntity),
            typeof(Domain.Entities.Department),
            typeof(Domain.Entities.CostCentre),
            typeof(Domain.Entities.TenantScopedRoleAssignment),
            typeof(Domain.Entities.InventoryCostSetting),
            typeof(Domain.Entities.InventoryActionIdempotencyRequest),
            typeof(Domain.Entities.InventoryLocation),
            typeof(Domain.Entities.InventoryItemUnitConversion),
            typeof(Domain.Entities.InventoryItemUnitConversionHistory),
            typeof(Domain.Entities.RecipeCostHistory),
            typeof(Domain.Entities.InventoryBalance),
            typeof(Domain.Entities.InventoryLot),
            typeof(Domain.Entities.InventoryCostLayer),
            typeof(Domain.Entities.PrepItem),
            typeof(Domain.Entities.RecipeVersion),
            typeof(Domain.Entities.RecipeIngredient),
            typeof(Domain.Entities.InventoryCostTransaction),
            typeof(Domain.Entities.MenuItem),
            typeof(Domain.Entities.InventoryTransfer),
            typeof(Domain.Entities.InventoryTransferLine),
            typeof(Domain.Entities.InventoryWasteDocument),
            typeof(Domain.Entities.InventoryWasteLine),
            typeof(Domain.Entities.InventoryCount),
            typeof(Domain.Entities.InventoryCountLine)
        };

        foreach (var entityType in protectedTypes)
        {
            var filter = context.Model.FindEntityType(entityType)?.GetQueryFilter();
            Assert.NotNull(filter);

            var setMethod = typeof(DbContext).GetMethod(nameof(DbContext.Set), Type.EmptyTypes)!
                .MakeGenericMethod(entityType);
            var query = (IQueryable)setMethod.Invoke(context, null)!;
            var sql = query.ToQueryString();
            Assert.Contains("tenant_id", sql, StringComparison.OrdinalIgnoreCase);
            Assert.Contains(tenantId.ToString(), sql, StringComparison.OrdinalIgnoreCase);
        }
    }

    private static AppDbContext CreateContext(Guid tenantId)
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(tenantId, "tenant-filter-test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=tenant_filter_test")
            .UseSnakeCaseNamingConvention()
            .Options;
        return new AppDbContext(options, tenantContext);
    }
}
