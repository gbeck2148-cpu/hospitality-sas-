---
name: HospitalityOS
description: A clear, dependable workspace for hospitality operations.
colors:
  brand-indigo-600: "#4968bb"
  brand-indigo-900: "#29385d"
  orders-forest: "#173c32"
  orders-route-yellow: "#f3c84b"
  orders-paper: "#fffdf5"
  orders-vermilion: "#8b3022"
  dashboard-enamel: "#142b43"
  dashboard-teal: "#2d9a8d"
  dashboard-amber: "#e6b642"
  dashboard-coral: "#dc5b49"
  dashboard-ground: "#edf0ef"
  dashboard-line: "#d7e0e1"
  neutral-white: "#ffffff"
  neutral-app-ground: "#f4f6fb"
  neutral-text: "#202b40"
  neutral-border: "#dde2ec"
typography:
  display:
    fontFamily: "Barlow Condensed, Inter, ui-sans-serif, sans-serif"
    fontSize: "clamp(2rem, 3vw, 4rem)"
    fontWeight: 700
    lineHeight: 1
    letterSpacing: "-0.03em"
  body:
    fontFamily: "Inter, ui-sans-serif, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: 1.5
rounded:
  compact: "5px"
  dashboard: "8px"
  control: "16px"
  app-card: "20px"
components:
  button-primary:
    backgroundColor: "{colors.brand-indigo-600}"
    textColor: "{colors.neutral-white}"
    rounded: "{rounded.control}"
  dashboard-action:
    backgroundColor: "{colors.dashboard-enamel}"
    textColor: "{colors.neutral-white}"
    rounded: "{rounded.compact}"
  dashboard-status:
    rounded: "{rounded.compact}"
---

# Design System: HospitalityOS

## Overview

**Creative North Star: "One Operating Standard, Distinct Service Scenes"**

HospitalityOS brings dense operational information into a consistent, task-first workspace. Navigation, familiar controls, keyboard focus, readable body typography, and explicit data states are shared foundations. Surface-specific visual worlds then help staff identify the kind of work in front of them rather than forcing every task into one generic dashboard template.

The Orders workspace uses the compact wayfinding language of Trotro Route Placards. The Platform Admin Overview and tenant Dashboard use the high-contrast status rhythm of an airport arrival board. These scoped systems keep their own palettes and signature cues; neither changes the application's navigation shell or turns status into color-only decoration.

**Key Characteristics:**
- Shared operational controls, shell conventions, and accessible text hierarchy.
- Route-specific color and display treatments stay within their documented surfaces.
- High-information layouts prioritize scan order, named states, and direct next actions.

## Colors

The shared application shell uses indigo and cool neutrals; Orders and Dashboard overviews use separate, deliberately bounded palettes.

### Primary
- **Application indigo:** the shared primary action and application brand scale.
- **Dashboard enamel navy:** the large portfolio and trading summary fields on overview surfaces.
- **Orders forest green:** the placard field and primary order emphasis in the Orders workspace.

### Secondary
- **Dashboard signal teal:** ready and ordinary states on dashboard overviews.
- **Orders route yellow:** the active service stop on the Orders route strip.

### Tertiary
- **Dashboard attention amber:** degraded or attention-needed states; pair with a written status.
- **Dashboard critical coral:** urgent exceptions and critical states; pair with a written status.
- **Orders vermilion:** stopped routes and actionable order errors.

### Neutral
- **Porcelain white and Orders paper:** readable work surfaces, scoped respectively to the overview boards and Orders.
- **Dashboard ground and line:** the overview boards' page ground and dividers.
- **Application ground, text, and border:** the shared shell's neutral surfaces, foregrounds, and control boundaries.

**The Scope Boundary Rule.** Do not spread an Orders or Dashboard palette into unrelated routes. Keep surface-specific color inside its documented workspace unless the shared application theme is deliberately changed.

## Typography

**Display Font:** Barlow Condensed (with Inter and system sans-serif fallbacks)  
**Body Font:** Inter, ui-sans-serif, system-ui, sans-serif  
**Label/Mono Font:** Use the existing application label styles; monospace is reserved for actual identifiers or code.

**Character:** Compact display numerals bring a destination-board rhythm to large dashboard values and Orders headings. The neutral body stack keeps tables, forms, and operational instructions familiar and legible.

### Hierarchy
- **Display** (700, fluid 2rem–4rem, tight leading): the dashboard's lead figures and compact section display where the scoped visual world calls for it.
- **Headline** (700, responsive 1.5rem–2rem): page and major work-area headings.
- **Title** (600–700, about 1.05rem): panel and section labels.
- **Body** (400, 14px, 1.5 line-height): operational content and supporting explanations.
- **Label** (600–750, 10–13px, tracked uppercase when table metadata): status legends, table headings, and compact metric labels.

## Layout

Keep the existing tenant and platform navigation shells. Inside a route, lead with its highest-value work: Orders keeps search, filters, and its service queue in view; Platform Admin starts with portfolio counts and a tenant status index; the tenant Dashboard starts with the selected venue and seven-day trading summary, followed by service exceptions and recent orders.

Use compact aligned readouts and named table columns on desktop. At narrow widths, overview summaries reflow to two columns or a stack; dense tables scroll horizontally instead of hiding fields. Preserve standard web navigation, buttons, selects, charts, and tables.

## Elevation & Depth

Operational surfaces rely on clear tonal fields and full borders rather than decorative shadows. Navy summary regions sit against light work surfaces. Use elevation only where the existing application component requires it; do not use glows to communicate status or importance.

## Shapes

Dashboard panels and summary fields use compact, lightly rounded corners (8px); dashboard actions and status labels use tighter corners (5px). Existing shared app cards and controls retain their larger familiar rounding (16–20px). Borders define dense tables and work areas without one-sided accent rails.

## Components

### Buttons
- Shared application primary and secondary actions retain the existing accessible control variants and visible keyboard focus.
- Dashboard actions use a compact, squared treatment; the primary tenant-management action uses enamel navy, while secondary actions remain porcelain white with a complete border.
- Orders actions keep their order-workspace treatment. Do not mix the two route-specific palettes.

### Chips
- Dashboard tenant and order statuses use a written label with a restrained tinted background and full boundary. Color is supplementary, never the only status cue.
- Orders route markers remain alongside the order's written state.

### Cards / Containers
- Dashboard work areas use flat white surfaces, a complete cool border, and an 8px corner. The portfolio and trading summary are distinct navy fields, not interchangeable metric cards.
- Orders queue and order-creation surfaces follow the Orders workspace direction.

### Inputs / Fields
- Keep the existing standard application field behavior and keyboard focus. The venue selector remains a labeled native select and stays connected to the venue API.

### Navigation
- Preserve the platform and tenant shells, labels, routes, and responsive navigation behavior. A surface's visual world does not replace the navigation model.

### Portfolio and Trading Readouts
Large tabular figures align in fixed columns within a dark field. Their labels and time scope remain visible; use only data returned by the existing APIs and make its snapshot/range clear.

## Do's and Don'ts

### Do:
- **Do** keep tenant, venue, and staff counts tied to their existing API responses.
- **Do** label loading, empty, error, and healthy zero-alert states distinctly.
- **Do** pair every colored status with readable text and a clear next action when one exists.
- **Do** preserve role-based routing, tenant scoping, entitlements, and controller permissions.

### Don't:
- **Don't** imply a live monitor or invent trends when the API returns a directory snapshot or a bounded report.
- **Don't** present missing or failed data as an all-clear result.
- **Don't** use a surface's distinctive palette as a generic decoration on unrelated pages.
- **Don't** replace standard controls, navigation, or readable table structure with a metaphor.
