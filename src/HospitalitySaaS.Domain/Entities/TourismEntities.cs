namespace HospitalitySaaS.Domain.Entities;

public sealed class TourismTenantSettings : IMustHaveTenant
{
    public Guid TenantId { get; set; }
    public string BaseCurrencyCode { get; set; } = string.Empty;
    public string SupportedCurrenciesJson { get; set; } = "[]";
    public decimal DefaultDepositPercentage { get; set; } = 30m;
    public int QuoteExpiryDays { get; set; } = 7;
    public string CancellationTiersJson { get; set; } = "[]";
    public decimal DiscountApprovalPercentage { get; set; } = 10m;
    public decimal? GmDiscountApprovalPercentage { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed record TourismCancellationTier(
    int MinimumDaysBeforeDeparture,
    decimal RefundPercentage);

public sealed class TourismDestination : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string? CountryCode { get; set; }
    public string? Description { get; set; }
    public string? ImageUrl { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismPackage : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DestinationId { get; set; }
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string? Description { get; set; }
    public string Status { get; set; } = "Draft";
    public int DurationDays { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismItineraryDay : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PackageId { get; set; }
    public int DayNumber { get; set; }
    public string Title { get; set; } = string.Empty;
    public string? Description { get; set; }
    public string? ActivitiesJson { get; set; }
}

public sealed class TourismPackageRate : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PackageId { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public DateOnly EffectiveFrom { get; set; }
    public DateOnly EffectiveTo { get; set; }
    public int MinimumTravelers { get; set; } = 1;
    public int? MaximumTravelers { get; set; }
    public decimal PricePerTraveler { get; set; }
    public decimal CostPerTraveler { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
}

public sealed class TourismDeparture : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PackageId { get; set; }
    public DateOnly StartsOn { get; set; }
    public DateOnly EndsOn { get; set; }
    public int MinimumTravelers { get; set; }
    public int Capacity { get; set; }
    public int ReservedTravelers { get; set; }
    public string Status { get; set; } = "Draft";
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal PricePerTraveler { get; set; }
    public decimal CostBudget { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismLead : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? OwnerUserId { get; set; }
    public Guid? DestinationId { get; set; }
    public string ContactName { get; set; } = string.Empty;
    public string? Email { get; set; }
    public string? Phone { get; set; }
    public int TravelerCount { get; set; }
    public DateOnly? PreferredStartDate { get; set; }
    public string Stage { get; set; } = "Open";
    public string? Notes { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismQuote : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid LeadId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid OwnerUserId { get; set; }
    public decimal GrossAmount { get; set; }
    public decimal DiscountAmount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Status { get; set; } = "Draft";
    public DateTimeOffset ExpiresAt { get; set; }
    public Guid? DiscountApprovedByUserId { get; set; }
    public DateTimeOffset? DiscountApprovedAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismPartner : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? SupplierId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string? ContactEmail { get; set; }
    public string? ContactPhone { get; set; }
    public decimal CommissionPercentage { get; set; }
    public bool MayViewNetRates { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismPartnerUser : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PartnerId { get; set; }
    public Guid UserAccountId { get; set; }
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? RevokedAt { get; set; }
}

public sealed class TourismBooking : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? QuoteId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid OwnerUserId { get; set; }
    public Guid? CustomerAccountId { get; set; }
    public Guid? PartnerId { get; set; }
    public string BookingReference { get; set; } = string.Empty;
    public string Status { get; set; } = "Pending";
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal TotalAmount { get; set; }
    public decimal DepositRequiredAmount { get; set; }
    public decimal AmountPaid { get; set; }
    public int TravelerCount { get; set; } = 1;
    public decimal? PartnerCommissionPercentageSnapshot { get; set; }
    public Guid? IdempotencyKey { get; set; }
    public string? RequestHash { get; set; }
    public string CancellationPolicySnapshotJson { get; set; } = "[]";
    public string? CancellationReason { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismTraveler : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public string FirstName { get; set; } = string.Empty;
    public string LastName { get; set; } = string.Empty;
    public DateOnly? DateOfBirth { get; set; }
    public string? Email { get; set; }
    public string? Phone { get; set; }
    public string? PassportNumber { get; set; }
    public string? IdentityDocumentNumber { get; set; }
    public string? Nationality { get; set; }
    public string? EmergencyContactName { get; set; }
    public string? EmergencyContactPhone { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismPayment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public Guid? OriginalPaymentId { get; set; }
    public Guid? CancellationRequestId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public Guid? JournalEntryId { get; set; }
    public decimal Amount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string PaymentType { get; set; } = "Collection";
    public string PaymentMethod { get; set; } = string.Empty;
    public string? Reference { get; set; }
    public string Status { get; set; } = "PendingAccounting";
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? RecordedAt { get; set; }
}

public sealed class TourismCancellationRequest : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public Guid RequestedByUserId { get; set; }
    public Guid? CompletedByUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
    public decimal RefundAmount { get; set; }
    public decimal RefundPercentage { get; set; }
    public string PolicySnapshotJson { get; set; } = "[]";
    public string PriorBookingStatus { get; set; } = "Confirmed";
    public string Status { get; set; } = "PendingFinance";
    public string? FinanceNote { get; set; }
    public DateTimeOffset RequestedAt { get; set; }
    public DateTimeOffset? CompletedAt { get; set; }
}

public sealed class TourismBookingAmendment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public Guid ChangedByUserId { get; set; }
    public Guid PreviousDepartureId { get; set; }
    public Guid NewDepartureId { get; set; }
    public decimal PreviousTotalAmount { get; set; }
    public decimal NewTotalAmount { get; set; }
    public int TravelerCount { get; set; }
    public string Reason { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismTravelerCheckIn : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid TravelerId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid RecordedByUserId { get; set; }
    public string Status { get; set; } = "CheckedIn";
    public DateTimeOffset RecordedAt { get; set; }
}

public sealed class TourismStopCompletion : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public int DayNumber { get; set; }
    public int ActivityIndex { get; set; }
    public Guid CompletedByUserId { get; set; }
    public DateTimeOffset CompletedAt { get; set; }
}

public sealed class TourismSupplierContract : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierId { get; set; }
    public string Name { get; set; } = string.Empty;
    public DateOnly EffectiveFrom { get; set; }
    public DateOnly EffectiveTo { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Status { get; set; } = "Draft";
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismAllotment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierContractId { get; set; }
    public Guid? DepartureId { get; set; }
    public string Description { get; set; } = string.Empty;
    public DateOnly ServiceDate { get; set; }
    public int AllocatedQuantity { get; set; }
    public int UsedQuantity { get; set; }
    public DateTimeOffset? ReleaseAt { get; set; }
    public string Status { get; set; } = "Active";
}

public sealed class TourismDepartureSupplierLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid SupplierContractId { get; set; }
    public Guid? AllotmentId { get; set; }
    public string Status { get; set; } = "Requested";
    public string? ConfirmationReference { get; set; }
    public DateTimeOffset? ConfirmedAt { get; set; }
}

public sealed class TourismSupplierPayable : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid SupplierLineId { get; set; }
    public Guid ApInvoiceId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismCommissionStatement : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid PartnerId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid ApInvoiceId { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal CommissionableAmount { get; set; }
    public decimal CommissionAmount { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismCommissionLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid StatementId { get; set; }
    public Guid BookingId { get; set; }
    public decimal CommissionableAmount { get; set; }
    public decimal CommissionPercentage { get; set; }
    public decimal CommissionAmount { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismAccountingSettings : IMustHaveTenant
{
    public Guid TenantId { get; set; }
    public Guid RevenueAccountId { get; set; }
    public Guid DepositLiabilityAccountId { get; set; }
    public Guid SupplierExpenseAccountId { get; set; }
    public Guid CommissionExpenseAccountId { get; set; }
    public Guid PayableAccountId { get; set; }
    public Guid OnTripExpenseAccountId { get; set; }
    public Guid OnTripExpensePayableAccountId { get; set; }
    public Guid UpdatedByUserId { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public sealed class TourismDepartureClose : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid JournalEntryId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public string CurrencyCode { get; set; } = string.Empty;
    public decimal RevenueRecognized { get; set; }
    public decimal SupplierCosts { get; set; }
    public decimal CommissionCosts { get; set; }
    public decimal OnTripExpenses { get; set; }
    public decimal NetMargin { get; set; }
    public Guid ClosedByUserId { get; set; }
    public DateTimeOffset ClosedAt { get; set; }
}

public sealed class TourismResourceAssignment : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid? StaffMemberId { get; set; }
    public Guid? VehicleId { get; set; }
    public Guid? FleetDriverId { get; set; }
    public Guid? FleetVehicleId { get; set; }
    public Guid? FleetReservationId { get; set; }
    public string ResourceRole { get; set; } = string.Empty;
    public DateTimeOffset AssignedAt { get; set; }
}

public sealed class TourismVehicle : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public string RegistrationNumber { get; set; } = string.Empty;
    public int Capacity { get; set; }
    public string Status { get; set; } = "Available";
    public DateOnly? ServiceDueOn { get; set; }
    public string DocumentsJson { get; set; } = "[]";
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismStaffCertification : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid StaffMemberId { get; set; }
    public string CertificationType { get; set; } = string.Empty;
    public string? Reference { get; set; }
    public DateOnly? ExpiresOn { get; set; }
    public Guid? CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public Guid? RevokedByUserId { get; set; }
    public DateTimeOffset? RevokedAt { get; set; }
}

public sealed class TourismVoucher : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public string VoucherNumber { get; set; } = string.Empty;
    public string Status { get; set; } = "Issued";
    public DateTimeOffset IssuedAt { get; set; }
}

public sealed class TourismIncident : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid? BookingId { get; set; }
    public Guid ReportedByUserId { get; set; }
    public string Severity { get; set; } = "Low";
    public string Status { get; set; } = "Open";
    public string Description { get; set; } = string.Empty;
    public DateTimeOffset ReportedAt { get; set; }
    public DateTimeOffset? ResolvedAt { get; set; }
}

public sealed class TourismOnTripExpense : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid DepartureId { get; set; }
    public Guid ReportedByUserId { get; set; }
    public decimal Amount { get; set; }
    public decimal? BaseAmount { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string Status { get; set; } = "Submitted";
    public string? FinanceNote { get; set; }
    public Guid? ReviewedByUserId { get; set; }
    public DateTimeOffset? ReviewedAt { get; set; }
    public Guid? JournalEntryId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public sealed class TourismFeedback : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid BookingId { get; set; }
    public Guid? TravelerId { get; set; }
    public int Rating { get; set; }
    public string? Comment { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public static class TourismWorkflow
{
    public static bool IsTourismJobRole(TenantJobRole role) =>
        role is TenantJobRole.TourismReservationsAgent
            or TenantJobRole.TourismSalesManager
            or TenantJobRole.TourismProductDesigner
            or TenantJobRole.TourismProcurementOfficer
            or TenantJobRole.TourismOperationsCoordinator
            or TenantJobRole.TourismGuideDriver
            or TenantJobRole.TourismCustomerService
            or TenantJobRole.TourismFleetManager
            or TenantJobRole.TourismExternalPartner;

    public static bool ContainsTourismJobRole(IEnumerable<string> roleKeys) =>
        roleKeys.Any(roleKey => Enum.TryParse<TenantJobRole>(roleKey, false, out var role)
            && Enum.IsDefined(role)
            && IsTourismJobRole(role));

    public static bool CanTransitionBooking(string current, string next) =>
        (current, next) switch
        {
            ("Pending", "Confirmed" or "Cancelled") => true,
            ("Confirmed", "FullyPaid" or "Amended" or "CancellationRequested" or "Cancelled" or "Completed" or "NoShow") => true,
            ("FullyPaid", "Amended" or "CancellationRequested" or "Cancelled" or "Completed" or "NoShow") => true,
            ("Amended", "Confirmed" or "FullyPaid" or "CancellationRequested" or "Cancelled" or "Completed" or "NoShow") => true,
            ("CancellationRequested", "Cancelled" or "Confirmed") => true,
            _ => false
        };

    public static bool CanTransitionDeparture(string current, string next) =>
        (current, next) switch
        {
            ("Draft", "Open" or "Cancelled") => true,
            ("Open", "Confirmed" or "Cancelled") => true,
            ("Confirmed", "InOperation" or "Cancelled") => true,
            ("InOperation", "Completed") => true,
            ("Completed", "Closed") => true,
            _ => false
        };

    public static bool CanConfirmDeparture(
        string currentStatus,
        bool hasGuide,
        bool hasDriver,
        bool hasVehicle,
        bool supplierLinesConfirmed,
        bool minimumTravelerCountMet) =>
        CanTransitionDeparture(currentStatus, "Confirmed")
        && hasGuide
        && hasDriver
        && hasVehicle
        && supplierLinesConfirmed
        && minimumTravelerCountMet;

    public static bool CanConfirmSupplierLines(IEnumerable<string> statuses) =>
        statuses.All(status => status is "Confirmed" or "Released");

    public static decimal CalculateCancellationRefund(
        decimal amountPaid,
        int daysBeforeDeparture,
        IReadOnlyCollection<TourismCancellationTier> tiers)
    {
        if (amountPaid < 0 || daysBeforeDeparture < 0)
            throw new ArgumentOutOfRangeException(nameof(amountPaid));
        var tier = tiers
            .Where(item => item.MinimumDaysBeforeDeparture <= daysBeforeDeparture)
            .OrderByDescending(item => item.MinimumDaysBeforeDeparture)
            .FirstOrDefault()
            ?? throw new InvalidOperationException("No cancellation tier covers this departure date.");
        if (tier.RefundPercentage is < 0 or > 100)
            throw new InvalidOperationException("Cancellation tier refund percentage is invalid.");
        return decimal.Round(
            amountPaid * tier.RefundPercentage / 100m, 2, MidpointRounding.AwayFromZero);
    }

    public static decimal CalculateDeposit(decimal totalAmount, decimal depositPercentage)
    {
        if (totalAmount < 0)
            throw new ArgumentOutOfRangeException(nameof(totalAmount), "Total amount cannot be negative.");
        if (depositPercentage is < 0 or > 100)
            throw new ArgumentOutOfRangeException(nameof(depositPercentage), "Deposit percentage must be from 0 to 100.");
        return decimal.Round(totalAmount * depositPercentage / 100m, 2, MidpointRounding.AwayFromZero);
    }
}
