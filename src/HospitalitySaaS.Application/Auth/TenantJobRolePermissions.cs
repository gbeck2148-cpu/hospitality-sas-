using HospitalitySaaS.Domain.Entities;

namespace HospitalitySaaS.Application.Auth;

public static class TenantJobRolePermissions
{
    public static bool CanJobRoleSatisfyRoleRequirement(
        IReadOnlyCollection<string> allowedRoles,
        bool hasExplicitDeny = false) =>
        !hasExplicitDeny && allowedRoles.Contains(nameof(UserRole.Manager), StringComparer.Ordinal);

    public static bool CanJobRoleSatisfyRoleRequirement(
        IReadOnlyCollection<string> allowedRoles,
        IReadOnlyCollection<string> jobRoles,
        bool hasExplicitDeny = false) =>
        !hasExplicitDeny &&
        allowedRoles.Contains(nameof(UserRole.Manager), StringComparer.Ordinal) &&
        jobRoles.Count > 0;

    public static bool IsManagerAllowed(string controller, string action, string method) =>
        IsController(controller, "GlobalSearch")
            && string.Equals(action, "Search", StringComparison.Ordinal)
            && string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase)
        || IsController(controller, "StorefrontSettings")
            && (string.Equals(method, "PUT", StringComparison.OrdinalIgnoreCase)
                    && string.Equals(action, "Put", StringComparison.Ordinal)
                || string.Equals(method, "POST", StringComparison.OrdinalIgnoreCase)
                    && IsAnyAction(action, "UploadLogo", "UploadWallpaper", "UploadBanner"))
        || IsController(controller, "StorefrontChannels")
            && (string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase)
                || string.Equals(method, "POST", StringComparison.OrdinalIgnoreCase)
                    && IsAnyAction(action, "Approve", "Reject", "Retry"))
        || IsController(controller, "Finance")
            && IsAnyAction(action, "RunLedgerHealth", "GetLatestLedgerHealth")
            && IsAnyMethod(method, "GET", "POST")
        || IsController(controller, "Finance")
            && IsAnyAction(action, "EvaluateDataReadiness", "GetLatestDataReadiness", "GetDataReadinessHistory")
            && IsAnyMethod(method, "GET", "POST")
        || IsController(controller, "Tourism")
            && IsAnyAction(action, "Dashboard", "GetSettings", "SaveSettings",
                "ListDepartures", "ListDestinations", "ListPackages",
                "ListLeads", "ListQuotes", "ListBookings", "GetBooking", "GetBookingTravelers",
                "ListSupplierContracts", "ListAllotments", "ListSupplierLines", "ListResourceAssignments",
                "ListVehicles")
        || IsController(controller, "Tourism")
            && (string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase)
                    && IsAnyAction(action, "ListPartners", "ListPartnerUsers", "ListPartnerSuppliers")
                || string.Equals(method, "POST", StringComparison.OrdinalIgnoreCase)
                    && string.Equals(action, "SavePartner", StringComparison.Ordinal))
        || IsController(controller, "Fleet")
            && (string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase)
                    && IsAnyAction(action, "ListVehicles", "ListDrivers")
                || string.Equals(method, "POST", StringComparison.OrdinalIgnoreCase)
                    && IsAnyAction(action, "CreateVehicle", "CreateDriver", "CreateDocument",
                        "CreateReservation", "CancelReservation", "CompleteReservation",
                        "CreateTrip", "DispatchTrip", "CompleteTrip"));

    public static bool IsAllowed(TenantJobRole role, string controller, string action, string method)
    {
        if (IsUniversalAllowed(controller, action, method))
            return true;

        var isRead = string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase);
        return role switch
        {
            TenantJobRole.GeneralStaff =>
                IsController(controller, "Dashboard")
                || IsController(controller, "MenuItems") && isRead
                || IsController(controller, "Orders") && IsAnyAction(action, "Place", "Get", "List", "SetTip", "UpdateStatus"),
            TenantJobRole.FrontDesk =>
                IsController(controller, "Finance") && action == "ListAccounts" && isRead
                || IsController(controller, "Customers") && IsAnyAction(action, "List", "Get") && isRead
                || IsController(controller, "HotelPms") && (
                    IsAnyAction(action, "ListRoomTypes", "ListRatePlans", "ListSeasonalRates", "ListChargeCodes",
                        "ListChargeRules", "ListRooms", "Availability", "ListGuests", "GetGuest", "ListCorporateAccounts",
                        "ListReservationGroups", "ListReservations", "GetReservation", "ListHousekeepingTasks",
                        "ListFolioWindows", "GetFolio") && isRead
                    || IsAnyAction(action, "CreateGuest", "UpdateGuestProfile", "CreateReservationGroup",
                        "CreateReservation", "ModifyReservation", "MoveReservationRoom", "CheckIn", "CollectDeposit",
                        "CreateFolioWindow", "PostFolioCharge", "CollectFolioPayment", "ApplyDeposit",
                        "RequestFolioAdjustment", "CheckOut", "Cancel", "NoShow")),
            TenantJobRole.Housekeeping =>
                IsController(controller, "HotelPms") && IsAnyAction(action, "ListRoomTypes", "ListRooms", "ChangeRoomStatus",
                    "ListHousekeepingTasks", "ChangeHousekeepingStatus", "HousekeepingProductivityReport"),
            TenantJobRole.Finance =>
                IsController(controller, "Finance")
                || IsController(controller, "Planning")
                || IsController(controller, "Tourism")
                    && IsAnyAction(action, "Dashboard", "GetTourismAccountingSettings",
                        "SaveTourismAccountingSettings", "RecordSupplierInvoice",
                        "ApproveOnTripExpense", "RejectOnTripExpense", "GetDeparturePnl", "CloseDeparture",
                        "ListBookingPayments", "ListPendingPayments",
                        "ListPendingCancellations", "ListBookings", "GetBooking", "ListCancellations",
                        "ListAmendments", "RecordPayment", "RecordRefund", "ReconcilePayment",
                        "RejectCancellation", "SettleBooking")
                || IsController(controller, "HotelPms") && (isRead || IsAnyAction(action, "ListFolioWindows", "GetFolio",
                    "CollectFolioPayment", "ApplyDeposit", "RefundFolioPayment", "RequestFolioAdjustment",
                    "DecideFolioAdjustment", "SettleFolioToCityLedger", "CloseFolio", "TransferFolioCharge",
                    "RevenueByChargeCodeReport", "ListNightAudits", "CloseNightAudit")),
            TenantJobRole.Auditor =>
                IsController(controller, "Planning") && isRead
                || IsController(controller, "Finance") && (
                    isRead
                    || IsAnyAction(action, "RunLedgerHealth", "CreateAuditFinding",
                        "UpdateAuditFinding", "SignOffAuditFinding", "CreateAuditPlan", "SignOffAuditPlan",
                        "UpdateAuditPlan", "CreateAuditEvidence", "UpdateAuditEvidence"))
                || IsController(controller, "AuditLogs") && isRead
                || IsController(controller, "Fleet") && isRead,
            TenantJobRole.PayrollHr =>
                IsController(controller, "Payroll") || IsController(controller, "StaffMembers"),
            TenantJobRole.RestaurantOperations =>
                IsController(controller, "Orders") || IsController(controller, "Payments")
                    && IsAnyAction(action, "List", "Get", "Initiate", "Refund", "RefundSplit", "Update")
                || IsController(controller, "DiningTables") || IsController(controller, "DiningSections")
                || IsController(controller, "Reservations") || IsController(controller, "Waitlist")
                || IsController(controller, "MenuItems") || IsController(controller, "MenuCategories")
                || IsController(controller, "Promotions") || IsController(controller, "Customers")
                || IsController(controller, "GiftCards") || IsController(controller, "Loyalty"),
            TenantJobRole.KitchenManager => IsController(controller, "Kitchen"),
            TenantJobRole.KitchenStaff =>
                IsController(controller, "Kitchen") && IsAnyAction(action, "ListStations", "GetStation",
                    "ListTickets", "GetTicket", "UpdateTicketStatus", "ListProduction", "SaveProduction",
                    "ListManualTickets", "CreateManualTicket", "UpdateManualTicketStatus",
                    "ListTeamMessages", "CreateTeamMessage", "AdjustKitchenInventory"),
            TenantJobRole.InventoryPurchasing =>
                IsController(controller, "Inventory") || IsController(controller, "InventoryCounts")
                || IsController(controller, "InventoryCategories") || IsController(controller, "Suppliers")
                || IsController(controller, "Deliveries"),
            TenantJobRole.Server =>
                IsController(controller, "Orders") && IsAnyAction(action, "Place", "Get", "List", "SetTip", "UpdateStatus")
                || IsController(controller, "Payments") && IsAnyAction(action, "List", "Get", "Initiate")
                || IsController(controller, "DiningTables") && (isRead || IsAnyAction(action, "AssignSection")),
            TenantJobRole.Host =>
                IsController(controller, "Reservations") || IsController(controller, "Waitlist")
                || IsController(controller, "DiningTables") && isRead
                || IsController(controller, "DiningSections") && isRead,
            TenantJobRole.Bartender =>
                IsController(controller, "Orders") && IsAnyAction(action, "Place", "Get", "List", "SetTip", "UpdateStatus")
                || IsController(controller, "MenuItems") && isRead
                || IsController(controller, "Payments") && IsAnyAction(action, "Initiate"),
            TenantJobRole.Cashier =>
                IsController(controller, "Payments") && IsAnyAction(action, "List", "Get", "Initiate", "RecordManualPayment")
                || IsController(controller, "Orders")
                    && IsAnyAction(action, "Get", "List", "SetTip", "UpdateStatus")
                || IsController(controller, "GiftCards"),
            TenantJobRole.TourismReservationsAgent =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListDepartures", "ListMyLeads", "CreateLead",
                    "ListMyQuotes", "CreateQuote", "AcceptQuote", "ConvertQuote", "ListMyBookings", "GetBooking",
                    "GetBookingTravelers", "AddTraveler", "RecordPayment",
                    "SendConfirmation"),
            TenantJobRole.TourismSalesManager =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListDepartures", "ListLeads", "ListQuotes", "ApproveDiscount",
                    "AssignLead", "ListBookings", "GetBooking", "GetBookingTravelers", "ListPartners",
                    "ListPartnerUsers", "ListPartnerSuppliers", "SavePartner"),
            TenantJobRole.TourismProductDesigner =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListDestinations", "CreateDestination", "ListPackages",
                    "SavePackage", "PublishPackage", "RetirePackage", "SaveItineraryDay",
                    "SavePackageRate", "ListDepartures", "CreateDeparture"),
            TenantJobRole.TourismProcurementOfficer =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListSupplierContracts", "CreateSupplierContract", "ListAllotments",
                    "SaveAllotment", "ListSupplierLines", "AddSupplierLine", "ConfirmSupplierLine",
                    "ReleaseSupplierLine"),
            TenantJobRole.TourismOperationsCoordinator =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListDepartures", "AssignResource", "ConfirmDeparture",
                    "StartDeparture", "CompleteDeparture", "CreateManifest", "ListVouchers",
                    "CreateVoucher", "ListIncidents", "ResolveIncident", "ListResourceAssignments",
                    "ListVehicles", "ListDrivers"),
            TenantJobRole.TourismGuideDriver =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "ListAssignedDepartures", "GetAssignedDeparture",
                    "CheckInTraveler", "ReportNoShow", "CreateIncident", "CreateOnTripExpense",
                    "CompleteStop", "CreateFeedback"),
            TenantJobRole.TourismCustomerService =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListBookings", "GetBooking", "AmendBooking",
                    "RequestCancellation", "ListCancellations", "ListAmendments",
                    "ListIncidents", "ResolveIncident", "SendCommunication", "ListVouchers",
                    "GetBookingTravelers", "AddTraveler"),
            TenantJobRole.TourismFleetManager =>
                IsController(controller, "Tourism")
                && IsAnyAction(action, "Dashboard", "ListVehicles", "ListDrivers", "ListFleetDriverStaff")
                || IsController(controller, "Fleet")
                && IsAnyAction(action, "ListVehicles", "ListDrivers", "CreateVehicle", "CreateDriver",
                    "CreateDocument", "CreateReservation", "CancelReservation", "CompleteReservation"),
            TenantJobRole.TourismExternalPartner =>
                IsController(controller, "TourismPartner")
                && IsAnyAction(action, "ListAvailability", "ListMyBookings", "CreateBooking",
                    "UploadTravelers", "ListVouchers", "ListInvoices", "ListCommissionStatements"),
            TenantJobRole.FleetManager =>
                IsController(controller, "Fleet"),
            TenantJobRole.VenueTransportCoordinator =>
                IsController(controller, "Fleet")
                && IsAnyAction(action, "ListVehicles", "ListDrivers", "CreateReservation", "CancelReservation",
                    "CompleteReservation",
                    "CreateTrip", "DispatchTrip", "CompleteTrip"),
            TenantJobRole.FleetDriver =>
                IsController(controller, "Fleet")
                && IsAnyAction(action, "ListOwnTrips", "GetOwnTrip", "CompleteOwnTrip",
                    "CreateDefectReport", "RecordFuel"),
            _ => false
        };
    }

    public static bool IsUniversalAllowed(string controller, string action, string method)
    {
        var isRead = string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase);
        if (IsController(controller, "GlobalSearch") && action == "Search" && isRead
            || IsController(controller, "Auth") && IsAnyAction(action, "Me", "Logout", "ChangePassword")
            || IsController(controller, "Mfa")
            || IsController(controller, "Notifications")
            || IsController(controller, "OAuth")
            || IsController(controller, "Venues") && isRead
            || IsController(controller, "TimeClock") && IsAnyAction(action, "ClockIn", "ClockOut", "BreakStart", "BreakEnd", "List")
            || IsController(controller, "TimeOff") && IsAnyAction(action, "Submit", "List", "Cancel")
            || IsController(controller, "TenantJobRolePermissions") && action == "MyPermissions" && isRead
            || IsController(controller, "Automations") && IsAnyAction(action,
                "ListAgents", "GetAgent", "CreateAgent", "UpdateAgent", "DeleteAgent",
                "SetEnabled", "RunAgent", "ListRuns", "ListTasks", "ListRecipients",
                "ListImprovementSuggestions", "SubmitTaskFeedback",
                "CompleteTask", "ApproveTask", "RejectTask"))
            return true;
        return false;
    }

    private static bool IsController(string actual, string expected) =>
        string.Equals(actual, expected, StringComparison.Ordinal);

    private static bool IsAnyAction(string actual, params string[] expected) =>
        expected.Contains(actual, StringComparer.Ordinal);

    private static bool IsAnyMethod(string actual, params string[] expected) =>
        expected.Contains(actual, StringComparer.OrdinalIgnoreCase);
}
