using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class TourismWorkflowTests
{
    [Theory]
    [InlineData("Pending", "Confirmed", true)]
    [InlineData("Confirmed", "FullyPaid", true)]
    [InlineData("Confirmed", "CancellationRequested", true)]
    [InlineData("FullyPaid", "Cancelled", true)]
    [InlineData("CancellationRequested", "Cancelled", true)]
    [InlineData("CancellationRequested", "Confirmed", true)]
    [InlineData("Cancelled", "Confirmed", false)]
    [InlineData("Pending", "FullyPaid", false)]
    [InlineData("Closed", "InOperation", false)]
    public void Booking_transitions_reject_illegal_state_skips(string current, string next, bool expected) =>
        Assert.Equal(expected, TourismWorkflow.CanTransitionBooking(current, next));

    [Theory]
    [InlineData("Draft", "Open", true)]
    [InlineData("Open", "Confirmed", true)]
    [InlineData("Confirmed", "InOperation", true)]
    [InlineData("Completed", "Closed", true)]
    [InlineData("Draft", "Confirmed", false)]
    [InlineData("Closed", "Open", false)]
    public void Departure_transitions_follow_the_operational_lifecycle(string current, string next, bool expected) =>
        Assert.Equal(expected, TourismWorkflow.CanTransitionDeparture(current, next));

    [Theory]
    [InlineData(true, true, true, true, true, true)]
    [InlineData(false, true, true, true, true, false)]
    [InlineData(true, false, true, true, true, false)]
    [InlineData(true, true, false, true, true, false)]
    [InlineData(true, true, true, false, true, false)]
    [InlineData(true, true, true, true, false, false)]
    public void Departure_confirmation_requires_every_readiness_condition(
        bool guide, bool driver, bool vehicle, bool suppliers, bool minimumPax, bool expected) =>
        Assert.Equal(expected,
            TourismWorkflow.CanConfirmDeparture("Open", guide, driver, vehicle, suppliers, minimumPax));

    [Theory]
    [InlineData(true, "Confirmed")]
    [InlineData(true, "Released")]
    [InlineData(false, "Requested")]
    public void Released_supplier_requirements_do_not_block_departure_confirmation(
        bool expected, string status) =>
        Assert.Equal(expected, TourismWorkflow.CanConfirmSupplierLines([status]));

    [Theory]
    [InlineData(125.55, 30, 37.67)]
    [InlineData(19.995, 100, 20)]
    [InlineData(19.995, 0, 0)]
    public void Deposit_uses_configured_percentage_and_currency_precision(
        decimal total, decimal percentage, decimal expected) =>
        Assert.Equal(expected, TourismWorkflow.CalculateDeposit(total, percentage));

    [Theory]
    [InlineData(30, 100, 30)]
    [InlineData(30, 10, 15)]
    [InlineData(19.99, 10, 10)]
    public void Cancellation_refund_uses_the_most_specific_tier_and_currency_rounding(
        decimal amountPaid, int daysBeforeDeparture, decimal expected)
    {
        TourismCancellationTier[] tiers =
        [
            new(14, 100),
            new(7, 50),
            new(0, 0)
        ];
        Assert.Equal(expected, TourismWorkflow.CalculateCancellationRefund(
            amountPaid, daysBeforeDeparture, tiers));
    }

    [Theory]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "CreateLead", "POST", true)]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "Dashboard", "GET", true)]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "ConvertQuote", "POST", true)]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "AddTraveler", "POST", true)]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "ApproveDiscount", "POST", false)]
    [InlineData(TenantJobRole.TourismSalesManager, "Tourism", "ApproveDiscount", "POST", true)]
    [InlineData(TenantJobRole.TourismProductDesigner, "Tourism", "PublishPackage", "POST", true)]
    [InlineData(TenantJobRole.TourismGuideDriver, "Tourism", "Dashboard", "GET", false)]
    [InlineData(TenantJobRole.TourismGuideDriver, "Tourism", "ListMyBookings", "GET", false)]
    [InlineData(TenantJobRole.TourismExternalPartner, "TourismPartner", "Dashboard", "GET", false)]
    [InlineData(TenantJobRole.TourismFleetManager, "Tourism", "ListVehicles", "GET", true)]
    [InlineData(TenantJobRole.TourismFleetManager, "Tourism", "ListDrivers", "GET", true)]
    [InlineData(TenantJobRole.TourismOperationsCoordinator, "Tourism", "ListDrivers", "GET", true)]
    [InlineData(TenantJobRole.TourismProductDesigner, "Tourism", "ListDrivers", "GET", false)]
    [InlineData(TenantJobRole.TourismCustomerService, "Tourism", "RefundBooking", "POST", false)]
    [InlineData(TenantJobRole.Finance, "Tourism", "ListBookingPayments", "GET", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "RecordPayment", "POST", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "RecordRefund", "POST", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "ReconcilePayment", "POST", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "ListPendingCancellations", "GET", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "RejectCancellation", "POST", true)]
    [InlineData(TenantJobRole.Finance, "Tourism", "SettleBooking", "POST", true)]
    [InlineData(TenantJobRole.TourismReservationsAgent, "Tourism", "RecordPayment", "POST", true)]
    [InlineData(TenantJobRole.Auditor, "Tourism", "RecordRefund", "POST", false)]
    public void Tourism_roles_receive_only_their_default_actions(
        TenantJobRole role, string controller, string action, string method, bool expected) =>
        Assert.Equal(expected, TenantJobRolePermissions.IsAllowed(role, controller, action, method));

    [Fact]
    public void Tourism_role_catalog_does_not_classify_existing_hospitality_roles_as_tourism()
    {
        Assert.True(TourismWorkflow.IsTourismJobRole(TenantJobRole.TourismExternalPartner));
        Assert.False(TourismWorkflow.IsTourismJobRole(TenantJobRole.Finance));
        Assert.False(TourismWorkflow.IsTourismJobRole(TenantJobRole.GeneralStaff));
        Assert.True(TourismWorkflow.ContainsTourismJobRole(["TourismGuideDriver", "Finance"]));
        Assert.False(TourismWorkflow.ContainsTourismJobRole(["Finance", "GeneralStaff"]));
    }

    [Fact]
    public void Tourism_partner_user_has_a_composite_foreign_key_to_its_partner()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=model-test;Username=test;Password=test")
            .Options;
        using var db = new AppDbContext(options, new TenantContext());

        var relationship = Assert.Single(
            db.Model.FindEntityType(typeof(TourismPartnerUser))!.GetForeignKeys(),
            foreignKey => foreignKey.PrincipalEntityType.ClrType == typeof(TourismPartner));

        Assert.Equal(new[] { "TenantId", "PartnerId" }, relationship.Properties.Select(property => property.Name));
        Assert.Equal(new[] { "TenantId", "Id" }, relationship.PrincipalKey.Properties.Select(property => property.Name));
        Assert.Equal(DeleteBehavior.Restrict, relationship.DeleteBehavior);
    }
}
