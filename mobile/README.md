# HospitalityOS Mobile

Flutter apps for iOS and Android share one codebase, with separate tenant and
customer sign-in flows and separately stored sessions.

## Run locally

Install Flutter, then from this directory run:

```sh
flutter pub get
flutter run
```

By default, the app targets `http://10.0.2.2:5001/api/v1` on Android emulators
and `http://localhost:5001/api/v1` elsewhere. Set `API_BASE_URL` when running
against another backend:

```sh
flutter run --dart-define=API_BASE_URL=https://your-host/api/v1
```

For an Android emulator, `10.0.2.2` is the host computer. Run the API on the
host at port `5001`; the welcome-screen endpoint note is setup guidance, not a
live connectivity check. Physical Android devices need a reachable host URL
instead of the emulator-only address.

Use HTTPS for real devices and production. The iOS local HTTP exception is for
simulator development only.

## Current coverage

- Tenant sign-in, MFA challenge, venue selection, overview, and mobile
  workspaces corresponding to the tenant web navigation: service, people,
  catalog and stock, business, guest services, and administration. Lists load
  tenant-scoped API data with search, refresh, record detail, loading, empty,
  and error states. Dedicated workflows cover staff profiles and roles, shift
  assignments and swaps, location-verified time clock actions and approval,
  storefront signup review, storefront account/team operations, storefront
  settings, supplier directory search and creation, and catalog CSV validation
  and application.
- Other modules expose their corresponding tenant API data and supported
  lifecycle actions. Current workflows include order and kitchen status
  transitions, reservation lifecycle, waitlist creation/seating, delivery
  assignment/status, table status, inventory adjustments/waste/counts,
  menu availability, shift-swap requests, notification inbox actions, and
  per-category notification preferences. Time off has a dedicated request flow
  with inclusive date ranges, status filters, conflict checks, manager review,
  and role-aware cancellation. User access supports invitations, staff-account
  linking, and role changes; tax rates support create, update, and deactivate;
  integrations supports API-key and webhook management. Create/edit/delete is
  limited to resources with compatible mobile forms; modules without those
  forms are explicitly read-only rather than sending guessed payloads.
- The supplier workspace includes purchase-order draft creation, submission,
  cancellation, idempotent goods receipt, requisition drafting/submission, and
  eligible-manager approvals. Approval-rule administration/delegations and
  supplier beneficiary changes still need dedicated mobile workflows.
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
principal and tenant using platform secure storage.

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
