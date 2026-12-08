# Procurement foundation decisions

- Approval rules choose the highest priority, then the most venue/department-specific matching scope; equal-priority ties at the same specificity form the approval chain.
- Existing purchase-order statuses remain unchanged; submission, receipt, and cancellation retain their current API lifecycle.
- Supplier `Status` is the procurement-facing source of truth and is synchronized with legacy `is_active` to preserve existing consumers.
- Purchase orders use the tenant finance base currency (falling back to the tenant currency used by the migration backfill when finance settings are absent) and round each line total to that ISO currency's minor units using midpoint-away-from-zero.
- Existing PO total columns are widened to four fractional digits so currencies with three or four minor units are not truncated; the down migration refuses to narrow if newer values cannot fit the old precision.
- Commitment movements retain the purchase-order currency and rounded document total; immutable movement rows record commitment, receipt, and release events.
- `IPostingService` is a DI alias to the existing scoped `FinanceService`, avoiding a parallel journal implementation.
- Supplier beneficiary changes require an Owner decision; sensitive request snapshots and account numbers are protected with tenant-specific data-protection purposes.
- Delegations can only have their end time changed after creation; identity/start fields are immutable and every expiry change is captured by the audit trigger.
- Migration rollback drops the additive procurement tables and columns; operators must back up any data created after migration 167 before applying its down script.
- Partial receipts keep the existing PO status as `Submitted`; full receipts or explicitly closed shortages within the configured under-tolerance become `Received`.
- Each receipt posts accepted quantity to inventory and credits GRNI in the same transaction; inventory, GRNI, and variance accounts plus venue-level tolerances must be configured before receiving.
- Invoice matching clears only the accepted receipt quantity at its accrued unit cost; beyond-tolerance differences remain draft exceptions until a different user approves with a reason.
- The AP immutability trigger permits only a first journal link when that journal is posted and source-linked to the invoice; invoice terms and established journal links remain immutable.
- Credit/debit notes against PO-linked invoices retain the source invoice link and may credit the inventory account; they do not reuse the PO link, which is unique to the original supplier invoice.
- Migration 168 rollback is refused while mappings, receiving/matching/note data, stock source links, or precision-dependent values exist.
- A payment run contains invoices from one venue and currency and records one item per invoice, keeping bank-account currency and posting dimensions unambiguous.
- Partial-payment withholding is calculated pro rata from the invoice subtotal against the paid amount and rounded to the currency's minor unit; tax policy owners should confirm this default before production use.
- Supplier advances are restricted to the tenant base currency until explicit FX valuation and realized/unrealized gain-loss handling is available.
- Approved requisitions populate PO lines from their approved quantities and costs; those line values remain fixed so the PO cannot diverge from its approval record.

# Accounting backbone decisions

- Accounting posting rules allocate the event amount by percentage on both debit and credit sides; each side must total exactly 100%, and residual minor units go to the last ordered line to preserve balance.
- When venue, department, and tax selectors produce equally specific rules, posting fails as ambiguous rather than guessing between mappings.
- Event posting currently accepts only the tenant base currency; non-base-currency events fail recoverably until explicit event FX conversion and gain/loss treatment are configured.
- The accounting request table is the durable retry queue; the worker enumerates tenant IDs through the restricted `app_worker` connection, then processes each tenant through the ordinary RLS-scoped application connection.
- Hotel, invoice, and settlement cutovers retain their existing idempotency keys and legacy request hashes so retries cannot double-post events created before the central path.
- Non-AP control reconciliations persist a caller-supplied, source-referenced subledger snapshot and independently calculate the GL side; this avoids inventing inventory valuation, payroll liability, or deposit valuation rules absent from the source modules.
- Control reconciliation balances are signed in the mapped account's normal-balance direction and must be submitted in tenant base currency; AP continues to use its existing movement-based reconciliation.
- Soft-close blocks posting exactly like Closed/Locked; final close requires the checklist to be clear, and reversal dates default to the earliest open period starting after the original journal date.
- Ledger-health runs are tenant-scoped and scheduled daily; polymorphic source references cannot prove that a source document still exists, so health checks detect missing journal links and pending posting requests rather than claiming source-table orphan detection.
- The ledger-health scheduler receives only `SELECT(id)` on `tenants` through the worker role; tenant data is read later through ordinary tenant-scoped application contexts.
- Cash-flow sections use explicit account classifications; statements flag unclassified balance-sheet accounts and report their reconciliation difference instead of presenting an unverified cash-flow total as complete.
- Historical backfill dry runs are read-only; prepared batches persist immutable source mappings, require a different approver and poster, and post all items atomically through the existing `IPostingService`.
- Inventory is reconciled under standard cost: opening quantity snapshots and dated standard-cost history are append-only, while receipt actual cost is used for GRNI and purchase-price variance is posted separately.
- Native control reconciliation now derives AR, inventory, payroll, hotel deposits, and provider settlements from source tables; incomplete source data or missing mappings make the preview explicitly incomplete and block preparation.
- Ledger-health source drill-down now resolves supported source types to their tenant source tables and distinguishes verified orphans from source types that cannot yet be resolved.
- Migration 169 now creates the chart-of-account tenant+ID unique index before composite withholding FK constraints; migration 175 allows only the first posted source-linked AR journal link, and migration 176 preserves bank unmatched-to-matched transitions while forbidding later rematching.
- P2P UI now exposes beneficiary-change management, procurement approval delegations, supplier-advance payment-run creation, and advance application workflows.
