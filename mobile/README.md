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

Use HTTPS for real devices and production. The iOS local HTTP exception is for
simulator development only.

## Current coverage

- Tenant sign-in, MFA challenge, venue selection, overview, and tenant module
  records. Endpoint-backed actions cover order and kitchen status transitions,
  reservation lifecycle, waitlist creation/seating, delivery assignment/status,
  table status, inventory adjustments/waste, inventory-count lines/submission/
  approval, menu availability, and time-off review. JSON create/edit/delete is
  limited to tables, shifts, menu items/categories, and inventory items;
  remaining modules are read-only until their workflows are implemented.
  Venue-bound screens use the selected venue, which is also supplied to create
  payloads where required.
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

Push notifications and Firebase are intentionally not included.

## Store signing

The Android release build never falls back to the debug key. To sign a release,
create `android/key.properties` locally with `storeFile`, `storePassword`,
`keyAlias`, and `keyPassword`; `storeFile` is relative to the `android`
directory. The properties file and keystore files are ignored by Git. Apple
distribution signing requires a registered bundle identifier, Apple Developer
team, and provisioning profile in Xcode. These credentials and store accounts
must be supplied by the app owner; do not commit signing secrets.

## Verify

```sh
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --simulator --no-codesign
```

The iOS simulator project supports simulator and device platforms. Xcode's
iOS 26.5 platform download currently reports that the version is unavailable;
an iOS simulator build therefore remains blocked until Apple makes that
component available. Store release signing is also owner-provided: Android
requires the local `android/key.properties` and keystore described above, and
iOS distribution requires the owner's Apple Developer team and provisioning.
