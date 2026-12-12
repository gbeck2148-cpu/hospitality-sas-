using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Domain.Entities;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class TenantJobRolePermissionTests
{
    [Theory]
    [InlineData(TenantJobRole.Finance, "Finance", "PostJournalEntry", "POST", true)]
    [InlineData(TenantJobRole.Finance, "Payroll", "FinalizeRun", "POST", false)]
    [InlineData(TenantJobRole.Auditor, "Finance", "ListJournals", "GET", true)]
    [InlineData(TenantJobRole.Auditor, "Finance", "RunLedgerHealth", "POST", true)]
    [InlineData(TenantJobRole.Auditor, "Finance", "SignOffAuditPlan", "POST", true)]
    [InlineData(TenantJobRole.Auditor, "Finance", "CreateAuditFinding", "POST", true)]
    [InlineData(TenantJobRole.Auditor, "Finance", "CreateAuditEvidence", "POST", true)]
    [InlineData(TenantJobRole.Auditor, "Finance", "PostJournalEntry", "POST", false)]
    [InlineData(TenantJobRole.Auditor, "Finance", "PostJournal", "POST", false)]
    [InlineData(TenantJobRole.Auditor, "Finance", "ClosePeriod", "POST", false)]
    [InlineData(TenantJobRole.Auditor, "AuditLogs", "List", "GET", true)]
    [InlineData(TenantJobRole.GeneralStaff, "MenuItems", "List", "GET", true)]
    [InlineData(TenantJobRole.GeneralStaff, "MenuItems", "Create", "POST", false)]
    [InlineData(TenantJobRole.GeneralStaff, "Payroll", "ListRuns", "GET", false)]
    [InlineData(TenantJobRole.PayrollHr, "Payroll", "FinalizeRun", "POST", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "UpdateTicketStatus", "POST", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "SaveProduction", "PUT", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "CreateManualTicket", "POST", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "CreateTeamMessage", "POST", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "AdjustKitchenInventory", "POST", true)]
    [InlineData(TenantJobRole.KitchenStaff, "Kitchen", "VoidTicket", "POST", false)]
    [InlineData(TenantJobRole.KitchenStaff, "Inventory", "Adjust", "POST", false)]
    [InlineData(TenantJobRole.Housekeeping, "HotelPms", "ChangeHousekeepingStatus", "POST", true)]
    [InlineData(TenantJobRole.Housekeeping, "HotelPms", "CreateRoom", "POST", false)]
    [InlineData(TenantJobRole.FrontDesk, "HotelPms", "CheckIn", "POST", true)]
    [InlineData(TenantJobRole.FrontDesk, "HotelPms", "CreateRoom", "POST", false)]
    public void Allows_only_role_scoped_actions(
        TenantJobRole role, string controller, string action, string method, bool expected)
    {
        Assert.Equal(expected, TenantJobRolePermissions.IsAllowed(role, controller, action, method));
    }

    [Theory]
    [InlineData("TenantJobRolePermissions", "ListRoles", "GET", false)]
    [InlineData("TenantJobRolePermissions", "CreateRole", "POST", false)]
    [InlineData("TenantJobRolePermissions", "Update", "PUT", false)]
    [InlineData("TenantJobRolePermissions", "DeleteRole", "DELETE", false)]
    [InlineData("Auth", "ListUsers", "GET", false)]
    [InlineData("Auth", "UpdateJobRoles", "PUT", false)]
    [InlineData("Finance", "ListAccounts", "GET", false)]
    [InlineData("Payroll", "FinalizeRun", "POST", false)]
    [InlineData("Orders", "UpdateStatus", "POST", false)]
    [InlineData("HotelPms", "CheckIn", "POST", false)]
    [InlineData("StorefrontSettings", "Put", "PUT", true)]
    [InlineData("StorefrontSettings", "UploadLogo", "POST", true)]
    [InlineData("StorefrontSettings", "UploadWallpaper", "POST", true)]
    [InlineData("StorefrontSettings", "UploadBanner", "POST", true)]
    [InlineData("StorefrontSettings", "UploadPageBuilderImage", "POST", true)]
    [InlineData("StorefrontSettings", "Delete", "DELETE", false)]
    [InlineData("StorefrontChannels", "GetChannels", "GET", true)]
    [InlineData("StorefrontChannels", "Approve", "POST", true)]
    [InlineData("StorefrontChannels", "ConfigureConnection", "POST", false)]
    [InlineData("Finance", "RunLedgerHealth", "POST", true)]
    [InlineData("Finance", "GetLatestLedgerHealth", "GET", true)]
    [InlineData("Finance", "PostJournal", "POST", false)]
    [InlineData("Tourism", "Dashboard", "GET", true)]
    [InlineData("Tourism", "RecordRefund", "POST", false)]
    [InlineData("Tourism", "GetSettings", "GET", true)]
    [InlineData("", "Unknown", "GET", false)]
    public void Manager_access_matches_explicitly_allowed_actions(
        string controller, string action, string method, bool expected)
    {
        Assert.Equal(expected, TenantJobRolePermissions.IsManagerAllowed(controller, action, method));
    }

    [Theory]
    [InlineData("Owner", false)]
    [InlineData("Owner,Manager", true)]
    [InlineData("Customer", false)]
    public void Job_roles_cannot_bypass_owner_only_role_requirements(string allowedRoles, bool expected)
    {
        Assert.Equal(
            expected,
            TenantJobRolePermissions.CanJobRoleSatisfyRoleRequirement(
                allowedRoles.Split(','),
                ["Manager"]));
    }

    [Fact]
    public void Explicit_deny_vetoes_job_role_grant_for_role_requirements()
    {
        Assert.False(TenantJobRolePermissions.CanJobRoleSatisfyRoleRequirement(
            ["Owner", "Manager"], ["Manager"], hasExplicitDeny: true));
    }

    [Fact]
    public void Auditor_job_role_satisfies_manager_gate_without_satisfying_owner_gate()
    {
        string[] auditorRole = [nameof(TenantJobRole.Auditor)];
        Assert.True(TenantJobRolePermissions.CanJobRoleSatisfyRoleRequirement(["Owner", "Manager"], auditorRole));
        Assert.False(TenantJobRolePermissions.CanJobRoleSatisfyRoleRequirement(["Owner"], auditorRole));
        Assert.False(TenantJobRolePermissions.CanJobRoleSatisfyRoleRequirement(["Owner", "Manager"], auditorRole, true));
    }

    [Fact]
    public void Global_search_is_readable_without_granting_access_to_search_categories()
    {
        Assert.True(TenantJobRolePermissions.IsUniversalAllowed("GlobalSearch", "Search", "GET"));
        Assert.True(TenantJobRolePermissions.IsManagerAllowed("GlobalSearch", "Search", "GET"));
        Assert.False(TenantJobRolePermissions.IsUniversalAllowed("GlobalSearch", "Search", "POST"));
        Assert.False(TenantJobRolePermissions.IsAllowed(TenantJobRole.GeneralStaff, "Customers", "List", "GET"));
    }

    [Fact]
    public void Automation_endpoints_are_universal_but_sensitive_actions_are_not()
    {
        Assert.True(TenantJobRolePermissions.IsUniversalAllowed("Automations", "RunAgent", "POST"));
        Assert.True(TenantJobRolePermissions.IsUniversalAllowed("Automations", "ApproveTask", "POST"));
        Assert.True(TenantJobRolePermissions.IsUniversalAllowed("Automations", "SubmitTaskFeedback", "POST"));
        Assert.True(TenantJobRolePermissions.IsUniversalAllowed("Automations", "ListImprovementSuggestions", "GET"));
        Assert.False(TenantJobRolePermissions.IsUniversalAllowed("Suppliers", "AutoReorder", "POST"));
        Assert.False(TenantJobRolePermissions.IsUniversalAllowed("Inventory", "Adjust", "POST"));
    }
}
