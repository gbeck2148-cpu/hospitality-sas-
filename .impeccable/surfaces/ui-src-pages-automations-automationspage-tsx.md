---
version: 1
slug: "ui-src-pages-automations-automationspage-tsx"
primary_target: "ui/src/pages/automations/AutomationsPage.tsx"
related_targets: []
---

## Surface

Automations workspace — Operate surface for tenant owners, managers, and staff who configure deterministic agents, review assigned work, and approve sensitive actions.

## Scope and constraints

Agents can be event-driven, scheduled, or run manually. Every active tenant staff user can create, edit, run, and use agents for assigned work. Agents monitor orders and low stock, assign staff follow-ups, and stage supplier-order drafts or inventory adjustments for explicit approval. Supplier orders are drafts only and are never transmitted automatically. Stock changes and purchase-order drafts require approval by a person with the corresponding operational permission. The surface must show real run/task states, preserve tenant scoping, and provide clear loading, empty, and error states.

## Direction contract

THESIS: Show the automations that create work beside the work they create; refuse a setup-only list that hides the operational consequences.

OWN-WORLD: Inherit the existing HospitalityOS operating interface: dark navy navigation, a cool slate workspace, white work surfaces, restrained indigo actions, and amber only for pending approval. Use the existing system typography, spacing, tables, dialogs, and status-chip conventions. The signature move is the balanced split between agent controls and active work; do not introduce a new visual identity or decorative metaphor.

STORY: Any tenant staff user can see which agents are active, what they last did, and which tasks need attention, then create or run an agent and assign work. Approval requests state exactly what will change and make clear that supplier drafts are not sent; stock changes and supplier drafts wait for an authorized human decision. Every action reports its result.

FIRST VIEWPORT: Place the Automation workspace heading and Create agent action above three compact counts. Below, give equal space to the agent roster and active-work column. Put approval requests first in that column, followed by assigned tasks. Keep trigger, last-run, and enabled state scannable; stack the columns on narrow screens without hiding actions or statuses.

FORM: Operations board, assigned lead; seed:4919d95257ddf5d7.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
