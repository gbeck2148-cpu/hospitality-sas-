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
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.request_hash IS DISTINCT FROM OLD.request_hash
            OR NEW.memo IS DISTINCT FROM OLD.memo
            OR NEW.due_date IS DISTINCT FROM OLD.due_date
            OR NEW.receivable_account_id IS DISTINCT FROM OLD.receivable_account_id
            OR NEW.revenue_account_id IS DISTINCT FROM OLD.revenue_account_id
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
                      AND journal.source_type = 'ar_invoice'
                )
            ))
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
            OR NEW.reconciliation_id IS DISTINCT FROM OLD.reconciliation_id
            OR NEW.transaction_date IS DISTINCT FROM OLD.transaction_date
            OR NEW.description IS DISTINCT FROM OLD.description
            OR NEW.amount IS DISTINCT FROM OLD.amount
            OR NEW.external_reference IS DISTINCT FROM OLD.external_reference
            OR NEW.matched_journal_line_id IS DISTINCT FROM OLD.matched_journal_line_id
            OR NEW.reconciled_at IS DISTINCT FROM OLD.reconciled_at
        ) THEN
            RAISE EXCEPTION 'Matched or reconciled bank transactions are immutable.'
                USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
