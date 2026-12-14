# API surface and code/module reference

## API conventions

- HTTP routes are versioned under `/api/v1`; controllers are in [`src/HospitalitySaaS.Api/Controllers/`](../src/HospitalitySaaS.Api/Controllers/).
- Authenticated requests use a bearer token. Tenant APIs additionally need the tenant resolved from the host or the local tenant lookup header. Platform-admin APIs use a separate token and `PlatformAdminAccess` policy.
- Most tenant routes use `AppDbContext`, tenant query filters, and PostgreSQL RLS. Public storefront/meal routes are explicitly anonymous and return narrower projections.
- API DTOs are generally declared near their controller. Core business rules belong in Application services, not UI components.
- Errors typically use HTTP 400 for invalid input, 401/403 for auth/authorization, 404 for absent resources, and 409 for conflicting business-state transitions; individual controllers may differ.
- Swagger is wired through Swashbuckle; inspect `Program.cs` for the environment in which it is enabled.

## Route catalogue

This is a route-family index, not an exhaustive action-by-action OpenAPI dump. The controller route attributes and action methods remain authoritative.

| Capability | Route family | Controller(s) |
|---|---|---|
| Tenant sign-in, user accounts, password/session management | `/api/v1/auth`, `/api/v1/auth/mfa`, `/api/v1/auth/oauth` | `AuthController`, `MfaController`, `OAuthController` |
| Platform sign-in and tenant administration | `/api/v1/platform-admin/auth`, `/api/v1/platform-admin/admins`, `/api/v1/platform-admin/tenants`, `/api/v1/platform-admin/audit-log` | `PlatformAdminAuthController`, `PlatformAdminAdminsController`, `PlatformAdminTenantsController` |
| Platform plans, subscription billing and payment configuration | `/api/v1/platform-admin/subscriptions`, `/api/v1/platform-admin/payment-accounts`, `/api/v1/platform-admin/tenants/{tenantId}/payment-gateways`, `/api/v1/platform-admin/tenants/{tenantId}/integrations` | `PlatformAdminSubscriptionsController`, `PlatformAdminPaymentAccountsController`, `PlatformAdminPaymentGatewaysController`, `PlatformAdminIntegrationsController` |
| Tenant subscription and payment setup | `/api/v1/subscription`, `/api/v1/payment-accounts` | `TenantSubscriptionController`, `TenantPaymentAccountsController` |
| Venue, catalog, orders, tables, reservations and waitlist | `/api/v1/venues`, `/api/v1/menu-items`, `/api/v1/menu-categories`, `/api/v1/orders`, `/api/v1/dining-tables*`, `/api/v1/reservations`, `/api/v1/waitlist` | `VenuesController`, `MenuItemsController`, `MenuCategoriesController`, `OrdersController`, `DiningTablesController`, `DiningSectionsController`, `ReservationsController`, `WaitlistController` |
| Kitchen, delivery, splits, gift cards, promotions and loyalty | `/api/v1/kitchen`, `/api/v1/deliveries`, `/api/v1/riders`, `/api/v1/orders/{id}/splits`, `/api/v1/gift-cards`, `/api/v1/promotions`, `/api/v1/loyalty` | `KitchenController`, `DeliveriesController`, `DeliveryRidersController`, `OrderSplitsController`, `GiftCardsController`, `PromotionsController`, `LoyaltyController` |
| Inventory and procurement | `/api/v1/inventory-items`, `/api/v1/inventory-categories`, `/api/v1/inventory-counts`, `/api/v1/inventory-cost-control`, `/api/v1/suppliers` | `InventoryController`, `InventoryCategoriesController`, `InventoryCountsController`, `InventoryCostControlController`, `SuppliersController` |
| Finance and payments | `/api/v1/finance`, `/api/v1/finance/planning`, `/api/v1/payments`, `/api/v1/tax-rates` | `FinanceController`, `FinancePlanningController`, `PaymentsController`, `TaxRatesController`; `/api/v1/finance/audit-*` supports audit plans, findings, evidence references, management responses, and independent sign-off for the tenant Auditor role |
| Hotel PMS | `/api/v1/hotel` | `HotelPmsController` |
| Tourism ERP | `/api/v1/tourism`, `/api/v1/tourism-partner`, `/api/v1/staff-members/tourism-certifications` | `TourismController`, `TourismPartnerController`, `StaffMembersController`; traveler/guide and partner workflows use record scoping |
| Fleet management | `/api/v1/fleet` | `FleetController`; tenant-scoped fleet inventory, compliance, reservations and trips |
| Fleet management | `/api/v1/fleet` | `FleetController` |
| Payroll | `/api/v1/payroll` | `PayrollController` |
| Staff, scheduling, shifts and time | `/api/v1/staff-members`, `/api/v1/operational-shifts`, `/api/v1/shift-assignments`, `/api/v1/shift-swaps`, `/api/v1/time-clock`, `/api/v1/time-off`, `/api/v1/user-access/role-permissions` | `StaffMembersController`, `OperationalShiftsController`, `ShiftAssignmentsController`, `ShiftSwapsController`, `TimeClockController`, `TimeOffController`, `TenantJobRolePermissionsController` |
| Reports and audit | `/api/v1/reports`, `/api/v1/audit-logs` | `ReportingController`, `AuditLogsController` |
| Tenant communications, notifications and API access | `/api/v1/customer-communications`, `/api/v1/notification-templates`, `/api/v1/notifications`, `/api/v1/api-keys`, `/api/v1/webhooks` | `CustomerCommunicationsController`, `NotificationTemplatesController`, `NotificationsController`, `ApiKeysController`, `WebhookSubscriptionsController` |
| Corporate meal booking and entity admin portals | `/api/v1/meal-booking/*`, `/api/v1/meal-portal`, `/api/v1/meal-portal/admin/*` | `MealBookingControllers`, `ContractMealPlansController`, `ContractInvoicesController`, `MealPortalController` |
| Customer storefront and account | `/api/v1/storefront`, `/api/v1/storefront/auth`, `/api/v1/storefront/orders`, `/api/v1/storefront/reservations`, `/api/v1/storefront/hotel-reservations`, `/api/v1/storefront/team`, `/api/v1/storefront/registrations`, `/api/v1/storefront/account` | `StorefrontController`, `StorefrontOrdersController`, `StorefrontReservationsController`, `StorefrontHotelReservationsController`, `StorefrontTeamController`, `StorefrontTeamOrdersController`, `StorefrontRegistrationFilesController`, `StorefrontRecoveryController`, `StorefrontAdminController`, `StorefrontSettingsController`, `StorefrontChannelsController` |
| Storefront channel webhooks | `/api/v1/webhooks/storefront-channels`, `/api/v1/webhooks/uber-eats/oauth/callback`, `/api/v1/webhooks/uber-eats/orders` | `StorefrontChannelWebhooksController`, `UberEatsOAuthController`, `UberEatsWebhooksController` |
| Files and customer directory | `/api/v1/files`, `/api/v1/customers` | `FilesController`, `CustomersController` |

### Example key actions

| Workflow | Example route/action | Source |
|---|---|---|
| Add the standard tenant-wide chart of accounts without replacing existing account definitions | Owner/Manager `POST /api/v1/finance/accounts/standard-template`; adds missing codes from the 1000–6000 asset, liability, equity, revenue, COGS, and operating-expense groups | [`FinanceController`](../src/HospitalitySaaS.Api/Controllers/FinanceController.cs), [`StandardChartOfAccounts`](../src/HospitalitySaaS.Application/Finance/StandardChartOfAccounts.cs) |
| Login and rotating refresh | `POST /api/v1/auth/login`, `POST /api/v1/auth/refresh` | [`AuthController`](../src/HospitalitySaaS.Api/Controllers/AuthController.cs) |
| Read tenant daily sales trend and fulfillment mix | Owner/Manager `GET /api/v1/reports/sales-trend?venueId={id}&from=YYYY-MM-DD&to=YYYY-MM-DD` (maximum 366 days); completed, non-refunded orders only, bucketed by UTC date | [`ReportingController`](../src/HospitalitySaaS.Api/Controllers/ReportingController.cs), [`ReportingService`](../src/HospitalitySaaS.Application/Reporting/ReportingService.cs) |
| Create, cancel, or complete a tenant-scoped Fleet reservation | `POST /api/v1/fleet/reservations`, `POST /api/v1/fleet/reservations/{reservationId}/cancel`, `POST /api/v1/fleet/reservations/{reservationId}/complete` | [`FleetController`](../src/HospitalitySaaS.Api/Controllers/FleetController.cs), [`FleetManagementService`](../src/HospitalitySaaS.Application/Fleet/FleetManagementService.cs) |
| Place/list/read order, update status | `POST/GET /api/v1/orders` | [`OrdersController`](../src/HospitalitySaaS.Api/Controllers/OrdersController.cs) |
| Create tourism quotes, convert accepted quotes to capacity-reserved bookings, and capture travelers | `POST /api/v1/tourism/quotes`, `POST /api/v1/tourism/quotes/{quoteId}/convert-to-booking`, `GET/POST /api/v1/tourism/bookings/{bookingId}/travelers` | [`TourismController`](../src/HospitalitySaaS.Api/Controllers/TourismController.cs) |
| Work kitchen tickets and inspect daily production | `GET /api/v1/kitchen/tickets?venueId={id}&activeOnly=true`, `POST /api/v1/kitchen/tickets/{id}/status` | [`KitchenController`](../src/HospitalitySaaS.Api/Controllers/KitchenController.cs) |
| Initiate payment and receive provider callback | `POST /api/v1/payments/orders/{orderId}/initiate`, `POST /api/v1/payments/webhook` | [`PaymentsController`](../src/HospitalitySaaS.Api/Controllers/PaymentsController.cs) |
| Provision tenant | `POST /api/v1/platform-admin/tenants/onboard` | [`PlatformAdminTenantsController`](../src/HospitalitySaaS.Api/Controllers/PlatformAdminTenantsController.cs) |
| Read platform portfolio and subscription analytics | Platform-admin-only `GET /api/v1/platform-admin/tenants/analytics?from=YYYY-MM-DD&to=YYYY-MM-DD` (maximum 366 days); paid subscription invoices are grouped by currency, with no tenant order revenue | [`PlatformAdminTenantsController`](../src/HospitalitySaaS.Api/Controllers/PlatformAdminTenantsController.cs), [`PlatformAdminAnalyticsService`](../src/HospitalitySaaS.Application/PlatformAdmin/PlatformAdminAnalyticsService.cs) |
| Validate meal-portal access link and place meal order | `GET /api/v1/meal-portal/validate`, `POST /api/v1/meal-portal/order` | [`MealPortalController`](../src/HospitalitySaaS.Api/Controllers/MealPortalController.cs) |
| Issue/revoke an entity admin dashboard link and authenticate the admin | `POST/GET/DELETE /api/v1/meal-booking/entities/{id}/admin-access-links`, `GET /api/v1/meal-portal/admin/validate`, `POST /api/v1/meal-portal/admin/request-code`, `POST /api/v1/meal-portal/admin/verify-code`, `GET /api/v1/meal-portal/admin/dashboard` | [`MealBookingControllers`](../src/HospitalitySaaS.Api/Controllers/MealBookingControllers.cs), [`MealPortalController`](../src/HospitalitySaaS.Api/Controllers/MealPortalController.cs) |
| Browse storefront tenant/menu | `GET /api/v1/storefront/tenant` and browse actions | [`StorefrontController`](../src/HospitalitySaaS.Api/Controllers/StorefrontController.cs) |
| Check available tables and request/list/cancel a customer reservation | `GET /api/v1/storefront/reservations/availability/tables`, `POST/GET /api/v1/storefront/reservations`, `POST /api/v1/storefront/reservations/{id}/cancel` | [`StorefrontReservationsController`](../src/HospitalitySaaS.Api/Controllers/StorefrontReservationsController.cs) |
| Check physical room availability and request/list hotel reservations | `GET /api/v1/storefront/hotel-reservations/availability`, `POST/GET /api/v1/storefront/hotel-reservations` | [`StorefrontHotelReservationsController`](../src/HospitalitySaaS.Api/Controllers/StorefrontHotelReservationsController.cs) |
| Discover subscription-enabled storefront categories and browse/book tours | `GET /api/v1/storefront/services`, public `GET /api/v1/storefront/tours`, and Customer-authenticated `GET/POST /api/v1/storefront/tours/bookings`; deposits use the tenant's active collection gateway configuration | [`StorefrontServicesController`](../src/HospitalitySaaS.Api/Controllers/StorefrontServicesController.cs), [`StorefrontTourismController`](../src/HospitalitySaaS.Api/Controllers/StorefrontTourismController.cs) |
| Track customer order and delivery status | `GET /api/v1/storefront/orders` | [`StorefrontOrdersController`](../src/HospitalitySaaS.Api/Controllers/StorefrontOrdersController.cs) |
| Connect an Uber Eats store and process native order notifications | Authenticated `POST /api/v1/storefront/channels/uber-eats/oauth`, store selection/activation actions, anonymous `GET /api/v1/webhooks/uber-eats/oauth/callback`, and signed `POST /api/v1/webhooks/uber-eats/orders` | [`UberEatsOAuthController`](../src/HospitalitySaaS.Api/Controllers/UberEatsOAuthController.cs), [`UberEatsWebhooksController`](../src/HospitalitySaaS.Api/Controllers/UberEatsWebhooksController.cs) |

Uber Eats Marketplace access requires Uber approval and the `eats.pos_provisioning` merchant OAuth scope. Configure the shared OAuth client ID and secret, HTTPS callback URI, and HTTPS frontend URL in **Platform Admin → Integrations → Shared storefront endpoints**. Each tenant Owner authorizes their own Uber merchant account and selects the store assigned to a venue. The developer-dashboard redirect URI must exactly match `/api/v1/webhooks/uber-eats/oauth/callback`. Configure the app webhook URL as `/api/v1/webhooks/uber-eats/orders`. API and authorization base URLs default to production endpoints; dashboard settings can override them for sandbox testing. The merchant OAuth token is protected at rest for the short-lived store-selection session and removed after activation; API calls use the shared app client credentials. Webhooks are verified against the raw request body with HMAC-SHA256 and the shared app client secret. Signed order notifications are durably queued before acknowledging; a worker retrieves order details and accepts only after a successful local import. Apply `201_storefront_channel_oauth_sessions.sql`, `203_platform_storefront_provider_settings.sql`, and `204_storefront_channel_provider_credentials.sql` before deployment. An approved Uber test account and credentials are required to validate live provisioning, catalog publishing, and order acceptance.

WhatsApp Business uses a shared Graph API version and tenant-specific phone number, access token, Business Account ID, catalog ID, webhook verify token, and Meta app secret. The webhook secrets are encrypted per tenant connection and checked against the connection ID in `/api/v1/webhooks/storefront-channels/{connectionId}/whatsapp`; POST events must include a valid Meta `X-Hub-Signature-256` header. Tenant Owners manage these values in **Settings → Storefront Channels**. Jumia Eats and Bolt Food API endpoints and request paths are shared platform settings in **Platform Admin → Integrations → Shared storefront endpoints**; tenant Owners manage their own Jumia client/refresh credentials and merchant brand/category/client codes, and their Bolt Integrator ID, Stores Region ID, and signing token, in Storefront Channels. Tenant channel credentials can be saved before shared endpoint setup is complete, but outbound syncing requires the shared endpoint settings to be ready.

Storefront table reservation actions require a `Customer` bearer token and the `tables_reservations` entitlement. `GET /api/v1/storefront/reservations/availability/tables` accepts `venueId`, `partySize`, and `reservationTime`; it returns available active physical tables that fit the party and have no overlapping two-hour reservation. Passing a `diningTableId` when creating a reservation holds that table for the same two-hour window; without it, the venue assigns seating later. Ownership is derived from the authenticated account, and list/cancel queries are scoped to that account and tenant.

Fleet reservation cancellation and completion require an authenticated Fleet manager, venue transport coordinator, Tourism fleet manager, or tenant Manager. The actor is taken from the bearer token; the request has no body. `POST /api/v1/fleet/reservations/{reservationId}/cancel` or `/complete` returns `200 { "id": "<reservationId>" }` after transitioning a reserved booking to `Cancelled` or `Completed`. Replaying the same transition returns the same success without another audit event. Opposite terminal transitions and reservations with an active dispatched trip are rejected. Missing or cross-tenant IDs return a conflict response without revealing whether another tenant owns the reservation. The successful state change and `FleetAuditEvent` are written in one transaction, or participate in an existing transaction, and release the vehicle and driver from the reservation overlap constraints.

Storefront hotel reservation actions require a `Customer` bearer token and the `hotel_pms` entitlement. Availability returns physical rooms only (not configured overbooking slots), and room reservations are attributed to a tenant-scoped hotel guest profile linked to the customer account. Storefront menu reads continue to use the active-and-available menu projection; customer pickup orders use the existing storefront order and tenant collection flow. Apply migration `126_storefront_hotel_guest_accounts.sql` after earlier migrations before deploying hotel booking.

Tour listings include only published packages with future, open departures and remaining capacity. Tour bookings require an active, approved customer account; the selected departure's capacity is held during the tenant-configured deposit collection window. Apply migration `205_storefront_tourism_checkout.sql` after the earlier tourism and booking-payment migrations before deploying storefront tour checkout.

Hotel reservation rate snapshots hold the quoted stay estimate separately from the guest folio's actual balance. A folio starts at zero and changes as charges, payments, deposits, and adjustments are posted; checkout closes an open folio only after its balance is settled and any required deposit is applied or refunded.

Regular storefront customers can create a lightweight Individual account during checkout with `POST /api/v1/storefront/auth/register/checkout`; successful registration signs them in so they can place orders and submit product ratings. Marketing email consent is optional, while Terms and Privacy acceptance is required. Card and mobile-money details continue through the existing payment-provider flow. The `/auth/register/individual` and `/auth/register/team` paths remain for dedicated-service Individual and institution/group applications, including their review process.

Customer order summaries include `deliveryStatus` when a delivery record exists (`Pending`, `Assigned`, `InTransit`, `Delivered`, or `Failed`); the storefront refreshes active orders every 10 seconds.

For live GPS tracking, the assigned rider's browser requests location permission while a delivery is `InTransit` and posts the latest point every 15 seconds to `POST /api/v1/riders/deliveries/{deliveryId}/location` with `{ "tenantId": "...", "latitude": 0, "longitude": 0 }`. The API accepts only the authenticated, tenant-approved rider assigned to that in-transit delivery and throttles updates to at most one every 10 seconds. Only the latest point and its timestamp are stored; the point is cleared when the delivery is delivered, failed, or reset. Tenant delivery list/detail responses include the current point only while in transit. `GET /api/v1/storefront/orders` includes it only for orders owned by the authenticated customer. The rider and tenant delivery screens link to OpenStreetMap driving directions when both live and destination coordinates are present. Storefront checkout can explicitly use the customer's current location as the drop-off pin; customers should select this only when at the delivery address. OpenStreetMap tiles are loaded directly by the browser. Apply migration `125_live_delivery_locations.sql` after the pending earlier migrations before deploying this feature.

Kitchen tickets are created atomically when an order is confirmed and are divided by assigned kitchen station. `GET /api/v1/kitchen/tickets` returns all station tickets by default; pass `stationId` to filter to one station or `unroutedOnly=true` for menu items without a station. `activeOnly=true` excludes bumped and voided tickets. Pass `date=YYYY-MM-DD` for a UTC-day production view; ticket lines include their order-time recipe snapshot and current inventory quantity/cost information.

Kitchen staff can progress a ticket with a string enum payload such as `{"newStatus":"InProgress"}`, then `Ready`, then `Bumped`. The first ticket started advances its order from `Confirmed` to `Preparing`; once all station tickets are `Ready` or `Bumped`, the order advances to `Ready`. Delivery orders create a pending delivery record at that transition. Ingredient stock is decremented when an order is placed and restored on eligible cancellation; kitchen status changes do not decrement stock a second time. The UI's daily production plan aggregates queued, preparing, ready, and handed-off dish counts and recipe-based ingredient demand. Estimated cost uses current inventory unit costs.

Kitchen roles can also save a per-dish production entry (`PUT /api/v1/kitchen/production`) with planned, cooked, ready, served, and leftover quantities, a due time, and notes. Ready + served + leftover cannot exceed cooked. `POST /api/v1/kitchen/manual-tickets` creates extra prep work outside an order; its status endpoint uses the same `New -> InProgress -> Ready -> Bumped` progression, with a reason required for voids. These manual tickets do not change order status or consume recipe stock.

`GET/POST /api/v1/kitchen/team-messages` provides venue-wide or ticket/order/manual-ticket-linked handoff messages. The kitchen workspace polls for new messages every 10 seconds. Kitchen staff may record a negative `Wasted` movement or a signed `Adjusted` stock correction through `POST /api/v1/kitchen/inventory/{inventoryItemId}/adjust`; both require a reason and are written through the inventory stock-movement ledger. This kitchen endpoint requires the inventory entitlement, and its role grant does not provide access to the general inventory adjustment API.

Hospitality cost control lives under `/api/v1/inventory-cost-control`: configure `WeightedAverage` or `FIFO`; maintain item unit conversions; create effective-dated menu/prep recipe versions with sub-recipes and allergens; inspect recipe cost history; and request recipe recalculation. `GET locations` and `GET prep-items` support tenant-scoped workflow selection. `GET reports/valuation` groups book value by venue, store room, and category and compares it with the mapped inventory control account. `GET reports/cogs` reports opening stock + receipts - closing stock, POS theoretical COGS, waste, stocktake adjustments, and ledger variance by period/category. `GET reports/menu-margins` provides current recipe cost, contribution margin, food-cost percent, popularity, and menu-engineering class; `GET reports/price-movement` flags recent receipt-price changes. `GET lots/expiry` returns expiring lots and FEFO picks.

Waste documents use `POST waste`, `POST waste/{id}/submit`, and `POST waste/{id}/approve` or `/reject`; approval consumes stock by location/lot and posts the write-off to mapped inventory and COGS accounts. Transfers use `POST transfers`, then `/dispatch` and `/receive` for the request, in-transit, and received transitions. Idempotency keys may be supplied in the `Idempotency-Key` header for document creation and consequential transitions; retries with the same key and payload replay the original successful result. Applying a menu price uses `POST menu-items/{id}/price-impact/apply` and requires both inventory and menu-catalog entitlements. Stock counts can be scheduled and blind, recorded line-by-line, submitted for approval with `POST /api/v1/inventory-counts/{id}/submit`, then approved at `/approve`; blind-count responses omit system quantities. Purchase suggestions create a Draft requisition only; they never submit or approve it. POS orders continue to consume the order-time recipe snapshot and post COGS when the tenant has both inventory and COGS mappings configured.

## Finance planning and data readiness

Migration 194 adds period/venue-scoped readiness assessments, migration 198 adds versioned budgets and forecast snapshots, and migration 199 adds journal-line venue/department attribution plus payroll attribution snapshots. `FinanceDataReadinessService` checks period closure, ledger health, applicable subledger-to-control reconciliations, bank sign-off, inventory sign-off, and venue attribution. A check with no applicable activity is `NotApplicable`, not a pass. Warnings make an assessment provisional, and current source evidence is re-fingerprinted when readiness history is read so changed data is marked stale.

`/api/v1/finance/planning` exposes:

- `GET/POST budgets`, `PUT budgets/{budgetVersionId}/lines`, `POST budgets/{budgetVersionId}/import`, and `GET budgets/{budgetVersionId}/export` for CSV import/export and account/department budget lines. Imports validate the complete CSV shape and line scope and are transactional.
- `POST budgets/{budgetVersionId}/submit`, `POST budgets/{budgetVersionId}/decision`, and `POST budgets/{budgetVersionId}/lock` for draft, maker-checker approval, and locking. Budget creation can snapshot period readiness assessments and fingerprints for a baseline range. Provisional or stale periods require an authorized Owner acknowledgement with a reason; stale snapshots are surfaced on budget and variance reads.
- `GET budgets/{budgetVersionId}/variance` for posted-GL actuals, account-aware favorable/unfavorable variances, statement reconciliation status, period trust evidence, and journal/source references. Journal detail is available through the existing Finance journal API. Department actuals use journal-line attribution; historical entries and payroll rows without reliable department attribution remain explicitly unallocated rather than being inferred from current staff assignments.
- `GET/POST scenarios` to save and compare price, occupancy, wage, and supplier-cost assumptions against an approved or locked budget without changing its lines.
- `GET labor` for posted payroll expense and payroll hours compared with scheduled hours, labor cost as a percentage of posted revenue, cost per cover/occupied room-night, and any unallocated payroll expense. Payroll expense attribution is based on the venue/department snapshot captured on each payroll line.
- `GET/POST forecasts` for Revenue, Expense, Account, Occupancy, Covers, Purchasing, and CashFlow measures. Methods are MovingAverage, SeasonalTrend, and BookingPace. Forecast responses include readiness evidence, method/source definition, data window, confidence bounds, and persisted holdout backtest points with MAPE. Forecasts are flagged stale when saved readiness evidence no longer matches current assessments.
- `POST forecasts/{forecastId}/reforecast` to save a rolling forecast with actuals through the selected period and projections for the remainder.

The Finance page's Planning tab provides the corresponding budget, CSV, scenario, variance drill-down, labor, F&B, forecast, backtest, and reforecast workflows. F&B actual/theoretical cost reuses the inventory COGS report and exposes recent price-movement alerts; it does not yet provide a distinct recipe-level price-versus-usage variance decomposition. Forecast sources have explicit limits: covers use confirmed/seated/completed table reservations (walk-ins are excluded), occupancy uses assigned room-nights against the physical room inventory, purchasing uses posted receipt costs rather than payments, and cash flow extrapolates posted cash-classified GL movement without future timing assumptions. Historical data without allocation evidence is shown as unallocated.

## Layer/module map

### Backend layers

| Layer | Responsibility | Main source paths |
|---|---|---|
| API | HTTP contracts, auth policies, middleware order, hosted service registration, static SPA delivery | [`src/HospitalitySaaS.Api/`](../src/HospitalitySaaS.Api/) |
| Application | Orchestration, validation, business workflows, provider-independent contracts | [`src/HospitalitySaaS.Application/`](../src/HospitalitySaaS.Application/) |
| Domain | Entities, enums, tenant marker interface, state vocabulary | [`src/HospitalitySaaS.Domain/`](../src/HospitalitySaaS.Domain/) |
| Infrastructure | EF Core, RLS connection/session behavior, gateways, storage, notifications, outbox | [`src/HospitalitySaaS.Infrastructure/`](../src/HospitalitySaaS.Infrastructure/) |
| Database | Forward and optional down migrations, seed scripts, role/bootstrap and migration runner | [`db/`](../db/) |

### Application service areas

There are 77 Application C# source files across these business areas. The service names below are direct paths; public method signatures and validation rules should be read at the linked class before changing behavior.

| Area | Source files / responsibility |
|---|---|
| Authentication | [`AuthService`](../src/HospitalitySaaS.Application/Auth/AuthService.cs), `MfaService`, `OAuthLoginService` — staff credential, MFA and OAuth lifecycle |
| Finance | [`FinanceService`](../src/HospitalitySaaS.Application/Finance/FinanceService.cs), [`FinanceDataReadinessService`](../src/HospitalitySaaS.Application/Finance/FinanceDataReadinessService.cs), [`FinancePlanningService`](../src/HospitalitySaaS.Application/Finance/FinancePlanningService.cs), `FinanceSettlementService` — periods, journals, AR/AP, bank workflows, settlements, readiness assessments, budget lifecycle and posted-GL forecasting |
| Hotel PMS | [`Hotel/`](../src/HospitalitySaaS.Application/Hotel/) — `HotelPmsService`, `HotelFolioService`, `HotelFolioSettlementService`, `HotelNightAuditService`, `HotelGuestProfileService`, `HotelReservationGroupService`, `HotelPropertySetupService`, `HotelLedgerService`, `HotelPmsReportService` |
| Fleet management | [`FleetManagementService`](../src/HospitalitySaaS.Application/Fleet/FleetManagementService.cs) — tenant-scoped vehicle reservations, cancellations, and trip lifecycle |
| Inventory and ordering | [`Ordering/`](../src/HospitalitySaaS.Application/Ordering/) — `OrderService`, `OrderSplitService`, `TaxService`; plus [`InventoryService`](../src/HospitalitySaaS.Application/Inventory/InventoryService.cs), `KitchenTicketService` |
| Payment | [`Payments/`](../src/HospitalitySaaS.Application/Payments/) — `PaymentService`, `PaymentAccountingService`, `TenantPaymentAccountsService` |
| Payroll | [`Payroll/`](../src/HospitalitySaaS.Application/Payroll/) — `PayrollService`, `PayrollSalaryPaymentService` |
| Staff operations | [`Staff/`](../src/HospitalitySaaS.Application/Staff/) — `StaffManagementService`, `TimeClockService`, `TimeOffService`; [`Shifts/`](../src/HospitalitySaaS.Application/Shifts/) — assignment/swap services and transition policies |
| Meal booking | [`MealBooking/`](../src/HospitalitySaaS.Application/MealBooking/) — entities, plans, members, schedules, orders, invoices, access links and ledger |
| Customer storefront | [`Storefront/`](../src/HospitalitySaaS.Application/Storefront/) — accounts, orders, recovery, registration files, team invites/orders, settings |
| Customer communications | [`Customers/`](../src/HospitalitySaaS.Application/Customers/) — customer directory and campaign delivery |
| Platform admin | [`PlatformAdmin/`](../src/HospitalitySaaS.Application/PlatformAdmin/) — admin auth, tenant provisioning, plans, module billing and provider configuration |
| Other operations | `Delivery/`, `Reservations/`, `Suppliers/`, `Reporting/`, `Marketing/`, `GiftCards/`, `Loyalty/`, `Files/`, `Notifications/` under `src/HospitalitySaaS.Application/` |

### Frontend areas

- [`ui/`](../ui/) is the management SPA. Its page areas include finance, hotel/PMS, payroll, staff/time, inventory, catalog, POS/orders, platform administration, customer communications, storefront administration, and role-specific operational dashboards.
- [`storefront/`](../storefront/) is the public customer application for tenant-branded browsing, registration, account recovery, individual/team orders, and customer preferences.
- The API serves the compiled SPA files. The frontend is not an authorization boundary; the API repeats tenant, role, and entitlement checks.

## Core class model

The following diagram shows the main collaboration shape rather than every service/entity type. See the entity catalogue in [data model](data-model.md) for domain types and the Application directories above for implementation classes.

```mermaid
classDiagram
  class Controller {
    +bind request DTO
    +authorize request
    +map result to HTTP response
  }
  class ApplicationService {
    +validate business state
    +coordinate persistence and integrations
  }
  class AppDbContext {
    +tenant-scoped DbSets
    +query filters
    +outbox event helper
  }
  class TenantContext {
    +TenantId
    +Subdomain
    +ActorId
  }
  class IMustHaveTenant {
    <<interface>>
    +TenantId
  }
  class OrderService {
    +PlaceOrderAsync(request, ct)
    +UpdateStatusAsync(orderId, status, ct)
  }
  class PaymentService {
    +InitiatePaymentAsync(orderId, splitId, ct)
    +HandleWebhookAsync(gateway, payload, signature, ct)
  }
  class FinanceService {
    +PostJournalAsync(journalId, ct)
    +ReverseJournalAsync(journalId, key, date, reason, ct)
  }
  class Order {
    +Id
    +TenantId
    +VenueId
    +Status
    +PaymentStatus
    +Total
  }
  class Payment {
    +Id
    +TenantId
    +OrderId
    +Status
    +Amount
    +ProviderPaymentIntentId
  }
  class JournalEntry {
    +Id
    +TenantId
    +Status
    +IdempotencyKey
    +ReversalOfId
  }
  Controller --> ApplicationService
  ApplicationService --> AppDbContext
  AppDbContext --> TenantContext
  OrderService ..> Order
  PaymentService ..> Payment
  PaymentService ..> Order
  FinanceService ..> JournalEntry
  Order ..|> IMustHaveTenant
  Payment ..|> IMustHaveTenant
  JournalEntry ..|> IMustHaveTenant
```

## Security boundaries

- Tenant roles are `Owner`, `Manager`, `Staff`; the application also supports tenant job-role permissions and module-entitlement attributes.
- Platform admins use separate auth and the `PlatformAdminAccess` policy; a tenant Owner token is not a platform-admin token.
- Anonymous endpoints are limited to explicitly public flows (storefront browse/auth, meal portal, signed provider/webhook callbacks, health).
- Entity admin links are tenant-scoped, stored as hashes, expire after 90 days, and can be revoked by tenant Owners or Managers. Admin verification codes are sent only to the entity's registered email or phone; successful verification creates a 30-minute read-only dashboard session. Apply migration `132_entity_admin_otp_dashboard_links.sql` before deploying this flow.
- API-key auth is handled by a custom authentication handler; scopes/claims must still pass downstream authorization.
- Tenant-owned entities implement `IMustHaveTenant` except documented platform/global records. EF query filters and PostgreSQL RLS are both used; do not add a tenant-owned entity without following the existing model/migration/RLS patterns.
- Tourism is a base package alongside Spot, Lounge, Restaurant, and Hotel. Platform admins can add the `tourism` bundle to a subscription plan; its `tourism_erp` entitlement grants access, while an explicit tenant feature flag set to `false` remains an override. Apply the full pending migration chain before deploying current Tourism features; migration 206 adds the platform module/bundle metadata.
- Tourism partner portal endpoints also require migration 195, which creates `tourism_partner_users` and commission statement tables and adds partner booking fields. Fleet migration 185 and multi-venue migration 186 must precede Tourism migration 190. Run the normal ordered migration runner through the latest migration before deployment; migrations are not run automatically by the Render/Railway runtime image.
- `/api/v1/tourism` currently covers destinations, package/itinerary/rate publishing, departures, leads, quotes, quote-to-booking conversion, traveler capture, supplier contracts, allotments, supplier lines, booking payments/refunds, cancellation requests, amendments, manifests, guide/driver operational records, vouchers, and incidents. Conversion accepts only an accepted, unexpired quote; departure capacity is locked and reserved atomically, and the booking snapshots the configured deposit requirement and cancellation terms. Collections/refunds post through existing finance mappings; pending accounting records require Finance reconciliation. Booking lists are owner-scoped by default; Sales Manager and Customer Service workflows may list tenant bookings. Supplier allotment usage is locked during confirmation; released supplier requirements no longer block departure readiness and may be re-added. An active contract can have at most one requested or confirmed requirement per departure.
- Tourism resource assignments use the shared Fleet domain rather than creating duplicate tourism vehicles: `GET /api/v1/tourism/vehicles` and `GET /api/v1/tourism/drivers` list tenant Fleet resources; `POST /api/v1/tourism/departures/{departureId}/resources` accepts a guide `staffMemberId`, a fleet `fleetDriverId`, or a `fleetVehicleId`. Pairing a vehicle and driver creates a Fleet reservation; replacing an active assignment cancels the existing reservation and creates the replacement inside the same database transaction. Departure confirmation verifies the active reservation, matching resource IDs/date range, vehicle capacity/status, and driver status/licence validity; departure completion marks the linked reservation completed. Fleet CRUD and reservation APIs remain under `/api/v1/fleet`, including `POST /api/v1/fleet/reservations/{reservationId}/cancel`.
- Owner role assignment and manual staff-account creation reject tourism roles unless the tenant has active `tourism_erp` entitlement and no explicit feature-flag disable. Platform admins can manage the override through the existing per-tenant feature-flag endpoint.
- Traveler audit snapshots omit date of birth, contact details, identity-document numbers, and emergency-contact fields. The current guide workflow returns a manifest only for departures assigned to the authenticated staff account; customer-facing booking ownership remains separately scoped.
- Tourism partner users are bound to a Tourism partner and require the `TourismExternalPartner` job role. Owners, Managers and Tourism Sales Managers link eligible accounts in Tourism → Tourism partners. `/api/v1/tourism-partner` exposes only that partner's departures, bookings, travelers, vouchers, pro-forma invoices and commission statements; partner booking creation is idempotent.
- Tourism accounting settings map revenue, deposit liability, supplier expense, commission expense, payables and on-trip expense ledgers. Finance records actual supplier AP invoices, reviews on-trip expense journals, settles partner commissions at departure close, recognizes net collections to revenue, and exposes departure P&L. Active supplier lines require actual AP invoices and all active bookings must be fully paid before close.
- Tourism HR certification endpoints live on `/api/v1/staff-members/tourism-certifications` and are gated by both `staff_hr_access` and `tourism_erp`. Expiry views, certification creation and revocation are recorded and tenant-scoped.
- Payment webhooks are anonymous at the HTTP-auth layer by design; provider signature validation is their authentication.
- Organization hierarchy endpoints live under `/api/v1/organization` and expose legal entities, departments, cost centres, and owner-managed scoped job-role assignments. Migration 186 introduces the hierarchy; migration 189 distinguishes legacy tenant-wide role mappings from explicit scope assignments. The global venue-scope filter checks request scope and returned venue references for users with explicit scoped configuration. Owners and legacy users without scoped assignments retain the existing tenant-wide behavior. This is a foundation: catalog publishing, consolidated reporting, and shared KPI views are not implied by these endpoints.

