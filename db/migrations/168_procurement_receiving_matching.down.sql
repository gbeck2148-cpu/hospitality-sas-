DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM procurement_account_mappings)
       OR EXISTS (SELECT 1 FROM purchase_order_receipts)
       OR EXISTS (SELECT 1 FROM ap_invoice_lines)
       OR EXISTS (SELECT 1 FROM ap_invoice_match_exceptions)
       OR EXISTS (SELECT 1 FROM ap_invoices
                  WHERE document_type <> 'Invoice'
                     OR original_invoice_id IS NOT NULL
                     OR created_by_user_id IS NOT NULL)
       OR EXISTS (SELECT 1 FROM stock_movements
                  WHERE source_type IS NOT NULL OR source_id IS NOT NULL OR idempotency_key IS NOT NULL)
       OR EXISTS (
            SELECT 1 FROM inventory_items
            WHERE current_quantity <> round(current_quantity, 3)
               OR abs(current_quantity) >= 1000000000
       )
       OR EXISTS (
            SELECT 1 FROM stock_movements
            WHERE quantity_delta <> round(quantity_delta, 3)
               OR abs(quantity_delta) >= 1000000000
       ) THEN
        RAISE EXCEPTION 'Cannot roll back procurement receiving/matching while mappings, receipt, match, note, source-link, or precision-dependent data exists.';
    END IF;
END;
$$;

DROP TABLE IF EXISTS ap_invoice_match_exceptions;
DROP TABLE IF EXISTS ap_invoice_lines;
DROP TABLE IF EXISTS purchase_order_receipt_lines;
DROP TABLE IF EXISTS purchase_order_receipts;
DROP TABLE IF EXISTS procurement_account_mappings;

DROP FUNCTION IF EXISTS assert_ap_invoice_line_scope();
DROP FUNCTION IF EXISTS assert_procurement_receipt_line_scope();
DROP FUNCTION IF EXISTS assert_procurement_receipt_scope();
DROP FUNCTION IF EXISTS prevent_procurement_receipt_mutation();
DROP FUNCTION IF EXISTS assert_procurement_account_mapping();

DROP INDEX IF EXISTS stock_movements_tenant_idempotency_uq;
DROP INDEX IF EXISTS stock_movements_tenant_source_idx;
ALTER TABLE stock_movements
    DROP COLUMN IF EXISTS source_type,
    DROP COLUMN IF EXISTS source_id,
    DROP COLUMN IF EXISTS idempotency_key;

ALTER TABLE ap_invoices
    DROP CONSTRAINT IF EXISTS ap_invoices_document_reference_check,
    DROP CONSTRAINT IF EXISTS ap_invoices_created_by_scope_fkey,
    DROP CONSTRAINT IF EXISTS ap_invoices_original_invoice_scope_fkey;
ALTER TABLE ap_invoices
    DROP COLUMN IF EXISTS document_type,
    DROP COLUMN IF EXISTS original_invoice_id,
    DROP COLUMN IF EXISTS created_by_user_id;

CREATE OR REPLACE FUNCTION assert_ap_invoice_tenant_refs()
RETURNS TRIGGER AS $$
BEGIN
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
          AND account.account_type = CASE WHEN NEW.purchase_order_id IS NULL THEN 'Expense' ELSE 'Asset' END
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
            OR NEW.journal_entry_id IS DISTINCT FROM OLD.journal_entry_id
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.request_hash IS DISTINCT FROM OLD.request_hash
            OR NEW.memo IS DISTINCT FROM OLD.memo
            OR NEW.due_date IS DISTINCT FROM OLD.due_date
            OR NEW.payable_account_id IS DISTINCT FROM OLD.payable_account_id
            OR NEW.expense_account_id IS DISTINCT FROM OLD.expense_account_id
            OR NEW.tax_account_id IS DISTINCT FROM OLD.tax_account_id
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

ALTER TABLE inventory_items
    ALTER COLUMN current_quantity TYPE NUMERIC(12, 3);
ALTER TABLE stock_movements
    ALTER COLUMN quantity_delta TYPE NUMERIC(12, 3);

DROP INDEX IF EXISTS ap_invoices_tenant_id_uq;
DROP INDEX IF EXISTS purchase_order_lines_tenant_id_uq;
