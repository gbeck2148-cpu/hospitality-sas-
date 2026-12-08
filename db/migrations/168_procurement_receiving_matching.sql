CREATE TABLE IF NOT EXISTS procurement_account_mappings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID REFERENCES venues(id) ON DELETE CASCADE,
    inventory_asset_account_id UUID NOT NULL REFERENCES chart_of_accounts(id) ON DELETE RESTRICT,
    grni_account_id UUID NOT NULL REFERENCES chart_of_accounts(id) ON DELETE RESTRICT,
    price_variance_account_id UUID NOT NULL REFERENCES chart_of_accounts(id) ON DELETE RESTRICT,
    quantity_over_tolerance_percent NUMERIC(7, 4) NOT NULL DEFAULT 0
        CHECK (quantity_over_tolerance_percent BETWEEN 0 AND 100),
    quantity_under_tolerance_percent NUMERIC(7, 4) NOT NULL DEFAULT 0
        CHECK (quantity_under_tolerance_percent BETWEEN 0 AND 100),
    price_tolerance_percent NUMERIC(7, 4) NOT NULL DEFAULT 0
        CHECK (price_tolerance_percent BETWEEN 0 AND 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id)
);

CREATE UNIQUE INDEX IF NOT EXISTS procurement_account_mappings_tenant_default_uq
    ON procurement_account_mappings (tenant_id) WHERE venue_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS procurement_account_mappings_tenant_venue_uq
    ON procurement_account_mappings (tenant_id, venue_id) WHERE venue_id IS NOT NULL;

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
            (NEW.price_variance_account_id, 'variance')
        ) AS mapped(account_id, role_name)
        LEFT JOIN chart_of_accounts chart ON chart.id = mapped.account_id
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
                AND (account.account_type <> 'Expense' OR account.normal_balance <> 'Debit')) THEN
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

CREATE UNIQUE INDEX IF NOT EXISTS purchase_order_lines_tenant_id_uq
    ON purchase_order_lines (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS ap_invoices_tenant_id_uq
    ON ap_invoices (tenant_id, id);

ALTER TABLE inventory_items
    ALTER COLUMN current_quantity TYPE NUMERIC(18, 4);
ALTER TABLE stock_movements
    ALTER COLUMN quantity_delta TYPE NUMERIC(18, 4);

ALTER TABLE ap_invoices
    ADD COLUMN IF NOT EXISTS document_type TEXT NOT NULL DEFAULT 'Invoice'
        CHECK (document_type IN ('Invoice', 'CreditNote', 'DebitNote')),
    ADD COLUMN IF NOT EXISTS original_invoice_id UUID,
    ADD COLUMN IF NOT EXISTS created_by_user_id UUID;

CREATE OR REPLACE FUNCTION assert_ap_invoice_tenant_refs()
RETURNS TRIGGER AS $$
DECLARE
    is_procurement_adjustment BOOLEAN;
BEGIN
    is_procurement_adjustment := NEW.document_type IN ('CreditNote', 'DebitNote')
        AND EXISTS (
            SELECT 1
            FROM ap_invoices original
            WHERE original.id = NEW.original_invoice_id
              AND original.tenant_id = NEW.tenant_id
              AND original.purchase_order_id IS NOT NULL
        );

    IF NEW.venue_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM venues WHERE id = NEW.venue_id AND tenant_id = NEW.tenant_id
    ) THEN RAISE EXCEPTION 'AP venue is outside the invoice tenant.'; END IF;
    IF NEW.supplier_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM suppliers WHERE id = NEW.supplier_id AND tenant_id = NEW.tenant_id
    ) THEN RAISE EXCEPTION 'AP supplier is outside the invoice tenant.'; END IF;
    IF NEW.payable_account_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM chart_of_accounts account
        WHERE account.id = NEW.payable_account_id AND account.tenant_id = NEW.tenant_id
          AND account.account_type = 'Liability' AND account.normal_balance = 'Credit'
          AND account.is_active AND (account.venue_id IS NULL OR account.venue_id = NEW.venue_id)
    ) THEN RAISE EXCEPTION 'AP requires an active credit-balance liability payable account.'; END IF;
    IF NEW.expense_account_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM chart_of_accounts account
        WHERE account.id = NEW.expense_account_id AND account.tenant_id = NEW.tenant_id
          AND account.account_type = CASE
              WHEN NEW.purchase_order_id IS NOT NULL OR is_procurement_adjustment THEN 'Asset'
              ELSE 'Expense'
          END
          AND account.normal_balance = 'Debit'
          AND account.is_active AND (account.venue_id IS NULL OR account.venue_id = NEW.venue_id)
    ) THEN RAISE EXCEPTION 'AP requires an active debit-balance expense or inventory asset account.'; END IF;
    IF NEW.tax_account_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM chart_of_accounts account
        WHERE account.id = NEW.tax_account_id AND account.tenant_id = NEW.tenant_id
          AND account.account_type = 'Asset' AND account.normal_balance = 'Debit'
          AND account.is_active AND (account.venue_id IS NULL OR account.venue_id = NEW.venue_id)
    ) THEN RAISE EXCEPTION 'AP requires an active debit-balance recoverable tax account.'; END IF;
    IF NEW.journal_entry_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM journal_entries WHERE id = NEW.journal_entry_id AND tenant_id = NEW.tenant_id
    ) THEN RAISE EXCEPTION 'AP journal is outside the invoice tenant.'; END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION prevent_finance_posted_document_mutation()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF TG_TABLE_NAME IN ('ar_invoices', 'ap_invoices') THEN
            IF OLD.journal_entry_id IS NOT NULL OR OLD.idempotency_key IS NOT NULL THEN
                RAISE EXCEPTION 'Posted finance documents cannot be deleted; use a reversal or correction.'
                    USING ERRCODE = '23514';
            END IF;
        ELSIF TG_TABLE_NAME IN ('ar_receipts', 'ap_payments') THEN
            IF OLD.journal_entry_id IS NOT NULL THEN
                RAISE EXCEPTION 'Posted finance documents cannot be deleted; use a reversal or correction.'
                    USING ERRCODE = '23514';
            END IF;
        ELSIF TG_TABLE_NAME = 'bank_transactions' AND OLD.reconciliation_id IS NOT NULL THEN
            RAISE EXCEPTION 'Posted finance documents cannot be deleted; use a reversal or correction.'
                USING ERRCODE = '23514';
        END IF;
        RETURN OLD;
    END IF;

    IF TG_TABLE_NAME = 'ar_invoices' THEN
        IF OLD.idempotency_key IS NOT NULL AND (
            NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
            OR NEW.venue_id IS DISTINCT FROM OLD.venue_id
            OR NEW.customer_id IS DISTINCT FROM OLD.customer_id
            OR NEW.invoice_number IS DISTINCT FROM OLD.invoice_number
            OR NEW.currency_code IS DISTINCT FROM OLD.currency_code
            OR NEW.subtotal IS DISTINCT FROM OLD.subtotal
            OR NEW.tax IS DISTINCT FROM OLD.tax
            OR NEW.total IS DISTINCT FROM OLD.total
            OR NEW.invoice_date IS DISTINCT FROM OLD.invoice_date
            OR NEW.accounting_basis IS DISTINCT FROM OLD.accounting_basis
            OR NEW.invoice_fx_rate IS DISTINCT FROM OLD.invoice_fx_rate
            OR NEW.base_total IS DISTINCT FROM OLD.base_total
            OR NEW.journal_entry_id IS DISTINCT FROM OLD.journal_entry_id
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.request_hash IS DISTINCT FROM OLD.request_hash
            OR NEW.memo IS DISTINCT FROM OLD.memo
            OR NEW.due_date IS DISTINCT FROM OLD.due_date
            OR NEW.receivable_account_id IS DISTINCT FROM OLD.receivable_account_id
            OR NEW.revenue_account_id IS DISTINCT FROM OLD.revenue_account_id
            OR NEW.tax_account_id IS DISTINCT FROM OLD.tax_account_id
        ) THEN
            RAISE EXCEPTION 'Invoice terms are immutable after creation; use a credit note or reversal.'
                USING ERRCODE = '23514';
        END IF;
    ELSIF TG_TABLE_NAME = 'ap_invoices' THEN
        IF OLD.idempotency_key IS NOT NULL AND (
            NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
            OR NEW.venue_id IS DISTINCT FROM OLD.venue_id
            OR NEW.supplier_id IS DISTINCT FROM OLD.supplier_id
            OR NEW.invoice_number IS DISTINCT FROM OLD.invoice_number
            OR NEW.currency_code IS DISTINCT FROM OLD.currency_code
            OR NEW.subtotal IS DISTINCT FROM OLD.subtotal
            OR NEW.tax IS DISTINCT FROM OLD.tax
            OR NEW.total IS DISTINCT FROM OLD.total
            OR NEW.invoice_date IS DISTINCT FROM OLD.invoice_date
            OR NEW.accounting_basis IS DISTINCT FROM OLD.accounting_basis
            OR NEW.invoice_fx_rate IS DISTINCT FROM OLD.invoice_fx_rate
            OR NEW.base_total IS DISTINCT FROM OLD.base_total
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.request_hash IS DISTINCT FROM OLD.request_hash
            OR NEW.memo IS DISTINCT FROM OLD.memo
            OR NEW.due_date IS DISTINCT FROM OLD.due_date
            OR NEW.payable_account_id IS DISTINCT FROM OLD.payable_account_id
            OR NEW.expense_account_id IS DISTINCT FROM OLD.expense_account_id
            OR NEW.tax_account_id IS DISTINCT FROM OLD.tax_account_id
            OR (NEW.journal_entry_id IS DISTINCT FROM OLD.journal_entry_id AND (
                OLD.journal_entry_id IS NOT NULL
                OR NEW.journal_entry_id IS NULL
                OR NOT EXISTS (
                    SELECT 1
                    FROM journal_entries journal
                    WHERE journal.id = NEW.journal_entry_id
                      AND journal.tenant_id = NEW.tenant_id
                      AND journal.status = 'Posted'
                      AND journal.source_id = OLD.id
                      AND journal.source_type = CASE NEW.document_type
                          WHEN 'Invoice' THEN 'ap_invoice'
                          WHEN 'CreditNote' THEN 'ap_credit_note'
                          ELSE 'ap_debit_note'
                      END
                )
            ))
        ) THEN
            RAISE EXCEPTION 'Invoice terms are immutable after creation; use a credit note or reversal.'
                USING ERRCODE = '23514';
        END IF;
    ELSIF TG_TABLE_NAME IN ('ar_receipts', 'ap_payments') THEN
        IF OLD.journal_entry_id IS NOT NULL THEN
            RAISE EXCEPTION 'Posted settlements are immutable; correct them with a reversal.'
                USING ERRCODE = '23514';
        END IF;
    ELSIF TG_TABLE_NAME = 'bank_transactions' THEN
        IF OLD.reconciliation_id IS NOT NULL AND (
            NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
            OR NEW.bank_account_id IS DISTINCT FROM OLD.bank_account_id
            OR NEW.transaction_date IS DISTINCT FROM OLD.transaction_date
            OR NEW.amount IS DISTINCT FROM OLD.amount
            OR NEW.external_reference IS DISTINCT FROM OLD.external_reference
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.reconciliation_id IS DISTINCT FROM OLD.reconciliation_id
        ) THEN
            RAISE EXCEPTION 'Statement transactions are immutable once assigned to a reconciliation.'
                USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ap_invoices_original_invoice_scope_fkey') THEN
        ALTER TABLE ap_invoices ADD CONSTRAINT ap_invoices_original_invoice_scope_fkey
            FOREIGN KEY (tenant_id, original_invoice_id)
            REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ap_invoices_created_by_scope_fkey') THEN
        ALTER TABLE ap_invoices ADD CONSTRAINT ap_invoices_created_by_scope_fkey
            FOREIGN KEY (tenant_id, created_by_user_id)
            REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ap_invoices_document_reference_check') THEN
        ALTER TABLE ap_invoices ADD CONSTRAINT ap_invoices_document_reference_check
            CHECK ((document_type = 'Invoice') = (original_invoice_id IS NULL));
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS purchase_order_receipts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE RESTRICT,
    purchase_order_id UUID NOT NULL,
    receipt_date DATE NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    status TEXT NOT NULL CHECK (status IN ('Posted', 'Rejected')),
    idempotency_key UUID NOT NULL,
    request_hash TEXT NOT NULL,
    journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    received_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, purchase_order_id)
        REFERENCES purchase_orders(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, received_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status = 'Posted') = (journal_entry_id IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS purchase_order_receipts_tenant_po_date_idx
    ON purchase_order_receipts (tenant_id, purchase_order_id, receipt_date);

CREATE TABLE IF NOT EXISTS purchase_order_receipt_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    receipt_id UUID NOT NULL,
    purchase_order_line_id UUID NOT NULL,
    quantity_received NUMERIC(18, 4) NOT NULL CHECK (quantity_received > 0),
    quantity_accepted NUMERIC(18, 4) NOT NULL CHECK (quantity_accepted >= 0),
    quantity_rejected NUMERIC(18, 4) NOT NULL CHECK (quantity_rejected >= 0),
    unit_cost NUMERIC(18, 4) NOT NULL CHECK (unit_cost >= 0),
    extended_cost NUMERIC(18, 4) NOT NULL CHECK (extended_cost >= 0),
    quality_status TEXT NOT NULL CHECK (quality_status IN ('Accepted', 'Partial', 'Rejected')),
    rejection_notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, receipt_id)
        REFERENCES purchase_order_receipts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, purchase_order_line_id)
        REFERENCES purchase_order_lines(tenant_id, id) ON DELETE RESTRICT,
    CHECK (quantity_accepted + quantity_rejected = quantity_received),
    CHECK ((quantity_rejected = 0 AND quality_status = 'Accepted')
        OR (quantity_accepted = 0 AND quality_status = 'Rejected')
        OR (quantity_accepted > 0 AND quantity_rejected > 0 AND quality_status = 'Partial')),
    CHECK ((quantity_rejected = 0) OR length(trim(COALESCE(rejection_notes, ''))) > 0)
);

CREATE TABLE IF NOT EXISTS ap_invoice_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    invoice_id UUID NOT NULL,
    line_number INTEGER NOT NULL CHECK (line_number > 0),
    purchase_order_line_id UUID NOT NULL,
    receipt_line_id UUID NOT NULL,
    quantity NUMERIC(18, 4) NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(18, 4) NOT NULL CHECK (unit_price >= 0),
    line_total NUMERIC(18, 4) NOT NULL CHECK (line_total >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, invoice_id, line_number),
    FOREIGN KEY (tenant_id, invoice_id)
        REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, purchase_order_line_id)
        REFERENCES purchase_order_lines(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, receipt_line_id)
        REFERENCES purchase_order_receipt_lines(tenant_id, id) ON DELETE RESTRICT,
    CHECK (line_total = round(quantity * unit_price, 4))
);

CREATE TABLE IF NOT EXISTS ap_invoice_match_exceptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    invoice_id UUID NOT NULL,
    exception_type TEXT NOT NULL CHECK (exception_type IN (
        'QuantityVariance', 'PriceVariance', 'ReceiptMismatch', 'TaxVariance'
    )),
    details TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Open' CHECK (status IN ('Open', 'Resolved')),
    resolution_reason TEXT,
    resolved_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, invoice_id)
        REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, resolved_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status = 'Resolved') =
        (resolution_reason IS NOT NULL AND resolved_by_user_id IS NOT NULL AND resolved_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ap_invoice_match_exceptions_tenant_status_idx
    ON ap_invoice_match_exceptions (tenant_id, status, created_at);
CREATE INDEX IF NOT EXISTS ap_invoice_lines_tenant_receipt_line_idx
    ON ap_invoice_lines (tenant_id, receipt_line_id);

CREATE OR REPLACE FUNCTION assert_procurement_receipt_scope()
RETURNS TRIGGER AS $$
DECLARE
    order_scope RECORD;
BEGIN
    SELECT tenant_id, venue_id, currency_code
      INTO order_scope
      FROM purchase_orders
     WHERE id = NEW.purchase_order_id;
    IF order_scope.tenant_id IS DISTINCT FROM NEW.tenant_id
       OR order_scope.venue_id IS DISTINCT FROM NEW.venue_id
       OR order_scope.currency_code IS DISTINCT FROM NEW.currency_code THEN
        RAISE EXCEPTION 'Receipt must match the purchase order tenant, venue, and currency.';
    END IF;
    IF NEW.journal_entry_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM journal_entries
         WHERE id = NEW.journal_entry_id AND tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'Receipt journal must belong to the receipt tenant.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS purchase_order_receipts_scope ON purchase_order_receipts;
CREATE TRIGGER purchase_order_receipts_scope
    BEFORE INSERT ON purchase_order_receipts
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_receipt_scope();

CREATE OR REPLACE FUNCTION assert_procurement_receipt_line_scope()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM purchase_order_receipts receipt
          JOIN purchase_order_lines order_line
            ON order_line.tenant_id = receipt.tenant_id
           AND order_line.purchase_order_id = receipt.purchase_order_id
         WHERE receipt.id = NEW.receipt_id
           AND receipt.tenant_id = NEW.tenant_id
           AND order_line.id = NEW.purchase_order_line_id
    ) THEN
        RAISE EXCEPTION 'Receipt line must reference a purchase-order line from the same receipt and tenant.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS purchase_order_receipt_lines_scope ON purchase_order_receipt_lines;
CREATE TRIGGER purchase_order_receipt_lines_scope
    BEFORE INSERT ON purchase_order_receipt_lines
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_receipt_line_scope();

CREATE OR REPLACE FUNCTION assert_ap_invoice_line_scope()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM ap_invoices invoice
          JOIN purchase_order_receipt_lines receipt_line
            ON receipt_line.tenant_id = invoice.tenant_id
           AND receipt_line.purchase_order_line_id = NEW.purchase_order_line_id
          JOIN purchase_order_receipts receipt
            ON receipt.tenant_id = receipt_line.tenant_id
           AND receipt.id = receipt_line.receipt_id
         WHERE invoice.id = NEW.invoice_id
           AND invoice.tenant_id = NEW.tenant_id
           AND invoice.purchase_order_id = receipt.purchase_order_id
           AND receipt_line.id = NEW.receipt_line_id
    ) THEN
        RAISE EXCEPTION 'AP invoice line must match a receipt and PO line for its linked purchase order.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS ap_invoice_lines_scope ON ap_invoice_lines;
CREATE TRIGGER ap_invoice_lines_scope
    BEFORE INSERT ON ap_invoice_lines
    FOR EACH ROW EXECUTE FUNCTION assert_ap_invoice_line_scope();

CREATE OR REPLACE FUNCTION prevent_procurement_receipt_mutation()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Procurement receipts and invoice lines are append-only.'
        USING ERRCODE = '23514';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS purchase_order_receipts_immutable ON purchase_order_receipts;
CREATE TRIGGER purchase_order_receipts_immutable
    BEFORE UPDATE OR DELETE ON purchase_order_receipts
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_receipt_mutation();
DROP TRIGGER IF EXISTS purchase_order_receipt_lines_immutable ON purchase_order_receipt_lines;
CREATE TRIGGER purchase_order_receipt_lines_immutable
    BEFORE UPDATE OR DELETE ON purchase_order_receipt_lines
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_receipt_mutation();
DROP TRIGGER IF EXISTS ap_invoice_lines_immutable ON ap_invoice_lines;
CREATE TRIGGER ap_invoice_lines_immutable
    BEFORE UPDATE OR DELETE ON ap_invoice_lines
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_receipt_mutation();
DROP TRIGGER IF EXISTS ap_invoice_match_exceptions_no_delete ON ap_invoice_match_exceptions;
CREATE TRIGGER ap_invoice_match_exceptions_no_delete
    BEFORE DELETE ON ap_invoice_match_exceptions
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_receipt_mutation();

ALTER TABLE stock_movements
    ADD COLUMN IF NOT EXISTS source_type TEXT,
    ADD COLUMN IF NOT EXISTS source_id UUID,
    ADD COLUMN IF NOT EXISTS idempotency_key UUID;

CREATE UNIQUE INDEX IF NOT EXISTS stock_movements_tenant_idempotency_uq
    ON stock_movements (tenant_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS stock_movements_tenant_source_idx
    ON stock_movements (tenant_id, source_type, source_id)
    WHERE source_id IS NOT NULL;

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'procurement_account_mappings',
        'purchase_order_receipts',
        'purchase_order_receipt_lines',
        'ap_invoice_lines',
        'ap_invoice_match_exceptions'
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

GRANT SELECT, INSERT, UPDATE ON procurement_account_mappings TO app_user;
GRANT SELECT, INSERT ON purchase_order_receipts, purchase_order_receipt_lines, ap_invoice_lines TO app_user;
GRANT SELECT, INSERT, UPDATE ON ap_invoice_match_exceptions TO app_user;
GRANT SELECT, INSERT ON stock_movements TO app_user;
REVOKE UPDATE, DELETE ON purchase_order_receipts, purchase_order_receipt_lines, ap_invoice_lines FROM app_user;
REVOKE DELETE ON ap_invoice_match_exceptions FROM app_user;

DROP TRIGGER IF EXISTS trg_audit_procurement_account_mappings ON procurement_account_mappings;
CREATE TRIGGER trg_audit_procurement_account_mappings
    AFTER INSERT OR UPDATE ON procurement_account_mappings
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_order_receipts ON purchase_order_receipts;
CREATE TRIGGER trg_audit_purchase_order_receipts
    AFTER INSERT ON purchase_order_receipts
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_order_receipt_lines ON purchase_order_receipt_lines;
CREATE TRIGGER trg_audit_purchase_order_receipt_lines
    AFTER INSERT ON purchase_order_receipt_lines
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_ap_invoice_lines ON ap_invoice_lines;
CREATE TRIGGER trg_audit_ap_invoice_lines
    AFTER INSERT ON ap_invoice_lines
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_ap_invoice_match_exceptions ON ap_invoice_match_exceptions;
CREATE TRIGGER trg_audit_ap_invoice_match_exceptions
    AFTER INSERT OR UPDATE ON ap_invoice_match_exceptions
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
