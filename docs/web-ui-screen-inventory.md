# System-wide web UI screen and interaction inventory

Generated from all non-test TSX sources under `ui/src`, the route tree, sidebar navigation, and API client declarations by `node tools/generate-web-ui-screen-inventory.mjs`.

- 71 routed page entries (70 distinct page components).
- 24 additional non-routed page files/components plus 100 non-test frontend TSX files scanned.
- 50 API client groups are declared in `ui/src/lib/services.ts`.
- Scope: the complete web frontend (tenant workspace, platform administration, auth, partner/portal flows, and shared UI), not backend-only API endpoints or mobile-only screens.
- Source inventory: it lists statically declared routes, controls, tab labels, dialogs, and service clients. Data, permissions, and viewport conditions can add runtime variations.

## App shells and shared experiences

- **Tenant workspace:** authenticated `/` shell; responsive navigation drawer, header, notification bell, global search, theme toggle, and role/permission/module-filtered navigation.
- **Authentication:** `/login`, `/register`, `/forgot-password`, `/reset-password`, OAuth callbacks (`/auth/callback/google`, `/auth/callback/apple`, `/auth/link-callback/google`).
- **Meal portal:** `/meal-portal` and `/meal-portal/admin` are standalone portal experiences; `/meal-booking/*` is the tenant-side management workflow.
- **Delivery rider:** `/rider` is a standalone rider workflow.
- **Platform administration:** `/admin/login` plus nested `/admin/*` administration workspace.
- **Cross-cutting states:** session restoration, lazy-load progress, access denied/module unavailable, entitlement/permission retry banners, empty/loading/error states, and mobile navigation open/close.

## Sidebar navigation groups

These are the web workspace navigation groups; visibility is filtered at runtime by role, permission, and subscription entitlement.

| Navigation group | Items / routes |
|---|---|
| Workspace | Dashboard (`/`); Venues (`/venues`) |
| Team | Staff (`/staff`); User Access (`/settings/users`); Scheduling (`/scheduling`); Shift Assignments (`/scheduling/shifts`); Shift Templates (`/scheduling/templates`); Shift Swaps (`/scheduling/swaps`); Time Clock (`/time-clock`); Time Off (`/time-off`) |
| Operations | Inventory (`/inventory`); Inventory Categories (`/inventory/categories`); Catalog Imports (`/catalog/imports`); Menu Items (`/menu`); Menu Categories (`/menu/categories`); Kitchen (`/kitchen`); Orders (`/orders`); Automations (`/automations`); Dining Tables (`/tables`); Reservations (`/reservations`); Waitlist (`/waitlist`); Suppliers (`/suppliers`); Hotel PMS (`/hotel`); Tourism (`/tourism`); Tourism Partners (`/tourism-partner`); Deliveries (`/deliveries`) |
| Guests & commerce | Customers (`/customers`); Customer Communications (`/customer-communications`); Loyalty (`/loyalty`); Gift Cards (`/gift-cards`); Promotions (`/promotions`); Payments (`/payments`); Meal Booking (`/meal-booking`); Storefront Signups (`/storefront/registrations`); Storefront Dashboard (`/storefront`); Storefront Operations (`/storefront/operations`); Storefront Setup (`/storefront/operations?tab=setup`) |
| Finance & reporting | Transactions (`/transactions`); Payroll (`/payroll`); Finance (`/finance`); Tax Rates (`/tax-rates`); Reports (`/reports`) |
| Administration | Audit Log (`/audit-log`); Integrations (`/settings/integrations`); Subscription & Billing (`/settings/billing`); Settings (`/settings`); Security (`/settings/security`); Notifications (`/settings/notifications`) |

## Routed screen index

| Route | Screen / menu label | Page component | Module gate | Permission gate | Source |
|---|---|---|---|---|---|
| `/rider` | Delivery Rider Portal | `DeliveryRiderPortalPage` | — | — | [DeliveryRiderPortalPage.tsx](../ui/src/pages/deliveries/DeliveryRiderPortalPage.tsx) |
| `/login` | Login | `LoginPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/register` | Register | `RegisterPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/forgot-password` | Forgot Password | `ForgotPasswordPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/reset-password` | Reset Password | `ResetPasswordPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/meal-portal/admin` | Entity Admin Portal | `EntityAdminPortalPage` | — | — | [EntityAdminPortalPage.tsx](../ui/src/pages/meal-booking/EntityAdminPortalPage.tsx) |
| `/meal-portal` | Meal Portal | `MealPortalPage` | — | — | [MealPortalPage.tsx](../ui/src/pages/meal-booking/MealPortalPage.tsx) |
| `/auth/callback/google` | OAuth Callback | `OAuthCallbackPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/auth/callback/apple` | OAuth Callback | `OAuthCallbackPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/auth/link-callback/google` | OAuth Link Callback | `OAuthLinkCallbackPage` | — | — | [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) |
| `/admin/login` | Platform Admin Login | `PlatformAdminLoginPage` | — | — | [PlatformAdminLoginPage.tsx](../ui/src/pages/platform-admin/PlatformAdminLoginPage.tsx) |
| `/admin` | Platform Admin Dashboard | `PlatformAdminDashboardPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/tenants` | Platform Admin Tenants | `PlatformAdminTenantsPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/admins` | Platform Admin Admins | `PlatformAdminAdminsPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/audit-log` | Platform Admin Audit Log | `PlatformAdminAuditLogPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/payment-gateways` | Platform Admin Payment Gateways | `PlatformAdminPaymentGatewaysPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/payment-accounts` | Platform Admin Payment Accounts | `PlatformAdminPaymentAccountsPage` | — | — | [PlatformAdminPaymentAccountsPage.tsx](../ui/src/pages/platform-admin/PlatformAdminPaymentAccountsPage.tsx) |
| `/admin/transactions` | Platform Admin Transactions | `PlatformAdminTransactionsPage` | — | — | [PlatformAdminBillingPage.tsx](../ui/src/pages/platform-admin/PlatformAdminBillingPage.tsx) |
| `/admin/integrations` | Platform Admin Integrations | `PlatformAdminIntegrationsPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/billing` | Platform Admin Billing | `PlatformAdminBillingPage` | — | — | [PlatformAdminBillingPage.tsx](../ui/src/pages/platform-admin/PlatformAdminBillingPage.tsx) |
| `/admin/settings` | Platform Admin Settings | `PlatformAdminSettingsPage` | — | — | [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) |
| `/admin/marketplace-page` | Platform Marketplace Page Builder | `PlatformMarketplacePageBuilderPage` | — | — | [PlatformMarketplacePageBuilderPage.tsx](../ui/src/pages/platform-admin/PlatformMarketplacePageBuilderPage.tsx) |
| `/` | Dashboard | `DashboardPage` | — | — | [DashboardPage.tsx](../ui/src/pages/dashboard/DashboardPage.tsx) |
| `/venues` | Venues | `VenuesPage` | — | Venues | [VenuesPage.tsx](../ui/src/pages/venues/VenuesPage.tsx) |
| `/staff` | Staff | `StaffPage` | staff_hr_access | StaffMembers | [StaffPage.tsx](../ui/src/pages/staff/StaffPage.tsx) |
| `/scheduling/shifts` | Shift Assignments | `ShiftsPage` | time_scheduling_attendance | ShiftAssignments | [ShiftsPages.tsx](../ui/src/pages/shifts/ShiftsPages.tsx) |
| `/scheduling/templates` | Shift Templates | `OperationalShiftsPage` | time_scheduling_attendance | OperationalShifts | [OperationalShiftsPage.tsx](../ui/src/pages/shifts/OperationalShiftsPage.tsx) |
| `/scheduling/swaps` | Shift Swaps | `ShiftSwapsPage` | time_scheduling_attendance | ShiftSwaps | [ShiftsPages.tsx](../ui/src/pages/shifts/ShiftsPages.tsx) |
| `/time-clock` | Time Clock | `TimeClockPage` | time_scheduling_attendance | TimeClock | [TimeClockPage.tsx](../ui/src/pages/time-clock/TimeClockPage.tsx) |
| `/time-off` | Time Off | `TimeOffPage` | time_scheduling_attendance | TimeOff | [TimeOffPage.tsx](../ui/src/pages/time-off/TimeOffPage.tsx) |
| `/inventory` | Inventory | `InventoryPage` | inventory_stock | Inventory, InventoryCounts | [InventoryPage.tsx](../ui/src/pages/inventory/InventoryPage.tsx) |
| `/inventory/cost-control` | Inventory Cost Control | `InventoryCostControlPage` | inventory_stock | Inventory | [InventoryCostControlPage.tsx](../ui/src/pages/inventory/InventoryCostControlPage.tsx) |
| `/automations` | Automations | `AutomationsPage` | — | Automations | [AutomationsPage.tsx](../ui/src/pages/automations/AutomationsPage.tsx) |
| `/catalog/imports` | Catalog Imports | `CatalogImportsPage` | — | — | [CatalogImportsPage.tsx](../ui/src/pages/catalog/CatalogImportsPage.tsx) |
| `/inventory/categories` | Inventory Categories | `InventoryCategoriesPage` | inventory_stock | InventoryCategories | [CategoriesPages.tsx](../ui/src/pages/catalog/CategoriesPages.tsx) |
| `/menu` | Menu Items | `MenuItemsPage` | menu_catalog | MenuItems | [MenuPage.tsx](../ui/src/pages/menu/MenuPage.tsx) |
| `/menu/categories` | Menu Categories | `MenuCategoriesPage` | menu_catalog | MenuCategories | [CategoriesPages.tsx](../ui/src/pages/catalog/CategoriesPages.tsx) |
| `/kitchen` | Kitchen | `KitchenPage` | kitchen_kds | Kitchen | [KitchenPage.tsx](../ui/src/pages/kitchen/KitchenPage.tsx) |
| `/orders` | Orders | `OrdersPage` | pos_orders | Orders | [OrdersPage.tsx](../ui/src/pages/orders/OrdersPage.tsx) |
| `/promotions` | Promotions | `PromotionsPage` | crm_loyalty_giftcards | Promotions | [PromotionsPage.tsx](../ui/src/pages/promotions/PromotionsPage.tsx) |
| `/payments` | Payments | `PaymentsPage` | pos_orders | Payments | [PaymentsPage.tsx](../ui/src/pages/payments/PaymentsPage.tsx) |
| `/transactions` | Transactions | `TenantTransactionsPage` | finance_accounting | TenantPaymentAccounts | [IntegrationsPage.tsx](../ui/src/pages/settings/IntegrationsPage.tsx) |
| `/payroll` | Payroll | `PayrollPage` | payroll_compliance | Payroll | [PayrollPage.tsx](../ui/src/pages/payroll/PayrollPage.tsx) |
| `/reservations` | Reservations | `ReservationsPage` | tables_reservations | Reservations | [ReservationsPage.tsx](../ui/src/pages/reservations/ReservationsPage.tsx) |
| `/waitlist` | Waitlist | `WaitlistPage` | tables_reservations | Waitlist | [WaitlistPage.tsx](../ui/src/pages/waitlist/WaitlistPage.tsx) |
| `/tables` | Dining Tables | `TablesPage` | tables_reservations | DiningTables, DiningSections | [TablesPage.tsx](../ui/src/pages/tables/TablesPage.tsx) |
| `/customers` | Customers | `CustomersPage` | crm_loyalty_giftcards | Customers | [CustomersPage.tsx](../ui/src/pages/customers/CustomersPage.tsx) |
| `/customer-communications` | Customer Communications | `CustomerCommunicationsPage` | crm_loyalty_giftcards | Customers | [CustomerCommunicationsPage.tsx](../ui/src/pages/customers/CustomerCommunicationsPage.tsx) |
| `/loyalty` | Loyalty | `LoyaltyPage` | crm_loyalty_giftcards | Loyalty | [LoyaltyPage.tsx](../ui/src/pages/loyalty/LoyaltyPage.tsx) |
| `/gift-cards` | Gift Cards | `GiftCardsPage` | crm_loyalty_giftcards | GiftCards | [GiftCardsPage.tsx](../ui/src/pages/gift-cards/GiftCardsPage.tsx) |
| `/deliveries` | Deliveries | `DeliveriesPage` | delivery_fulfillment | Deliveries | [DeliveriesPage.tsx](../ui/src/pages/deliveries/DeliveriesPage.tsx) |
| `/suppliers` | Suppliers | `SuppliersPage` | procurement_suppliers | Suppliers | [SuppliersPage.tsx](../ui/src/pages/suppliers/SuppliersPage.tsx) |
| `/finance` | Finance | `FinancePage` | finance_accounting | Finance | [FinancePage.tsx](../ui/src/pages/finance/FinancePage.tsx) |
| `/audit-log` | Audit Log | `AuditLogsPage` | audit_compliance_logs | AuditLogs | [AuditLogsPage.tsx](../ui/src/pages/audit/AuditLogsPage.tsx) |
| `/hotel` | Hotel PMS | `HotelPmsPage` | hotel_pms | HotelPms | [HotelPmsPage.tsx](../ui/src/pages/hotel/HotelPmsPage.tsx) |
| `/tourism` | Tourism | `TourismDashboardPage` | tourism_erp | action-level permission | [TourismDashboardPage.tsx](../ui/src/pages/tourism/TourismDashboardPage.tsx) |
| `/tourism-partner` | Tourism Partners | `TourismPartnerPage` | tourism_erp | TourismPartner | [TourismPartnerPage.tsx](../ui/src/pages/tourism/TourismPartnerPage.tsx) |
| `/tax-rates` | Tax Rates | `TaxRatesPage` | finance_accounting | TaxRates | [TaxRatesPage.tsx](../ui/src/pages/tax-rates/TaxRatesPage.tsx) |
| `/meal-booking/*` | Meal Booking | `MealBookingPage` | corporate_meal_portal | ContractEntities, MealPortal, ContractMealPlans, MealTypeOptions | [MealBookingPage.tsx](../ui/src/pages/meal-booking/MealBookingPage.tsx) |
| `/reports` | Reports | `ReportsPage` | reporting_analytics | Reporting | [ReportsPage.tsx](../ui/src/pages/reports/ReportsPage.tsx) |
| `/settings` | Settings | `SettingsPage` | — | action-level permission | [SettingsPage.tsx](../ui/src/pages/settings/SettingsPage.tsx) |
| `/settings/profile` | User Profile | `UserProfilePage` | — | — | [UserProfilePage.tsx](../ui/src/pages/settings/UserProfilePage.tsx) |
| `/settings/integrations` | Integrations | `IntegrationsPage` | — | WebhookSubscriptions, StorefrontChannels | [IntegrationsPage.tsx](../ui/src/pages/settings/IntegrationsPage.tsx) |
| `/settings/billing` | Subscription & Billing | `SubscriptionPage` | — | — | [SubscriptionPage.tsx](../ui/src/pages/settings/SubscriptionPage.tsx) |
| `/settings/users` | User Access | `UserAccessPage` | staff_hr_access | action-level permission | [UserAccessPage.tsx](../ui/src/pages/settings/UserAccessPage.tsx) |
| `/settings/security` | Security | `SecuritySettingsPage` | — | Mfa, OAuth | [SecuritySettingsPage.tsx](../ui/src/pages/settings/SecuritySettingsPage.tsx) |
| `/settings/notifications` | Notifications | `NotificationPreferencesPage` | — | Notifications | [NotificationPreferencesPage.tsx](../ui/src/pages/settings/NotificationPreferencesPage.tsx) |
| `/storefront/registrations` | Storefront Signups | `StorefrontRegistrationsPage` | storefront_online_ordering | StorefrontRegistrationFiles, StorefrontAdmin | [StorefrontRegistrationsPage.tsx](../ui/src/pages/storefront/StorefrontRegistrationsPage.tsx) |
| `/storefront` | Storefront Dashboard | `StorefrontDashboardPage` | storefront_online_ordering | StorefrontAdmin | [StorefrontDashboardPage.tsx](../ui/src/pages/storefront/StorefrontDashboardPage.tsx) |
| `/storefront/operations` | Storefront Operations, Storefront Setup | `StorefrontOperationsPage` | storefront_online_ordering | StorefrontAdmin, StorefrontOrders, StorefrontSettings | [StorefrontOperationsPage.tsx](../ui/src/pages/storefront/StorefrontOperationsPage.tsx) |
| `/storefront/settings` | Storefront Settings | `StorefrontSettingsPage` | storefront_online_ordering | action-level permission | [StorefrontSettingsPage.tsx](../ui/src/pages/storefront/StorefrontSettingsPage.tsx) |

## Entitled modules and mapped screens

Module keys below are the web app entitlement gates, not a complete product/service taxonomy. Routes without a gate are still listed in the routed screen index.

| Module key | Screens | Routes |
|---|---|---|
| `staff_hr_access` | `StaffPage`, `UserAccessPage` | `/staff`, `/settings/users` |
| `time_scheduling_attendance` | `ShiftsPage`, `OperationalShiftsPage`, `ShiftSwapsPage`, `TimeClockPage`, `TimeOffPage` | `/scheduling/shifts`, `/scheduling/templates`, `/scheduling/swaps`, `/time-clock`, `/time-off` |
| `inventory_stock` | `InventoryPage`, `InventoryCostControlPage`, `InventoryCategoriesPage` | `/inventory`, `/inventory/cost-control`, `/inventory/categories` |
| `menu_catalog` | `MenuItemsPage`, `MenuCategoriesPage` | `/menu`, `/menu/categories` |
| `kitchen_kds` | `KitchenPage` | `/kitchen` |
| `pos_orders` | `OrdersPage`, `PaymentsPage` | `/orders`, `/payments` |
| `crm_loyalty_giftcards` | `PromotionsPage`, `CustomersPage`, `CustomerCommunicationsPage`, `LoyaltyPage`, `GiftCardsPage` | `/promotions`, `/customers`, `/customer-communications`, `/loyalty`, `/gift-cards` |
| `finance_accounting` | `TenantTransactionsPage`, `FinancePage`, `TaxRatesPage` | `/transactions`, `/finance`, `/tax-rates` |
| `payroll_compliance` | `PayrollPage` | `/payroll` |
| `tables_reservations` | `ReservationsPage`, `WaitlistPage`, `TablesPage` | `/reservations`, `/waitlist`, `/tables` |
| `delivery_fulfillment` | `DeliveriesPage` | `/deliveries` |
| `procurement_suppliers` | `SuppliersPage` | `/suppliers` |
| `audit_compliance_logs` | `AuditLogsPage` | `/audit-log` |
| `hotel_pms` | `HotelPmsPage` | `/hotel` |
| `tourism_erp` | `TourismDashboardPage`, `TourismPartnerPage` | `/tourism`, `/tourism-partner` |
| `corporate_meal_portal` | `MealBookingPage` | `/meal-booking/*` |
| `reporting_analytics` | `ReportsPage` | `/reports` |
| `storefront_online_ordering` | `StorefrontRegistrationsPage`, `StorefrontDashboardPage`, `StorefrontOperationsPage`, `StorefrontSettingsPage` | `/storefront/registrations`, `/storefront`, `/storefront/operations`, `/storefront/settings` |

## Frontend service/API client catalog

All named service client groups declared in [services.ts](../ui/src/lib/services.ts); these represent UI-to-API domains, not individual backend endpoints.

| Service client | Routed screen consumers detected |
|---|---|
| `authApi` | `/staff`, `/suppliers`, `/settings/users` |
| `userAccessApi` | `/staff`, `/settings/users` |
| `auditLogsApi` | `/audit-log` |
| `tourismApi` | `/tourism` |
| `fleetApi` | Not found in route component imports; may be used by child/shared UI or not currently mounted. |
| `tourismPartnerApi` | `/tourism-partner` |
| `tourismHrApi` | Not found in route component imports; may be used by child/shared UI or not currently mounted. |
| `venuesApi` | `/`, `/venues`, `/staff`, `/automations`, `/catalog/imports`, `/promotions`, `/transactions`, `/reservations`, `/suppliers`, `/finance`, `/hotel`, `/reports` |
| `staffApi` | `/staff`, `/scheduling/shifts`, `/scheduling/templates`, `/scheduling/swaps`, `/time-clock`, `/time-off`, `/orders`, `/tables`, `/settings/users` |
| `shiftAssignmentsApi` | `/scheduling/shifts`, `/scheduling/swaps` |
| `operationalShiftsApi` | `/scheduling/shifts`, `/scheduling/templates` |
| `shiftSwapsApi` | `/scheduling/swaps` |
| `timeClockApi` | `/time-clock` |
| `timeOffApi` | `/time-off` |
| `inventoryCategoriesApi` | `/inventory` |
| `inventoryApi` | `/inventory`, `/automations`, `/kitchen`, `/suppliers` |
| `automationsApi` | `/automations` |
| `menuCategoriesApi` | `/menu` |
| `menuItemsApi` | `/inventory/cost-control`, `/menu`, `/kitchen`, `/orders`, `/reservations` |
| `catalogImportsApi` | `/catalog/imports` |
| `kitchenApi` | `/`, `/kitchen` |
| `ordersApi` | `/`, `/orders`, `/waitlist`, `/deliveries` |
| `promotionsApi` | `/orders`, `/promotions` |
| `incentiveEligibilitiesApi` | `/menu`, `/reservations` |
| `paymentsApi` | `/orders`, `/payments`, `/transactions` |
| `payrollApi` | `/payroll` |
| `reportsApi` | `/`, `/reports` |
| `reservationsApi` | `/reservations`, `/waitlist` |
| `waitlistApi` | `/waitlist` |
| `mealBookingsApi` | `/waitlist` |
| `diningTablesApi` | `/orders`, `/reservations`, `/waitlist`, `/tables` |
| `diningSectionsApi` | `/tables` |
| `taxRatesApi` | `/tax-rates`, `/settings` |
| `customersApi` | `/customers`, `/hotel` |
| `customerCommunicationsApi` | `/customer-communications` |
| `loyaltyApi` | `/orders`, `/loyalty` |
| `giftCardsApi` | `/orders`, `/gift-cards` |
| `suppliersApi` | `/suppliers` |
| `deliveryRidersApi` | `/rider` |
| `deliveriesApi` | `/deliveries` |
| `notificationsApi` | `/settings/notifications` |
| `notificationTemplatesApi` | `/transactions` |
| `apiKeysApi` | `/transactions` |
| `storefrontChannelSyncApi` | Not found in route component imports; may be used by child/shared UI or not currently mounted. |
| `webhooksApi` | `/transactions` |
| `tenantPaymentAccountsApi` | `/transactions` |
| `tenantSubscriptionApi` | `/settings/billing` |
| `financeApi` | `/transactions`, `/finance`, `/hotel` |
| `hotelPmsApi` | `/waitlist`, `/hotel` |
| `storefrontAdminApi` | `/`, `/storefront` |

## Per-screen controls and state surfaces

Buttons below are source-declared click targets, including icon-only controls when an accessible label is present. Tab candidates include segmented controls such as appearance options. Verify visual grouping, validation, and conditional content in the running app.

### /rider — Delivery Rider Portal

Page source: [DeliveryRiderPortalPage.tsx](../ui/src/pages/deliveries/DeliveryRiderPortalPage.tsx) · Component: `DeliveryRiderPortalPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Delivery Partner Portal; Tenant applications; Deliveries; Waiting for tenant approval; Notifications

**Buttons / actions (10):** Sign out (L217); Sign in (L226); Register (L227); unlabeled / dynamic (L265); Refresh (L293); unlabeled / dynamic (L309); Picked up / In transit (L310); Mark delivered (L312); Report failed (L313); Mark read (L349)

**Fields (6):** input: label association needs visual/runtime review (L233); input: label association needs visual/runtime review (L234); input: type=tel (L236); input: type=email (L239); input: type=password (L240); input: type=checkbox (L251)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `deliveryRidersApi`

### /login — Login

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `LoginPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Welcome back; Manage your hospitality business with confidence

**Buttons / actions (2):** {showPassword ? 'Hide password' : 'Show password'} (L206); unlabeled / dynamic (L226)

**Fields (3):** input: e.g. derricks / type=text (L172); input: you@example.com / type=email (L184); input: Enter your password / type={showPassword ? 'text' : 'password'} (L197)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (3):** Forgot password? → dynamic destination (L217); Create one → /register (L234); Rider sign in or registration → /rider (L238)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /register — Register

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `RegisterPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Registration by invitation

**Buttons / actions (0):** None statically detected.

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** Sign in → /login (L393)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /forgot-password — Forgot Password

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `ForgotPasswordPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Forgot your password?

**Buttons / actions (1):** unlabeled / dynamic (L469)

**Fields (2):** input: e.g. acme (L448); input: you@example.com / type=email (L459)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Back to sign in → /login (L441); Sign in → /login (L473)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /reset-password — Reset Password

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `ResetPasswordPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Set your password

**Buttons / actions (1):** unlabeled / dynamic (L544)

**Fields (1):** input: type=password (L533)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Go to sign in → /login (L519); Back to sign in → /login (L526)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /meal-portal/admin — Entity Admin Portal

Page source: [EntityAdminPortalPage.tsx](../ui/src/pages/meal-booking/EntityAdminPortalPage.tsx) · Component: `EntityAdminPortalPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Entity admin dashboard; Verify your identity; Recent meal orders

**Buttons / actions (4):** unlabeled / dynamic (L246); unlabeled / dynamic (L256); Send a new code (L264); Sign out (L289)

**Fields (2):** input: channel / type=radio (L217); input: label association needs visual/runtime review (L232)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /meal-portal — Meal Portal

Page source: [MealPortalPage.tsx](../ui/src/pages/meal-booking/MealPortalPage.tsx) · Component: `MealPortalPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Access Link Invalid; Meal Ordering; Saved Dietary Preferences; My Orders; Available Menus for; Your Selections ( ); Verify your identity; Review Your Order; Order Placed Successfully!; Orders placed:

**Buttons / actions (11):** unlabeled / dynamic (L437); unlabeled / dynamic (L485); unlabeled / dynamic (L499); Add (L559); Remove (L582); Review Order (L600); unlabeled / dynamic (L639); Back to selections (L648); unlabeled / dynamic (L649); Back (L685); unlabeled / dynamic (L686)

**Fields (9):** select: label association needs visual/runtime review (L410); input: type=checkbox (L455); select: label association needs visual/runtime review (L463); select: label association needs visual/runtime review (L469); input: e.g. peanuts, shellfish (L477); input: Additional notes (L481); input: type=date (L530); input: type=checkbox (L589); input: label association needs visual/runtime review (L633)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /auth/callback/google — OAuth Callback

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `OAuthCallbackPage` · Module: `none` · Permission: `not declared on route`

**Buttons / actions (0):** None statically detected.

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** Back to sign in → /login (L307)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /auth/callback/apple — OAuth Callback

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `OAuthCallbackPage` · Module: `none` · Permission: `not declared on route`

**Buttons / actions (0):** None statically detected.

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** Back to sign in → /login (L307)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /auth/link-callback/google — OAuth Link Callback

Page source: [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) · Component: `OAuthLinkCallbackPage` · Module: `none` · Permission: `not declared on route`

**Buttons / actions (2):** Return to Security Settings (L355); Back to Security Settings (L362)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/login — Platform Admin Login

Page source: [PlatformAdminLoginPage.tsx](../ui/src/pages/platform-admin/PlatformAdminLoginPage.tsx) · Component: `PlatformAdminLoginPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Control Center; Platform Administration; Sign in

**Buttons / actions (1):** unlabeled / dynamic (L114)

**Fields (2):** input: admin@company.com / type=email (L90); input: Enter your password / type=password (L103)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin — Platform Admin Dashboard

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminDashboardPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Platform health; Tenant portfolio; Platform growth; Feature enablement; Platform subscription sales; Tenant status; Recent tenants

**Buttons / actions (2):** Retry (L106); Retry (L143)

**Fields (2):** select: Platform analytics period (L91); select: Subscription sales currency (L198)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (0):** None statically detected.

**Links (3):** View tenant directory → /admin/tenants (L97); Onboard tenant → /admin/tenants (L98); View all → /admin/tenants (L251)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/tenants — Platform Admin Tenants

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminTenantsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Usage (last 30 days); Status; Feature Flags

**Buttons / actions (8):** unlabeled / dynamic (L383); Onboard Tenant (L397); Onboard Tenant (L417); View (L445); Cancel (L547); unlabeled / dynamic (L548); unlabeled / dynamic (L620); {key.replace(/_/g, ' ')} (L636)

**Fields (4):** select: label association needs visual/runtime review (L520); input: e.g. GH (L531); select: label association needs visual/runtime review (L534); select: label association needs visual/runtime review (L540)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (7):** <Modal> “Onboard New Tenant” (L510); <Modal> “Loading...” (L590); <Modal> “Not Found” (L591); <Modal> “{detail.name}” (L594); <OnboardTenantModal> (L400); <OnboardTenantModal> (L458); <TenantDetailModal> (L459)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/admins — Platform Admin Admins

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminAdminsPage` · Module: `none` · Permission: `not declared on route`

**Buttons / actions (4):** Create Admin (L708); Deactivate (L752); Cancel (L806); unlabeled / dynamic (L807)

**Fields (2):** select: label association needs visual/runtime review (L731); select: label association needs visual/runtime review (L797)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (2):** <Modal> “Create Platform Admin” (L790); <CreateAdminModal> (L761)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/audit-log — Platform Admin Audit Log

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminAuditLogPage` · Module: `none` · Permission: `not declared on route`

**Buttons / actions (0):** None statically detected.

**Fields (0):** None statically detected.

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/payment-gateways — Platform Admin Payment Gateways

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminPaymentGatewaysPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Payment Gateway Configurations; Default collection-settlement destination; Third-Party Payments

**Buttons / actions (13):** Customer Collections (L1094); Third-Party Payouts (L1105); Add Gateway (L1127); unlabeled / dynamic (L1160); Edit (L1165); Delete (L1166); unlabeled / dynamic (L1268); Add Payment Provider (L1294); unlabeled / dynamic (L1325); Edit (L1328); Delete (L1329); unlabeled / dynamic (L1358); Cancel (L1361)

**Fields (7):** select: label association needs visual/runtime review (L1082); select: label association needs visual/runtime review (L1199); select: label association needs visual/runtime review (L1213); input: label association needs visual/runtime review (L1234); input: label association needs visual/runtime review (L1244); select: label association needs visual/runtime review (L1258); select: label association needs visual/runtime review (L1346)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (1):** <Modal> “{form.purpose === 'third_party' ? editId ? 'Edit Third-Party Payment Gateway' : 'Add Third-Party Payment Gateway' : editId ? 'Edit Collection Gateway' : 'Add Collection Gateway'}” · state setShowForm (L1339)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/payment-accounts — Platform Admin Payment Accounts

Page source: [PlatformAdminPaymentAccountsPage.tsx](../ui/src/pages/platform-admin/PlatformAdminPaymentAccountsPage.tsx) · Component: `PlatformAdminPaymentAccountsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Tenant payment accounts; Provider balances; Recent internal transfers; Internal transfer

**Buttons / actions (5):** Refresh (L133); Sync (L153); Transfer (L154); Cancel (L195); unlabeled / dynamic (L196)

**Fields (1):** input: type=number (L192)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (1):** role="dialog" “Internal transfer” (L190)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/transactions — Platform Admin Transactions

Page source: [PlatformAdminBillingPage.tsx](../ui/src/pages/platform-admin/PlatformAdminBillingPage.tsx) · Component: `PlatformAdminTransactionsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Platform transactions

**Buttons / actions (6):** unlabeled / dynamic (L2276); Retry (L2278); Transfer (L2289); Pay out to saved beneficiary (L2295); Check status (L2302); Check status (L2309)

**Fields (4):** input: Transfer amount / type=number (L2289); select: label association needs visual/runtime review (L2292); input: type=number (L2293); input: label association needs visual/runtime review (L2294)

**Tab candidates (6):** Subscriptions; Plans; Modules & Entitlements; Invoices; Transactions; Billing Config

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/integrations — Platform Admin Integrations

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminIntegrationsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Integration Configurations

**Buttons / actions (6):** Add Integration (L1532); unlabeled / dynamic (L1560); Edit (L1565); Delete (L1566); unlabeled / dynamic (L1603); Cancel (L1606)

**Fields (3):** select: label association needs visual/runtime review (L1515); select: label association needs visual/runtime review (L1582); select: label association needs visual/runtime review (L1588)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (1):** <Modal> “{editId ? 'Edit Integration' : 'Add Integration'}” · state setShowForm (L1577)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/billing — Platform Admin Billing

Page source: [PlatformAdminBillingPage.tsx](../ui/src/pages/platform-admin/PlatformAdminBillingPage.tsx) · Component: `PlatformAdminBillingPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Subscription Billing; Plan history; Module catalog; Base bundle services; Plan entitlements; Tenant add-on requests; Tenant add-ons & entitlements; Platform Beneficiary & Settlement; Platform payment configuration

**Buttons / actions (19):** unlabeled / dynamic (L282); Retry (L336); Retry payment (L477); Cancel subscription (L486); unlabeled / dynamic (L682); unlabeled / dynamic (L927); Cancel edit (L935); unlabeled / dynamic (L1024); Archive (L1028); unlabeled / dynamic (L1116); Retry tenant details (L1387); unlabeled / dynamic (L1409); Save bundle services (L1430); Save plan modules (L1470); Approve (L1514); Decline (L1514); Assign add-on (L1537); unlabeled / dynamic (L1860); unlabeled / dynamic (L1974)

**Fields (45):** input: e.g. starter / type=text (L699); input: e.g. Starter / type=text (L711); textarea: Optional short description (L722); select: label association needs visual/runtime review (L732); input: No trial / type=number (L755); input: {form.planType === 'free' ? '0' : 'Set price later'} / type=number (L770); input: {form.planType === 'free' ? '0' : 'Optional'} / type=number (L783); select: label association needs visual/runtime review (L796); input: type=number (L815); input: ISO 4217 code / type=text (L830); input: 0 / type=number (L843); input: Leave blank for unlimited / type=number (L854); input: Leave blank for unlimited / type=number (L866); select: label association needs visual/runtime review (L879); input: type=checkbox (L894); input: type=checkbox (L919); input: External reference (optional) / External reference (optional) (L1109); input: type=number (L1405); input: type=number (L1406); input: label association needs visual/runtime review (L1407); select: label association needs visual/runtime review (L1426); select: label association needs visual/runtime review (L1443); select: Plan ID (L1467); input: type=checkbox (L1475); input: type=checkbox (L1493); select: Tenant ID (L1526); select: Add-on module (L1530); select: Billing Cycle addon Cycle (L1534); select: label association needs visual/runtime review (L1736); select: label association needs visual/runtime review (L1750); input: For example, MTNGH (L1766); input: For example, MTN Ghana (L1795); input: label association needs visual/runtime review (L1808); input: label association needs visual/runtime review (L1820); select: label association needs visual/runtime review (L1887); input: https://your-production-eganow-host / type=url (L1912); input: {isHubtel ? 'Hubtel API ID' : 'Eganow API username'} / type=text (L1917); input: type=password (L1921); input: {isHubtel ? 'Collection account number' : 'Eganow x-Auth value'} / type=text (L1925); input: type=url (L1929); input: {config?.hasPayoutXAuth && selectedProviderConfigured ? 'Leave blank to keep current' : 'Disbursement account number'} (L1934); input: type=checkbox (L1941); input: type=checkbox (L1948); select: label association needs visual/runtime review (L1957); select: label association needs visual/runtime review (L1965)

**Tab candidates (6):** Subscriptions; Plans; Modules & Entitlements; Invoices; Transactions; Billing Config

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/settings — Platform Admin Settings

Page source: [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) · Component: `PlatformAdminSettingsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Marketplace page builder; Platform Settings

**Buttons / actions (0):** None statically detected.

**Fields (2):** input: {placeholder} / type={type} (L1659); select: label association needs visual/runtime review (L1669)

**Tab candidates (2):** Customer Collections; Third-Party Payouts

**Dialogs / popup candidates (1):** <SharedModal> (L1649)

**Links (1):** Marketplace page builder Configure the public directory layout, storefront cards, responsive grid, and visual effects. → /admin/marketplace-page (L1620)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /admin/marketplace-page — Platform Marketplace Page Builder

Page source: [PlatformMarketplacePageBuilderPage.tsx](../ui/src/pages/platform-admin/PlatformMarketplacePageBuilderPage.tsx) · Component: `PlatformMarketplacePageBuilderPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Marketplace page builder

**Buttons / actions (1):** unlabeled / dynamic (L62)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### / — Dashboard

Page source: [DashboardPage.tsx](../ui/src/pages/dashboard/DashboardPage.tsx) · Component: `DashboardPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Service overview; Choose a venue to see operations; Trading overview; Storefront subscribers; Needs attention; Recent orders; Sales and order trend; Top selling items; Order mix

**Buttons / actions (15):** New order (L276); Open storefront (L317); Retry kitchen status (L339); Open kitchen (L349); Retry stock status (L367); Review stock (L378); View orders (L400); Retry orders (L408); Retry sales trend (L446); Retry product sales (L482); Retry order mix (L513); Kitchen (L545); Inventory (L546); Staff (L547); Reports (L548)

**Fields (1):** select: Trading period (L269)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `storefrontAdminApi`, `reportsApi`, `venuesApi`, `ordersApi`, `kitchenApi`

### /venues — Venues

Page source: [VenuesPage.tsx](../ui/src/pages/venues/VenuesPage.tsx) · Component: `VenuesPage` · Module: `none` · Permission: `Venues`

**Buttons / actions (7):** Add Venue (L97); Edit (L122); Delete (L131); Cancel (L161); unlabeled / dynamic (L162); Cancel (L209); unlabeled / dynamic (L210)

**Fields (11):** input: Search venues... / Search venues... (L95); input: e.g. Acme Uptown (L144); select: label association needs visual/runtime review (L148); select: label association needs visual/runtime review (L154); input: label association needs visual/runtime review (L174); select: label association needs visual/runtime review (L178); input: type=time (L185); select: label association needs visual/runtime review (L189); input: type=time (L197); input: type=number (L201); input: type=number (L205)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (6):** <Modal> “Add New Venue” · state setShowModal (L139); <Modal> “Edit Venue” · state setEditVenue (L169); setShowModal( (L46); setShowModal( (L97); setShowModal( (L139); setShowModal( (L161)

**Links (0):** None statically detected.

**Service APIs referenced:** `venuesApi`

### /staff — Staff

Page source: [StaffPage.tsx](../ui/src/pages/staff/StaffPage.tsx) · Component: `StaffPage` · Module: `staff_hr_access` · Permission: `StaffMembers`

**Buttons / actions (13):** Add Staff (L318); unlabeled / dynamic (L405); Cancel (L462); unlabeled / dynamic (L463); Cancel (L497); unlabeled / dynamic (L498); Cancel (L514); unlabeled / dynamic (L515); Edit staff (L527); Terminate (L535); unlabeled / dynamic (L564); unlabeled / dynamic (L573); Set Compensation (L589)

**Fields (28):** input: Search staff... / Search staff... (L309); select: Status Filter (L311); select: label association needs visual/runtime review (L382); input: e.g. Head Chef, CFO, Branch Manager (L388); input: Add a custom operational role / Custom qualification name (L404); input: label association needs visual/runtime review (L410); input: label association needs visual/runtime review (L411); input: type=email (L413); select: label association needs visual/runtime review (L415); input: type=date (L419); input: accountMode / type=radio (L426); input: accountMode / type=radio (L431); input: type=password (L438); select: label association needs visual/runtime review (L447); input: label association needs visual/runtime review (L474); input: label association needs visual/runtime review (L475); input: type=email (L477); input: label association needs visual/runtime review (L478); select: label association needs visual/runtime review (L480); input: type=date (L484); input: type=date (L511); textarea: Reason for termination... (L512); input: Staff member photo / type=file (L563); input: type=date (L572); select: label association needs visual/runtime review (L582); input: type=date (L583); input: type=number (L585); input: type=number (L587)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (9):** <Modal> “Add Staff Member” · state setShowModal (L369); <Modal> “Edit Staff Member” · state setEditMember (L470); <Modal> “dynamic title” · state setTerminateMember (L505); <Modal> “dynamic title” · state setDetailId (L522); setShowModal( (L167); setShowModal( (L175); setShowModal( (L318); setShowModal( (L369); setShowModal( (L462)

**Links (0):** None statically detected.

**Service APIs referenced:** `staffApi`, `venuesApi`, `userAccessApi`, `authApi`

### /scheduling/shifts — Shift Assignments

Page source: [ShiftsPages.tsx](../ui/src/pages/shifts/ShiftsPages.tsx) · Component: `ShiftsPage` · Module: `time_scheduling_attendance` · Permission: `ShiftAssignments`

**Headings:** Shift Assignments; Active Staff ( )

**Buttons / actions (7):** Assign Shift (L117); Complete (L149); No-show (L150); Cancel (L151); Assign (L184); Cancel (L212); unlabeled / dynamic (L213)

**Fields (2):** select: label association needs visual/runtime review (L199); select: label association needs visual/runtime review (L206)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (6):** <Modal> “Assign Shift” · state setShowModal (L194); setShowModal( (L60); setShowModal( (L117); setShowModal( (L184); setShowModal( (L194); setShowModal( (L212)

**Links (2):** Manage shift templates → /scheduling/templates (L96); Manage templates → /scheduling/templates (L116)

**Service APIs referenced:** `staffApi`, `shiftAssignmentsApi`, `operationalShiftsApi`

### /scheduling/templates — Shift Templates

Page source: [OperationalShiftsPage.tsx](../ui/src/pages/shifts/OperationalShiftsPage.tsx) · Component: `OperationalShiftsPage` · Module: `time_scheduling_attendance` · Permission: `OperationalShifts`

**Headings:** Shift Templates

**Buttons / actions (6):** New Shift Template (L125); – assigned · target Required role: Details (L132); Delete (L156); Edit (L157); Cancel (L187); unlabeled / dynamic (L188)

**Fields (5):** input: e.g. Friday Dinner Service (L166); input: type=datetime-local (L168); input: type=datetime-local (L169); input: type=number (L171); select: label association needs visual/runtime review (L174)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (7):** <Modal> “{selectedShift.label}” · state setSelectedShift (L149); <Modal> “{editing ? 'Edit Shift Template' : 'New Shift Template'}” (L163); setShowModal( (L45); setShowModal( (L58); setShowModal( (L87); setShowModal( (L163); setShowModal( (L187)

**Links (0):** None statically detected.

**Service APIs referenced:** `operationalShiftsApi`, `staffApi`

### /scheduling/swaps — Shift Swaps

Page source: [ShiftsPages.tsx](../ui/src/pages/shifts/ShiftsPages.tsx) · Component: `ShiftSwapsPage` · Module: `time_scheduling_attendance` · Permission: `ShiftSwaps`

**Headings:** Shift Swap Requests

**Buttons / actions (10):** Request Swap (L378); Accept as me (L417); Cancel (L420); Approve (L424); Reject (L425); Delete (L429); Cancel (L507); unlabeled / dynamic (L508); Cancel (L520); Confirm Reject (L521)

**Fields (3):** select: label association needs visual/runtime review (L468); select: label association needs visual/runtime review (L501); textarea: Reason for rejection... (L518)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (6):** <Modal> “Request Shift Swap” · state setShowModal (L463); <Modal> “Reject Swap” · state setRejectSwap (L515); setShowModal( (L265); setShowModal( (L378); setShowModal( (L463); setShowModal( (L507)

**Links (0):** None statically detected.

**Service APIs referenced:** `staffApi`, `shiftAssignmentsApi`, `shiftSwapsApi`

### /time-clock — Time Clock

Page source: [TimeClockPage.tsx](../ui/src/pages/time-clock/TimeClockPage.tsx) · Component: `TimeClockPage` · Module: `time_scheduling_attendance` · Permission: `TimeClock`

**Headings:** Clock In; Approve Completed Entries; Currently Clocked In ( ); Time Clock History; Active Staff at Venue ( )

**Buttons / actions (10):** unlabeled / dynamic (L191); unlabeled / dynamic (L207); unlabeled / dynamic (L245); unlabeled / dynamic (L250); unlabeled / dynamic (L254); History (L270); Start Break (L341); End Break (L342); Clock Out (L343); Clock In (L348)

**Fields (3):** select: Staff ID (L178); input: type=date (L205); input: type=date (L206)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `staffApi`, `timeClockApi`

### /time-off — Time Off

Page source: [TimeOffPage.tsx](../ui/src/pages/time-off/TimeOffPage.tsx) · Component: `TimeOffPage` · Module: `time_scheduling_attendance` · Permission: `TimeOff`

**Headings:** Time-Off Requests; Active Staff ( )

**Buttons / actions (13):** Check Conflicts (L131); Request Time Off (L145); Conflicts (L179); Review (L183); Cancel (L188); Request (L222); Dismiss (L249); Cancel (L270); unlabeled / dynamic (L271); Approve (L282); Reject (L285); Cancel (L291); unlabeled / dynamic (L292)

**Fields (6):** select: Status Filter (L153); select: label association needs visual/runtime review (L259); input: type=date (L265); input: type=date (L266); textarea: e.g. Family event, vacation... (L268); textarea: Add notes... (L289)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (7):** <Modal> “Request Time Off” · state setShowModal (L254); <Modal> “dynamic title” · state setReviewRequest (L278); setShowModal( (L54); setShowModal( (L145); setShowModal( (L222); setShowModal( (L254); setShowModal( (L270)

**Links (0):** None statically detected.

**Service APIs referenced:** `staffApi`, `timeOffApi`

### /inventory — Inventory

Page source: [InventoryPage.tsx](../ui/src/pages/inventory/InventoryPage.tsx) · Component: `InventoryPage` · Module: `inventory_stock` · Permission: `Inventory, InventoryCounts`

**Headings:** Cost control; Inventory Counts

**Buttons / actions (23):** unlabeled / dynamic (L344); Add Item (L490); Adjust (L532); unlabeled / dynamic (L533); unlabeled / dynamic (L534); unlabeled / dynamic (L535); Previous (L550); Next (L551); Start Count (L560); unlabeled / dynamic (L571); Cancel (L596); unlabeled / dynamic (L597); unlabeled / dynamic (L643); Close (L655); unlabeled / dynamic (L657); unlabeled / dynamic (L666); Cancel (L689); unlabeled / dynamic (L689); Cancel (L703); unlabeled / dynamic (L703); Close (L737); Cancel (L754); unlabeled / dynamic (L754)

**Fields (26):** input: COGS from date / type=date (L376); input: COGS to date / type=date (L377); input: Transfer report from date / type=date (L431); input: Transfer report to date / type=date (L432); input: Purchasing report from date / type=date (L457); input: Purchasing report to date / type=date (L458); input: Search inventory... / Search inventory... (L483); input: type=checkbox (L486); input: Optional notes for this count (L589); input: type=checkbox (L591); input: type=datetime-local (L594); input: Line inventory Item ID / type=number (L630); select: label association needs visual/runtime review (L681); input: type=number (L687); input: {adjustForm.movementType === 'Wasted' ? 'e.g. Spoilage, breakage, expired' : 'e.g. Delivery received, correction...'} (L688); input: label association needs visual/runtime review (L698); input: label association needs visual/runtime review (L699); input: type=number (L700); input: Required for inventory reconciliation / type=number (L701); select: label association needs visual/runtime review (L702); input: e.g. San Marzano Tomatoes (L746); input: label association needs visual/runtime review (L747); select: label association needs visual/runtime review (L749); input: type=number (L750); input: Used for inventory valuation / type=number (L752); select: label association needs visual/runtime review (L753)

**Tab candidates (6):** valuation; cogs; margins; expiry; transfers; purchasing

**Dialogs / popup candidates (10):** <Modal> “Start Inventory Count” · state setShowStartCount (L585); <Modal> “Inventory Count” · state setSelectedCountId (L604); <Modal> “dynamic title” · state setAdjustItem (L677); <Modal> “Edit Inventory Item” · state setEditItem (L695); <Modal> “dynamic title” · state setMovementsItem (L709); <Modal> “Add Inventory Item” · state setShowModal (L743); setShowModal( (L231); setShowModal( (L490); setShowModal( (L743); setShowModal( (L754)

**Links (0):** None statically detected.

**Service APIs referenced:** `inventoryApi`, `inventoryCategoriesApi`

### /inventory/cost-control — Inventory Cost Control

Page source: [InventoryCostControlPage.tsx](../ui/src/pages/inventory/InventoryCostControlPage.tsx) · Component: `InventoryCostControlPage` · Module: `inventory_stock` · Permission: `Inventory`

**Headings:** Cost-control workflows; Cost-control workflows; New recipe version; Request a stock transfer; Transfer lifecycle; Record waste or expiry; Approval queue and history

**Buttons / actions (22):** unlabeled / dynamic (L168); Remove ingredient (L216); Add ingredient (L220); Create version (L223); Create prep item (L238); Recalculate cost (L251); Preview impact (L256); Apply price (L260); Load selected owner versions (L276); Remove (L308); Add line (L311); Request transfer (L313); Dispatch (L330); Receive requested quantities (L331); Reverse (L332); Remove (L360); Add line (L363); Create waste document (L365); Submit (L383); Approve and post (L385); Reject (L386); Reverse (L388)

**Fields (28):** select: label association needs visual/runtime review (L182); select: label association needs visual/runtime review (L187); input: type=number (L194); input: type=number (L195); input: label association needs visual/runtime review (L196); select: label association needs visual/runtime review (L204); select: label association needs visual/runtime review (L205); input: type=number (L210); input: label association needs visual/runtime review (L211); input: type=number (L213); input: type=number (L214); input: New prep item name / New prep item name (L244); input: Prep output unit (L244); select: label association needs visual/runtime review (L249); input: type=number (L255); select: label association needs visual/runtime review (L298); select: label association needs visual/runtime review (L299); input: label association needs visual/runtime review (L300); select: label association needs visual/runtime review (L305); input: type=number (L306); input: label association needs visual/runtime review (L307); select: label association needs visual/runtime review (L349); input: Waste, expiry, spoilage (L350); input: label association needs visual/runtime review (L351); input: type=url (L352); select: label association needs visual/runtime review (L357); input: type=number (L358); input: label association needs visual/runtime review (L359)

**Tab candidates (3):** recipes; transfers; waste

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Return to inventory → /inventory (L143); Inventory and reports → /inventory (L153)

**Service APIs referenced:** `menuItemsApi`, `inventoryCostControlApi`

### /automations — Automations

Page source: [AutomationsPage.tsx](../ui/src/pages/automations/AutomationsPage.tsx) · Component: `AutomationsPage` · Module: `none` · Permission: `Automations`

**Headings:** Automations; Agent roster; Active work; Needs your approval; Assigned to you; Improvement suggestions; Agent safety controls; Detected issues

**Buttons / actions (19):** Refresh (L538); Create agent (L546); Run now (L628); Edit (L636); unlabeled / dynamic (L644); unlabeled / dynamic (L652); Delete (L660); Select low-risk (up to 20) (L759); unlabeled / dynamic (L778); Approve (L846); Reject (L854); Mark complete (L890); Edit (L979); unlabeled / dynamic (L1036); unlabeled / dynamic (L1081); Cancel (L1337); unlabeled / dynamic (L1345); Cancel (L1387); unlabeled / dynamic (L1395)

**Fields (27):** select: label association needs visual/runtime review (L725); select: label association needs visual/runtime review (L739); input: Explain why these requests are approved (L769); input: type=checkbox (L834); select: label association needs visual/runtime review (L996); select: label association needs visual/runtime review (L1006); input: type=checkbox (L1016); input: type=checkbox (L1020); input: type=number (L1026); select: label association needs visual/runtime review (L1048); select: label association needs visual/runtime review (L1063); input: label association needs visual/runtime review (L1070); input: type=number (L1074); input: Owner,Manager (L1078); input: e.g. Order follow-up (L1155); select: label association needs visual/runtime review (L1167); select: label association needs visual/runtime review (L1179); select: label association needs visual/runtime review (L1193); input: type=number (L1206); select: label association needs visual/runtime review (L1222); select: label association needs visual/runtime review (L1236); input: Positive to add; negative to subtract / type=number (L1252); input: label association needs visual/runtime review (L1270); textarea: label association needs visual/runtime review (L1280); textarea: Optional context for this agent (L1294); select: label association needs visual/runtime review (L1312); textarea: label association needs visual/runtime review (L1375)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (10):** <Modal> “{editingAgent ? 'Edit automation' : 'Create an automation'}” (L1145); <Modal> “{decisionAction === 'approve' ? 'Approve proposal' : 'Reject proposal'}” (L1358); openCreateDialog( (L236); setDialogOpen( (L240); openEditDialog( (L295); setDialogOpen( (L312); setDialogOpen( (L392); openEditDialog( (L638); setDialogOpen( (L1147); setDialogOpen( (L1339)

**Links (0):** None statically detected.

**Service APIs referenced:** `automationsApi`, `venuesApi`, `inventoryApi`

### /catalog/imports — Catalog Imports

Page source: [CatalogImportsPage.tsx](../ui/src/pages/catalog/CatalogImportsPage.tsx) · Component: `CatalogImportsPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Catalog imports

**Buttons / actions (4):** Download CSV template (L190); unlabeled / dynamic (L193); Revalidate edits (L210); Confirm and apply (L214)

**Fields (4):** select: label association needs visual/runtime review (L151); select: label association needs visual/runtime review (L166); input: type=file (L178); input: label association needs visual/runtime review (L238)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `venuesApi`, `catalogImportsApi`

### /inventory/categories — Inventory Categories

Page source: [CategoriesPages.tsx](../ui/src/pages/catalog/CategoriesPages.tsx) · Component: `InventoryCategoriesPage` · Module: `inventory_stock` · Permission: `InventoryCategories`

**Buttons / actions (0):** None statically detected.

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /menu — Menu Items

Page source: [MenuPage.tsx](../ui/src/pages/menu/MenuPage.tsx) · Component: `MenuItemsPage` · Module: `menu_catalog` · Permission: `MenuItems`

**Buttons / actions (8):** Add Item (L183); unlabeled / dynamic (L198); Edit (L212); unlabeled / dynamic (L213); Cancel (L236); unlabeled / dynamic (L236); Cancel (L260); unlabeled / dynamic (L260)

**Fields (16):** input: Search menu... / Search menu... (L177); select: Category Filter (L179); input: label association needs visual/runtime review (L226); input: label association needs visual/runtime review (L227); select: label association needs visual/runtime review (L229); input: type=number (L230); input: Existing free-text classification (L232); textarea: label association needs visual/runtime review (L233); input: type=file (L235); input: label association needs visual/runtime review (L245); input: label association needs visual/runtime review (L246); select: label association needs visual/runtime review (L248); input: type=number (L249); input: label association needs visual/runtime review (L251); textarea: label association needs visual/runtime review (L252); input: type=file (L256)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (7):** <Modal> “Add Menu Item” · state setShowModal (L223); <Modal> “Edit Menu Item” · state setEditItem (L242); setShowModal( (L82); setShowModal( (L90); setShowModal( (L183); setShowModal( (L223); setShowModal( (L236)

**Links (0):** None statically detected.

**Service APIs referenced:** `menuItemsApi`, `menuCategoriesApi`, `incentiveEligibilitiesApi`

### /menu/categories — Menu Categories

Page source: [CategoriesPages.tsx](../ui/src/pages/catalog/CategoriesPages.tsx) · Component: `MenuCategoriesPage` · Module: `menu_catalog` · Permission: `MenuCategories`

**Buttons / actions (5):** Add category (L147); unlabeled / dynamic (L156); Cancel (L184); Delete (L185); unlabeled / dynamic (L186)

**Fields (4):** input: label association needs visual/runtime review (L139); input: type=number (L144); input: label association needs visual/runtime review (L175); input: type=number (L180)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (1):** <Modal> “dynamic title” · state setEditing (L170)

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /kitchen — Kitchen

Page source: [KitchenPage.tsx](../ui/src/pages/kitchen/KitchenPage.tsx) · Component: `KitchenPage` · Module: `kitchen_kds` · Permission: `Kitchen`

**Headings:** Unrouted ticket thresholds; Daily production plan; Ingredient demand and budget estimate; Kitchen prep entry; Manual kitchen tickets; Team handoff; Ingredient adjustments

**Buttons / actions (22):** Manage Stations (L630); Add Station (L631); Up (L664); Down (L665); Edit (L666); Deactivate (L676); unlabeled / dynamic (L701); unlabeled / dynamic (L879); Cancel edit (L882); Edit (L908); unlabeled / dynamic (L953); unlabeled / dynamic (L971); Void (L972); unlabeled / dynamic (L995); unlabeled / dynamic (L1035); unlabeled / dynamic (L1089); Details (L1097); Void (L1101); Cancel (L1121); unlabeled / dynamic (L1121); Cancel (L1136); unlabeled / dynamic (L1136)

**Fields (28):** input: type=number (L691); input: type=number (L697); input: type=date (L718); select: label association needs visual/runtime review (L853); input: type=number (L867); input: type=datetime-local (L872); input: Batch prep, dietary notes, or handoff details (L876); select: label association needs visual/runtime review (L927); input: e.g. Staff meal or catering batch (L937); input: type=number (L940); select: label association needs visual/runtime review (L943); input: type=datetime-local (L948); input: Special prep or handoff instructions (L951); select: Message Context (L988); input: Allergy, timing, substitution, or handoff update / Allergy, timing, substitution, or handoff update (L994); select: label association needs visual/runtime review (L1019); select: label association needs visual/runtime review (L1025); input: {stockForm.movementType === 'Wasted' ? 'Enter a positive amount' : 'Use a negative value to reduce'} / type=number (L1030); input: e.g. Burnt batch, breakage, or verified recount (L1033); select: label association needs visual/runtime review (L1050); input: e.g. Grill, Sauté, Salad (L1115); input: type=number (L1116); input: type=number (L1118); input: type=number (L1119); input: label association needs visual/runtime review (L1130); input: type=number (L1131); input: type=number (L1133); input: type=number (L1134)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (7):** <Modal> “Add Kitchen Station” · state setShowStationModal (L1112); <Modal> “Edit Station” · state setEditStation (L1127); <Modal> “dynamic title” · state setDetailTicket (L1142); setShowStationModal( (L353); setShowStationModal( (L638); setShowStationModal( (L1112); setShowStationModal( (L1121)

**Links (0):** None statically detected.

**Service APIs referenced:** `kitchenApi`, `menuItemsApi`, `inventoryApi`

### /orders — Orders

Page source: [OrdersPage.tsx](../ui/src/pages/orders/OrdersPage.tsx) · Component: `OrdersPage` · Module: `pos_orders` · Permission: `Orders`

**Headings:** Orders; Build the ticket; Order items; Price adjustments

**Buttons / actions (26):** New order (L891); unlabeled / dynamic (L928); Cancel (L931); View receipt (L961); Confirm void (L979); Cancel (L980); Void line (L983); Add (L1001); Apply (L1021); Redeem (L1031); Close (L1045); Close (L1113); Retry providers (L1127); Close (L1239); unlabeled / dynamic (L1240); Close (L1253); Close (L1277); unlabeled / dynamic (L1279); Add item (L1363); unlabeled / dynamic (L1378); unlabeled / dynamic (L1380); unlabeled / dynamic (L1385); unlabeled / dynamic (L1415); Retry (L1461); Cancel (L1482); unlabeled / dynamic (L1483)

**Fields (34):** input: Search orders... / Search orders... (L884); select: Status Filter (L886); input: Void reason / Void reason (L978); select: Add Menu Item ID (L996); input: Add Qty / type=number (L1000); input: Gift card code / Gift card code (L1019); input: Loyalty account ID / Loyalty account ID (L1029); select: label association needs visual/runtime review (L1170); input: type={orderForm.paymentMethod === 'card' ? 'text' : 'tel'} (L1185); input: label association needs visual/runtime review (L1201); input: type=number (L1206); input: type=number (L1210); input: type=password (L1214); input: type=email (L1222); input: label association needs visual/runtime review (L1265); select: label association needs visual/runtime review (L1298); select: label association needs visual/runtime review (L1304); input: Name (L1310); select: label association needs visual/runtime review (L1315); input: Street address / Street address (L1338); input: City / City (L1347); input: Region / Region / state (L1348); input: Postal code / Postal code (L1349); input: Country / Country (L1350); input: Delivery notes / Delivery notes (optional) (L1352); select: label association needs visual/runtime review (L1370); input: type=number (L1379); input: No onions, sauce on the side… (L1390); input: 0.00 / type=number (L1407); input: Promotion code / Enter code (L1430); input: 0.00 / type=number (L1439); input: Reason for adjustment (L1443); select: label association needs visual/runtime review (L1451); input: Reason for comp (L1458)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (2):** <Modal> “dynamic title” (L944); <Modal> “dynamic title” (L1071)

**Links (1):** Continue to secure provider checkout → {collectionResult.clientSecret} (L1151)

**Service APIs referenced:** `ordersApi`, `menuItemsApi`, `diningTablesApi`, `staffApi`, `paymentsApi`, `promotionsApi`, `giftCardsApi`, `loyaltyApi`

### /promotions — Promotions

Page source: [PromotionsPage.tsx](../ui/src/pages/promotions/PromotionsPage.tsx) · Component: `PromotionsPage` · Module: `crm_loyalty_giftcards` · Permission: `Promotions`

**Headings:** Promotions

**Buttons / actions (8):** New Promotion (L148); Edit (L181); unlabeled / dynamic (L182); unlabeled / dynamic (L183); Cancel (L210); unlabeled / dynamic (L210); Cancel (L221); unlabeled / dynamic (L221)

**Fields (9):** input: e.g. WELCOME10 (L198); input: label association needs visual/runtime review (L199); select: label association needs visual/runtime review (L201); input: type=number (L204); input: type=datetime-local (L206); input: type=datetime-local (L207); input: type=number (L209); input: label association needs visual/runtime review (L219); input: type=number (L220)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (2):** <Modal> “New Promotion” · state setShowCreate (L195); <Modal> “dynamic title” · state setEditing (L216)

**Links (0):** None statically detected.

**Service APIs referenced:** `promotionsApi`, `venuesApi`

### /payments — Payments

Page source: [PaymentsPage.tsx](../ui/src/pages/payments/PaymentsPage.tsx) · Component: `PaymentsPage` · Module: `pos_orders` · Permission: `Payments`

**Headings:** Payments

**Buttons / actions (9):** Detail (L160); Confirm received (L162); unlabeled / dynamic (L172); Cash/bank refund (L175); Close (L227); Cancel (L250); unlabeled / dynamic (L251); Cancel (L276); unlabeled / dynamic (L277)

**Fields (4):** select: Status Filter (L129); input: label association needs visual/runtime review (L241); select: label association needs visual/runtime review (L267); input: label association needs visual/runtime review (L273)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (3):** <Modal> “Payment Detail” · state setDetailPayment (L193); <Modal> “Confirm Late Provider Payment” · state setConfirmLateSuccessPayment (L235); <Modal> “Record Cash or Bank Refund” · state setManualRefundPayment (L263)

**Links (0):** None statically detected.

**Service APIs referenced:** `paymentsApi`

### /transactions — Transactions

Page source: [IntegrationsPage.tsx](../ui/src/pages/settings/IntegrationsPage.tsx) · Component: `TenantTransactionsPage` · Module: `finance_accounting` · Permission: `TenantPaymentAccounts`

**Headings:** Issued keys; Webhook subscriptions; Recent delivery attempts; Effective templates; Collection and payout balances; Collections; Accounting mappings; Third-party beneficiaries; Default collection-settlement destination; Send external payout; External payout history; Automatic settlement history; Internal transfer history

**Buttons / actions (28):** unlabeled / dynamic (L194); Revoke (L211); Add webhook (L316); unlabeled / dynamic (L330); unlabeled / dynamic (L333); Delete (L334); Refresh (L343); unlabeled / dynamic (L359); Previous (L381); Next (L382); New override (L563); · · v · (L568); unlabeled / dynamic (L601); Preview (L602); Send test (L603); Version history (L604); Revert to default (L605); unlabeled / dynamic (L1029); Check status (L1054); unlabeled / dynamic (L1066); unlabeled / dynamic (L1078); Reconcile accounting (L1136); unlabeled / dynamic (L1218); Cancel (L1221); Edit (L1241); unlabeled / dynamic (L1242); unlabeled / dynamic (L1297); Check status (L1317)

**Fields (27):** input: Night audit integration (L180); select: label association needs visual/runtime review (L184); input: type=datetime-local (L192); input: https://example.com/webhooks/hospitality / type=url (L310); input: * or comma-separated event names (L314); input: label association needs visual/runtime review (L591); select: label association needs visual/runtime review (L593); input: label association needs visual/runtime review (L594); input: label association needs visual/runtime review (L596); input: label association needs visual/runtime review (L597); textarea: label association needs visual/runtime review (L598); textarea: label association needs visual/runtime review (L612); input: {selected.channel === 'Email' ? 'recipient@example.com' : selected.channel === 'Push' ? 'User ID (optional, defaults to you)' : 'User ID (optional, defaults to you)'} (L616); input: type=number (L1065); select: label association needs visual/runtime review (L1090); select: label association needs visual/runtime review (L1118); select: label association needs visual/runtime review (L1171); input: e.g. contractor (L1183); input: e.g. Green Valley Produce (L1188); select: label association needs visual/runtime review (L1192); select: label association needs visual/runtime review (L1202); input: label association needs visual/runtime review (L1211); input: {editingBeneficiaryId ? 'Leave blank to keep saved number' : 'Bank or mobile-money number'} (L1215); select: label association needs visual/runtime review (L1276); input: type=number (L1284); select: label association needs visual/runtime review (L1288); input: label association needs visual/runtime review (L1295)

**Tab candidates (4):** API keys; Webhooks; Notification templates; Sales channels

**Dialogs / popup candidates (2):** <OneTimeSecretModal> “API key created” · state setCreatedKey (L168); <OneTimeSecretModal> “Webhook created” · state setCreatedSecret (L299)

**Links (1):** Payroll → /payroll (L1226)

**Service APIs referenced:** `apiKeysApi`, `webhooksApi`, `notificationTemplatesApi`, `tenantPaymentAccountsApi`, `paymentsApi`, `venuesApi`, `financeApi`

### /payroll — Payroll

Page source: [PayrollPage.tsx](../ui/src/pages/payroll/PayrollPage.tsx) · Component: `PayrollPage` · Module: `payroll_compliance` · Permission: `Payroll`

**Headings:** Payroll calculation rules; Payroll Runs; Payroll filings

**Buttons / actions (16):** Payroll runs (L222); Salary beneficiaries (L231); unlabeled / dynamic (L286); New Payroll Run (L298); Detail (L328); unlabeled / dynamic (L331); Void (L332); Delete (L333); Pay Salaries (L337); Cancel (L374); unlabeled / dynamic (L375); Close (L444); unlabeled / dynamic (L446); unlabeled / dynamic (L495); unlabeled / dynamic (L573); Close (L592)

**Fields (9):** input: type=number (L255); input: type=number (L261); select: label association needs visual/runtime review (L267); input: type=number (L275); input: type=checkbox (L280); input: type=date (L361); input: type=date (L362); select: label association needs visual/runtime review (L366); input: type=date (L387)

**Tab candidates (2):** Payroll runs; Salary beneficiaries

**Dialogs / popup candidates (3):** <Modal> “New Payroll Run” · state setShowCreate (L357); <Modal> “Pay Salary Run” · state setSalaryPaymentRunId (L382); <Modal> “Payroll Run Detail” · state setDetailRunId (L509)

**Links (0):** None statically detected.

**Service APIs referenced:** `payrollApi`

### /reservations — Reservations

Page source: [ReservationsPage.tsx](../ui/src/pages/reservations/ReservationsPage.tsx) · Component: `ReservationsPage` · Module: `tables_reservations` · Permission: `Reservations`

**Headings:** Reservation deposits; Reservation service packages; Availability defaults; Reservations; Secure reservation with a deposit; Deposit and refund history

**Buttons / actions (22):** unlabeled / dynamic (L506); Add package (L519); Edit (L534); Cancel (L599); unlabeled / dynamic (L600); unlabeled / dynamic (L629); unlabeled / dynamic (L642); New Reservation (L661); unlabeled / dynamic (L686); Edit (L688); Confirm (L690); Seat (L691); Complete (L692); No-Show (L693); Cancel (L694); Close (L813); unlabeled / dynamic (L814); Close (L859); Cancel (L880); unlabeled / dynamic (L881); Cancel (L899); unlabeled / dynamic (L900)

**Fields (45):** input: type=checkbox (L470); select: label association needs visual/runtime review (L476); input: type=number (L483); select: label association needs visual/runtime review (L488); input: type=number (L495); input: type=number (L500); input: label association needs visual/runtime review (L543); input: type=number (L546); select: label association needs visual/runtime review (L549); input: e.g. GHS (L554); textarea: label association needs visual/runtime review (L560); input: type=checkbox (L566); input: type=checkbox (L576); input: type=number (L583); select: label association needs visual/runtime review (L588); input: type=number (L614); input: type=number (L622); input: type=date (L637); input: type=number (L638); input: type=time (L639); input: type=time (L640); input: type=number (L641); input: John Smith (L708); input: +1 (555) 123-4567 (L710); input: type=number (L711); input: type=datetime-local (L713); textarea: Allergies, special occasions, seating preferences... (L714); select: label association needs visual/runtime review (L724); select: label association needs visual/runtime review (L745); select: label association needs visual/runtime review (L752); input: 024 000 0000 (L763); input: label association needs visual/runtime review (L766); input: type=email (L771); input: label association needs visual/runtime review (L776); input: type=email (L779); input: label association needs visual/runtime review (L782); input: MM (L786); input: YYYY (L789); input: label association needs visual/runtime review (L792); select: label association needs visual/runtime review (L873); input: label association needs visual/runtime review (L891); input: label association needs visual/runtime review (L893); input: type=number (L894); input: type=datetime-local (L896); textarea: label association needs visual/runtime review (L897)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (4):** <Modal> “New Reservation” · state setShowCreate (L705); <Modal> “Reservation Detail” · state setDetailId (L821); <Modal> “dynamic title” · state setSeatRes (L868); <Modal> “Edit Reservation” · state setEditRes (L888)

**Links (1):** Continue to secure payment → {collectionResult.clientSecret} (L808)

**Service APIs referenced:** `reservationsApi`, `diningTablesApi`, `menuItemsApi`, `venuesApi`, `incentiveEligibilitiesApi`

### /waitlist — Waitlist

Page source: [WaitlistPage.tsx](../ui/src/pages/waitlist/WaitlistPage.tsx) · Component: `WaitlistPage` · Module: `tables_reservations` · Permission: `Waitlist`

**Headings:** Today at this venue

**Buttons / actions (15):** unlabeled / dynamic (L347); Add to Waitlist (L348); Details (L374); Edit (L376); Notify (L379); Seat (L382); Cancel (L385); unlabeled / dynamic (L387); Cancel (L408); unlabeled / dynamic (L409); Cancel (L426); unlabeled / dynamic (L427); Cancel (L444); unlabeled / dynamic (L445); Close (L464)

**Fields (9):** select: label association needs visual/runtime review (L400); input: e.g. John Smith (L419); input: 555-0100 (L420); input: type=number (L422); input: 20 / type=number (L423); input: label association needs visual/runtime review (L437); input: label association needs visual/runtime review (L438); input: type=number (L440); input: type=number (L441)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (8):** <Modal> “dynamic title” · state setSeatTarget (L395); <Modal> “Add to Waitlist” · state setShowModal (L416); <Modal> “Edit Waitlist Entry” · state setEditEntry (L434); <Modal> “Waitlist Entry Details” (L452); setShowModal( (L167); setShowModal( (L348); setShowModal( (L416); setShowModal( (L426)

**Links (0):** None statically detected.

**Service APIs referenced:** `waitlistApi`, `ordersApi`, `reservationsApi`, `hotelPmsApi`, `mealBookingsApi`, `diningTablesApi`

### /tables — Dining Tables

Page source: [TablesPage.tsx](../ui/src/pages/tables/TablesPage.tsx) · Component: `TablesPage` · Module: `tables_reservations` · Permission: `DiningTables, DiningSections`

**Headings:** Floor Plan; Sections / Zones; Server Section Assignments

**Buttons / actions (18):** unlabeled / dynamic (L292); Add Table (L295); Edit (L317); unlabeled / dynamic (L318); Free (L321); Seat (L322); Reserve (L323); Release (L337); unlabeled / dynamic (L353); Cancel (L354); unlabeled / dynamic (L367); unlabeled / dynamic (L368); Assign / Replace for Date (L402); Cancel (L438); unlabeled / dynamic (L439); Remove photo (L463); Cancel (L476); unlabeled / dynamic (L477)

**Fields (14):** select: Section Filter (L287); input: type=checkbox (L307); input: Section name (e.g. Patio, Bar) / Section name (e.g. Patio, Bar) (L352); input: type=date (L383); select: label association needs visual/runtime review (L389); select: label association needs visual/runtime review (L396); input: e.g. Table 11 (L423); input: type=number (L424); select: label association needs visual/runtime review (L427); input: type=file (L434); input: label association needs visual/runtime review (L449); input: type=number (L450); select: label association needs visual/runtime review (L453); input: type=file (L460)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (7):** <Modal> “Add Dining Table” · state setShowModal (L420); <Modal> “Edit Table” · state setEditTable (L446); setShowModal( (L118); setShowModal( (L125); setShowModal( (L295); setShowModal( (L420); setShowModal( (L438)

**Links (0):** None statically detected.

**Service APIs referenced:** `diningTablesApi`, `diningSectionsApi`, `staffApi`

### /customers — Customers

Page source: [CustomersPage.tsx](../ui/src/pages/customers/CustomersPage.tsx) · Component: `CustomersPage` · Module: `crm_loyalty_giftcards` · Permission: `Customers`

**Buttons / actions (7):** Search (L135); Add Customer (L137); Previous (L184); Next (L192); Close customer details (L210); Cancel (L275); unlabeled / dynamic (L276)

**Fields (11):** input: Search by name, email, or phone... / Search by name, email, or phone... / type=text (L127); input: type=checkbox (L224); input: type=checkbox (L234); input: First name / First name * (L255); input: Last name / Last name * (L256); input: Email / Email / type=email (L258); input: Phone / Phone (L259); input: type=checkbox (L264); input: type=checkbox (L268); input: Tags (comma-separated, e.g. VIP,Regular) / Tags (comma-separated, e.g. VIP,Regular) (L272); textarea: Notes / Notes (L273)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (6):** <Modal> “Add Customer” · state setShowModal (L251); role="dialog" “” (L207); setShowModal( (L47); setShowModal( (L137); setShowModal( (L251); setShowModal( (L275)

**Links (0):** None statically detected.

**Service APIs referenced:** `customersApi`

### /customer-communications — Customer Communications

Page source: [CustomerCommunicationsPage.tsx](../ui/src/pages/customers/CustomerCommunicationsPage.tsx) · Component: `CustomerCommunicationsPage` · Module: `crm_loyalty_giftcards` · Permission: `Customers`

**Headings:** Customer communications; Create campaign or individual message; Recent campaigns

**Buttons / actions (3):** Search (L173); Toggle visible (L174); unlabeled / dynamic (L205)

**Fields (10):** input: label association needs visual/runtime review (L119); input: type=checkbox (L125); input: type=checkbox (L129); input: label association needs visual/runtime review (L139); textarea: label association needs visual/runtime review (L144); input: recipient-mode / type=radio (L150); input: recipient-mode / type=radio (L154); select: Source (L162); input: Search recipients / Search recipients (L167); input: type=checkbox (L186)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `customerCommunicationsApi`

### /loyalty — Loyalty

Page source: [LoyaltyPage.tsx](../ui/src/pages/loyalty/LoyaltyPage.tsx) · Component: `LoyaltyPage` · Module: `crm_loyalty_giftcards` · Permission: `Loyalty`

**Headings:** Loyalty Programs; — Members

**Buttons / actions (10):** Create Program (L127); Enroll Customer (L176); Earn (L197); Redeem (L200); Transactions (L203); Refresh (L218); Cancel (L265); unlabeled / dynamic (L266); Cancel (L279); unlabeled / dynamic (L280)

**Fields (5):** input: Program name / Program name * (L249); input: type=number (L253); input: type=number (L257); input: type=number (L261); input: Customer ID / Customer ID (L276)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (2):** <Modal> “Create Loyalty Program” · state setShowCreateProgram (L247); <Modal> “Enroll Customer” · state setShowEnroll (L274)

**Links (0):** None statically detected.

**Service APIs referenced:** `loyaltyApi`

### /gift-cards — Gift Cards

Page source: [GiftCardsPage.tsx](../ui/src/pages/gift-cards/GiftCardsPage.tsx) · Component: `GiftCardsPage` · Module: `crm_loyalty_giftcards` · Permission: `GiftCards`

**Buttons / actions (12):** Issue Gift Card (L153); Redeem (L154); Details (L177); Refund balance (L179); Void (L186); Cancel (L220); unlabeled / dynamic (L221); Cancel (L236); unlabeled / dynamic (L237); Cancel (L259); unlabeled / dynamic (L260); Close (L299)

**Fields (12):** input: type=number (L202); select: label association needs visual/runtime review (L205); input: Purchaser name / Purchaser name (L211); input: Purchaser email / Purchaser email / type=email (L212); input: Recipient name / Recipient name (L215); input: Recipient email / Recipient email / type=email (L216); textarea: Message (optional) / Message (optional) (L218); input: Gift card code / Gift card code * (L230); input: type=number (L233); input: type=number (L247); select: label association needs visual/runtime review (L250); input: label association needs visual/runtime review (L256)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (4):** <Modal> “Issue Gift Card” · state setShowCreate (L198); <Modal> “Redeem Gift Card” · state setShowRedeem (L228); <Modal> “Refund Gift Card Balance” · state setShowRefund (L244); <Modal> “Gift Card Details” (L267)

**Links (0):** None statically detected.

**Service APIs referenced:** `giftCardsApi`

### /deliveries — Deliveries

Page source: [DeliveriesPage.tsx](../ui/src/pages/deliveries/DeliveriesPage.tsx) · Component: `DeliveriesPage` · Module: `delivery_fulfillment` · Permission: `Deliveries`

**Headings:** Rider applications; Assign Rider — Order #

**Buttons / actions (12):** New Delivery (L212); unlabeled / dynamic (L228); Approve (L236); Decline (L237); Details (L289); Assign Rider / Driver (L291); → (L296); Cancel (L383); unlabeled / dynamic (L384); Close (L418); Cancel (L446); unlabeled / dynamic (L447)

**Fields (7):** select: label association needs visual/runtime review (L253); select: label association needs visual/runtime review (L351); input: Street, city, notes... (L373); select: label association needs visual/runtime review (L376); select: label association needs visual/runtime review (L430); select: label association needs visual/runtime review (L436); input: Staff member ID (L443)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (8):** <Modal> “New Delivery” · state setShowCreate (L341); <Modal> “Delivery Details” (L397); role="dialog" “Assign Rider — Order #” (L427); setAssignModal( (L58); setAssignModal( (L154); setAssignModal( (L291); setAssignModal( (L426); setAssignModal( (L446)

**Links (0):** None statically detected.

**Service APIs referenced:** `deliveriesApi`, `ordersApi`

### /suppliers — Suppliers

Page source: [SuppliersPage.tsx](../ui/src/pages/suppliers/SuppliersPage.tsx) · Component: `SuppliersPage` · Module: `procurement_suppliers` · Permission: `Suppliers`

**Headings:** Create requisition; Requested items; Approval inbox; Submit supplier beneficiary change; Approval delegation

**Buttons / actions (31):** Suppliers ( ) (L439); Purchase Orders ( ) (L442); Requisitions ( ) (L445); Approvals ( ) (L448); Beneficiaries (L451); Delegations (L454); Add line (L484); unlabeled / dynamic (L506); unlabeled / dynamic (L513); Submit for approval (L533); Refresh inbox (L547); Approve (L560); Reject (L567); unlabeled / dynamic (L604); Approve (L618); Reject (L620); unlabeled / dynamic (L650); End delegation (L658); Add Supplier (L677); New PO (L710); Submit (L732); Receive (L737); Cancel (L742); Cancel (L774); unlabeled / dynamic (L775); + Add line (L807); Remove purchase order line (L818); Cancel (L825); unlabeled / dynamic (L826); Cancel (L874); unlabeled / dynamic (L875)

**Fields (39):** input: Requisition title / Requisition title (L467); select: Requisition currency (L469); input: Department / Department (L474); input: Cost centre / Cost centre (L476); input: Requisition notes / Notes (optional) (L478); select: label association needs visual/runtime review (L490); input: Description (L497); input: Quantity / type=number (L499); input: Estimated unit cost / type=number (L501); input: Budget code (L504); input: Reason required to reject (L564); select: Beneficiary supplier (L579); select: Beneficiary action (L583); input: Beneficiary label (L587); input: Provider (L589); input: Partner code (L591); select: Beneficiary account type (L593); input: Account name (L597); input: Account number (L599); input: Currency (L601); select: Delegator (L637); select: Delegate (L641); input: Delegation valid from / type=datetime-local (L645); input: Delegation valid to / type=datetime-local (L647); input: Supplier name / Supplier name * (L766); input: Contact name / Contact name (L767); input: Email / Email / type=email (L769); input: Phone / Phone (L770); input: Address / Address (L772); select: Approved requisition (L786); select: Purchase order supplier (L794); input: type=date (L800); input: Notes / Notes (L802); select: Line inventory Item ID (L811); input: Line quantity Ordered / Qty / type=number (L815); input: Line unit Cost / Cost / type=number (L816); input: type=number (L847); input: type=number (L855); input: label association needs visual/runtime review (L863)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (3):** <Modal> “Add Supplier” · state setShowCreateSupplier (L764); <Modal> “New Purchase Order” · state setShowCreatePO (L783); <Modal> “dynamic title” · state setReceiptOrder (L833)

**Links (1):** Finance &gt; Workflows → /finance (L749)

**Service APIs referenced:** `suppliersApi`, `venuesApi`, `inventoryApi`, `authApi`

### /finance — Finance

Page source: [FinancePage.tsx](../ui/src/pages/finance/FinancePage.tsx) · Component: `FinancePage` · Module: `finance_accounting` · Permission: `Finance`

**Headings:** Create and post journal; Journal entries; Tenant accounting settings; Propose effective-dated FX rate; Trial balance · to ·; Period data readiness; Ledger integrity audit; Audit findings; Audit plan; Findings and management actions; Evidence register

**Buttons / actions (35):** unlabeled / dynamic (L484); Remove line (L542); Add line (L547); Post journal (L548); Post (L567); Delete (L568); Reverse (L569); Confirm (L575); Cancel (L576); Previous (L587); Next (L588); Add account (L606); unlabeled / dynamic (L618); Create period (L631); Close (L640); Lock (L641); Confirm (L645); Cancel (L646); Reopen (L647); Save settings (L689); Submit for approval (L700); Approve (L708); Reject (L708); Run report (L721); Evaluate readiness (L763); Run audit (L867); Track as audit finding (L917); Create audit plan (L955); Mark complete (L970); Independent sign-off (L971); Record finding (L1012); Independent sign-off (L1030); Record management response (L1044); Verify action and mark resolved (L1049); Link evidence (L1090)

**Fields (49):** select: label association needs visual/runtime review (L472); input: type=date (L518); input: label association needs visual/runtime review (L521); select: label association needs visual/runtime review (L528); input: type=number (L534); input: type=number (L537); input: label association needs visual/runtime review (L540); input: Reversal Date / type=date (L573); input: Reason for reversal / Reason for reversal (L574); input: Account code / Code (L600); input: Account name / Account name (L601); select: Account type (L602); select: Normal balance (L605); select: Parent account (L607); input: type=date (L629); input: type=date (L630); input: Reason required / Reason required (L644); select: label association needs visual/runtime review (L664); select: label association needs visual/runtime review (L665); select: label association needs visual/runtime review (L666); input: type=number (L667); select: label association needs visual/runtime review (L670); select: label association needs visual/runtime review (L671); select: label association needs visual/runtime review (L675); select: label association needs visual/runtime review (L682); select: Source currency code (L696); input: type=number (L697); input: Rate effective from date / type=date (L698); input: Rate source / Rate source (L699); input: type=date (L719); input: type=date (L720); select: label association needs visual/runtime review (L749); input: label association needs visual/runtime review (L940); input: type=date (L943); input: type=date (L946); input: type=date (L949); textarea: label association needs visual/runtime review (L952); input: label association needs visual/runtime review (L986); select: label association needs visual/runtime review (L989); select: label association needs visual/runtime review (L995); select: label association needs visual/runtime review (L1000); input: type=date (L1006); textarea: label association needs visual/runtime review (L1009); textarea: label association needs visual/runtime review (L1037); input: label association needs visual/runtime review (L1069); input: label association needs visual/runtime review (L1072); select: label association needs visual/runtime review (L1075); select: label association needs visual/runtime review (L1081); textarea: label association needs visual/runtime review (L1087)

**Tab candidates (9):** Journal ledger; Chart of accounts; Accounting periods; FX & settings; Trial balance; AR/AP & banking; Data readiness; Planning; Financial audit

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** icon / dynamic → {evidence.reference} (L1097)

**Service APIs referenced:** `venuesApi`, `financeApi`

### /audit-log — Audit Log

Page source: [AuditLogsPage.tsx](../ui/src/pages/audit/AuditLogsPage.tsx) · Component: `AuditLogsPage` · Module: `audit_compliance_logs` · Permission: `AuditLogs`

**Headings:** Access restricted; Audit log

**Buttons / actions (4):** Apply filters (L101); Clear (L102); Previous (L160); Next (L161)

**Fields (5):** input: e.g. hotel_reservations (L77); input: UUID (L82); input: UUID (L87); input: type=datetime-local (L92); input: type=datetime-local (L97)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `auditLogsApi`

### /hotel — Hotel PMS

Page source: [HotelPmsPage.tsx](../ui/src/pages/hotel/HotelPmsPage.tsx) · Component: `HotelPmsPage` · Module: `hotel_pms` · Permission: `HotelPms`

**Headings:** Hotel PMS; Room types; Rooms; Rate plans and effective-dated rates; Charge codes and ledger mapping; Tax and service-charge rules; Book a room; Guest profiles; Reservations; Modify reservation ·; Housekeeping tasks; Guest folio; Folio windows; Charges; Payments, deposit application, and refunds; Adjustment and void approval; Settle and close folio; Night audit and PMS reports; Arrivals and departures; In-house guests; Revenue by charge code; Cancellations and no-shows; Housekeeping productivity; Manager flash report; Night audit history

**Buttons / actions (50):** Dismiss error (L1144); Dismiss message (L1150); unlabeled / dynamic (L1186); Refresh (L1192); unlabeled / dynamic (L1219); Cancel (L1222); Edit (L1237); Add room (L1261); Add rate plan (L1314); unlabeled / dynamic (L1371); Cancel edit (L1372); Edit (L1386); Delete (L1387); Add charge code (L1416); Add rule (L1459); unlabeled / dynamic (L1591); Add guest (L1612); Save guest profile (L1637); Add corporate account (L1649); Save mapping (L1660); Add group (L1675); Merge profiles (L1690); unlabeled / dynamic (L1733); Collect deposit (L1780); Edit (L1789); Assign (L1804); {!reservation.roomId ? 'Assign a room before check-in' : undefined} (L1807); Cancel (L1808); No-show (L1809); Move (L1824); Check out (L1825); Cancel edit (L1839); Save reservation changes (L1850); Add task (L1872); Mark (L1887); Return to service (L1892); Add window (L1963); Post charge (L1995); Select for void (L2013); Transfer (L2046); Apply to receivable (L2097); Post payment (L2118); Post refund (L2135); Submit for independent approval (L2174); Approve (L2192); Reject (L2193); City-ledger AR invoice (L2212); Close settled folio (L2215); Refresh reports (L2237); unlabeled / dynamic (L2238)

**Fields (126):** input: label association needs visual/runtime review (L1213); input: type=number (L1214); input: type=number (L1215); input: type=number (L1216); input: label association needs visual/runtime review (L1217); select: label association needs visual/runtime review (L1248); input: label association needs visual/runtime review (L1252); input: label association needs visual/runtime review (L1253); input: label association needs visual/runtime review (L1254); input: type=file (L1255); select: label association needs visual/runtime review (L1256); input: type=file (L1277); select: Room status (L1287); input: label association needs visual/runtime review (L1310); input: label association needs visual/runtime review (L1311); input: type=date (L1312); input: type=date (L1313); input: type=number (L1323); select: label association needs visual/runtime review (L1324); input: type=number (L1330); select: label association needs visual/runtime review (L1332); input: type=number (L1338); select: label association needs visual/runtime review (L1344); input: type=number (L1347); select: label association needs visual/runtime review (L1348); input: type=number (L1353); select: label association needs visual/runtime review (L1358); select: label association needs visual/runtime review (L1362); input: type=number (L1366); input: type=date (L1367); input: type=date (L1368); input: type=number (L1369); input: label association needs visual/runtime review (L1403); input: label association needs visual/runtime review (L1404); select: label association needs visual/runtime review (L1405); select: label association needs visual/runtime review (L1410); input: type=checkbox (L1414); input: type=checkbox (L1415); select: label association needs visual/runtime review (L1435); select: label association needs visual/runtime review (L1439); select: label association needs visual/runtime review (L1448); select: label association needs visual/runtime review (L1451); input: type=number (L1454); input: type=number (L1455); input: type=date (L1456); input: type=date (L1457); input: type=checkbox (L1458); select: label association needs visual/runtime review (L1479); select: label association needs visual/runtime review (L1483); select: label association needs visual/runtime review (L1487); select: label association needs visual/runtime review (L1491); input: type=date (L1495); input: type=date (L1496); input: type=number (L1497); input: type=number (L1498); select: label association needs visual/runtime review (L1499); select: label association needs visual/runtime review (L1530); select: label association needs visual/runtime review (L1537); input: label association needs visual/runtime review (L1550); input: label association needs visual/runtime review (L1554); input: type=email (L1560); input: label association needs visual/runtime review (L1566); input: type=email (L1570); input: label association needs visual/runtime review (L1574); input: label association needs visual/runtime review (L1578); input: label association needs visual/runtime review (L1579); input: label association needs visual/runtime review (L1580); input: label association needs visual/runtime review (L1608); input: label association needs visual/runtime review (L1609); input: type=email (L1610); input: label association needs visual/runtime review (L1611); input: Search name, email, or phone (L1622); select: label association needs visual/runtime review (L1624); select: label association needs visual/runtime review (L1628); textarea: label association needs visual/runtime review (L1632); input: label association needs visual/runtime review (L1642); input: label association needs visual/runtime review (L1643); input: type=email (L1644); select: label association needs visual/runtime review (L1645); select: Account ID (L1656); input: label association needs visual/runtime review (L1669); input: label association needs visual/runtime review (L1670); select: label association needs visual/runtime review (L1671); select: label association needs visual/runtime review (L1682); select: label association needs visual/runtime review (L1686); select: Hotel deposit clearing asset account (L1702); select: Hotel deposit liability charge code (L1713); select: Deposit payment method (L1723); select: Move Room ID (L1792); select: Move Room ID (L1812); input: type=date (L1842); input: type=date (L1843); select: label association needs visual/runtime review (L1844); input: type=number (L1848); input: type=number (L1849); select: label association needs visual/runtime review (L1865); select: label association needs visual/runtime review (L1869); select: label association needs visual/runtime review (L1914); input: label association needs visual/runtime review (L1962); select: label association needs visual/runtime review (L1982); select: label association needs visual/runtime review (L1986); input: type=date (L1990); input: label association needs visual/runtime review (L1991); input: type=number (L1992); input: label association needs visual/runtime review (L1993); select: Transfer charge to window (L2024); input: Transfer reason / Reason (L2036); select: label association needs visual/runtime review (L2088); input: type=number (L2096); select: label association needs visual/runtime review (L2103); input: type=number (L2107); select: label association needs visual/runtime review (L2109); select: label association needs visual/runtime review (L2114); select: label association needs visual/runtime review (L2125); input: type=number (L2133); input: label association needs visual/runtime review (L2134); select: label association needs visual/runtime review (L2149); select: label association needs visual/runtime review (L2154); select: label association needs visual/runtime review (L2158); input: Enter amount (+/-) / type=number (L2163); select: label association needs visual/runtime review (L2166); input: Describe the adjustment (L2172); input: Required for approval (L2173); input: Decision or rejection reason / Decision note / rejection reason (L2191); input: type=date (L2208); input: type=date (L2235)

**Tab candidates (6):** Reservations; Rooms; Housekeeping; Property setup; Folios; Night audit & reports

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** Continue to secure provider checkout → {reservationPaymentResult.clientSecret} (L1164)

**Service APIs referenced:** `venuesApi`, `hotelPmsApi`, `financeApi`, `customersApi`

### /tourism — Tourism

Page source: [TourismDashboardPage.tsx](../ui/src/pages/tourism/TourismDashboardPage.tsx) · Component: `TourismDashboardPage` · Module: `tourism_erp` · Permission: `action-level permission`

**Buttons / actions (1):** Refresh (L55)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `tourismApi`

### /tourism-partner — Tourism Partners

Page source: [TourismPartnerPage.tsx](../ui/src/pages/tourism/TourismPartnerPage.tsx) · Component: `TourismPartnerPage` · Module: `tourism_erp` · Permission: `TourismPartner`

**Headings:** Tourism partner portal; Your tourism partner account is not linked yet

**Buttons / actions (2):** unlabeled / dynamic (L37); Try again (L52)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `tourismPartnerApi`

### /tax-rates — Tax Rates

Page source: [TaxRatesPage.tsx](../ui/src/pages/tax-rates/TaxRatesPage.tsx) · Component: `TaxRatesPage` · Module: `finance_accounting` · Permission: `TaxRates`

**Headings:** Tax Rates

**Buttons / actions (4):** Add Tax Rate (L77); Deactivate (L95); Cancel (L126); unlabeled / dynamic (L126)

**Fields (2):** input: e.g. Alcohol, Food, General. Leave empty for default. (L124); input: e.g. 8.5 / type=number (L125)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (5):** <Modal> “Add Tax Rate” · state setShowModal (L121); setShowModal( (L31); setShowModal( (L77); setShowModal( (L121); setShowModal( (L126)

**Links (0):** None statically detected.

**Service APIs referenced:** `taxRatesApi`

### /meal-booking/* — Meal Booking

Page source: [MealBookingPage.tsx](../ui/src/pages/meal-booking/MealBookingPage.tsx) · Component: `MealBookingPage` · Module: `corporate_meal_portal` · Permission: `ContractEntities, MealPortal, ContractMealPlans, MealTypeOptions`

**Headings:** Meal Booking; No contract entities yet; Entity Configuration; Recent Orders

**Buttons / actions (3):** New Entity (L105); unlabeled / dynamic (L115); Create First Entity (L132)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (1):** <EntityFormModal> (L251)

**Links (11):** Contract Plans → plans (L96); Meal Types → meal-types (L99); Kitchen Report → kitchen (L102); Members total → dynamic destination (L170); Orders today → dynamic destination (L174); Schedules Menu planning → schedules (L178); Access Links Ordering portal → dynamic destination (L182); Credit & Ledger Deposit, view transactions → dynamic destination (L190); Kitchen Summary Production report → kitchen (L194); Invoices Generate and manually record Postpaid invoices → dynamic destination (L200); View all → dynamic destination (L210)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /reports — Reports

Page source: [ReportsPage.tsx](../ui/src/pages/reports/ReportsPage.tsx) · Component: `ReportsPage` · Module: `reporting_analytics` · Permission: `Reporting`

**Headings:** Revenue by Item (top 10); Sales by Item; Labor Cost Analysis; Hourly Sales; Daily sales and order trend; Staff Performance; Top Customers by LTV; Low Stock Items ( ); Saved Reports

**Buttons / actions (6):** unlabeled / dynamic (L166); unlabeled / dynamic (L172); unlabeled / dynamic (L180); Refresh (L339); Load (L341); Delete (L341)

**Fields (6):** input: Dates from / type=date (L153); input: Dates to / type=date (L155); input: type=number (L157); input: type=number (L158); input: Report name (L171); select: Export format (L175)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `venuesApi`, `reportsApi`

### /settings — Settings

Page source: [SettingsPage.tsx](../ui/src/pages/settings/SettingsPage.tsx) · Component: `SettingsPage` · Module: `none` · Permission: `action-level permission`

**Headings:** Appearance; Tax Rates; More business settings

**Buttons / actions (7):** unlabeled / dynamic (L62); unlabeled / dynamic (L120); Cancel (L121); Add Category Rate (L124); unlabeled / dynamic (L168); Cancel (L169); % (L172)

**Fields (3):** input: Category (leave empty for default) / Category (leave empty for default) (L114); input: New tax rate percentage / 8.25 / type=number (L117); input: type=number (L165)

**Tab candidates (3):** Light; Dark; System

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Integrations & operations API keys, webhooks, notification templates, and payment-provider balances. → /settings/integrations (L135); Subscription & billing Compare plans, manage subscription payment, and review invoices. → /settings/billing (L140)

**Service APIs referenced:** `taxRatesApi`

### /settings/profile — User Profile

Page source: [UserProfilePage.tsx](../ui/src/pages/settings/UserProfilePage.tsx) · Component: `UserProfilePage` · Module: `none` · Permission: `not declared on route`

**Headings:** My profile

**Buttons / actions (1):** unlabeled / dynamic (L92)

**Fields (1):** input: type=file (L80)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /settings/integrations — Integrations

Page source: [IntegrationsPage.tsx](../ui/src/pages/settings/IntegrationsPage.tsx) · Component: `IntegrationsPage` · Module: `none` · Permission: `WebhookSubscriptions, StorefrontChannels`

**Headings:** Integrations & operations

**Buttons / actions (1):** unlabeled / dynamic (L70)

**Fields (0):** None statically detected.

**Tab candidates (4):** API keys; Webhooks; Notification templates; Sales channels

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /settings/billing — Subscription & Billing

Page source: [SubscriptionPage.tsx](../ui/src/pages/settings/SubscriptionPage.tsx) · Component: `SubscriptionPage` · Module: `none` · Permission: `not declared on route`

**Headings:** Subscription & billing; Subscription & billing; Subscription & billing; Available plans; Module entitlements; Add-on services; Usage (tracked, not auto-charged); Invoice history

**Buttons / actions (11):** unlabeled / dynamic (L434); Undo scheduled cancellation (L444); Cancel scheduled change (L454); unlabeled / dynamic (L464); unlabeled / dynamic (L521); {listedPrice != null && price != null && price )} venues · staff {!!plan.moduleKeys?.length && ( )} (L558); unlabeled / dynamic (L700); unlabeled / dynamic (L739); unlabeled / dynamic (L781); unlabeled / dynamic (L818); Refresh (L856)

**Fields (14):** input: type=checkbox (L418); select: label association needs visual/runtime review (L478); select: label association needs visual/runtime review (L497); input: type=tel (L504); input: type=email (L511); select: label association needs visual/runtime review (L616); input: type=checkbox (L623); select: label association needs visual/runtime review (L639); select: label association needs visual/runtime review (L659); input: type=tel (L666); input: type=email (L673); input: type=checkbox (L687); select: label association needs visual/runtime review (L809); input: label association needs visual/runtime review (L816)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (1):** Continue to secure payment → {paymentUrl} (L362)

**Service APIs referenced:** `tenantSubscriptionApi`

### /settings/users — User Access

Page source: [UserAccessPage.tsx](../ui/src/pages/settings/UserAccessPage.tsx) · Component: `UserAccessPage` · Module: `staff_hr_access` · Permission: `action-level permission`

**Headings:** Tenant users; Application roles; Linked staff profile

**Buttons / actions (11):** unlabeled / dynamic (L357); User roles (L364); Roles & permissions (L370); account · (L395); unlabeled / dynamic (L427); Rename (L437); Delete (L438); unlabeled / dynamic (L458); Reset (L510); unlabeled / dynamic (L547); unlabeled / dynamic (L569)

**Fields (8):** input: staff@example.com / type=email (L335); input: Search tenant users / Search email or role (L385); input: e.g. Night Auditor (L425); input: label association needs visual/runtime review (L435); select: label association needs visual/runtime review (L449); input: Controller, action, or method (L455); select: label association needs visual/runtime review (L505); select: label association needs visual/runtime review (L557)

**Tab candidates (2):** User roles; Roles & permissions

**Dialogs / popup candidates (1):** <Modal> “{selectedAccount.email}” · state setSelectedAccount (L528)

**Links (0):** None statically detected.

**Service APIs referenced:** `authApi`, `staffApi`, `userAccessApi`

### /settings/security — Security

Page source: [SecuritySettingsPage.tsx](../ui/src/pages/settings/SecuritySettingsPage.tsx) · Component: `SecuritySettingsPage` · Module: `none` · Permission: `Mfa, OAuth`

**Headings:** Security; Authenticator app (TOTP); Connected sign-in providers

**Buttons / actions (8):** I've saved these codes (L174); Disable (L191); Enable (L193); Regenerate backup codes (L198); Confirm (L224); Confirm (L240); unlabeled / dynamic (L256); Unlink (L276)

**Fields (2):** input: 6-digit code / 6-digit code (L217); input: Current password / Current password / type=password (L233)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /settings/notifications — Notifications

Page source: [NotificationPreferencesPage.tsx](../ui/src/pages/settings/NotificationPreferencesPage.tsx) · Component: `NotificationPreferencesPage` · Module: `none` · Permission: `Notifications`

**Headings:** Notification Preferences

**Buttons / actions (0):** None statically detected.

**Fields (1):** input: type=checkbox (L86)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** `notificationsApi`

### /storefront/registrations — Storefront Signups

Page source: [StorefrontRegistrationsPage.tsx](../ui/src/pages/storefront/StorefrontRegistrationsPage.tsx) · Component: `StorefrontRegistrationsPage` · Module: `storefront_online_ordering` · Permission: `StorefrontRegistrationFiles, StorefrontAdmin`

**Headings:** Storefront registrations

**Buttons / actions (7):** unlabeled / dynamic (L114); · · (L142); Confirm rejection (L179); Cancel (L181); unlabeled / dynamic (L186); Reject (L190); Download (L244)

**Fields (1):** textarea: Reason (shown to the applicant's team, required) / Reason (shown to the applicant's team, required) (L173)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (0):** None statically detected.

**Service APIs referenced:** No direct `lib/services` API import detected.

### /storefront — Storefront Dashboard

Page source: [StorefrontDashboardPage.tsx](../ui/src/pages/storefront/StorefrontDashboardPage.tsx) · Component: `StorefrontDashboardPage` · Module: `storefront_online_ordering` · Permission: `StorefrontAdmin`

**Headings:** Subscriber overview; Signup activity; Recent subscribers

**Buttons / actions (1):** unlabeled / dynamic (L119)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (5):** Review signups → /storefront/registrations (L65); Storefront operations → /storefront/operations (L68); Manage signups → /storefront/registrations (L113); Review customer signups Verify submitted details and approve eligible accounts. → /storefront/registrations (L159); Open storefront operations Manage customer orders, recurring templates, and team activity. → /storefront/operations (L166)

**Service APIs referenced:** `storefrontAdminApi`

### /storefront/operations — Storefront Operations, Storefront Setup

Page source: [StorefrontOperationsPage.tsx](../ui/src/pages/storefront/StorefrontOperationsPage.tsx) · Component: `StorefrontOperationsPage` · Module: `storefront_online_ordering` · Permission: `StorefrontAdmin, StorefrontOrders, StorefrontSettings`

**Headings:** Storefront operations; Customer accounts; Orders; Templates; Team summary; Team members; Team invites; Meal orders; Invoices

**Buttons / actions (4):** · · (L146); Suspend (L200); Reactivate (L200); Revoke (L210)

**Fields (0):** None statically detected.

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Operations → /storefront/operations (L42); Storefront setup → /storefront/operations?tab=setup (L51)

**Service APIs referenced:** No direct `lib/services` API import detected.

### /storefront/settings — Storefront Settings

Page source: [StorefrontSettingsPage.tsx](../ui/src/pages/storefront/StorefrontSettingsPage.tsx) · Component: `StorefrontSettingsPage` · Module: `storefront_online_ordering` · Permission: `action-level permission`

**Headings:** Storefront setup; Customer policies; Contact; Ordering

**Buttons / actions (1):** unlabeled / dynamic (L276)

**Fields (25):** input: your-store (L175); input: Shown instead of your tenant name (L179); input: label association needs visual/runtime review (L180); textarea: A short message shown beneath your shop name (L181); textarea: label association needs visual/runtime review (L182); input: type=file (L185); input: label association needs visual/runtime review (L189); input: Brand colour picker / type=color (L194); input: Brand colour hex value / #2563eb (L195); input: type=file (L200); input: https://… / type=text (L204); input: type=file (L208); input: https://… / type=text (L212); select: label association needs visual/runtime review (L216); select: label association needs visual/runtime review (L226); textarea: A closing message or additional customer information (L237); textarea: label association needs visual/runtime review (L240); textarea: label association needs visual/runtime review (L244); input: label association needs visual/runtime review (L252); input: type=email (L253); input: label association needs visual/runtime review (L255); input: Mon–Fri 8am–9pm, Sat 10am–6pm (L256); input: type=number (L262); input: type=checkbox (L264); input: label association needs visual/runtime review (L268)

**Tab candidates (0):** None statically detected.

**Dialogs / popup candidates (0):** None statically detected.

**Links (2):** Preview customer storefront → {storefrontUrl} (L145); Menu items → /menu (L149)

**Service APIs referenced:** No direct `lib/services` API import detected.

## Screens and embedded page files without direct routes

These files may render as tabs, panels, modals, or tests within a routed screen. They are intentionally listed for design review; tests are not screens.

- [RoleDashboard.tsx](../ui/src/pages/dashboard/RoleDashboard.tsx)
- [FinancePlanningPanel.tsx](../ui/src/pages/finance/FinancePlanningPanel.tsx)
- [FinanceWorkflows.tsx](../ui/src/pages/finance/FinanceWorkflows.tsx)
- [AccessLinksPage.tsx](../ui/src/pages/meal-booking/AccessLinksPage.tsx)
- [ContractMealPlansPage.tsx](../ui/src/pages/meal-booking/ContractMealPlansPage.tsx)
- [EntityAdminWorkspace.tsx](../ui/src/pages/meal-booking/EntityAdminWorkspace.tsx)
- [EntityContractProposalsPanel.tsx](../ui/src/pages/meal-booking/EntityContractProposalsPanel.tsx)
- [EntityFormModal.tsx](../ui/src/pages/meal-booking/EntityFormModal.tsx)
- [EntityInvoicesPage.tsx](../ui/src/pages/meal-booking/EntityInvoicesPage.tsx)
- [EntityMembersPage.tsx](../ui/src/pages/meal-booking/EntityMembersPage.tsx)
- [EntityOrdersPage.tsx](../ui/src/pages/meal-booking/EntityOrdersPage.tsx)
- [KitchenSummaryPage.tsx](../ui/src/pages/meal-booking/KitchenSummaryPage.tsx)
- [MealTypesPage.tsx](../ui/src/pages/meal-booking/MealTypesPage.tsx)
- [SchedulesPage.tsx](../ui/src/pages/meal-booking/SchedulesPage.tsx)
- [OrderSplitsPanel.tsx](../ui/src/pages/orders/OrderSplitsPanel.tsx)
- [PayrollCompliance.tsx](../ui/src/pages/payroll/PayrollCompliance.tsx)
- [SalaryBeneficiariesTab.tsx](../ui/src/pages/payroll/SalaryBeneficiariesTab.tsx)
- [PlatformAdminLayout.tsx](../ui/src/pages/platform-admin/PlatformAdminLayout.tsx)
- [PlatformStorefrontChannelsPanel.tsx](../ui/src/pages/platform-admin/PlatformStorefrontChannelsPanel.tsx)
- [StorefrontChannelsPanel.tsx](../ui/src/pages/settings/StorefrontChannelsPanel.tsx)
- [StorefrontPageBuilderEditor.tsx](../ui/src/pages/storefront/StorefrontPageBuilderEditor.tsx)
- [TourismFleetPanel.tsx](../ui/src/pages/tourism/TourismFleetPanel.tsx)
- [TourismPackagesPanel.tsx](../ui/src/pages/tourism/TourismPackagesPanel.tsx)
- [TourismPartnersPanel.tsx](../ui/src/pages/tourism/TourismPartnersPanel.tsx)

## Complete frontend TSX component/control index

This file-level pass includes routed files, embedded panels, shared components, and shell/provider sources. Routed-page details above are more screen-specific; this section ensures controls in co-located and shared code are not omitted.

| Source file | Exported components | Buttons / actions | Fields | Tabs | Popups | Service clients |
|---|---|---|---|---|---|---|
| [App.tsx](../ui/src/App.tsx) | App | — | — | — | — | — |
| [DeliveryTrackingMap.tsx](../ui/src/components/DeliveryTrackingMap.tsx) | DeliveryTrackingMap | — | — | — | — | — |
| [PermissionGate.tsx](../ui/src/components/authorization/PermissionGate.tsx) | PermissionGate | — | — | — | — | — |
| [ModuleGate.tsx](../ui/src/components/entitlements/ModuleGate.tsx) | ModuleAccessNotice, ModuleGate | — | — | — | — | — |
| [IncentiveEligibilityFields.tsx](../ui/src/components/incentives/IncentiveEligibilityFields.tsx) | IncentiveEligibilityFields | — | input: type=checkbox (L62); input: type=checkbox (L73); input: type=checkbox (L82) | — | — | incentiveEligibilitiesApi |
| [AppLayout.tsx](../ui/src/components/layout/AppLayout.tsx) | AppLayout | Retry (L38); Retry (L50) | — | — | setSidebarOpen( (L16); setSidebarOpen( (L18) | — |
| [GlobalSearch.tsx](../ui/src/components/layout/GlobalSearch.tsx) | GlobalSearch | Open search (L133); Close search (L175); Try again (L202); unlabeled / dynamic (L225) | input: {scope === 'platformAdmin' ? 'Search tenants, admins, subscriptions…' : 'Search customers, orders, staff, and more…'} / {scope === 'platformAdmin' ? 'Search tenants, admins, subscriptions…' : 'Search customers, orders, staff, and more…'} / type=search (L159) | — | <dialog> “{scope === 'platformAdmin' ? 'Search platform records' : 'Search workspace'}” (L144); setOpen( (L43); setOpen( (L102); setOpen( (L135); setOpen( (L147) | — |
| [NotificationBell.tsx](../ui/src/components/layout/NotificationBell.tsx) | NotificationBell | unlabeled / dynamic (L89); unlabeled / dynamic (L110); Retry (L124); Mark as read (L148) | — | — | setOpen( (L51); setOpen( (L59) | notificationsApi |
| [Sidebar.tsx](../ui/src/components/layout/Sidebar.tsx) | Sidebar, Header | Close navigation (L195); Close navigation (L216); unlabeled / dynamic (L235); Sign out (L292); Open navigation menu (L322) | — | — | — | — |
| [SkipLink.tsx](../ui/src/components/layout/SkipLink.tsx) | SkipLink | — | — | — | — | — |
| [shared.tsx](../ui/src/components/shared.tsx) | DialogProvider, Modal, LoadingSpinner, ErrorBanner, EmptyState, VenueSelector | Dismiss error (L179); Close dialog (L187); Cancel (L195); unlabeled / dynamic (L196); Close dialog (L235); Close dialog (L239); Retry (L272); Retry (L340) | input: {request.placeholder} / type={request.inputType ?? 'text'} (L191); select: Venue (L352) | — | role="dialog" “dialog” (L184); role="dialog" “” (L236) | venuesApi |
| [MultiSelectDropdown.tsx](../ui/src/components/shared/MultiSelectDropdown.tsx) | MultiSelectDropdown | — | input: type=checkbox (L47) | — | — | — |
| [OneTimeSecretModal.tsx](../ui/src/components/shared/OneTimeSecretModal.tsx) | OneTimeSecretModal | Close and discard secret (L62); unlabeled / dynamic (L73); Download JSON (L80); Close and discard (L81) | textarea: label association needs visual/runtime review (L71) | — | role="dialog" “” (L54) | — |
| [PaginationControls.tsx](../ui/src/components/shared/PaginationControls.tsx) | PaginationControls | First page (L36); Previous page (L37); Next page (L39); Last page (L40) | select: Rows per page (L30) | — | — | — |
| [ThemeToggle.tsx](../ui/src/components/shared/ThemeToggle.tsx) | ThemeToggle | unlabeled / dynamic (L9) | — | — | — | — |
| [useAuth.tsx](../ui/src/hooks/useAuth.tsx) | AuthProvider | — | — | — | — | authApi |
| [useEntitlements.tsx](../ui/src/hooks/useEntitlements.tsx) | EntitlementsProvider | — | — | — | — | tenantSubscriptionApi |
| [useMyPermissions.tsx](../ui/src/hooks/useMyPermissions.tsx) | MyPermissionsProvider | — | — | — | — | — |
| [usePlatformAdminAuth.tsx](../ui/src/hooks/usePlatformAdminAuth.tsx) | PlatformAdminAuthProvider | — | — | — | — | — |
| [useTheme.tsx](../ui/src/hooks/useTheme.tsx) | ThemeProvider | — | — | — | — | — |
| [main.tsx](../ui/src/main.tsx) | — | — | — | — | — | — |
| [AuditLogsPage.tsx](../ui/src/pages/audit/AuditLogsPage.tsx) | AuditLogsPage | Apply filters (L101); Clear (L102); Previous (L160); Next (L161) | input: e.g. hotel_reservations (L77); input: UUID (L82); input: UUID (L87); input: type=datetime-local (L92); input: type=datetime-local (L97) | — | — | auditLogsApi |
| [AuthPages.tsx](../ui/src/pages/auth/AuthPages.tsx) | LoginPage, OAuthCallbackPage, OAuthLinkCallbackPage, RegisterPage, ForgotPasswordPage, ResetPasswordPage | unlabeled / dynamic (L44); unlabeled / dynamic (L49); unlabeled / dynamic (L101); Back to sign in (L104); {showPassword ? 'Hide password' : 'Show password'} (L206); unlabeled / dynamic (L226); Return to Security Settings (L355); Back to Security Settings (L362); unlabeled / dynamic (L469); unlabeled / dynamic (L544) | input: 123456 (L92); input: e.g. derricks / type=text (L172); input: you@example.com / type=email (L184); input: Enter your password / type={showPassword ? 'text' : 'password'} (L197); input: e.g. acme (L448); input: you@example.com / type=email (L459); input: type=password (L533) | — | — | — |
| [AutomationsPage.tsx](../ui/src/pages/automations/AutomationsPage.tsx) | AutomationsPage | unlabeled / dynamic (L155); Refresh (L538); Create agent (L546); Run now (L628); Edit (L636); unlabeled / dynamic (L644); unlabeled / dynamic (L652); Delete (L660); Select low-risk (up to 20) (L759); unlabeled / dynamic (L778); Approve (L846); Reject (L854); Mark complete (L890); Edit (L979); unlabeled / dynamic (L1036); unlabeled / dynamic (L1081); Cancel (L1337); unlabeled / dynamic (L1345); Cancel (L1387); unlabeled / dynamic (L1395) | select: label association needs visual/runtime review (L126); input: What should be improved? (L144); select: label association needs visual/runtime review (L725); select: label association needs visual/runtime review (L739); input: Explain why these requests are approved (L769); input: type=checkbox (L834); select: label association needs visual/runtime review (L996); select: label association needs visual/runtime review (L1006); input: type=checkbox (L1016); input: type=checkbox (L1020); input: type=number (L1026); select: label association needs visual/runtime review (L1048); select: label association needs visual/runtime review (L1063); input: label association needs visual/runtime review (L1070); input: type=number (L1074); input: Owner,Manager (L1078); input: e.g. Order follow-up (L1155); select: label association needs visual/runtime review (L1167); select: label association needs visual/runtime review (L1179); select: label association needs visual/runtime review (L1193); input: type=number (L1206); select: label association needs visual/runtime review (L1222); select: label association needs visual/runtime review (L1236); input: Positive to add; negative to subtract / type=number (L1252); input: label association needs visual/runtime review (L1270); textarea: label association needs visual/runtime review (L1280); textarea: Optional context for this agent (L1294); select: label association needs visual/runtime review (L1312); textarea: label association needs visual/runtime review (L1375) | — | <Modal> “{editingAgent ? 'Edit automation' : 'Create an automation'}” (L1145); <Modal> “{decisionAction === 'approve' ? 'Approve proposal' : 'Reject proposal'}” (L1358); openCreateDialog( (L236); setDialogOpen( (L240); openEditDialog( (L295); setDialogOpen( (L312); setDialogOpen( (L392); openEditDialog( (L638); setDialogOpen( (L1147); setDialogOpen( (L1339) | automationsApi, inventoryApi, venuesApi |
| [CatalogImportsPage.tsx](../ui/src/pages/catalog/CatalogImportsPage.tsx) | CatalogImportsPage | Download CSV template (L190); unlabeled / dynamic (L193); Revalidate edits (L210); Confirm and apply (L214) | select: label association needs visual/runtime review (L151); select: label association needs visual/runtime review (L166); input: type=file (L178); input: label association needs visual/runtime review (L238) | — | — | catalogImportsApi, venuesApi |
| [CategoriesPages.tsx](../ui/src/pages/catalog/CategoriesPages.tsx) | InventoryCategoriesPage, MenuCategoriesPage | Add category (L147); unlabeled / dynamic (L156); Cancel (L184); Delete (L185); unlabeled / dynamic (L186) | input: label association needs visual/runtime review (L139); input: type=number (L144); input: label association needs visual/runtime review (L175); input: type=number (L180) | — | <Modal> “dynamic title” · state setEditing (L170) | — |
| [CustomerCommunicationsPage.tsx](../ui/src/pages/customers/CustomerCommunicationsPage.tsx) | CustomerCommunicationsPage | Search (L173); Toggle visible (L174); unlabeled / dynamic (L205) | input: label association needs visual/runtime review (L119); input: type=checkbox (L125); input: type=checkbox (L129); input: label association needs visual/runtime review (L139); textarea: label association needs visual/runtime review (L144); input: recipient-mode / type=radio (L150); input: recipient-mode / type=radio (L154); select: Source (L162); input: Search recipients / Search recipients (L167); input: type=checkbox (L186) | — | — | customerCommunicationsApi |
| [CustomersPage.tsx](../ui/src/pages/customers/CustomersPage.tsx) | CustomersPage | Search (L135); Add Customer (L137); Previous (L184); Next (L192); Close customer details (L210); Cancel (L275); unlabeled / dynamic (L276) | input: Search by name, email, or phone... / Search by name, email, or phone... / type=text (L127); input: type=checkbox (L224); input: type=checkbox (L234); input: First name / First name * (L255); input: Last name / Last name * (L256); input: Email / Email / type=email (L258); input: Phone / Phone (L259); input: type=checkbox (L264); input: type=checkbox (L268); input: Tags (comma-separated, e.g. VIP,Regular) / Tags (comma-separated, e.g. VIP,Regular) (L272); textarea: Notes / Notes (L273) | — | <Modal> “Add Customer” · state setShowModal (L251); role="dialog" “” (L207); setShowModal( (L47); setShowModal( (L137); setShowModal( (L251); setShowModal( (L275) | customersApi |
| [DashboardPage.tsx](../ui/src/pages/dashboard/DashboardPage.tsx) | DashboardPage | New order (L276); Open storefront (L317); Retry kitchen status (L339); Open kitchen (L349); Retry stock status (L367); Review stock (L378); View orders (L400); Retry orders (L408); Retry sales trend (L446); Retry product sales (L482); Retry order mix (L513); Kitchen (L545); Inventory (L546); Staff (L547); Reports (L548) | select: Trading period (L269) | — | — | reportsApi, ordersApi, kitchenApi, storefrontAdminApi, venuesApi |
| [RoleDashboard.tsx](../ui/src/pages/dashboard/RoleDashboard.tsx) | RoleDashboard | unlabeled / dynamic (L219) | — | — | — | diningTablesApi, financeApi, hotelPmsApi, inventoryApi, kitchenApi, ordersApi, reservationsApi, timeClockApi, waitlistApi |
| [DeliveriesPage.tsx](../ui/src/pages/deliveries/DeliveriesPage.tsx) | DeliveriesPage | New Delivery (L212); unlabeled / dynamic (L228); Approve (L236); Decline (L237); Details (L289); Assign Rider / Driver (L291); → (L296); Cancel (L383); unlabeled / dynamic (L384); Close (L418); Cancel (L446); unlabeled / dynamic (L447) | select: label association needs visual/runtime review (L253); select: label association needs visual/runtime review (L351); input: Street, city, notes... (L373); select: label association needs visual/runtime review (L376); select: label association needs visual/runtime review (L430); select: label association needs visual/runtime review (L436); input: Staff member ID (L443) | — | <Modal> “New Delivery” · state setShowCreate (L341); <Modal> “Delivery Details” (L397); role="dialog" “Assign Rider — Order #” (L427); setAssignModal( (L58); setAssignModal( (L154); setAssignModal( (L291); setAssignModal( (L426); setAssignModal( (L446) | deliveriesApi, ordersApi |
| [DeliveryRiderPortalPage.tsx](../ui/src/pages/deliveries/DeliveryRiderPortalPage.tsx) | DeliveryRiderPortalPage | Sign out (L217); Sign in (L226); Register (L227); unlabeled / dynamic (L265); Refresh (L293); unlabeled / dynamic (L309); Picked up / In transit (L310); Mark delivered (L312); Report failed (L313); Mark read (L349) | input: label association needs visual/runtime review (L233); input: label association needs visual/runtime review (L234); input: type=tel (L236); input: type=email (L239); input: type=password (L240); input: type=checkbox (L251) | — | — | deliveryRidersApi |
| [FinancePage.tsx](../ui/src/pages/finance/FinancePage.tsx) | FinancePage | unlabeled / dynamic (L484); Remove line (L542); Add line (L547); Post journal (L548); Post (L567); Delete (L568); Reverse (L569); Confirm (L575); Cancel (L576); Previous (L587); Next (L588); Add account (L606); unlabeled / dynamic (L618); Create period (L631); Close (L640); Lock (L641); Confirm (L645); Cancel (L646); Reopen (L647); Save settings (L689); Submit for approval (L700); Approve (L708); Reject (L708); Run report (L721); Evaluate readiness (L763); Run audit (L867); Track as audit finding (L917); Create audit plan (L955); Mark complete (L970); Independent sign-off (L971); Record finding (L1012); Independent sign-off (L1030); Record management response (L1044); Verify action and mark resolved (L1049); Link evidence (L1090) | select: label association needs visual/runtime review (L472); input: type=date (L518); input: label association needs visual/runtime review (L521); select: label association needs visual/runtime review (L528); input: type=number (L534); input: type=number (L537); input: label association needs visual/runtime review (L540); input: Reversal Date / type=date (L573); input: Reason for reversal / Reason for reversal (L574); input: Account code / Code (L600); input: Account name / Account name (L601); select: Account type (L602); select: Normal balance (L605); select: Parent account (L607); input: type=date (L629); input: type=date (L630); input: Reason required / Reason required (L644); select: label association needs visual/runtime review (L664); select: label association needs visual/runtime review (L665); select: label association needs visual/runtime review (L666); input: type=number (L667); select: label association needs visual/runtime review (L670); select: label association needs visual/runtime review (L671); select: label association needs visual/runtime review (L675); select: label association needs visual/runtime review (L682); select: Source currency code (L696); input: type=number (L697); input: Rate effective from date / type=date (L698); input: Rate source / Rate source (L699); input: type=date (L719); input: type=date (L720); select: label association needs visual/runtime review (L749); input: label association needs visual/runtime review (L940); input: type=date (L943); input: type=date (L946); input: type=date (L949); textarea: label association needs visual/runtime review (L952); input: label association needs visual/runtime review (L986); select: label association needs visual/runtime review (L989); select: label association needs visual/runtime review (L995); select: label association needs visual/runtime review (L1000); input: type=date (L1006); textarea: label association needs visual/runtime review (L1009); textarea: label association needs visual/runtime review (L1037); input: label association needs visual/runtime review (L1069); input: label association needs visual/runtime review (L1072); select: label association needs visual/runtime review (L1075); select: label association needs visual/runtime review (L1081); textarea: label association needs visual/runtime review (L1087) | Journal ledger; Chart of accounts; Accounting periods; FX & settings; Trial balance; AR/AP & banking; Data readiness; Planning; Financial audit | — | financeApi, venuesApi |
| [FinancePlanningPanel.tsx](../ui/src/pages/finance/FinancePlanningPanel.tsx) | FinancePlanningPanel | Create draft (L331); Export CSV (L380); Submit for approval (L395); Approve (L406); Return to draft (L408); Lock version (L413); Save budget line (L476); Load journal lines (L532); Save scenario (L625); Load reports (L683); Create forecast (L827); Create rolling reforecast (L906) | input: label association needs visual/runtime review (L315); input: type=number (L319); input: type=month (L324); input: type=month (L328); input: type=checkbox (L338); input: Explain why this baseline is acceptable despite its warnings (L345); select: label association needs visual/runtime review (L360); input: Import budget CSV / type=file (L385); input: Decision comment (L403); input: type=month (L427); select: label association needs visual/runtime review (L431); select: label association needs visual/runtime review (L440); input: type=number (L450); input: type=number (L458); input: type=number (L465); input: label association needs visual/runtime review (L472); input: label association needs visual/runtime review (L585); input: type=number (L589); input: type=number (L594); input: type=number (L599); input: type=number (L604); select: label association needs visual/runtime review (L609); select: label association needs visual/runtime review (L617); input: type=date (L676); input: type=date (L680); input: label association needs visual/runtime review (L755); select: label association needs visual/runtime review (L759); select: label association needs visual/runtime review (L772); select: label association needs visual/runtime review (L783); input: type=month (L791); input: type=month (L795); input: type=number (L799); input: type=number (L805); input: type=checkbox (L810); input: Explain why this baseline is acceptable despite its readiness warnings (L817); input: type=month (L835); input: type=number (L839); input: type=checkbox (L843); input: Explain why the rolling baseline is acceptable despite its readiness warnings (L849) | — | — | financeApi, inventoryApi |
| [FinanceWorkflows.tsx](../ui/src/pages/finance/FinanceWorkflows.tsx) | FinanceWorkflows | unlabeled / dynamic (L592); Refresh (L597); unlabeled / dynamic (L636); Cancel edit (L647); Remove (L742); + Add invoice (L749); Create payment run (L766); Create advance payment run (L793); Apply advance (L819); Approve (L839); Release payouts (L842); Retry (L861); Check status (L863); Reconcile (L876); Prepare reconciliation (L950); Sign off (L971); Preview (L995); Prepare reconciliation (L996); Sign off (L1040); Resolve (L1077); Add bank (L1100); Start reconciliation (L1127); Review (L1140); Complete (L1151); Import statement transaction (L1159); Find posted journal lines (L1171); Match (L1177); unlabeled / dynamic (L1266); unlabeled / dynamic (L1302); Edit (L1303); Post (L1304); Post settlement (L1339) | select: label association needs visual/runtime review (L708); input: Payment amount / type=number (L726); select: label association needs visual/runtime review (L732); select: Payout bank account (L755); input: Payment date / type=date (L763); select: Advance supplier (L773); select: Advance beneficiary (L777); input: Advance amount / Amount / type=number (L783); select: Advance bank account (L785); input: Advance payment date / type=date (L790); select: Advance to apply (L805); select: Invoice to apply advance (L810); input: Advance application amount / Application amount / type=number (L815); input: Advance application date / type=date (L817); select: label association needs visual/runtime review (L869); select: Supplier statement (L901); input: AP reconciliation date / type=date (L948); select: Subledger type (L988); input: Subledger reconciliation date / type=date (L993); input: Variance sign-off note / Variance review note (L1037); input: Approval reason (L1074); input: Account name / Account name (L1091); select: General ledger account (L1092); input: Account mask (optional) / Account mask (optional) (L1095); select: Bank account currency (L1096); input: Opening balance / Opening balance / type=number (L1099); select: Bank account to reconcile (L1120); input: Statement period start date / type=date (L1123); input: Statement period end date / type=date (L1124); input: Opening balance / Opening balance / type=number (L1125); input: Closing balance / Closing balance / type=number (L1126); input: Statement transaction date / type=date (L1155); input: Signed amount (+ deposit, - withdrawal) / Signed amount (+ deposit, - withdrawal) / type=number (L1156); input: Description / Description (L1157); input: External reference / External reference (L1158); select: Item ID (L1174); select: Party ID (L1228); input: Invoice number / Invoice number (L1232); input: Invoice Date / type=date (L1233); select: Received purchase order (L1235); select: Currency Code (L1245); input: Subtotal / Subtotal / type=number (L1249); input: Tax / Tax / type=number (L1250); input: Due date / type=date (L1251); input: Memo (optional) / Memo (optional) (L1252); select: Operation Account ID (L1253); select: Subledger Account ID (L1257); select: Tax Account ID (L1262); input: type=number (L1330); select: Bank Account ID (L1331); input: type=number (L1334); input: Transaction Date / type=date (L1335); input: Method (optional) / Method (optional) (L1336); input: Reference (optional) / Reference (optional) (L1337) | Accounts receivable; Accounts payable; Bank reconciliation | — | customersApi, financeApi, suppliersApi |
| [GiftCardsPage.tsx](../ui/src/pages/gift-cards/GiftCardsPage.tsx) | GiftCardsPage | Issue Gift Card (L153); Redeem (L154); Details (L177); Refund balance (L179); Void (L186); Cancel (L220); unlabeled / dynamic (L221); Cancel (L236); unlabeled / dynamic (L237); Cancel (L259); unlabeled / dynamic (L260); Close (L299) | input: type=number (L202); select: label association needs visual/runtime review (L205); input: Purchaser name / Purchaser name (L211); input: Purchaser email / Purchaser email / type=email (L212); input: Recipient name / Recipient name (L215); input: Recipient email / Recipient email / type=email (L216); textarea: Message (optional) / Message (optional) (L218); input: Gift card code / Gift card code * (L230); input: type=number (L233); input: type=number (L247); select: label association needs visual/runtime review (L250); input: label association needs visual/runtime review (L256) | — | <Modal> “Issue Gift Card” · state setShowCreate (L198); <Modal> “Redeem Gift Card” · state setShowRedeem (L228); <Modal> “Refund Gift Card Balance” · state setShowRefund (L244); <Modal> “Gift Card Details” (L267) | giftCardsApi |
| [HotelPmsPage.tsx](../ui/src/pages/hotel/HotelPmsPage.tsx) | HotelPmsPage | Dismiss error (L1144); Dismiss message (L1150); unlabeled / dynamic (L1186); Refresh (L1192); unlabeled / dynamic (L1219); Cancel (L1222); Edit (L1237); Add room (L1261); Add rate plan (L1314); unlabeled / dynamic (L1371); Cancel edit (L1372); Edit (L1386); Delete (L1387); Add charge code (L1416); Add rule (L1459); unlabeled / dynamic (L1591); Add guest (L1612); Save guest profile (L1637); Add corporate account (L1649); Save mapping (L1660); Add group (L1675); Merge profiles (L1690); unlabeled / dynamic (L1733); Collect deposit (L1780); Edit (L1789); Assign (L1804); {!reservation.roomId ? 'Assign a room before check-in' : undefined} (L1807); Cancel (L1808); No-show (L1809); Move (L1824); Check out (L1825); Cancel edit (L1839); Save reservation changes (L1850); Add task (L1872); Mark (L1887); Return to service (L1892); Add window (L1963); Post charge (L1995); Select for void (L2013); Transfer (L2046); Apply to receivable (L2097); Post payment (L2118); Post refund (L2135); Submit for independent approval (L2174); Approve (L2192); Reject (L2193); City-ledger AR invoice (L2212); Close settled folio (L2215); Refresh reports (L2237); unlabeled / dynamic (L2238) | input: label association needs visual/runtime review (L1213); input: type=number (L1214); input: type=number (L1215); input: type=number (L1216); input: label association needs visual/runtime review (L1217); select: label association needs visual/runtime review (L1248); input: label association needs visual/runtime review (L1252); input: label association needs visual/runtime review (L1253); input: label association needs visual/runtime review (L1254); input: type=file (L1255); select: label association needs visual/runtime review (L1256); input: type=file (L1277); select: Room status (L1287); input: label association needs visual/runtime review (L1310); input: label association needs visual/runtime review (L1311); input: type=date (L1312); input: type=date (L1313); input: type=number (L1323); select: label association needs visual/runtime review (L1324); input: type=number (L1330); select: label association needs visual/runtime review (L1332); input: type=number (L1338); select: label association needs visual/runtime review (L1344); input: type=number (L1347); select: label association needs visual/runtime review (L1348); input: type=number (L1353); select: label association needs visual/runtime review (L1358); select: label association needs visual/runtime review (L1362); input: type=number (L1366); input: type=date (L1367); input: type=date (L1368); input: type=number (L1369); input: label association needs visual/runtime review (L1403); input: label association needs visual/runtime review (L1404); select: label association needs visual/runtime review (L1405); select: label association needs visual/runtime review (L1410); input: type=checkbox (L1414); input: type=checkbox (L1415); select: label association needs visual/runtime review (L1435); select: label association needs visual/runtime review (L1439); select: label association needs visual/runtime review (L1448); select: label association needs visual/runtime review (L1451); input: type=number (L1454); input: type=number (L1455); input: type=date (L1456); input: type=date (L1457); input: type=checkbox (L1458); select: label association needs visual/runtime review (L1479); select: label association needs visual/runtime review (L1483); select: label association needs visual/runtime review (L1487); select: label association needs visual/runtime review (L1491); input: type=date (L1495); input: type=date (L1496); input: type=number (L1497); input: type=number (L1498); select: label association needs visual/runtime review (L1499); select: label association needs visual/runtime review (L1530); select: label association needs visual/runtime review (L1537); input: label association needs visual/runtime review (L1550); input: label association needs visual/runtime review (L1554); input: type=email (L1560); input: label association needs visual/runtime review (L1566); input: type=email (L1570); input: label association needs visual/runtime review (L1574); input: label association needs visual/runtime review (L1578); input: label association needs visual/runtime review (L1579); input: label association needs visual/runtime review (L1580); input: label association needs visual/runtime review (L1608); input: label association needs visual/runtime review (L1609); input: type=email (L1610); input: label association needs visual/runtime review (L1611); input: Search name, email, or phone (L1622); select: label association needs visual/runtime review (L1624); select: label association needs visual/runtime review (L1628); textarea: label association needs visual/runtime review (L1632); input: label association needs visual/runtime review (L1642); input: label association needs visual/runtime review (L1643); input: type=email (L1644); select: label association needs visual/runtime review (L1645); select: Account ID (L1656); input: label association needs visual/runtime review (L1669); input: label association needs visual/runtime review (L1670); select: label association needs visual/runtime review (L1671); select: label association needs visual/runtime review (L1682); select: label association needs visual/runtime review (L1686); select: Hotel deposit clearing asset account (L1702); select: Hotel deposit liability charge code (L1713); select: Deposit payment method (L1723); select: Move Room ID (L1792); select: Move Room ID (L1812); input: type=date (L1842); input: type=date (L1843); select: label association needs visual/runtime review (L1844); input: type=number (L1848); input: type=number (L1849); select: label association needs visual/runtime review (L1865); select: label association needs visual/runtime review (L1869); select: label association needs visual/runtime review (L1914); input: label association needs visual/runtime review (L1962); select: label association needs visual/runtime review (L1982); select: label association needs visual/runtime review (L1986); input: type=date (L1990); input: label association needs visual/runtime review (L1991); input: type=number (L1992); input: label association needs visual/runtime review (L1993); select: Transfer charge to window (L2024); input: Transfer reason / Reason (L2036); select: label association needs visual/runtime review (L2088); input: type=number (L2096); select: label association needs visual/runtime review (L2103); input: type=number (L2107); select: label association needs visual/runtime review (L2109); select: label association needs visual/runtime review (L2114); select: label association needs visual/runtime review (L2125); input: type=number (L2133); input: label association needs visual/runtime review (L2134); select: label association needs visual/runtime review (L2149); select: label association needs visual/runtime review (L2154); select: label association needs visual/runtime review (L2158); input: Enter amount (+/-) / type=number (L2163); select: label association needs visual/runtime review (L2166); input: Describe the adjustment (L2172); input: Required for approval (L2173); input: Decision or rejection reason / Decision note / rejection reason (L2191); input: type=date (L2208); input: type=date (L2235) | Reservations; Rooms; Housekeeping; Property setup; Folios; Night audit & reports | — | customersApi, financeApi, hotelPmsApi, venuesApi |
| [InventoryCostControlPage.tsx](../ui/src/pages/inventory/InventoryCostControlPage.tsx) | InventoryCostControlPage | unlabeled / dynamic (L168); Remove ingredient (L216); Add ingredient (L220); Create version (L223); Create prep item (L238); Recalculate cost (L251); Preview impact (L256); Apply price (L260); Load selected owner versions (L276); Remove (L308); Add line (L311); Request transfer (L313); Dispatch (L330); Receive requested quantities (L331); Reverse (L332); Remove (L360); Add line (L363); Create waste document (L365); Submit (L383); Approve and post (L385); Reject (L386); Reverse (L388) | select: label association needs visual/runtime review (L182); select: label association needs visual/runtime review (L187); input: type=number (L194); input: type=number (L195); input: label association needs visual/runtime review (L196); select: label association needs visual/runtime review (L204); select: label association needs visual/runtime review (L205); input: type=number (L210); input: label association needs visual/runtime review (L211); input: type=number (L213); input: type=number (L214); input: New prep item name / New prep item name (L244); input: Prep output unit (L244); select: label association needs visual/runtime review (L249); input: type=number (L255); select: label association needs visual/runtime review (L298); select: label association needs visual/runtime review (L299); input: label association needs visual/runtime review (L300); select: label association needs visual/runtime review (L305); input: type=number (L306); input: label association needs visual/runtime review (L307); select: label association needs visual/runtime review (L349); input: Waste, expiry, spoilage (L350); input: label association needs visual/runtime review (L351); input: type=url (L352); select: label association needs visual/runtime review (L357); input: type=number (L358); input: label association needs visual/runtime review (L359) | recipes; transfers; waste | — | inventoryCostControlApi, menuItemsApi |
| [InventoryPage.tsx](../ui/src/pages/inventory/InventoryPage.tsx) | InventoryPage | unlabeled / dynamic (L344); Add Item (L490); Adjust (L532); unlabeled / dynamic (L533); unlabeled / dynamic (L534); unlabeled / dynamic (L535); Previous (L550); Next (L551); Start Count (L560); unlabeled / dynamic (L571); Cancel (L596); unlabeled / dynamic (L597); unlabeled / dynamic (L643); Close (L655); unlabeled / dynamic (L657); unlabeled / dynamic (L666); Cancel (L689); unlabeled / dynamic (L689); Cancel (L703); unlabeled / dynamic (L703); Close (L737); Cancel (L754); unlabeled / dynamic (L754) | input: COGS from date / type=date (L376); input: COGS to date / type=date (L377); input: Transfer report from date / type=date (L431); input: Transfer report to date / type=date (L432); input: Purchasing report from date / type=date (L457); input: Purchasing report to date / type=date (L458); input: Search inventory... / Search inventory... (L483); input: type=checkbox (L486); input: Optional notes for this count (L589); input: type=checkbox (L591); input: type=datetime-local (L594); input: Line inventory Item ID / type=number (L630); select: label association needs visual/runtime review (L681); input: type=number (L687); input: {adjustForm.movementType === 'Wasted' ? 'e.g. Spoilage, breakage, expired' : 'e.g. Delivery received, correction...'} (L688); input: label association needs visual/runtime review (L698); input: label association needs visual/runtime review (L699); input: type=number (L700); input: Required for inventory reconciliation / type=number (L701); select: label association needs visual/runtime review (L702); input: e.g. San Marzano Tomatoes (L746); input: label association needs visual/runtime review (L747); select: label association needs visual/runtime review (L749); input: type=number (L750); input: Used for inventory valuation / type=number (L752); select: label association needs visual/runtime review (L753) | valuation; cogs; margins; expiry; transfers; purchasing | <Modal> “Start Inventory Count” · state setShowStartCount (L585); <Modal> “Inventory Count” · state setSelectedCountId (L604); <Modal> “dynamic title” · state setAdjustItem (L677); <Modal> “Edit Inventory Item” · state setEditItem (L695); <Modal> “dynamic title” · state setMovementsItem (L709); <Modal> “Add Inventory Item” · state setShowModal (L743); setShowModal( (L231); setShowModal( (L490); setShowModal( (L743); setShowModal( (L754) | inventoryApi, inventoryCategoriesApi |
| [KitchenPage.tsx](../ui/src/pages/kitchen/KitchenPage.tsx) | KitchenPage | Manage Stations (L630); Add Station (L631); Up (L664); Down (L665); Edit (L666); Deactivate (L676); unlabeled / dynamic (L701); unlabeled / dynamic (L879); Cancel edit (L882); Edit (L908); unlabeled / dynamic (L953); unlabeled / dynamic (L971); Void (L972); unlabeled / dynamic (L995); unlabeled / dynamic (L1035); unlabeled / dynamic (L1089); Details (L1097); Void (L1101); Cancel (L1121); unlabeled / dynamic (L1121); Cancel (L1136); unlabeled / dynamic (L1136) | input: type=number (L691); input: type=number (L697); input: type=date (L718); select: label association needs visual/runtime review (L853); input: type=number (L867); input: type=datetime-local (L872); input: Batch prep, dietary notes, or handoff details (L876); select: label association needs visual/runtime review (L927); input: e.g. Staff meal or catering batch (L937); input: type=number (L940); select: label association needs visual/runtime review (L943); input: type=datetime-local (L948); input: Special prep or handoff instructions (L951); select: Message Context (L988); input: Allergy, timing, substitution, or handoff update / Allergy, timing, substitution, or handoff update (L994); select: label association needs visual/runtime review (L1019); select: label association needs visual/runtime review (L1025); input: {stockForm.movementType === 'Wasted' ? 'Enter a positive amount' : 'Use a negative value to reduce'} / type=number (L1030); input: e.g. Burnt batch, breakage, or verified recount (L1033); select: label association needs visual/runtime review (L1050); input: e.g. Grill, Sauté, Salad (L1115); input: type=number (L1116); input: type=number (L1118); input: type=number (L1119); input: label association needs visual/runtime review (L1130); input: type=number (L1131); input: type=number (L1133); input: type=number (L1134) | — | <Modal> “Add Kitchen Station” · state setShowStationModal (L1112); <Modal> “Edit Station” · state setEditStation (L1127); <Modal> “dynamic title” · state setDetailTicket (L1142); setShowStationModal( (L353); setShowStationModal( (L638); setShowStationModal( (L1112); setShowStationModal( (L1121) | inventoryApi, kitchenApi, menuItemsApi |
| [LoyaltyPage.tsx](../ui/src/pages/loyalty/LoyaltyPage.tsx) | LoyaltyPage | Create Program (L127); Enroll Customer (L176); Earn (L197); Redeem (L200); Transactions (L203); Refresh (L218); Cancel (L265); unlabeled / dynamic (L266); Cancel (L279); unlabeled / dynamic (L280) | input: Program name / Program name * (L249); input: type=number (L253); input: type=number (L257); input: type=number (L261); input: Customer ID / Customer ID (L276) | — | <Modal> “Create Loyalty Program” · state setShowCreateProgram (L247); <Modal> “Enroll Customer” · state setShowEnroll (L274) | loyaltyApi |
| [AccessLinksPage.tsx](../ui/src/pages/meal-booking/AccessLinksPage.tsx) | AccessLinksPage | Collect Payment (L163); Access Links (L172); Ledger Transactions (L178); Generate Link (L190); {copiedLinkId === link.id ? 'Copied URL' : 'Copy URL'} (L223); Deactivate (L225); unlabeled / dynamic (L272); Copy link (L296); Revoke (L332); Cancel (L484); unlabeled / dynamic (L485); unlabeled / dynamic (L607); Cancel (L651); unlabeled / dynamic (L652) | input: label association needs visual/runtime review (L253); input: type=email (L258); input: type=tel (L263); textarea: label association needs visual/runtime review (L268); input: New entity admin dashboard link (L289); input: e.g. Week 34 Staff Ordering (L444); input: type=date (L449); input: type=date (L452); input: Unlimited / type=number (L457); input: e.g. DAY_SHIFT (L460); input: type=checkbox (L468); input: 0.00 / type=number (L603); select: label association needs visual/runtime review (L617); input: type=tel (L624); input: label association needs visual/runtime review (L628); input: label association needs visual/runtime review (L631); input: type=number (L635); input: type=number (L638); input: type=password (L641); input: type=email (L646) | Access Links; Ledger Transactions; momo; card | role="dialog" “Generate Access Link” (L439); role="dialog" “Collect payment” (L590); <GenerateLinkModal> (L402); <DepositModal> (L403) | — |
| [ContractMealPlansPage.tsx](../ui/src/pages/meal-booking/ContractMealPlansPage.tsx) | ContractMealPlansPage | New Plan (L153); Close (L166); Cancel (L248); unlabeled / dynamic (L249); Edit (L274); Deactivate (L276); Reactivate (L278) | input: e.g. Staff Lunch - Weekdays (L171); select: label association needs visual/runtime review (L175); textarea: Optional notes about this contract offer (L183); select: label association needs visual/runtime review (L190); input: type=number (L198); input: ISO 4217 code (L202); input: type=number (L206); select: label association needs visual/runtime review (L210); input: type=checkbox (L215); input: type=number (L220); input: No limit / type=number (L224); input: No limit / type=number (L228); input: type=checkbox (L235); input: type=checkbox (L246) | — | — | — |
| [EntityAdminPortalPage.tsx](../ui/src/pages/meal-booking/EntityAdminPortalPage.tsx) | EntityAdminPortalPage | unlabeled / dynamic (L246); unlabeled / dynamic (L256); Send a new code (L264); Sign out (L289) | input: channel / type=radio (L217); input: label association needs visual/runtime review (L232) | — | — | — |
| [EntityAdminWorkspace.tsx](../ui/src/pages/meal-booking/EntityAdminWorkspace.tsx) | EntityAdminWorkspace | unlabeled / dynamic (L544); Refresh (L554); unlabeled / dynamic (L593); unlabeled / dynamic (L662); Edit (L695); Remove (L696); unlabeled / dynamic (L715); Cancel (L716); Cancel (L734); Copy (L755); Deactivate (L756); Create link (L769); unlabeled / dynamic (L820); unlabeled / dynamic (L844) | select: label association needs visual/runtime review (L572); input: label association needs visual/runtime review (L607); select: label association needs visual/runtime review (L610); input: type=number (L617); input: type=number (L620); select: label association needs visual/runtime review (L623); input: type=number (L629); input: type=number (L632); input: type=number (L635); textarea: label association needs visual/runtime review (L639); input: type=checkbox (L646); input: type=checkbox (L658); input: label association needs visual/runtime review (L707); input: label association needs visual/runtime review (L708); input: label association needs visual/runtime review (L709); input: type=email (L710); input: type=tel (L711); input: label association needs visual/runtime review (L712); input: type=checkbox (L713); input: label association needs visual/runtime review (L765); input: type=datetime-local (L766); input: type=datetime-local (L767); input: label association needs visual/runtime review (L768); input: type=number (L818); select: label association needs visual/runtime review (L826); input: type=tel (L828); input: label association needs visual/runtime review (L831); input: label association needs visual/runtime review (L832); input: type=number (L834); input: type=number (L835); input: type=password (L836); input: type=email (L840) | Contract; Members; Orders; Ordering links; Credit and top-ups; momo; card | — | — |
| [EntityContractProposalsPanel.tsx](../ui/src/pages/meal-booking/EntityContractProposalsPanel.tsx) | EntityContractProposalsPanel | unlabeled / dynamic (L107); Reject (L110) | — | — | — | — |
| [EntityFormModal.tsx](../ui/src/pages/meal-booking/EntityFormModal.tsx) | EntityFormModal | unlabeled / dynamic (L276); Cancel (L317); unlabeled / dynamic (L318) | input: e.g. Hubtel Ghana (L161); select: label association needs visual/runtime review (L166); select: label association needs visual/runtime review (L177); select: label association needs visual/runtime review (L195); input: type=number (L204); input: label association needs visual/runtime review (L209); input: type=number (L218); input: type=number (L227); select: label association needs visual/runtime review (L232); input: type=checkbox (L242); input: type=number (L256); input: Unlimited / type=number (L263); input: Unlimited / type=number (L268); input: Optional (L294); textarea: Optional (L299); input: Optional / type=email (L304); input: Optional (L309) | — | role="dialog" “Contract Entity” (L153) | — |
| [EntityInvoicesPage.tsx](../ui/src/pages/meal-booking/EntityInvoicesPage.tsx) | EntityInvoicesPage | unlabeled / dynamic (L118); Cancel (L147); Record paid (L148); Mark paid (L153); Cancel invoice (L154) | input: type=date (L110); input: type=date (L113); input: type=date (L116); input: Payment reference / Payment reference (L145) | — | — | — |
| [EntityMembersPage.tsx](../ui/src/pages/meal-booking/EntityMembersPage.tsx) | EntityMembersPage | Bulk Import (L52); Add Member (L55); Set preferences (L109); Edit preferences (L114); Remove (L115); Cancel (L191); unlabeled / dynamic (L192); Cancel (L246); unlabeled / dynamic (L247); Cancel (L340); unlabeled / dynamic (L341) | input: Search members... / Search members... (L63); input: label association needs visual/runtime review (L168); input: label association needs visual/runtime review (L170); input: type=email (L174); input: label association needs visual/runtime review (L176); input: Staff ID (L180); input: label association needs visual/runtime review (L182); input: e.g. DAY_SHIFT (L186); input: e.g. SPOUSE, CHILD (L188); textarea: Member import CSV data / {"firstName,lastName,email,department\nJohn,Doe,john@example.com,Engineering\nJane,Smith,jane@example.com,Marketing"} (L242); input: type=checkbox (L311); select: label association needs visual/runtime review (L319); select: label association needs visual/runtime review (L325); textarea: List any allergies... (L332); textarea: Additional notes... (L336) | — | role="dialog" “Add Member” (L163); role="dialog" “Bulk Import Members” (L238); role="dialog" “Dietary Preferences” (L305); <AddMemberModal> (L128); <BulkImportModal> (L131); <PreferencesModal> (L134) | — |
| [EntityOrdersPage.tsx](../ui/src/pages/meal-booking/EntityOrdersPage.tsx) | EntityOrdersPage | Clear (L117); Mark Served (L160); Cancel (L163); Mark Ready (L169); Mark Served (L172) | input: Search by member or item... / Search by member or item... (L102); input: Date Filter / type=date (L105); select: Status Filter (L107) | — | — | — |
| [KitchenSummaryPage.tsx](../ui/src/pages/meal-booking/KitchenSummaryPage.tsx) | KitchenSummaryPage | unlabeled / dynamic (L42); Print (L46) | input: type=date (L39) | — | — | — |
| [MealBookingPage.tsx](../ui/src/pages/meal-booking/MealBookingPage.tsx) | MealBookingPage | New Entity (L105); unlabeled / dynamic (L115); Create First Entity (L132) | — | — | <EntityFormModal> (L251) | — |
| [MealPortalPage.tsx](../ui/src/pages/meal-booking/MealPortalPage.tsx) | MealPortalPage | unlabeled / dynamic (L437); unlabeled / dynamic (L485); unlabeled / dynamic (L499); Add (L559); Remove (L582); Review Order (L600); unlabeled / dynamic (L639); Back to selections (L648); unlabeled / dynamic (L649); Back (L685); unlabeled / dynamic (L686) | select: label association needs visual/runtime review (L410); input: type=checkbox (L455); select: label association needs visual/runtime review (L463); select: label association needs visual/runtime review (L469); input: e.g. peanuts, shellfish (L477); input: Additional notes (L481); input: type=date (L530); input: type=checkbox (L589); input: label association needs visual/runtime review (L633) | — | — | — |
| [MealTypesPage.tsx](../ui/src/pages/meal-booking/MealTypesPage.tsx) | MealTypesPage | Add (L86) | input: New meal type name / e.g. Brunch (L77); input: label association needs visual/runtime review (L105); input: type=number (L125); input: type=checkbox (L139) | — | — | — |
| [SchedulesPage.tsx](../ui/src/pages/meal-booking/SchedulesPage.tsx) | SchedulesPage | New Schedule (L64); Publish (L99); Edit (L103); unlabeled / dynamic (L106); unlabeled / dynamic (L232); Add Item (L244); Remove menu item (L268); Cancel (L279); unlabeled / dynamic (L280) | input: e.g. Week 34 Lunch Menu (L197); select: label association needs visual/runtime review (L202); input: type=date (L213); input: type=date (L218); input: e.g. DAY_SHIFT (L223); input: Item name / Item name (L252); input: Price / Price / type=number (L254); input: Description / Description (L256); input: type=file (L259) | — | role="dialog" “Schedule” (L190); <ScheduleFormModal> (L120) | — |
| [MenuPage.tsx](../ui/src/pages/menu/MenuPage.tsx) | MenuItemsPage | Add Item (L183); unlabeled / dynamic (L198); Edit (L212); unlabeled / dynamic (L213); Cancel (L236); unlabeled / dynamic (L236); Cancel (L260); unlabeled / dynamic (L260) | input: Search menu... / Search menu... (L177); select: Category Filter (L179); input: label association needs visual/runtime review (L226); input: label association needs visual/runtime review (L227); select: label association needs visual/runtime review (L229); input: type=number (L230); input: Existing free-text classification (L232); textarea: label association needs visual/runtime review (L233); input: type=file (L235); input: label association needs visual/runtime review (L245); input: label association needs visual/runtime review (L246); select: label association needs visual/runtime review (L248); input: type=number (L249); input: label association needs visual/runtime review (L251); textarea: label association needs visual/runtime review (L252); input: type=file (L256) | — | <Modal> “Add Menu Item” · state setShowModal (L223); <Modal> “Edit Menu Item” · state setEditItem (L242); setShowModal( (L82); setShowModal( (L90); setShowModal( (L183); setShowModal( (L223); setShowModal( (L236) | menuCategoriesApi, menuItemsApi, incentiveEligibilitiesApi |
| [OrderSplitsPanel.tsx](../ui/src/pages/orders/OrderSplitsPanel.tsx) | OrderSplitPlanBuilder, OrderSplitsPanel | No split (L102); Split evenly (L110); Split by items (L118); Split evenly (L308); Split by items (L309); Cancel (L383); unlabeled / dynamic (L384) | input: type=number (L133); input: label association needs visual/runtime review (L154); input: ID index / type=number (L182); input: type=number (L344); input: label association needs visual/runtime review (L354); input: ID index / type=number (L369) | — | — | ordersApi |
| [OrdersPage.tsx](../ui/src/pages/orders/OrdersPage.tsx) | OrdersPage | unlabeled / dynamic (L155); New order (L891); unlabeled / dynamic (L928); Cancel (L931); View receipt (L961); Confirm void (L979); Cancel (L980); Void line (L983); Add (L1001); Apply (L1021); Redeem (L1031); Close (L1045); Close (L1113); Retry providers (L1127); Close (L1239); unlabeled / dynamic (L1240); Close (L1253); Close (L1277); unlabeled / dynamic (L1279); Add item (L1363); unlabeled / dynamic (L1378); unlabeled / dynamic (L1380); unlabeled / dynamic (L1385); unlabeled / dynamic (L1415); Retry (L1461); Cancel (L1482); unlabeled / dynamic (L1483) | select: label association needs visual/runtime review (L93); input: Contact number / type=tel (L109); input: Search orders... / Search orders... (L884); select: Status Filter (L886); input: Void reason / Void reason (L978); select: Add Menu Item ID (L996); input: Add Qty / type=number (L1000); input: Gift card code / Gift card code (L1019); input: Loyalty account ID / Loyalty account ID (L1029); select: label association needs visual/runtime review (L1170); input: type={orderForm.paymentMethod === 'card' ? 'text' : 'tel'} (L1185); input: label association needs visual/runtime review (L1201); input: type=number (L1206); input: type=number (L1210); input: type=password (L1214); input: type=email (L1222); input: label association needs visual/runtime review (L1265); select: label association needs visual/runtime review (L1298); select: label association needs visual/runtime review (L1304); input: Name (L1310); select: label association needs visual/runtime review (L1315); input: Street address / Street address (L1338); input: City / City (L1347); input: Region / Region / state (L1348); input: Postal code / Postal code (L1349); input: Country / Country (L1350); input: Delivery notes / Delivery notes (optional) (L1352); select: label association needs visual/runtime review (L1370); input: type=number (L1379); input: No onions, sauce on the side… (L1390); input: 0.00 / type=number (L1407); input: Promotion code / Enter code (L1430); input: 0.00 / type=number (L1439); input: Reason for adjustment (L1443); select: label association needs visual/runtime review (L1451); input: Reason for comp (L1458) | — | <Modal> “dynamic title” (L944); <Modal> “dynamic title” (L1071) | ordersApi, menuItemsApi, promotionsApi, staffApi, diningTablesApi, paymentsApi, giftCardsApi, loyaltyApi |
| [PaymentsPage.tsx](../ui/src/pages/payments/PaymentsPage.tsx) | PaymentsPage | Detail (L160); Confirm received (L162); unlabeled / dynamic (L172); Cash/bank refund (L175); Close (L227); Cancel (L250); unlabeled / dynamic (L251); Cancel (L276); unlabeled / dynamic (L277) | select: Status Filter (L129); input: label association needs visual/runtime review (L241); select: label association needs visual/runtime review (L267); input: label association needs visual/runtime review (L273) | — | <Modal> “Payment Detail” · state setDetailPayment (L193); <Modal> “Confirm Late Provider Payment” · state setConfirmLateSuccessPayment (L235); <Modal> “Record Cash or Bank Refund” · state setManualRefundPayment (L263) | paymentsApi |
| [PayrollCompliance.tsx](../ui/src/pages/payroll/PayrollCompliance.tsx) | PayrollCompliance | Save payroll account mappings (L239); unlabeled / dynamic (L288); Approve (L300); Save staff tax profile (L347); Close on (L354); Create deduction type (L408); Assign deduction (L435); unlabeled / dynamic (L454); Deactivate (L476); Prepare PAYE report (L503); View (L514); Record submission (L515); Close (L525) | select: label association needs visual/runtime review (L229); input: label association needs visual/runtime review (L251); input: label association needs visual/runtime review (L255); input: type=number (L259); input: type=date (L263); input: label association needs visual/runtime review (L267); input: type=date (L271); input: label association needs visual/runtime review (L276); input: type=url (L280); textarea: Paste verified PayrollTaxRules JSON with effective dates matching this jurisdiction. (L284); select: label association needs visual/runtime review (L313); select: label association needs visual/runtime review (L320); select: label association needs visual/runtime review (L327); select: label association needs visual/runtime review (L333); input: type=date (L339); input: type=checkbox (L343); input: type=date (L361); input: label association needs visual/runtime review (L374); input: label association needs visual/runtime review (L378); select: label association needs visual/runtime review (L382); select: label association needs visual/runtime review (L389); select: label association needs visual/runtime review (L396); input: type=checkbox (L404); input: type=checkbox (L405); input: type=checkbox (L406); select: label association needs visual/runtime review (L414); select: label association needs visual/runtime review (L421); input: type=number (L428); input: type=date (L432); select: label association needs visual/runtime review (L448); select: Filing jurisdiction (L494); input: Filing period start date / type=date (L499); input: Filing period end date / type=date (L501); input: External submission reference / External submission reference (L506) | — | — | financeApi, payrollApi, staffApi |
| [PayrollPage.tsx](../ui/src/pages/payroll/PayrollPage.tsx) | PayrollPage | Payroll runs (L222); Salary beneficiaries (L231); unlabeled / dynamic (L286); New Payroll Run (L298); Detail (L328); unlabeled / dynamic (L331); Void (L332); Delete (L333); Pay Salaries (L337); Cancel (L374); unlabeled / dynamic (L375); Close (L444); unlabeled / dynamic (L446); unlabeled / dynamic (L495); unlabeled / dynamic (L573); Close (L592) | input: type=number (L255); input: type=number (L261); select: label association needs visual/runtime review (L267); input: type=number (L275); input: type=checkbox (L280); input: type=date (L361); input: type=date (L362); select: label association needs visual/runtime review (L366); input: type=date (L387) | Payroll runs; Salary beneficiaries | <Modal> “New Payroll Run” · state setShowCreate (L357); <Modal> “Pay Salary Run” · state setSalaryPaymentRunId (L382); <Modal> “Payroll Run Detail” · state setDetailRunId (L509) | payrollApi |
| [SalaryBeneficiariesTab.tsx](../ui/src/pages/payroll/SalaryBeneficiariesTab.tsx) | SalaryBeneficiariesTab | Close beneficiary form (L146); unlabeled / dynamic (L217); Cancel (L225); unlabeled / dynamic (L268); unlabeled / dynamic (L277) | select: label association needs visual/runtime review (L153); select: label association needs visual/runtime review (L168); input: label association needs visual/runtime review (L185); input: {editing.beneficiaryId ? 'Leave blank to keep saved number' : 'Bank or mobile-money number'} (L195); input: label association needs visual/runtime review (L207) | — | — | payrollApi |
| [PlatformAdminBillingPage.tsx](../ui/src/pages/platform-admin/PlatformAdminBillingPage.tsx) | PlatformAdminBillingPage, PlatformAdminTransactionsPage | unlabeled / dynamic (L282); Retry (L336); Retry payment (L477); Cancel subscription (L486); unlabeled / dynamic (L682); unlabeled / dynamic (L927); Cancel edit (L935); unlabeled / dynamic (L1024); Archive (L1028); unlabeled / dynamic (L1116); Retry tenant details (L1387); unlabeled / dynamic (L1409); Save bundle services (L1430); Save plan modules (L1470); Approve (L1514); Decline (L1514); Assign add-on (L1537); unlabeled / dynamic (L1860); unlabeled / dynamic (L1974); unlabeled / dynamic (L2276); Retry (L2278); Transfer (L2289); Pay out to saved beneficiary (L2295); Check status (L2302); Check status (L2309) | input: e.g. starter / type=text (L699); input: e.g. Starter / type=text (L711); textarea: Optional short description (L722); select: label association needs visual/runtime review (L732); input: No trial / type=number (L755); input: {form.planType === 'free' ? '0' : 'Set price later'} / type=number (L770); input: {form.planType === 'free' ? '0' : 'Optional'} / type=number (L783); select: label association needs visual/runtime review (L796); input: type=number (L815); input: ISO 4217 code / type=text (L830); input: 0 / type=number (L843); input: Leave blank for unlimited / type=number (L854); input: Leave blank for unlimited / type=number (L866); select: label association needs visual/runtime review (L879); input: type=checkbox (L894); input: type=checkbox (L919); input: External reference (optional) / External reference (optional) (L1109); input: type=number (L1405); input: type=number (L1406); input: label association needs visual/runtime review (L1407); select: label association needs visual/runtime review (L1426); select: label association needs visual/runtime review (L1443); select: Plan ID (L1467); input: type=checkbox (L1475); input: type=checkbox (L1493); select: Tenant ID (L1526); select: Add-on module (L1530); select: Billing Cycle addon Cycle (L1534); select: label association needs visual/runtime review (L1736); select: label association needs visual/runtime review (L1750); input: For example, MTNGH (L1766); input: For example, MTN Ghana (L1795); input: label association needs visual/runtime review (L1808); input: label association needs visual/runtime review (L1820); select: label association needs visual/runtime review (L1887); input: https://your-production-eganow-host / type=url (L1912); input: {isHubtel ? 'Hubtel API ID' : 'Eganow API username'} / type=text (L1917); input: type=password (L1921); input: {isHubtel ? 'Collection account number' : 'Eganow x-Auth value'} / type=text (L1925); input: type=url (L1929); input: {config?.hasPayoutXAuth && selectedProviderConfigured ? 'Leave blank to keep current' : 'Disbursement account number'} (L1934); input: type=checkbox (L1941); input: type=checkbox (L1948); select: label association needs visual/runtime review (L1957); select: label association needs visual/runtime review (L1965); input: Transfer amount / type=number (L2289); select: label association needs visual/runtime review (L2292); input: type=number (L2293); input: label association needs visual/runtime review (L2294) | Subscriptions; Plans; Modules & Entitlements; Invoices; Transactions; Billing Config | — | — |
| [PlatformAdminLayout.tsx](../ui/src/pages/platform-admin/PlatformAdminLayout.tsx) | PlatformAdminLayout, PlatformAdminSidebar, PlatformAdminHeader | Close navigation (L85); Close navigation (L108); Sign out (L148); Open navigation menu (L172) | — | — | setSidebarOpen( (L40); setSidebarOpen( (L42) | — |
| [PlatformAdminLoginPage.tsx](../ui/src/pages/platform-admin/PlatformAdminLoginPage.tsx) | PlatformAdminLoginPage | unlabeled / dynamic (L114) | input: admin@company.com / type=email (L90); input: Enter your password / type=password (L103) | — | — | — |
| [PlatformAdminPages.tsx](../ui/src/pages/platform-admin/PlatformAdminPages.tsx) | PlatformAdminDashboardPage, PlatformAdminTenantsPage, PlatformAdminAdminsPage, PlatformAdminAuditLogPage, PlatformAdminPaymentGatewaysPage, PlatformAdminIntegrationsPage, PlatformAdminSettingsPage | Retry (L106); Retry (L143); unlabeled / dynamic (L383); Onboard Tenant (L397); Onboard Tenant (L417); View (L445); Cancel (L547); unlabeled / dynamic (L548); unlabeled / dynamic (L620); {key.replace(/_/g, ' ')} (L636); Create Admin (L708); Deactivate (L752); Cancel (L806); unlabeled / dynamic (L807); Customer Collections (L1094); Third-Party Payouts (L1105); Add Gateway (L1127); unlabeled / dynamic (L1160); Edit (L1165); Delete (L1166); unlabeled / dynamic (L1268); Add Payment Provider (L1294); unlabeled / dynamic (L1325); Edit (L1328); Delete (L1329); unlabeled / dynamic (L1358); Cancel (L1361); Add Integration (L1532); unlabeled / dynamic (L1560); Edit (L1565); Delete (L1566); unlabeled / dynamic (L1603); Cancel (L1606) | select: Platform analytics period (L91); select: Subscription sales currency (L198); select: label association needs visual/runtime review (L520); input: e.g. GH (L531); select: label association needs visual/runtime review (L534); select: label association needs visual/runtime review (L540); select: label association needs visual/runtime review (L731); select: label association needs visual/runtime review (L797); select: label association needs visual/runtime review (L1082); select: label association needs visual/runtime review (L1199); select: label association needs visual/runtime review (L1213); input: label association needs visual/runtime review (L1234); input: label association needs visual/runtime review (L1244); select: label association needs visual/runtime review (L1258); select: label association needs visual/runtime review (L1346); select: label association needs visual/runtime review (L1515); select: label association needs visual/runtime review (L1582); select: label association needs visual/runtime review (L1588); input: {placeholder} / type={type} (L1659); select: label association needs visual/runtime review (L1669) | Customer Collections; Third-Party Payouts | <Modal> “Onboard New Tenant” (L510); <Modal> “Loading...” (L590); <Modal> “Not Found” (L591); <Modal> “{detail.name}” (L594); <Modal> “Create Platform Admin” (L790); <Modal> “{form.purpose === 'third_party' ? editId ? 'Edit Third-Party Payment Gateway' : 'Add Third-Party Payment Gateway' : editId ? 'Edit Collection Gateway' : 'Add Collection Gateway'}” · state setShowForm (L1339); <Modal> “{editId ? 'Edit Integration' : 'Add Integration'}” · state setShowForm (L1577); <OnboardTenantModal> (L400); <OnboardTenantModal> (L458); <TenantDetailModal> (L459); <CreateAdminModal> (L761); <SharedModal> (L1649) | — |
| [PlatformAdminPaymentAccountsPage.tsx](../ui/src/pages/platform-admin/PlatformAdminPaymentAccountsPage.tsx) | PlatformAdminPaymentAccountsPage | Refresh (L133); Sync (L153); Transfer (L154); Cancel (L195); unlabeled / dynamic (L196) | input: type=number (L192) | — | role="dialog" “Internal transfer” (L190) | — |
| [PlatformMarketplacePageBuilderPage.tsx](../ui/src/pages/platform-admin/PlatformMarketplacePageBuilderPage.tsx) | PlatformMarketplacePageBuilderPage | unlabeled / dynamic (L62) | — | — | — | — |
| [PlatformStorefrontChannelsPanel.tsx](../ui/src/pages/platform-admin/PlatformStorefrontChannelsPanel.tsx) | PlatformStorefrontChannelsPanel | Retry (L177); unlabeled / dynamic (L237); unlabeled / dynamic (L291) | input: type=checkbox (L202); input: {isSecret && secretConfigured ? 'Saved; enter a new value to rotate' : ''} / type={field.type ?? 'text'} (L275) | — | — | — |
| [PromotionsPage.tsx](../ui/src/pages/promotions/PromotionsPage.tsx) | PromotionsPage | New Promotion (L148); Edit (L181); unlabeled / dynamic (L182); unlabeled / dynamic (L183); Cancel (L210); unlabeled / dynamic (L210); Cancel (L221); unlabeled / dynamic (L221) | input: e.g. WELCOME10 (L198); input: label association needs visual/runtime review (L199); select: label association needs visual/runtime review (L201); input: type=number (L204); input: type=datetime-local (L206); input: type=datetime-local (L207); input: type=number (L209); input: label association needs visual/runtime review (L219); input: type=number (L220) | — | <Modal> “New Promotion” · state setShowCreate (L195); <Modal> “dynamic title” · state setEditing (L216) | promotionsApi, venuesApi |
| [ReportsPage.tsx](../ui/src/pages/reports/ReportsPage.tsx) | ReportsPage | unlabeled / dynamic (L166); unlabeled / dynamic (L172); unlabeled / dynamic (L180); Refresh (L339); Load (L341); Delete (L341) | input: Dates from / type=date (L153); input: Dates to / type=date (L155); input: type=number (L157); input: type=number (L158); input: Report name (L171); select: Export format (L175) | — | — | reportsApi, venuesApi |
| [ReservationsPage.tsx](../ui/src/pages/reservations/ReservationsPage.tsx) | ReservationsPage | unlabeled / dynamic (L506); Add package (L519); Edit (L534); Cancel (L599); unlabeled / dynamic (L600); unlabeled / dynamic (L629); unlabeled / dynamic (L642); New Reservation (L661); unlabeled / dynamic (L686); Edit (L688); Confirm (L690); Seat (L691); Complete (L692); No-Show (L693); Cancel (L694); Close (L813); unlabeled / dynamic (L814); Close (L859); Cancel (L880); unlabeled / dynamic (L881); Cancel (L899); unlabeled / dynamic (L900) | input: type=checkbox (L470); select: label association needs visual/runtime review (L476); input: type=number (L483); select: label association needs visual/runtime review (L488); input: type=number (L495); input: type=number (L500); input: label association needs visual/runtime review (L543); input: type=number (L546); select: label association needs visual/runtime review (L549); input: e.g. GHS (L554); textarea: label association needs visual/runtime review (L560); input: type=checkbox (L566); input: type=checkbox (L576); input: type=number (L583); select: label association needs visual/runtime review (L588); input: type=number (L614); input: type=number (L622); input: type=date (L637); input: type=number (L638); input: type=time (L639); input: type=time (L640); input: type=number (L641); input: John Smith (L708); input: +1 (555) 123-4567 (L710); input: type=number (L711); input: type=datetime-local (L713); textarea: Allergies, special occasions, seating preferences... (L714); select: label association needs visual/runtime review (L724); select: label association needs visual/runtime review (L745); select: label association needs visual/runtime review (L752); input: 024 000 0000 (L763); input: label association needs visual/runtime review (L766); input: type=email (L771); input: label association needs visual/runtime review (L776); input: type=email (L779); input: label association needs visual/runtime review (L782); input: MM (L786); input: YYYY (L789); input: label association needs visual/runtime review (L792); select: label association needs visual/runtime review (L873); input: label association needs visual/runtime review (L891); input: label association needs visual/runtime review (L893); input: type=number (L894); input: type=datetime-local (L896); textarea: label association needs visual/runtime review (L897) | — | <Modal> “New Reservation” · state setShowCreate (L705); <Modal> “Reservation Detail” · state setDetailId (L821); <Modal> “dynamic title” · state setSeatRes (L868); <Modal> “Edit Reservation” · state setEditRes (L888) | reservationsApi, diningTablesApi, menuItemsApi, venuesApi, incentiveEligibilitiesApi |
| [IntegrationsPage.tsx](../ui/src/pages/settings/IntegrationsPage.tsx) | IntegrationsPage, TenantTransactionsPage | unlabeled / dynamic (L70); unlabeled / dynamic (L194); Revoke (L211); Add webhook (L316); unlabeled / dynamic (L330); unlabeled / dynamic (L333); Delete (L334); Refresh (L343); unlabeled / dynamic (L359); Previous (L381); Next (L382); New override (L563); · · v · (L568); unlabeled / dynamic (L601); Preview (L602); Send test (L603); Version history (L604); Revert to default (L605); unlabeled / dynamic (L1029); Check status (L1054); unlabeled / dynamic (L1066); unlabeled / dynamic (L1078); Reconcile accounting (L1136); unlabeled / dynamic (L1218); Cancel (L1221); Edit (L1241); unlabeled / dynamic (L1242); unlabeled / dynamic (L1297); Check status (L1317) | input: Night audit integration (L180); select: label association needs visual/runtime review (L184); input: type=datetime-local (L192); input: https://example.com/webhooks/hospitality / type=url (L310); input: * or comma-separated event names (L314); input: label association needs visual/runtime review (L591); select: label association needs visual/runtime review (L593); input: label association needs visual/runtime review (L594); input: label association needs visual/runtime review (L596); input: label association needs visual/runtime review (L597); textarea: label association needs visual/runtime review (L598); textarea: label association needs visual/runtime review (L612); input: {selected.channel === 'Email' ? 'recipient@example.com' : selected.channel === 'Push' ? 'User ID (optional, defaults to you)' : 'User ID (optional, defaults to you)'} (L616); input: type=number (L1065); select: label association needs visual/runtime review (L1090); select: label association needs visual/runtime review (L1118); select: label association needs visual/runtime review (L1171); input: e.g. contractor (L1183); input: e.g. Green Valley Produce (L1188); select: label association needs visual/runtime review (L1192); select: label association needs visual/runtime review (L1202); input: label association needs visual/runtime review (L1211); input: {editingBeneficiaryId ? 'Leave blank to keep saved number' : 'Bank or mobile-money number'} (L1215); select: label association needs visual/runtime review (L1276); input: type=number (L1284); select: label association needs visual/runtime review (L1288); input: label association needs visual/runtime review (L1295) | API keys; Webhooks; Notification templates; Sales channels | <OneTimeSecretModal> “API key created” · state setCreatedKey (L168); <OneTimeSecretModal> “Webhook created” · state setCreatedSecret (L299) | apiKeysApi, financeApi, notificationTemplatesApi, paymentsApi, tenantPaymentAccountsApi, venuesApi, webhooksApi |
| [NotificationPreferencesPage.tsx](../ui/src/pages/settings/NotificationPreferencesPage.tsx) | NotificationPreferencesPage | — | input: type=checkbox (L86) | — | — | notificationsApi |
| [SecuritySettingsPage.tsx](../ui/src/pages/settings/SecuritySettingsPage.tsx) | SecuritySettingsPage | I've saved these codes (L174); Disable (L191); Enable (L193); Regenerate backup codes (L198); Confirm (L224); Confirm (L240); unlabeled / dynamic (L256); Unlink (L276) | input: 6-digit code / 6-digit code (L217); input: Current password / Current password / type=password (L233) | — | — | — |
| [SettingsPage.tsx](../ui/src/pages/settings/SettingsPage.tsx) | SettingsPage | unlabeled / dynamic (L62); unlabeled / dynamic (L120); Cancel (L121); Add Category Rate (L124); unlabeled / dynamic (L168); Cancel (L169); % (L172) | input: Category (leave empty for default) / Category (leave empty for default) (L114); input: New tax rate percentage / 8.25 / type=number (L117); input: type=number (L165) | Light; Dark; System | — | taxRatesApi |
| [StorefrontChannelsPanel.tsx](../ui/src/pages/settings/StorefrontChannelsPanel.tsx) | StorefrontChannelsPanel | unlabeled / dynamic (L366); Generate order webhook secret (L429); Disconnect (L433); unlabeled / dynamic (L454); unlabeled / dynamic (L670); Reject (L721); unlabeled / dynamic (L722); unlabeled / dynamic (L726); unlabeled / dynamic (L762) | select: label association needs visual/runtime review (L356); input: {provider.connection ? 'Leave blank to keep the current value' : ''} (L465); input: {provider.connection ? 'Leave blank to keep the current value' : ''} / type=number (L481); input: {provider.connection ? 'Leave blank to keep the current value' : ''} (L495); input: {provider.connection ? 'Leave blank to keep the current value' : ''} / type=number (L508); input: {provider.connection ? 'Leave blank to keep the current value' : ''} (L522); input: {provider.connection ? 'Comma-separated; leave blank to keep current values' : 'Comma-separated'} (L535); input: {provider.connection ? 'Leave blank to keep the current value' : ''} (L552); input: {provider.connection ? 'Leave blank to keep the current value' : ''} / type=number (L565); input: label association needs visual/runtime review (L585); input: label association needs visual/runtime review (L600); input: label association needs visual/runtime review (L612); input: {provider.connection ? 'Leave blank to keep the saved token' : ''} / type=password (L624); input: {provider.connection ? 'Leave blank to keep the saved secret' : ''} / type=password (L639); input: {provider.connection ? 'Leave blank to keep the current token' : ''} / type=password (L657) | — | <OneTimeSecretModal> “dynamic title” · state setWebhookSetup (L683) | storefrontChannelSyncApi |
| [SubscriptionPage.tsx](../ui/src/pages/settings/SubscriptionPage.tsx) | SubscriptionPage | unlabeled / dynamic (L434); Undo scheduled cancellation (L444); Cancel scheduled change (L454); unlabeled / dynamic (L464); unlabeled / dynamic (L521); {listedPrice != null && price != null && price )} venues · staff {!!plan.moduleKeys?.length && ( )} (L558); unlabeled / dynamic (L700); unlabeled / dynamic (L739); unlabeled / dynamic (L781); unlabeled / dynamic (L818); Refresh (L856) | input: type=checkbox (L418); select: label association needs visual/runtime review (L478); select: label association needs visual/runtime review (L497); input: type=tel (L504); input: type=email (L511); select: label association needs visual/runtime review (L616); input: type=checkbox (L623); select: label association needs visual/runtime review (L639); select: label association needs visual/runtime review (L659); input: type=tel (L666); input: type=email (L673); input: type=checkbox (L687); select: label association needs visual/runtime review (L809); input: label association needs visual/runtime review (L816) | — | — | tenantSubscriptionApi |
| [UserAccessPage.tsx](../ui/src/pages/settings/UserAccessPage.tsx) | UserAccessPage | unlabeled / dynamic (L357); User roles (L364); Roles & permissions (L370); account · (L395); unlabeled / dynamic (L427); Rename (L437); Delete (L438); unlabeled / dynamic (L458); Reset (L510); unlabeled / dynamic (L547); unlabeled / dynamic (L569) | input: staff@example.com / type=email (L335); input: Search tenant users / Search email or role (L385); input: e.g. Night Auditor (L425); input: label association needs visual/runtime review (L435); select: label association needs visual/runtime review (L449); input: Controller, action, or method (L455); select: label association needs visual/runtime review (L505); select: label association needs visual/runtime review (L557) | User roles; Roles & permissions | <Modal> “{selectedAccount.email}” · state setSelectedAccount (L528) | authApi, staffApi, userAccessApi |
| [UserProfilePage.tsx](../ui/src/pages/settings/UserProfilePage.tsx) | UserProfilePage | unlabeled / dynamic (L92) | input: type=file (L80) | — | — | — |
| [OperationalShiftsPage.tsx](../ui/src/pages/shifts/OperationalShiftsPage.tsx) | OperationalShiftsPage | New Shift Template (L125); – assigned · target Required role: Details (L132); Delete (L156); Edit (L157); Cancel (L187); unlabeled / dynamic (L188) | input: e.g. Friday Dinner Service (L166); input: type=datetime-local (L168); input: type=datetime-local (L169); input: type=number (L171); select: label association needs visual/runtime review (L174) | — | <Modal> “{selectedShift.label}” · state setSelectedShift (L149); <Modal> “{editing ? 'Edit Shift Template' : 'New Shift Template'}” (L163); setShowModal( (L45); setShowModal( (L58); setShowModal( (L87); setShowModal( (L163); setShowModal( (L187) | operationalShiftsApi, staffApi |
| [ShiftsPages.tsx](../ui/src/pages/shifts/ShiftsPages.tsx) | ShiftsPage, ShiftSwapsPage | Assign Shift (L117); Complete (L149); No-show (L150); Cancel (L151); Assign (L184); Cancel (L212); unlabeled / dynamic (L213); Request Swap (L378); Accept as me (L417); Cancel (L420); Approve (L424); Reject (L425); Delete (L429); Cancel (L507); unlabeled / dynamic (L508); Cancel (L520); Confirm Reject (L521) | select: label association needs visual/runtime review (L199); select: label association needs visual/runtime review (L206); select: label association needs visual/runtime review (L468); select: label association needs visual/runtime review (L501); textarea: Reason for rejection... (L518) | — | <Modal> “Assign Shift” · state setShowModal (L194); <Modal> “Request Shift Swap” · state setShowModal (L463); <Modal> “Reject Swap” · state setRejectSwap (L515); setShowModal( (L60); setShowModal( (L117); setShowModal( (L184); setShowModal( (L194); setShowModal( (L212); setShowModal( (L265); setShowModal( (L378); setShowModal( (L463); setShowModal( (L507) | operationalShiftsApi, shiftAssignmentsApi, shiftSwapsApi, staffApi |
| [StaffPage.tsx](../ui/src/pages/staff/StaffPage.tsx) | StaffPage | Add Staff (L318); unlabeled / dynamic (L405); Cancel (L462); unlabeled / dynamic (L463); Cancel (L497); unlabeled / dynamic (L498); Cancel (L514); unlabeled / dynamic (L515); Edit staff (L527); Terminate (L535); unlabeled / dynamic (L564); unlabeled / dynamic (L573); Set Compensation (L589) | input: Search staff... / Search staff... (L309); select: Status Filter (L311); select: label association needs visual/runtime review (L382); input: e.g. Head Chef, CFO, Branch Manager (L388); input: Add a custom operational role / Custom qualification name (L404); input: label association needs visual/runtime review (L410); input: label association needs visual/runtime review (L411); input: type=email (L413); select: label association needs visual/runtime review (L415); input: type=date (L419); input: accountMode / type=radio (L426); input: accountMode / type=radio (L431); input: type=password (L438); select: label association needs visual/runtime review (L447); input: label association needs visual/runtime review (L474); input: label association needs visual/runtime review (L475); input: type=email (L477); input: label association needs visual/runtime review (L478); select: label association needs visual/runtime review (L480); input: type=date (L484); input: type=date (L511); textarea: Reason for termination... (L512); input: Staff member photo / type=file (L563); input: type=date (L572); select: label association needs visual/runtime review (L582); input: type=date (L583); input: type=number (L585); input: type=number (L587) | — | <Modal> “Add Staff Member” · state setShowModal (L369); <Modal> “Edit Staff Member” · state setEditMember (L470); <Modal> “dynamic title” · state setTerminateMember (L505); <Modal> “dynamic title” · state setDetailId (L522); setShowModal( (L167); setShowModal( (L175); setShowModal( (L318); setShowModal( (L369); setShowModal( (L462) | authApi, staffApi, userAccessApi, venuesApi |
| [StorefrontDashboardPage.tsx](../ui/src/pages/storefront/StorefrontDashboardPage.tsx) | StorefrontDashboardPage | unlabeled / dynamic (L119) | — | — | — | storefrontAdminApi |
| [StorefrontOperationsPage.tsx](../ui/src/pages/storefront/StorefrontOperationsPage.tsx) | StorefrontOperationsPage | · · (L146); Suspend (L200); Reactivate (L200); Revoke (L210) | — | — | — | — |
| [StorefrontPageBuilderEditor.tsx](../ui/src/pages/storefront/StorefrontPageBuilderEditor.tsx) | StorefrontPageBuilderEditor | {['menu', 'rooms', 'tour-packages', 'storefronts'].includes(block.type) && {[1, 2, 3].slice(0, block.contentLayout === 'featured' ? 1 : undefined).map(item => )} } {block.buttonLabel && block.buttonUrl && ( )} Select to edit (L151); Add section (L327); unlabeled / dynamic (L366); unlabeled / dynamic (L376); unlabeled / dynamic (L377); unlabeled / dynamic (L384); Add your first section (L397); Remove section (L410); Desktop (L423); Mobile (L426); unlabeled / dynamic (L488); unlabeled / dynamic (L493); unlabeled / dynamic (L494); {option.description} (L504); unlabeled / dynamic (L521); Responsive position and size (L547) | input: type=color (L343); input: type=color (L344); input: https://… or uploaded image path / type=url (L345); select: label association needs visual/runtime review (L346); select: label association needs visual/runtime review (L347); input: type=range (L348); select: label association needs visual/runtime review (L349); select: label association needs visual/runtime review (L350); input: label association needs visual/runtime review (L408); input: Add a heading (L524); textarea: Write a short message for customers (L525); input: https://… or uploaded image path / type=url (L526); input: Browse the menu (L528); input: #menu or /orders (L529); input: Show all (L532); select: label association needs visual/runtime review (L534); select: label association needs visual/runtime review (L535); select: label association needs visual/runtime review (L537); input: type=color (L540); input: type=color (L541); select: label association needs visual/runtime review (L542); input: type=number (L543); input: type=number (L557) | — | — | — |
| [StorefrontRegistrationsPage.tsx](../ui/src/pages/storefront/StorefrontRegistrationsPage.tsx) | StorefrontRegistrationsPage | unlabeled / dynamic (L114); · · (L142); Confirm rejection (L179); Cancel (L181); unlabeled / dynamic (L186); Reject (L190); Download (L244) | textarea: Reason (shown to the applicant's team, required) / Reason (shown to the applicant's team, required) (L173) | — | — | — |
| [StorefrontSettingsPage.tsx](../ui/src/pages/storefront/StorefrontSettingsPage.tsx) | StorefrontSettingsPage | unlabeled / dynamic (L276) | input: your-store (L175); input: Shown instead of your tenant name (L179); input: label association needs visual/runtime review (L180); textarea: A short message shown beneath your shop name (L181); textarea: label association needs visual/runtime review (L182); input: type=file (L185); input: label association needs visual/runtime review (L189); input: Brand colour picker / type=color (L194); input: Brand colour hex value / #2563eb (L195); input: type=file (L200); input: https://… / type=text (L204); input: type=file (L208); input: https://… / type=text (L212); select: label association needs visual/runtime review (L216); select: label association needs visual/runtime review (L226); textarea: A closing message or additional customer information (L237); textarea: label association needs visual/runtime review (L240); textarea: label association needs visual/runtime review (L244); input: label association needs visual/runtime review (L252); input: type=email (L253); input: label association needs visual/runtime review (L255); input: Mon–Fri 8am–9pm, Sat 10am–6pm (L256); input: type=number (L262); input: type=checkbox (L264); input: label association needs visual/runtime review (L268) | — | — | — |
| [SuppliersPage.tsx](../ui/src/pages/suppliers/SuppliersPage.tsx) | SuppliersPage | Suppliers ( ) (L439); Purchase Orders ( ) (L442); Requisitions ( ) (L445); Approvals ( ) (L448); Beneficiaries (L451); Delegations (L454); Add line (L484); unlabeled / dynamic (L506); unlabeled / dynamic (L513); Submit for approval (L533); Refresh inbox (L547); Approve (L560); Reject (L567); unlabeled / dynamic (L604); Approve (L618); Reject (L620); unlabeled / dynamic (L650); End delegation (L658); Add Supplier (L677); New PO (L710); Submit (L732); Receive (L737); Cancel (L742); Cancel (L774); unlabeled / dynamic (L775); + Add line (L807); Remove purchase order line (L818); Cancel (L825); unlabeled / dynamic (L826); Cancel (L874); unlabeled / dynamic (L875) | input: Requisition title / Requisition title (L467); select: Requisition currency (L469); input: Department / Department (L474); input: Cost centre / Cost centre (L476); input: Requisition notes / Notes (optional) (L478); select: label association needs visual/runtime review (L490); input: Description (L497); input: Quantity / type=number (L499); input: Estimated unit cost / type=number (L501); input: Budget code (L504); input: Reason required to reject (L564); select: Beneficiary supplier (L579); select: Beneficiary action (L583); input: Beneficiary label (L587); input: Provider (L589); input: Partner code (L591); select: Beneficiary account type (L593); input: Account name (L597); input: Account number (L599); input: Currency (L601); select: Delegator (L637); select: Delegate (L641); input: Delegation valid from / type=datetime-local (L645); input: Delegation valid to / type=datetime-local (L647); input: Supplier name / Supplier name * (L766); input: Contact name / Contact name (L767); input: Email / Email / type=email (L769); input: Phone / Phone (L770); input: Address / Address (L772); select: Approved requisition (L786); select: Purchase order supplier (L794); input: type=date (L800); input: Notes / Notes (L802); select: Line inventory Item ID (L811); input: Line quantity Ordered / Qty / type=number (L815); input: Line unit Cost / Cost / type=number (L816); input: type=number (L847); input: type=number (L855); input: label association needs visual/runtime review (L863) | — | <Modal> “Add Supplier” · state setShowCreateSupplier (L764); <Modal> “New Purchase Order” · state setShowCreatePO (L783); <Modal> “dynamic title” · state setReceiptOrder (L833) | authApi, suppliersApi, inventoryApi, venuesApi |
| [TablesPage.tsx](../ui/src/pages/tables/TablesPage.tsx) | TablesPage | unlabeled / dynamic (L292); Add Table (L295); Edit (L317); unlabeled / dynamic (L318); Free (L321); Seat (L322); Reserve (L323); Release (L337); unlabeled / dynamic (L353); Cancel (L354); unlabeled / dynamic (L367); unlabeled / dynamic (L368); Assign / Replace for Date (L402); Cancel (L438); unlabeled / dynamic (L439); Remove photo (L463); Cancel (L476); unlabeled / dynamic (L477) | select: Section Filter (L287); input: type=checkbox (L307); input: Section name (e.g. Patio, Bar) / Section name (e.g. Patio, Bar) (L352); input: type=date (L383); select: label association needs visual/runtime review (L389); select: label association needs visual/runtime review (L396); input: e.g. Table 11 (L423); input: type=number (L424); select: label association needs visual/runtime review (L427); input: type=file (L434); input: label association needs visual/runtime review (L449); input: type=number (L450); select: label association needs visual/runtime review (L453); input: type=file (L460) | — | <Modal> “Add Dining Table” · state setShowModal (L420); <Modal> “Edit Table” · state setEditTable (L446); setShowModal( (L118); setShowModal( (L125); setShowModal( (L295); setShowModal( (L420); setShowModal( (L438) | diningTablesApi, diningSectionsApi, staffApi |
| [TaxRatesPage.tsx](../ui/src/pages/tax-rates/TaxRatesPage.tsx) | TaxRatesPage | Add Tax Rate (L77); Deactivate (L95); Cancel (L126); unlabeled / dynamic (L126) | input: e.g. Alcohol, Food, General. Leave empty for default. (L124); input: e.g. 8.5 / type=number (L125) | — | <Modal> “Add Tax Rate” · state setShowModal (L121); setShowModal( (L31); setShowModal( (L77); setShowModal( (L121); setShowModal( (L126) | taxRatesApi |
| [TimeClockPage.tsx](../ui/src/pages/time-clock/TimeClockPage.tsx) | TimeClockPage | unlabeled / dynamic (L191); unlabeled / dynamic (L207); unlabeled / dynamic (L245); unlabeled / dynamic (L250); unlabeled / dynamic (L254); History (L270); Start Break (L341); End Break (L342); Clock Out (L343); Clock In (L348) | select: Staff ID (L178); input: type=date (L205); input: type=date (L206) | — | — | timeClockApi, staffApi |
| [TimeOffPage.tsx](../ui/src/pages/time-off/TimeOffPage.tsx) | TimeOffPage | Check Conflicts (L131); Request Time Off (L145); Conflicts (L179); Review (L183); Cancel (L188); Request (L222); Dismiss (L249); Cancel (L270); unlabeled / dynamic (L271); Approve (L282); Reject (L285); Cancel (L291); unlabeled / dynamic (L292) | select: Status Filter (L153); select: label association needs visual/runtime review (L259); input: type=date (L265); input: type=date (L266); textarea: e.g. Family event, vacation... (L268); textarea: Add notes... (L289) | — | <Modal> “Request Time Off” · state setShowModal (L254); <Modal> “dynamic title” · state setReviewRequest (L278); setShowModal( (L54); setShowModal( (L145); setShowModal( (L222); setShowModal( (L254); setShowModal( (L270) | timeOffApi, staffApi |
| [TourismDashboardPage.tsx](../ui/src/pages/tourism/TourismDashboardPage.tsx) | TourismDashboardPage | Refresh (L55) | — | — | — | tourismApi |
| [TourismFleetPanel.tsx](../ui/src/pages/tourism/TourismFleetPanel.tsx) | TourismFleetPanel | unlabeled / dynamic (L248); unlabeled / dynamic (L281); unlabeled / dynamic (L325); unlabeled / dynamic (L358); unlabeled / dynamic (L402); unlabeled / dynamic (L441); unlabeled / dynamic (L480); Close (L512); unlabeled / dynamic (L542); unlabeled / dynamic (L572) | input: label association needs visual/runtime review (L254); input: label association needs visual/runtime review (L257); input: label association needs visual/runtime review (L260); select: label association needs visual/runtime review (L263); select: label association needs visual/runtime review (L268); select: label association needs visual/runtime review (L273); input: type=number (L278); select: label association needs visual/runtime review (L331); input: label association needs visual/runtime review (L338); input: label association needs visual/runtime review (L341); input: type=date (L344); input: type=checkbox (L352); select: label association needs visual/runtime review (L409); input: type=date (L418); input: type=date (L421); input: type=number (L424); input: type=number (L427); input: type=number (L430); input: type=number (L433); input: label association needs visual/runtime review (L436); select: label association needs visual/runtime review (L525); select: label association needs visual/runtime review (L555) | — | — | fleetApi, tourismApi |
| [TourismPackagesPanel.tsx](../ui/src/pages/tourism/TourismPackagesPanel.tsx) | TourismPackagesPanel | New package (L203); Cancel (L288); unlabeled / dynamic (L299); {showDestinationForm ? 'Close destination form' : 'Add destination'} (L314); Cancel (L413); unlabeled / dynamic (L414) | input: label association needs visual/runtime review (L243); input: GH (L253); textarea: label association needs visual/runtime review (L263); input: type=file (L271); select: label association needs visual/runtime review (L329); input: label association needs visual/runtime review (L357); input: label association needs visual/runtime review (L367); input: type=number (L378); input: USD (L390); textarea: label association needs visual/runtime review (L403) | — | — | incentiveEligibilitiesApi, tourismApi |
| [TourismPartnerPage.tsx](../ui/src/pages/tourism/TourismPartnerPage.tsx) | TourismPartnerPage | unlabeled / dynamic (L37); Try again (L52) | — | — | — | tourismPartnerApi |
| [TourismPartnersPanel.tsx](../ui/src/pages/tourism/TourismPartnersPanel.tsx) | TourismPartnersPanel | Add partner (L138); Manage access (L180); Close partner form (L198); Cancel (L263); unlabeled / dynamic (L264) | input: label association needs visual/runtime review (L204); select: label association needs visual/runtime review (L207); input: type=email (L213); input: type=tel (L216); input: type=number (L219); input: type=checkbox (L237); input: type=checkbox (L254); input: type=checkbox (L258) | — | setFormOpen( (L49); setFormOpen( (L57); setFormOpen( (L74) | tourismApi |
| [VenuesPage.tsx](../ui/src/pages/venues/VenuesPage.tsx) | VenuesPage | Add Venue (L97); Edit (L122); Delete (L131); Cancel (L161); unlabeled / dynamic (L162); Cancel (L209); unlabeled / dynamic (L210) | input: Search venues... / Search venues... (L95); input: e.g. Acme Uptown (L144); select: label association needs visual/runtime review (L148); select: label association needs visual/runtime review (L154); input: label association needs visual/runtime review (L174); select: label association needs visual/runtime review (L178); input: type=time (L185); select: label association needs visual/runtime review (L189); input: type=time (L197); input: type=number (L201); input: type=number (L205) | — | <Modal> “Add New Venue” · state setShowModal (L139); <Modal> “Edit Venue” · state setEditVenue (L169); setShowModal( (L46); setShowModal( (L97); setShowModal( (L139); setShowModal( (L161) | venuesApi |
| [WaitlistPage.tsx](../ui/src/pages/waitlist/WaitlistPage.tsx) | WaitlistPage | unlabeled / dynamic (L347); Add to Waitlist (L348); Details (L374); Edit (L376); Notify (L379); Seat (L382); Cancel (L385); unlabeled / dynamic (L387); Cancel (L408); unlabeled / dynamic (L409); Cancel (L426); unlabeled / dynamic (L427); Cancel (L444); unlabeled / dynamic (L445); Close (L464) | select: label association needs visual/runtime review (L400); input: e.g. John Smith (L419); input: 555-0100 (L420); input: type=number (L422); input: 20 / type=number (L423); input: label association needs visual/runtime review (L437); input: label association needs visual/runtime review (L438); input: type=number (L440); input: type=number (L441) | — | <Modal> “dynamic title” · state setSeatTarget (L395); <Modal> “Add to Waitlist” · state setShowModal (L416); <Modal> “Edit Waitlist Entry” · state setEditEntry (L434); <Modal> “Waitlist Entry Details” (L452); setShowModal( (L167); setShowModal( (L348); setShowModal( (L416); setShowModal( (L426) | waitlistApi, diningTablesApi, ordersApi, reservationsApi, hotelPmsApi, mealBookingsApi |

## Mobile design capture checklist

- Capture each routed page at the target phone width in: initial/loading, populated, empty, validation/error, and permission/module-restricted states where applicable.
- For each listed action, open its resulting editor, confirmation, menu, or detail view; record dismissal, back behavior, save/cancel behavior, and destructive confirmation.
- Follow every in-page tab candidate and record the selected state, content, and any tab-specific actions.
- Exercise the tenant navigation drawer, search, notification panel, profile/theme actions, and platform-admin navigation as separate shell states.
- Include representative long lists, forms, keyboard-visible layouts, and scroll positions; source inventory cannot infer API-dependent content or every runtime branch.

## Inventory limitations

- Generated from route declarations and source-level JSX. Dynamically assembled labels, controls rendered by data, CSS-only interactions, canvas/maps, and controls implemented in shared children may not be attributed to the parent screen.
- The per-screen section covers routed page components. Follow links to shared components and inspect [shared UI](../ui/src/components/) and the applicable child pages when they own further interaction states.
- Re-run after UI changes with `node tools/generate-web-ui-screen-inventory.mjs`; update the checklist with screenshots separately when visual evidence is required.
