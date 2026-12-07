---
version: 1
slug: "ui-src-pages-orders-orderspage-tsx"
primary_target: "ui/src/pages/orders/OrdersPage.tsx"
related_targets: ["ui/src/pages/orders/OrderSplitsPanel.tsx"]
---

## Surface

Orders workspace — Operate surface for hospitality staff who create, track, adjust, split, and collect payment for venue orders.

## Scope and constraints

Order entry captures items, tip, one promotion or manual discount/comp, and optional bill splits before collection. Payment method and contact/payment details stay in the separate initiation step. Split checks are created after the order is saved and its adjustments are attempted. If an adjustment or split fails, show the failure and allow staff to continue to collection at the confirmed order total. Preserve tenant scoping, current order states, manager/owner authorization for discounts and comps, and explicit loading, error, and retry states.

## Direction contract

THESIS: Make each order's next service stop unmistakable without changing how staff navigate the page.

OWN-WORLD: Trotro destination placards: deep green sign fields, warm sign yellow, off-white ground, and a small vermilion signal; use bold, legible sign lettering, compact route-number density, and one signature route strip. Keep the normal app shell, sortable table, standard controls, and clear written statuses. The route strip is a progress layer, never a replacement for order facts.

STORY: Staff build the complete order and its price adjustments and split plan before collection, then choose a payment method and provide payment details in a separate step. Each setup result is explicit; failed optional actions do not hide the saved order or block collection.

FIRST VIEWPORT: Keep Orders, search, status filters, and the sortable service queue immediately visible. Show the order's active workflow stop in a compact route strip beside its written status. New Order opens a focused, responsive form with items and pricing options together; payment method and contact/account details remain in the later collection step.

FORM: Trotro Route Placards, assigned lead, candidate 3 of seven; seed:092addc3c096c471.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
