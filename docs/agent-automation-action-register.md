# Agent and automation action register

This register is the implementation baseline for ERP agents. It is a capability
classification, not a grant of agent access. An agent principal is never an
approval identity and may not call an HTTP action that mutates ERP state.

## Core policy

1. Read-only actions may be queried only by an authorized agent principal.
2. Draft-preparing actions create records that remain outside operational state
   until human approval.
3. Consequential actions require human approval, a matching tenant/venue policy,
   a different approver identity, and an execution trace.
4. The agent API policy fails closed: any non-GET HTTP action is denied unless a
   future explicitly reviewed draft endpoint is registered as draft-preparing.

## Read-only action register

Read-only controllers and route families:

| Controller area | Route family / action set |
|---|---|
| Platform and tenant administration | `PlatformAdmin*`, `Organization`, `Venues`, `Auth` list/status/session reads, `TenantJobRolePermissions`, `ApiKeys` list |
| Catalog and merchandising | `CatalogImports`, `MenuCategories`, `MenuItems`, `Promotions`, `GiftCards`, `Loyalty`, `MultiVenueCatalog`, `StorefrontMarketplace` reads |
| Sales and operations | `Orders`, `OrderSplits`, `Reservations`, `DiningTables`, `DiningSections`, `Waitlist`, `Deliveries`, `Kitchen`, `GlobalSearch` reads |
| Hotel PMS | room, type, rate, guest, reservation, folio, housekeeping, night-audit and report reads |
| Tourism | departure, package, destination, quote, booking, traveler, supplier, allotment, voucher, incident and report reads |
| Inventory and procurement | item, category, count, location, stock, valuation, COGS, lot/expiry, supplier, requisition, PO and receipt reads |
| Finance and accounting | accounts, journals, statements, reconciliations, periods, control balances, audit plans/findings and ledger-health reads |
| Payroll and staff | employees, payroll runs, payslips, timesheets, shifts, shift assignments, swap requests and time-off reads |
| Fleet | vehicle, driver, document, reservation, trip and report reads |
| Customers and communications | customer directories, profiles, communications, templates, notification and registration-file reads |
| Storefront and partner portals | catalog, availability, account, order, hotel, team and partner reads |
| Reporting and automation | reports, issues, tasks, agents, runs and controls reads |

Read-only classification applies to health, list, availability, history,
dashboard and reporting endpoints even if a controller uses `POST` for a
complex report request. Those reads must remain tenant- and venue-scoped.

## Draft-preparing actions

| Action family | Existing/proposed behavior | Approval state |
|---|---|---|
| Supplier reorder draft | Analyze low-stock items and prepare purchase-order drafts; do not issue or send | Existing automation proposal |
| Inventory adjustment draft | Prepare a quantity adjustment with evidence and notes; do not change stock | Existing high-risk proposal |
| Requisition from purchasing suggestions | Create draft requisition only | Required |
| Supplier invoice exception draft | Explain duplicate or match exceptions; do not post or pay | Required |
| Manual journal correction draft | Prepare balanced journal lines and preview impact; do not post | Required, threshold-aware |
| Stock write-off draft | Prepare stock movement/write-off document; do not consume stock | Required |
| Variance commentary | Create draft explanation for a budget or cost variance | Low-risk draft |
| Fleet/booking follow-up | Create review or follow-up tasks; do not alter operations | Low-risk draft |

## Consequential action register

### Money movement and payment

| Action family | Examples | Existing protection |
|---|---|---|
| Supplier beneficiary/bank details | Submit beneficiary change, decide change | Role-aware beneficiary workflow |
| Supplier payment and payment runs | Approve/payment-run actions, supplier payout | Existing approval/payment-run services; no common agent policy |
| Tenant payment account changes | Configure gateway and settlement account | Role and tenant controls |
| Customer and folio payments/refunds | Initiate, refund, settle, apply deposit | Payment/folio workflows |
| Platform subscription payment | Purchase, reconcile or activate tenant subscription | Platform-admin workflows |
| Payroll payout and salary payment | Approve, commit, finalize or pay payroll | Payroll approval/payout workflows |

### Ledger, close and accounting

| Action family | Examples | Existing protection |
|---|---|---|
| Manual journals | Create, update, delete, post or reverse journal | Period lock and posting controls; threshold policy missing |
| Period lifecycle | Soft-close, close, reopen, lock | Existing period close checklist; common approval threshold missing |
| Accounting backfill | Approve and post backfill | Existing approved/post split |
| Reconciliation sign-off | Bank, AP and control reconciliation sign-off | Independent sign-off exists |
| Exchange-rate change | Approve exchange rate | Existing approval |
| Finance readiness override | Record accepted provisional basis | Maker/owner workflow exists |

### Inventory and procurement

| Action family | Examples | Existing protection |
|---|---|---|
| Stock movement/write-off | Adjust, waste, transfer, receive, dispatch | Stock and posting workflows |
| Inventory count completion | Complete, approve or mutate count | Existing completion/approval flow |
| Requisition/PO/receipt/invoice | Create, submit, approve, reject, receive, match | Procurement approval rules and maker-checker |
| Supplier bank/beneficiary change | Submit and decide | Beneficiary-change workflow |

### Payroll, staff and approval rules

| Action family | Examples | Existing protection |
|---|---|---|
| Payroll approval/finalization/payout | Calculate, approve, post accrual, pay | Existing role/payout controls |
| Timesheet and shift changes | Submit, approve, swap or clock | Staff/shift workflows |
| Time-off decisions | Approve or reject | Existing staff workflow |
| Approval-rule changes | Change thresholds, approver roles or delegations | Configurable procurement rules; no common policy enforcement |

### Operations and external effects

| Action family | Examples | Existing protection |
|---|---|---|
| Orders and tickets | Confirm, status change, void, split, delivery reset | Operational role permissions |
| PMS/Folio | Check-in/out, reservation changes, charge/payment, adjustments | PMS workflows |
| Tourism | Confirm/start/complete departure, cancellation, payment or partner actions | Role/workflow controls |
| Fleet | Dispatch, complete, dispose or change assignments | Fleet state and role controls |
| Communications and channels | Send campaign, approve channel, issue external vouchers | Existing role/webhook flows |
| Platform configuration | Tenant onboarding, payment provider, subscription and API credentials | Platform-admin-only controls |

## Existing automation foundation

The codebase already contains:

- `AutomationAgentPrincipal`, `TenantAgentControl`, `ErpIssue`, `ErpProposal`,
  `ErpProposalApproval`, `ErpProposalExecutionLink`, and run logs.
- Tenant and venue-scoped proposal and issue data.
- Immutable run, approval and execution-link history in migration 193.
- Kill switch, agent kill switch, dry run, and hourly-run controls.
- Low-risk bulk approval limits and maker-checker checks.
- Supplier-order and inventory-adjustment approval execution.

Primary gaps before broad agent rollout:

- No authenticated agent principal claim or direct consequential-action deny policy
  in the central authorization handler.
- Tenant action approval policies exist as an entity/migration but are not yet
  enforced by all consequential services.
- Proposal execution only covers supplier-order drafts and inventory adjustments.
- Detection is limited; duplicate invoice, payroll, budget, ledger and F&B
  anomaly detectors are not implemented.
- No complete preview of journals/payments for every proposal type.
- No immutable execution receipt tying every result to approver, proposal,
  journal, payment or source document.
- Bulk approval must remain low-risk only and must never cover money, ledger,
  payroll, stock write-off or period actions.
