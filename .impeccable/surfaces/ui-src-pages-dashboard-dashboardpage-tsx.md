---
version: 1
slug: "ui-src-pages-dashboard-dashboardpage-tsx"
primary_target: "ui/src/pages/dashboard/DashboardPage.tsx"
related_targets: ["ui/src/pages/platform-admin/PlatformAdminPages.tsx"]
---

## Surface

Platform Admin Overview and tenant Dashboard — Operate surfaces for platform administrators and tenant owners/managers. These views share a visual language but not data scope or responsibilities.

## Scope and constraints

Platform Admin summarizes the existing tenant directory response and links into tenant management; it must not imply live monitoring or billing data it does not fetch. Tenant Dashboard stays scoped to the selected venue and current reporting endpoints. Preserve owner/manager dashboard access, role-user `RoleDashboard` routing, entitlements, venue selection, report ranges, quick-action routes, and existing chart data. Use plain-language status labels, explicit loading/error/empty states, and avoid treating absent data as a healthy result.

## Direction contract

THESIS: Make each overview a dependable status read: portfolio health for platform staff, and trading plus service exceptions for venue operators. Refuse the default grid of interchangeable KPI cards and charts.

OWN-WORLD: Airport arrivals and departures displays: enamel navy fields, porcelain-white working surfaces, teal for ordinary/ready states, amber for attention, and coral for critical states. Use tightly aligned numbers, a fixed status column, concise labels, and strong contrast. Keep standard app navigation, buttons, selects, charts, and tables; never imply a live feed when the API provides only a snapshot.

STORY: Platform administrators read tenant totals and status before opening the tenant directory or onboarding. Venue operators select a venue, read its seven-day trading summary, and see kitchen or stock exceptions before recent orders and product mix.

FIRST VIEWPORT: Platform Admin leads with a navy portfolio roll-up, a labeled status distribution, and a recent-tenant table whose status column stays aligned; directory and onboarding actions remain obvious. Tenant Dashboard leads with the selected venue and seven-day revenue in a navy trading field, followed by compact order, average-value, and kitchen metrics; a focused attention queue and recent-order board come before charts and quick actions.

FORM: The Arrival Board, Impeccable’s top-ranked grounded candidate and pick; seed:1c62fede1eb640b7.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

## Unresolved decisions

No product or behavior decisions block implementation. The user asked to continue without choosing from the hidden board, so this build follows The Arrival Board, the round’s Impeccable’s Pick.
