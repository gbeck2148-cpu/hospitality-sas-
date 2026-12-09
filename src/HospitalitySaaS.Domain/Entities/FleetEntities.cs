using System.Text.Json.Serialization;

namespace HospitalitySaaS.Domain.Entities;

[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetVehicleType { Shuttle, Van, Car, Truck, Motorbike, Other }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetFuelType { Petrol, Diesel, Electric, Hybrid, Other }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetOwnershipType { Owned, Leased, Rented, ThirdParty }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetVehicleStatus { Active, InMaintenance, OutOfService, Disposed }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetDriverStatus { Active, Suspended, Inactive }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetDocumentType { Insurance, Registration, Inspection, Permit, DriverLicence, Medical, Training, Other }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetReservationStatus { Reserved, Cancelled, Completed }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetTripPurpose { GuestTransfer, Delivery, SupplierPickup, StaffTransport, Maintenance, Other }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetTripStatus { Planned, Dispatched, Completed, Cancelled }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetWorkOrderType { Preventive, Corrective, Inspection, AccidentRepair, Tyre, Service }
[JsonConverter(typeof(JsonStringEnumConverter))]
public enum FleetWorkOrderStatus { Draft, Submitted, Approved, InProgress, Completed, Cancelled }

public class FleetVehicle : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? HomeVenueId { get; set; }
    public string Registration { get; set; } = string.Empty;
    public string? Vin { get; set; }
    public string Make { get; set; } = string.Empty;
    public string Model { get; set; } = string.Empty;
    public short? ModelYear { get; set; }
    public FleetVehicleType Type { get; set; }
    public FleetFuelType FuelType { get; set; }
    public FleetOwnershipType Ownership { get; set; }
    public FleetVehicleStatus Status { get; set; } = FleetVehicleStatus.Active;
    public short? SeatingCapacity { get; set; }
    public decimal? LoadCapacityKg { get; set; }
    public decimal OdometerKm { get; set; }
    public decimal EngineHours { get; set; }
    public decimal? TankCapacityLitres { get; set; }
    public decimal? AcquisitionCost { get; set; }
    public DateOnly? AcquiredOn { get; set; }
    public Guid? FixedAssetId { get; set; }
    public string? TelematicsDeviceId { get; set; }
    public string? CostCentreCode { get; set; }
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public class FleetDriver : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? StaffMemberId { get; set; }
    public string? ExternalName { get; set; }
    public string? ExternalContractorReference { get; set; }
    public string LicenceClass { get; set; } = string.Empty;
    public string LicenceNumberCiphertext { get; set; } = string.Empty;
    public DateOnly LicenceExpiresOn { get; set; }
    public string EndorsementsJson { get; set; } = "[]";
    public string VehicleQualificationsJson { get; set; } = "[]";
    public FleetDriverStatus Status { get; set; } = FleetDriverStatus.Active;
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetComplianceDocument : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VehicleId { get; set; }
    public Guid? DriverId { get; set; }
    public FleetDocumentType Type { get; set; }
    public string Issuer { get; set; } = string.Empty;
    public string DocumentNumber { get; set; } = string.Empty;
    public DateOnly EffectiveOn { get; set; }
    public DateOnly ExpiresOn { get; set; }
    public Guid? FileUploadId { get; set; }
    public string RenewalStatus { get; set; } = "Current";
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetVehicleReservation : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid? DriverId { get; set; }
    public Guid? VenueId { get; set; }
    public string Department { get; set; } = string.Empty;
    public string Purpose { get; set; } = string.Empty;
    public DateTimeOffset StartsAt { get; set; }
    public DateTimeOffset EndsAt { get; set; }
    public FleetReservationStatus Status { get; set; } = FleetReservationStatus.Reserved;
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public Guid CreatedByUserId { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetTrip : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid? VenueId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid DriverId { get; set; }
    public Guid? ReservationId { get; set; }
    public FleetTripPurpose Purpose { get; set; }
    public string Origin { get; set; } = string.Empty;
    public string Destination { get; set; } = string.Empty;
    public DateTimeOffset PlannedStartAt { get; set; }
    public DateTimeOffset? PlannedEndAt { get; set; }
    public DateTimeOffset? ActualStartAt { get; set; }
    public DateTimeOffset? ActualEndAt { get; set; }
    public decimal StartOdometerKm { get; set; }
    public decimal? EndOdometerKm { get; set; }
    public decimal? PassengerCount { get; set; }
    public decimal? LoadKg { get; set; }
    public Guid? HotelReservationId { get; set; }
    public Guid? PurchaseOrderId { get; set; }
    public Guid? GoodsReceiptId { get; set; }
    public Guid? ShiftAssignmentId { get; set; }
    public bool IsComplimentary { get; set; }
    public Guid? FolioChargeId { get; set; }
    public FleetTripStatus Status { get; set; } = FleetTripStatus.Planned;
    public Guid IdempotencyKey { get; set; }
    public string RequestHash { get; set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetOdometerReading : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid? TripId { get; set; }
    public decimal OdometerKm { get; set; }
    public decimal EngineHours { get; set; }
    public string Source { get; set; } = string.Empty;
    public Guid? IdempotencyKey { get; set; }
    public Guid RecordedByUserId { get; set; }
    public DateTimeOffset RecordedAt { get; set; }
    public bool IsCorrection { get; set; }
    public Guid? ApprovalRequestId { get; set; }
    public string? CorrectionReason { get; set; }
}

public class FleetFuelTransaction : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid? DriverId { get; set; }
    public Guid? TripId { get; set; }
    public DateTimeOffset PurchasedAt { get; set; }
    public string Station { get; set; } = string.Empty;
    public string? CardReference { get; set; }
    public decimal Litres { get; set; }
    public decimal UnitPrice { get; set; }
    public decimal TotalCost { get; set; }
    public decimal OdometerKm { get; set; }
    public string CurrencyCode { get; set; } = string.Empty;
    public string AnomalyFlagsJson { get; set; } = "[]";
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetWorkOrder : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid? SupplierId { get; set; }
    public FleetWorkOrderType Type { get; set; }
    public FleetWorkOrderStatus Status { get; set; } = FleetWorkOrderStatus.Draft;
    public string Description { get; set; } = string.Empty;
    public DateTimeOffset? DowntimeStartedAt { get; set; }
    public DateTimeOffset? DowntimeEndedAt { get; set; }
    public decimal PartsCost { get; set; }
    public decimal LabourCost { get; set; }
    public Guid? PurchaseOrderId { get; set; }
    public Guid? ApprovalRequestId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetMaintenanceSchedule : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public string Name { get; set; } = string.Empty;
    public int? IntervalDays { get; set; }
    public decimal? IntervalKm { get; set; }
    public decimal? IntervalEngineHours { get; set; }
    public DateOnly? NextDueOn { get; set; }
    public decimal? NextDueOdometerKm { get; set; }
    public decimal? NextDueEngineHours { get; set; }
    public bool IsActive { get; set; } = true;
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetWorkOrderLine : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid WorkOrderId { get; set; }
    public Guid? InventoryItemId { get; set; }
    public string LineType { get; set; } = "Part";
    public string Description { get; set; } = string.Empty;
    public decimal Quantity { get; set; }
    public decimal UnitCost { get; set; }
    public decimal LineTotal { get; set; }
}

public class FleetDefectReport : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid DriverId { get; set; }
    public Guid? TripId { get; set; }
    public string Severity { get; set; } = "Normal";
    public string Description { get; set; } = string.Empty;
    public Guid? WorkOrderId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset ReportedAt { get; set; }
}

public class FleetIncident : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid? DriverId { get; set; }
    public Guid? TripId { get; set; }
    public string Type { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public decimal Cost { get; set; }
    public string RecoveryPolicy { get; set; } = "NoRecovery";
    public string Status { get; set; } = "Open";
    public Guid? ApprovalRequestId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public DateTimeOffset OccurredAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

public class FleetAuditEvent : IMustHaveTenant
{
    public Guid Id { get; set; }
    public Guid TenantId { get; set; }
    public Guid ActorUserId { get; set; }
    public string EntityType { get; set; } = string.Empty;
    public Guid EntityId { get; set; }
    public string Action { get; set; } = string.Empty;
    public string? BeforeValues { get; set; }
    public string? AfterValues { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}
