-- AP control movements, supplier payment runs, advances, and reconciliation.
-- All balances in ap_subledger_movements are signed as credits minus debits.

CREATE UNIQUE INDEX IF NOT EXISTS chart_of_accounts_payment_run_scope_uq
    ON chart_of_accounts (tenant_id, id);

ALTER TABLE ap_payments
    ADD COLUMN IF NOT EXISTS withholding_amount NUMERIC(18,4) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS withholding_account_id UUID;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ap_payments_withholding_amount_check') THEN
        ALTER TABLE ap_payments ADD CONSTRAINT ap_payments_withholding_amount_check
            CHECK (withholding_amount >= 0);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ap_payments_withholding_account_scope_fkey') THEN
        ALTER TABLE ap_payments ADD CONSTRAINT ap_payments_withholding_account_scope_fkey
            FOREIGN KEY (tenant_id, withholding_account_id)
            REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;

ALTER TABLE procurement_account_mappings
    ADD COLUMN IF NOT EXISTS withholding_liability_account_id UUID,
    ADD COLUMN IF NOT EXISTS supplier_advance_account_id UUID;

CREATE UNIQUE INDEX IF NOT EXISTS bank_accounts_payment_run_scope_uq
    ON bank_accounts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS venues_payment_run_scope_uq
    ON venues (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS user_accounts_payment_run_scope_uq
    ON user_accounts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS chart_of_accounts_payment_run_scope_uq
    ON chart_of_accounts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS journal_entries_payment_run_scope_uq
    ON journal_entries (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS suppliers_payment_run_scope_uq
    ON suppliers (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS ap_invoices_payment_run_scope_uq
    ON ap_invoices (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS supplier_payment_beneficiaries_payment_run_scope_uq
    ON supplier_payment_beneficiaries (tenant_id, supplier_id, id);

CREATE TABLE IF NOT EXISTS ap_subledger_movements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    account_id UUID NOT NULL,
    journal_entry_id UUID NOT NULL,
    source_type TEXT NOT NULL,
    source_id UUID NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    signed_document_amount NUMERIC(18,4) NOT NULL,
    signed_base_amount NUMERIC(18,4) NOT NULL,
    posting_date DATE NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, journal_entry_id, account_id),
    FOREIGN KEY (tenant_id, account_id)
        REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS ap_subledger_movements_tenant_account_date_idx
    ON ap_subledger_movements (tenant_id, account_id, posting_date);
CREATE INDEX IF NOT EXISTS ap_subledger_movements_tenant_source_idx
    ON ap_subledger_movements (tenant_id, source_type, source_id);

CREATE UNIQUE INDEX IF NOT EXISTS bank_transactions_tenant_id_id_uq
    ON bank_transactions (tenant_id, id);

CREATE TABLE IF NOT EXISTS supplier_payment_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    bank_account_id UUID NOT NULL,
    venue_id UUID,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    payment_date DATE NOT NULL,
    idempotency_key UUID NOT NULL,
    request_hash TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Draft'
        CHECK (status IN ('Draft', 'Approved', 'Released', 'Completed', 'Partial', 'Failed')),
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    approved_by_user_id UUID,
    approved_at TIMESTAMPTZ,
    released_by_user_id UUID,
    released_at TIMESTAMPTZ,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, bank_account_id)
        REFERENCES bank_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approved_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, released_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status = 'Draft' AND approved_at IS NULL AND released_at IS NULL)
        OR (status = 'Approved' AND approved_at IS NOT NULL AND released_at IS NULL)
        OR (status IN ('Released', 'Completed', 'Partial', 'Failed')
            AND approved_at IS NOT NULL AND released_at IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS supplier_payment_run_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    payment_run_id UUID NOT NULL,
    supplier_id UUID NOT NULL,
    invoice_id UUID,
    beneficiary_id UUID NOT NULL,
    is_advance BOOLEAN NOT NULL DEFAULT FALSE,
    invoice_amount NUMERIC(18,4) NOT NULL CHECK (invoice_amount > 0),
    withholding_amount NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK (withholding_amount >= 0),
    net_amount NUMERIC(18,4) NOT NULL CHECK (net_amount > 0),
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    status TEXT NOT NULL DEFAULT 'Pending'
        CHECK (status IN ('Pending', 'Submitted', 'Confirmed', 'Failed', 'Reconciled')),
    error TEXT,
    journal_entry_id UUID,
    advance_id UUID,
    bank_transaction_id UUID,
    reconciled_by_user_id UUID,
    reconciled_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, payment_run_id)
        REFERENCES supplier_payment_runs(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, supplier_id)
        REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, supplier_id, beneficiary_id)
        REFERENCES supplier_payment_beneficiaries(tenant_id, supplier_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, invoice_id)
        REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, bank_transaction_id)
        REFERENCES bank_transactions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reconciled_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((is_advance AND invoice_id IS NULL) OR (NOT is_advance AND invoice_id IS NOT NULL)),
    CHECK ((status = 'Reconciled') = (bank_transaction_id IS NOT NULL AND reconciled_at IS NOT NULL AND reconciled_by_user_id IS NOT NULL)),
    CHECK (withholding_amount < invoice_amount AND net_amount = invoice_amount - withholding_amount)
);

CREATE UNIQUE INDEX IF NOT EXISTS supplier_payment_run_items_bank_transaction_uq
    ON supplier_payment_run_items (tenant_id, bank_transaction_id)
    WHERE bank_transaction_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS supplier_payment_run_items_invoice_uq
    ON supplier_payment_run_items (tenant_id, payment_run_id, invoice_id)
    WHERE invoice_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS supplier_payment_run_items_run_idx
    ON supplier_payment_run_items (tenant_id, payment_run_id, status);

CREATE TABLE IF NOT EXISTS supplier_payment_attempts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    payment_run_item_id UUID NOT NULL,
    attempt_number INTEGER NOT NULL CHECK (attempt_number > 0),
    gateway_config_id UUID NOT NULL,
    provider TEXT NOT NULL,
    transaction_id TEXT NOT NULL,
    provider_reference TEXT,
    amount NUMERIC(18,4) NOT NULL CHECK (amount > 0),
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    status TEXT NOT NULL CHECK (status IN ('pending', 'submitted', 'confirmed', 'failed', 'reversed')),
    error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, payment_run_item_id, attempt_number),
    UNIQUE (tenant_id, transaction_id),
    FOREIGN KEY (tenant_id, payment_run_item_id)
        REFERENCES supplier_payment_run_items(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS supplier_payment_attempt_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    attempt_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('pending', 'submitted', 'confirmed', 'failed', 'reversed')),
    detail TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, attempt_id)
        REFERENCES supplier_payment_attempts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS supplier_advances (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_id UUID NOT NULL,
    payment_run_item_id UUID NOT NULL,
    account_id UUID NOT NULL,
    journal_entry_id UUID NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    original_amount NUMERIC(18,4) NOT NULL CHECK (original_amount > 0),
    balance NUMERIC(18,4) NOT NULL CHECK (balance >= 0 AND balance <= original_amount),
    original_base_amount NUMERIC(18,4) NOT NULL CHECK (original_base_amount > 0),
    base_balance NUMERIC(18,4) NOT NULL CHECK (base_balance >= 0 AND base_balance <= original_base_amount),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, payment_run_item_id),
    FOREIGN KEY (tenant_id, supplier_id)
        REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, payment_run_item_id)
        REFERENCES supplier_payment_run_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, account_id)
        REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'supplier_payment_run_items_advance_scope_fkey'
    ) THEN
        ALTER TABLE supplier_payment_run_items
            ADD CONSTRAINT supplier_payment_run_items_advance_scope_fkey
            FOREIGN KEY (tenant_id, advance_id)
            REFERENCES supplier_advances(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS supplier_advance_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    advance_id UUID NOT NULL,
    invoice_id UUID NOT NULL,
    idempotency_key UUID NOT NULL,
    amount NUMERIC(18,4) NOT NULL CHECK (amount > 0),
    base_amount NUMERIC(18,4) NOT NULL CHECK (base_amount > 0),
    journal_entry_id UUID NOT NULL,
    applied_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, advance_id)
        REFERENCES supplier_advances(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, invoice_id)
        REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, applied_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS ap_control_reconciliations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    as_of_date DATE NOT NULL,
    status TEXT NOT NULL DEFAULT 'Open' CHECK (status IN ('Open', 'Balanced', 'Variance', 'SignedOff')),
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    signed_off_by_user_id UUID,
    signed_off_at TIMESTAMPTZ,
    signoff_note TEXT,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, signed_off_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status = 'SignedOff') = (signed_off_at IS NOT NULL AND signed_off_by_user_id IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS ap_control_reconciliation_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    reconciliation_id UUID NOT NULL,
    account_id UUID NOT NULL,
    subledger_balance NUMERIC(18,4) NOT NULL,
    general_ledger_balance NUMERIC(18,4) NOT NULL,
    variance NUMERIC(18,4) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, reconciliation_id, account_id),
    FOREIGN KEY (tenant_id, reconciliation_id)
        REFERENCES ap_control_reconciliations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, account_id)
        REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (variance = general_ledger_balance - subledger_balance)
);

CREATE TABLE IF NOT EXISTS ap_control_reconciliation_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    reconciliation_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    event_type TEXT NOT NULL CHECK (event_type IN ('Created', 'SignedOff')),
    note TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, reconciliation_id)
        REFERENCES ap_control_reconciliations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE OR REPLACE FUNCTION assert_procurement_account_mapping()
RETURNS TRIGGER AS $$
DECLARE
    account RECORD;
BEGIN
    IF NEW.venue_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM venues WHERE id = NEW.venue_id AND tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'Procurement account mapping venue must belong to its tenant.';
    END IF;

    FOR account IN
        SELECT mapped.role_name, chart.tenant_id, chart.venue_id, chart.is_active,
               chart.account_type, chart.normal_balance
        FROM (VALUES
            (NEW.inventory_asset_account_id, 'inventory'),
            (NEW.grni_account_id, 'grni'),
            (NEW.price_variance_account_id, 'variance'),
            (NEW.withholding_liability_account_id, 'withholding'),
            (NEW.supplier_advance_account_id, 'advance')
        ) AS mapped(account_id, role_name)
        LEFT JOIN chart_of_accounts chart ON chart.id = mapped.account_id
        WHERE mapped.account_id IS NOT NULL
    LOOP
        IF account.tenant_id IS DISTINCT FROM NEW.tenant_id
           OR account.is_active IS DISTINCT FROM TRUE
           OR (account.venue_id IS NOT NULL AND account.venue_id IS DISTINCT FROM NEW.venue_id) THEN
            RAISE EXCEPTION 'Procurement mappings require active accounts in the same tenant and venue scope.';
        END IF;
        IF (account.role_name = 'inventory'
                AND (account.account_type <> 'Asset' OR account.normal_balance <> 'Debit'))
           OR (account.role_name = 'grni'
                AND (account.account_type <> 'Liability' OR account.normal_balance <> 'Credit'))
           OR (account.role_name = 'variance'
                AND (account.account_type <> 'Expense' OR account.normal_balance <> 'Debit'))
           OR (account.role_name = 'withholding'
                AND (account.account_type <> 'Liability' OR account.normal_balance <> 'Credit'))
           OR (account.role_name = 'advance'
                AND (account.account_type <> 'Asset' OR account.normal_balance <> 'Debit')) THEN
            RAISE EXCEPTION 'Procurement account mapping has an incompatible account type or normal balance.';
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS procurement_account_mappings_validate ON procurement_account_mappings;
CREATE TRIGGER procurement_account_mappings_validate
    BEFORE INSERT OR UPDATE ON procurement_account_mappings
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_account_mapping();

CREATE OR REPLACE FUNCTION record_ap_subledger_movement_for_journal()
RETURNS TRIGGER AS $$
DECLARE
    control_account_id UUID;
    document_currency TEXT;
    document_source_type TEXT;
    document_source_id UUID;
    source_journal_id UUID;
BEGIN
    IF NEW.status <> 'Posted' THEN
        RETURN NEW;
    END IF;

    IF NEW.reversal_of_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM ap_subledger_movements
        WHERE tenant_id = NEW.tenant_id AND journal_entry_id = NEW.reversal_of_id
    ) THEN
        INSERT INTO ap_subledger_movements (
            tenant_id, account_id, journal_entry_id, source_type, source_id,
            currency_code, signed_document_amount, signed_base_amount, posting_date
        )
        SELECT NEW.tenant_id, line.account_id, NEW.id, 'ap_journal_reversal', NEW.id,
               COALESCE(line.transaction_currency_code, original.currency_code, NEW.currency_code),
               SUM(CASE WHEN line.credit > 0
                        THEN ABS(COALESCE(line.transaction_amount, line.credit))
                        ELSE -ABS(COALESCE(line.transaction_amount, line.debit)) END),
               SUM(line.credit - line.debit), NEW.journal_date
        FROM journal_lines line
        JOIN ap_subledger_movements original
          ON original.tenant_id = NEW.tenant_id
         AND original.journal_entry_id = NEW.reversal_of_id
         AND original.account_id = line.account_id
        WHERE line.tenant_id = NEW.tenant_id AND line.journal_entry_id = NEW.id
        GROUP BY line.account_id, line.transaction_currency_code, original.currency_code
        ON CONFLICT (tenant_id, journal_entry_id, account_id) DO NOTHING;
        RETURN NEW;
    END IF;

    document_source_type := NEW.source_type;
    document_source_id := NEW.source_id;
    source_journal_id := NEW.id;

    IF NEW.source_type IN ('ap_invoice', 'ap_credit_note', 'ap_debit_note') THEN
        SELECT payable_account_id, currency_code
        INTO control_account_id, document_currency
        FROM ap_invoices
        WHERE tenant_id = NEW.tenant_id AND id = NEW.source_id;
    ELSIF NEW.source_type = 'ap_payment' THEN
        SELECT invoice.payable_account_id, invoice.currency_code
        INTO control_account_id, document_currency
        FROM ap_payments payment
        JOIN ap_invoices invoice
          ON invoice.tenant_id = payment.tenant_id AND invoice.id = payment.invoice_id
        WHERE payment.tenant_id = NEW.tenant_id AND payment.id = NEW.source_id;
    ELSIF NEW.source_type = 'ap_advance_application' THEN
        SELECT invoice.payable_account_id, invoice.currency_code
        INTO control_account_id, document_currency
        FROM supplier_advance_applications application
        JOIN ap_invoices invoice
          ON invoice.tenant_id = application.tenant_id AND invoice.id = application.invoice_id
        WHERE application.tenant_id = NEW.tenant_id AND application.id = NEW.source_id;
    ELSE
        RETURN NEW;
    END IF;

    IF control_account_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO ap_subledger_movements (
        tenant_id, account_id, journal_entry_id, source_type, source_id,
        currency_code, signed_document_amount, signed_base_amount, posting_date
    )
    SELECT NEW.tenant_id, line.account_id, NEW.id, document_source_type, document_source_id,
           COALESCE(line.transaction_currency_code, document_currency, NEW.currency_code),
           SUM(CASE WHEN line.credit > 0
                    THEN ABS(COALESCE(line.transaction_amount, line.credit))
                    ELSE -ABS(COALESCE(line.transaction_amount, line.debit)) END),
           SUM(line.credit - line.debit), NEW.journal_date
    FROM journal_lines line
    WHERE line.tenant_id = NEW.tenant_id
      AND line.journal_entry_id = source_journal_id
      AND line.account_id = control_account_id
    GROUP BY line.account_id, line.transaction_currency_code
    ON CONFLICT (tenant_id, journal_entry_id, account_id) DO NOTHING;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS journal_entries_ap_subledger_posted ON journal_entries;
CREATE TRIGGER journal_entries_ap_subledger_posted
    AFTER UPDATE OF status ON journal_entries
    FOR EACH ROW WHEN (NEW.status = 'Posted')
    EXECUTE FUNCTION record_ap_subledger_movement_for_journal();

-- Populate the control subledger from already-posted AP source journals.
INSERT INTO ap_subledger_movements (
    tenant_id, account_id, journal_entry_id, source_type, source_id,
    currency_code, signed_document_amount, signed_base_amount, posting_date
)
SELECT journal.tenant_id, line.account_id, journal.id, journal.source_type, journal.source_id,
       COALESCE(line.transaction_currency_code, invoice.currency_code, journal.currency_code),
       SUM(CASE WHEN line.credit > 0
                THEN ABS(COALESCE(line.transaction_amount, line.credit))
                ELSE -ABS(COALESCE(line.transaction_amount, line.debit)) END),
       SUM(line.credit - line.debit), journal.journal_date
FROM journal_entries journal
JOIN journal_lines line
  ON line.tenant_id = journal.tenant_id AND line.journal_entry_id = journal.id
JOIN LATERAL (
    SELECT ap.payable_account_id, ap.currency_code
    FROM ap_invoices ap
    WHERE ap.tenant_id = journal.tenant_id
      AND (
          (journal.source_type IN ('ap_invoice', 'ap_credit_note', 'ap_debit_note')
              AND ap.id = journal.source_id)
          OR (journal.source_type = 'ap_payment' AND EXISTS (
              SELECT 1 FROM ap_payments payment
              WHERE payment.tenant_id = journal.tenant_id
                AND payment.id = journal.source_id AND payment.invoice_id = ap.id
          ))
      )
) invoice ON invoice.payable_account_id = line.account_id
WHERE journal.status = 'Posted'
  AND journal.source_type IN ('ap_invoice', 'ap_payment', 'ap_credit_note', 'ap_debit_note')
GROUP BY journal.tenant_id, line.account_id, journal.id, journal.source_type,
         journal.source_id, line.transaction_currency_code, invoice.currency_code,
         journal.currency_code, journal.journal_date
ON CONFLICT (tenant_id, journal_entry_id, account_id) DO NOTHING;

CREATE OR REPLACE FUNCTION prevent_ap_append_only_mutation()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION '% is append-only; corrections must use a new source document.',
        TG_TABLE_NAME USING ERRCODE = '23514';
END;
$$ LANGUAGE plpgsql;

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'ap_subledger_movements',
        'supplier_payment_attempt_events',
        'supplier_advance_applications',
        'ap_control_reconciliation_lines',
        'ap_control_reconciliation_events'
    ]
    LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS %I_append_only ON %I', table_name, table_name);
        EXECUTE format(
            'CREATE TRIGGER %I_append_only BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION prevent_ap_append_only_mutation()',
            table_name, table_name);
    END LOOP;
END;
$$;

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'ap_subledger_movements',
        'supplier_payment_runs',
        'supplier_payment_run_items',
        'supplier_payment_attempts',
        'supplier_payment_attempt_events',
        'supplier_advances',
        'supplier_advance_applications',
        'ap_control_reconciliations',
        'ap_control_reconciliation_lines',
        'ap_control_reconciliation_events'
    ]
    LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_select ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_insert ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_update ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())',
            table_name);
    END LOOP;
END;
$$;

REVOKE UPDATE, DELETE ON
    ap_subledger_movements,
    supplier_payment_attempt_events,
    supplier_advance_applications,
    ap_control_reconciliation_lines,
    ap_control_reconciliation_events
FROM app_user;

GRANT SELECT, INSERT ON
    ap_subledger_movements,
    supplier_payment_attempt_events,
    supplier_advance_applications,
    ap_control_reconciliation_lines,
    ap_control_reconciliation_events
TO app_user;
GRANT SELECT, INSERT, UPDATE ON
    supplier_payment_runs,
    supplier_payment_run_items,
    supplier_payment_attempts,
    supplier_advances,
    ap_control_reconciliations
TO app_user;

DROP TRIGGER IF EXISTS trg_audit_supplier_payment_runs ON supplier_payment_runs;
CREATE TRIGGER trg_audit_supplier_payment_runs
    AFTER INSERT OR UPDATE ON supplier_payment_runs
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

DROP TRIGGER IF EXISTS trg_audit_supplier_payment_run_items ON supplier_payment_run_items;
CREATE TRIGGER trg_audit_supplier_payment_run_items
    AFTER INSERT OR UPDATE ON supplier_payment_run_items
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
