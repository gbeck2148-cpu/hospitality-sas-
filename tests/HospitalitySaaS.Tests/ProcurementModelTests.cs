using EFCore.NamingConventions;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class ProcurementModelTests
{
    [Fact]
    public void ProcurementEntitiesAreMappedWithTenantFiltersAndRelationships()
    {
        var tenantContext = new TenantContext();
        tenantContext.Set(Guid.NewGuid(), "model-test");
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=not_used;Username=not_used;Password=not_used")
            .UseSnakeCaseNamingConvention()
            .Options;
        using var db = new AppDbContext(options, tenantContext);
        var entityTypes = new[]
        {
            typeof(ProcurementRequisition),
            typeof(ProcurementRequisitionLine),
            typeof(ProcurementApprovalRule),
            typeof(ProcurementApprovalDelegation),
            typeof(ProcurementApprovalRequest),
            typeof(ProcurementApprovalDecision),
            typeof(PurchaseOrderAmendment),
            typeof(PurchaseOrderCommitment),
            typeof(SupplierPaymentBeneficiary),
            typeof(SupplierBeneficiaryChangeRequest)
        };

        foreach (var clrType in entityTypes)
        {
            var entityType = db.Model.FindEntityType(clrType);
            Assert.NotNull(entityType);
            Assert.NotEmpty(entityType!.GetDeclaredQueryFilters());
        }

        Assert.NotEmpty(db.Model.FindEntityType(typeof(ProcurementRequisitionLine))!.GetForeignKeys());
        Assert.NotEmpty(db.Model.FindEntityType(typeof(PurchaseOrder))!.GetForeignKeys());
    }
}
