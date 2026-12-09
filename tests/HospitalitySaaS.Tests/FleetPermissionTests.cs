using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Domain.Entities;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class FleetPermissionTests
{
    [Fact]
    public void FleetManagerCanManageFleetWhileAuditorIsReadOnly()
    {
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.FleetManager, "Fleet", "CreateVehicle", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.Auditor, "Fleet", "ListVehicles", "GET"));
        Assert.False(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.Auditor, "Fleet", "CreateVehicle", "POST"));
    }

    [Fact]
    public void VenueCoordinatorCanScheduleAndDispatchButCannotManageRegisters()
    {
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.VenueTransportCoordinator, "Fleet", "CreateReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.VenueTransportCoordinator, "Fleet", "CancelReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.VenueTransportCoordinator, "Fleet", "CompleteReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.VenueTransportCoordinator, "Fleet", "DispatchTrip", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.TourismFleetManager, "Fleet", "CancelReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.TourismFleetManager, "Fleet", "CompleteReservation", "POST"));
        Assert.False(TenantJobRolePermissions.IsAllowed(
            TenantJobRole.VenueTransportCoordinator, "Fleet", "CreateVehicle", "POST"));
    }

    [Fact]
    public void ManagersCanAccessFleetEndpoints()
    {
        Assert.True(TenantJobRolePermissions.IsManagerAllowed("Fleet", "CreateVehicle", "POST"));
        Assert.True(TenantJobRolePermissions.IsManagerAllowed("Fleet", "CancelReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsManagerAllowed("Fleet", "CompleteReservation", "POST"));
        Assert.True(TenantJobRolePermissions.IsManagerAllowed("Fleet", "ListVehicles", "GET"));
    }
}
