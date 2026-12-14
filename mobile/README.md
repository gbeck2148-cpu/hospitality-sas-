# HospitalityOS Mobile

Flutter apps for iOS and Android share one codebase, with separate tenant and
customer sign-in flows and separately stored sessions.

## Run locally

Install Flutter, then from this directory run:

```sh
flutter pub get
flutter run
```

By default, the app targets the live Railway API at
`https://intimr.up.railway.app/api/v1`. To use another deployment or a local
backend, override `API_BASE_URL` at build/run time:

```sh
flutter run --dart-define=API_BASE_URL=https://your-service.example/api/v1
```

For local development, use `http://10.0.2.2:5001/api/v1` on Android emulators
or `http://localhost:5001/api/v1` on iOS simulators. Physical devices need a
reachable host URL instead of an emulator-only address. The sign-in screen can
check the configured backend health endpoint before authentication.

Use HTTPS for real devices and production. Local HTTP is only for simulator
development.

## Current coverage

- A shared Material 3 theme keeps buttons, fields, status feedback, dialogs,
  and bottom sheets consistent across the mobile workspaces. Tenant and
  customer navigation uses a bottom bar on phones and an adaptive rail on
  expanded layouts. Tenant navigation follows the operations language in the
  product reference: Home, Bookings, Orders, Finance, and More.
- Shared visual values live in `lib/ui/mobile_theme.dart`: use `MobilePalette`,
  `MobileSpacing`, `MobileRadius`, `MobileTypography`, `MobileIconSize`,
  `MobileLayout`, and `MobileTouchTarget` instead of adding screen-specific
  copies of common colors, type sizes, and dimensions. Summary rows, permission
  controls, and dashboard metrics reflow to available width; dialogs adapt to
  the viewport.
  Business defaults should come from tenant/API data or remain unset until the
  user provides them; API enum values remain explicit contract options.
- Dedicated mobile forms replace raw JSON entry for venue, inventory, inventory
  category, menu item, and menu category create/edit workflows. API 404 and
  403 responses are translated into actionable plan, entitlement, and permission
  guidance instead of raw HTTP labels.
- Tenant sign-in, MFA challenge, venue selection, overview, and mobile
  workspaces corresponding to the tenant web navigation: service, people,
  catalog and stock, business, guest services, and administration. Lists load
  tenant-scoped API data with search, refresh, record detail, loading, empty,
  and error states. Dedicated workflows cover staff profiles and roles,
  shift-template creation, editing and deletion with staffing targets and
  operational-role requirements, searchable and status-filtered shift
  assignments with an active-staff roster and manager-only actions, and swaps,
  location-verified time clock actions and approval,
  storefront signup review, storefront account/team operations, storefront
  settings with page-builder section/block editing and image uploads, supplier
  directory search and creation, and catalog CSV validation and application.
- Procurement is exposed as dedicated workspaces for supplier purchase orders,
  requisitions and approvals, and approval rules and delegations. These reuse
  one implementation path so they do not duplicate supplier or approval logic.
- Native image selection and upload is supported for menu items, signed-in user
  and staff profile photos, tourism destinations (used on related package
  cards), hotel rooms, and dining tables. JPEG, PNG, WebP, and GIF files are
  accepted up to the backend's 10 MB limit.
- Other modules expose their corresponding tenant API data and supported
  lifecycle actions. Current workflows include order and kitchen status
  transitions, reservation lifecycle, waitlist creation/seating, delivery
  assignment/status, table status, inventory adjustments/waste/counts,
  menu availability, shift-swap requests, notification inbox actions, and
  per-category notification preferences. Time off has a dedicated request flow
  with inclusive date ranges, status filters, conflict checks, manager review,
  and role-aware cancellation. User access supports searchable, paginated
  accounts, invitations with operational-role assignment, staff-account
  linking, account-role changes, and custom-role permission management. Tax
  rates support create, update, and deactivate; integrations supports API-key
  and webhook management. Create/edit/delete is
  limited to resources with compatible mobile forms; modules without those
  forms are explicitly read-only rather than sending guessed payloads.
- Payroll currently supports run listing, draft calculation, run details and
  payslip summaries, draft deletion/voiding, and overtime-rule review and
  owner-only editing. Finalization and salary payout still require approved
  automation proposals; payroll beneficiaries, filings, compliance workflows,
  and approved proposal management require the Automations workspace. Issued
  payslip PDFs can be shared from the payroll run detail sheet.
- Finance currently supports Journal ledger, Chart of accounts, Accounting
  periods, FX & settings, and Trial balance: balanced journal drafts with separate-user proposal approval and
  proposal-gated posting; property-scoped accounts with parent and activation
  controls; tenant-wide period creation, close-checklist review,
  proposal-gated close/reopen, owner-only locking/reopening, FX & settings.
  The FX tab supports owner-only finance settings, effective-dated exchange
  rate drafts, and Draft exchange-rate approval/rejection. Trial balance supports
  date range and property scope, posted-ledger totals, and balance warnings.
  AR/AP & banking supports customer and supplier invoice creation/listing,
  invoice settlement, bank-account creation, and reconciliation creation.
  Data readiness supports period and property scoping, latest-assessment
  loading, evaluation, stale-status detection, and expandable evidence checks.
  Planning supports budget listing/creation, line entry, variance, submission,
  owner decisions and locking, forecast creation/listing, scenario creation,
  labor analysis, and Financial audit ledger integrity checks, audit plans,
  findings, management responses, independent sign-off, and evidence links.
- Tax rates support venue-scoped decimal-to-percentage display, create/update,
  and deactivation.
- Reports supports operational report selection, date/property scope, saved-report
  CRUD, loading current report payloads, and sharing CSV, XLSX, or PDF exports.
- Audit log supports owner/manager/auditor access, tenant-scoped filtering,
  pagination, operation/table summaries, and before/after JSON details.
- Integrations supports owner-only API keys, webhook create/delete,
  notification-template effective-listing/edit-preview/remove override, and
  storefront sales-channel/review status display.
- Security supports MFA TOTP enrollment/confirmation, disablement with password,
  backup-code regeneration, linked-provider listing, Google unlink restrictions,
  and Google authorization launch.
- Subscription & billing supports current-plan, entitlement, usage, add-on, and
  invoice review, plus explicit free/trial activation, cancellation, auto-renew,
  and add-on scheduling actions.
- Notifications supports inbox read/remove/read-all actions, per-category
  channel preferences, and push-device status for the signed-in account.
- Automations supports agent listing/create/run/enable/delete, task actions and
  feedback, proposal approval/rejection, issue review, controls, and improvement
  suggestions.
- Hotel PMS supports property-scoped room types and rooms, room-status changes,
  guest creation, reservation creation and lifecycle actions, and housekeeping
  task/status management.
- Tourism supports overview metrics, destinations, package creation/publish/retire,
  departure creation and lifecycle actions.
- Tourism partners supports availability, partner booking creation, own bookings,
  vouchers, invoices, and commission statements.
- Orders supports property-scoped queue listing, status filters, detail view,
  order placement, and lifecycle transitions with delivery-aware dispatch.
- Kitchen supports property/station filters, ticket start/ready/bump/void actions,
  manual tickets, status changes, and team-message review.
- Menu supports property-scoped items, category assignment, availability toggles,
  creation/deactivation, and dedicated menu-category create/edit/delete.
- Tables and reservations support property-scoped table creation/status, reservation
  creation, and confirm/seat/complete/cancel/no-show lifecycle actions.
- Waitlist supports join, notify, seat, and cancel actions.
- Deliveries supports ready-order creation, rider/staff assignment, rider application
  review, and delivery status transitions.
- Rider entry opens a separate rider workspace with registration/login,
  tenant applications, delivery claiming and status updates, location reporting,
  notification read state, and local sign-out.
- Meal contracts have a dedicated operations workspace for plans, schedules,
  meal types, entities, members and preferences, access links, proposal review,
  invoices, balances, top-up initiation/status refresh, collection partners,
  and kitchen summaries. Top-ups use the tenant's configured collection
  provider and active methods; Paystack card payments use hosted checkout.
  The tenant API does not expose top-up history or a separate payment
  completion endpoint; pending top-ups can be refreshed after provider
  confirmation.
- Meal-plan members and entity administrators have separate token-based portal
  workspaces for meal ordering, preferences, member management, access links,
  order review, and contract administration.
- Incentive eligibility supports selecting a menu item, reservation package,
  or tourism package before saving promotion, loyalty, and gift-card rules.
  Dining sections supports section CRUD and date-specific server coverage.
- Multi-venue catalog supports shared item create/update, publish with
  venue-override conflict feedback, and audited KPI-definition export.
- Tenant password recovery supports reset requests and token-based password
  updates without revealing whether an email belongs to an account.
- Staff supports profiles, employment status, and owner-only compensation history.
- Shift templates and assignments support create/edit/delete templates and assign,
  confirm, complete, no-show, and cancel assignment actions.
- The supplier workspace includes purchase-order draft creation, submission,
  cancellation, idempotent goods receipt, requisition drafting/submission, and
  eligible-manager approvals. Owners can configure procurement approval rules
  and create or end approval delegations. Supplier beneficiary changes still
  need a dedicated mobile workflow.
- Venue-bound modules use the selected venue and pass it to the relevant API
  requests. Backend authorization remains authoritative; mobile does not
  bypass tenant scoping or the API's role checks.
- Customer marketplace discovery, menu search and category filters, cart,
  cash/card/mobile-money payment initiation, reservations with availability
  checks and cancellation, order history, account sign-in/creation, and
  communication preferences. Payment details are validated before order
  creation, and retrying a failed payment reuses the already-created order.
- Offline connectivity banner and `hospitalityos://?tenant=<subdomain>` deep
  links.

The mobile app uses the existing `/api/v1` backend. Tenant requests send
`X-Tenant-ID`; customer storefront requests resolve the tenant with the
`tenant` query parameter. Access and refresh tokens are stored separately per
principal and tenant using platform secure storage. Riders use an independent
bearer-token principal without tenant scoping or storefront refresh. Meal-portal
session tokens are held in memory and sent only through their explicit
member/admin request headers.

For iOS debug builds running in the Simulator, secure-storage values use
process-memory storage because the local ad-hoc simulator signature may not
include Keychain entitlements. These values are cleared when the app restarts.
iOS devices and non-debug builds continue to use Keychain secure storage.

Push notifications and Firebase are intentionally not included. Catalog import
on mobile currently accepts pasted CSV text; the web app's XLSX/PDF parsing and
registration-file download/review are not yet available in the mobile client.

## Store signing

The Android release build never falls back to the debug key. To sign a release,
create `android/key.properties` locally with `storeFile`, `storePassword`,
`keyAlias`, and `keyPassword`; `storeFile` is relative to the `android`
directory. The properties file and keystore files are ignored by Git. Apple
distribution signing requires a registered bundle identifier, Apple Developer
team, and provisioning profile in Xcode. These credentials and store accounts
must be supplied by the app owner; do not commit signing secrets. Without
`key.properties`, a release APK is unsigned and cannot be installed or
distributed; use `flutter run` or `flutter install --debug` for emulator
testing.

## Verify

```sh
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --simulator --no-codesign
```

The Android debug APK and iOS simulator app build successfully with the
commands above. Store release signing is owner-provided: Android requires the
local `android/key.properties` and keystore described above, and iOS
distribution requires the owner's Apple Developer team and provisioning.
