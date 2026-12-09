# Fleet management discovery and implementation plan

## Discovery findings

The existing application already provides several integration points that Fleet
should extend rather than duplicate:

- Tenant and venue foundations: `Tenant`, `Venue`, `StaffMember`,
  `ITenantContext`, tenant-aware EF Core persistence, and PostgreSQL tenant RLS.
- Purchasing: `Supplier`, purchase orders and lines, procurement requisitions,
  maker-checker approval requests/decisions, goods receipts, AP invoices, and
  supplier payment runs.
- Operations: `Reservation`, `HotelReservation`, hotel folios, operational
  shifts, inventory balances/stock movements, and file uploads.
- Finance: chart of accounts, accounting periods, journal entries/lines,
  posting rules and requests, idempotency fields, source-to-journal links, and
  journal reversal support.
- People and communications: staff employment/payroll, in-app notifications,
  and audit logging.
- Existing delivery is customer-order fulfillment (`Delivery` and rider
  workflows), not vehicle, trip, guest transfer, or supplier-pickup fleet
  management. It can remain independent while Fleet trips optionally reference
  procurement and PMS sources.

The Tourism module has `TourismVehicle` and resource assignments for tour
operations, but no general hospitality fleet register, driver licensing model,
or vehicle lifecycle shared across shuttle, delivery, staff transport, and
maintenance use cases. No fixed-asset register or depreciation schedule was
found. A vehicle-to-fixed-asset association therefore remains nullable until a
fixed-asset module exists; Fleet must not claim to perform depreciation or
disposal accounting without that subledger. No reusable cost-centre entity was
found, though procurement stores cost-centre codes. Existing chart-of-account
and journal infrastructure is available for supported cost postings, but must
be called through its posting service.

At discovery, the highest migration file present was 184. Fleet was added as
185 without editing an earlier migration. Migrations 186-188 appeared in the
worktree during implementation and are also uncommitted, as are numerous
source, UI, documentation, and build-output files. Those changes are outside
this task's authored changes and must be preserved; do not reuse their version
numbers for additional Fleet work.

## Proposed model

Use tenant-scoped Fleet aggregates with an optional venue and cost-centre
assignment. Vehicles own current status and odometer/hour readings; immutable
reading history records normal updates and approved corrections. Drivers may
link to a tenant `StaffMember` or represent an external contractor. Compliance
documents reference an optional uploaded file and carry effective/expiry dates.
Assignments and reservations use time ranges and database-enforced overlap
protection for the same vehicle or driver. Trips link the assigned vehicle and
driver and may reference a hotel reservation, purchase order/receipt, or shift.
Fuel, maintenance/work-order lines, defects, incidents, and other vehicle costs
are separate source records so reporting and accounting retain traceability.
Fleet actions that require maker-checker approval should use the existing
approval workflow where its source/action model fits, and must never bypass the
finance posting and period-control services.

## Delivery plan and boundaries

1. Establish the Fleet schema and domain registrations on migration 185:
   vehicle/driver registers, tenant and venue constraints, readings, documents,
   reservations, assignments, trips, fuel, and maintenance/incident records.
2. Add service and API flows with explicit tenant/reference validation,
   idempotency, append-only audit events, compliance-aware dispatch, booking
   conflict prevention, and monotonic odometer rules.
3. Add a mobile-friendly Fleet UI and route/permission integration without
   changing the existing last-mile delivery workflow.
4. Integrate supplier procurement, inventory parts, guest-folio charging,
   payroll data handoff, approvals, notifications, and finance posting only
   through the existing module services and supported source-link model.
5. Add focused PostgreSQL-backed service/tenant-isolation/idempotency tests,
   then run the solution build and test suite.

Accounting decisions must be explicit per supported workflow: leased/rented
vehicle accounting follows tenant policy; depreciation and disposal remain
blocked until fixed-asset accounting exists; driver deductions remain in the
approved payroll flow. Automation may prepare evidence-backed proposals only.
This plan does not treat an unimplemented integration as completed.

## Current implementation checkpoint

Migration 185 adds tenant-isolated tables for vehicles, drivers, compliance
documents, reservations, trips, odometer history, fuel transactions,
maintenance schedules/work orders/lines, defects, incidents, and append-only
Fleet audit events. It enforces tenant-matched references, reservation overlap
exclusion constraints, monotonic vehicle readings, and immutable audit/reading
history. The API currently exposes vehicle/driver listing and creation,
compliance document creation, reservation and trip planning, and trip dispatch
and completion. Driver licence numbers are stored using ASP.NET Core Data
Protection ciphertext. Manager, fleet-manager, venue-coordinator, and auditor
permissions are wired for those endpoints.

This checkpoint does not yet include Fleet UI screens, fuel entry/import or
anomaly review, defect/work-order/incident APIs, approval workflows,
accounting/fixed-asset postings, folio charging, procurement/AP execution,
payroll handoff, reports, automation proposals, or the end-to-end/tenant
isolation test matrix. Paid guest transfer trips are explicitly rejected until
the PMS folio charge flow is integrated; they must currently be complimentary.
