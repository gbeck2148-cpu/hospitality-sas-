DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM supplier_payment_runs)
       OR EXISTS (SELECT 1 FROM supplier_payment_run_items)
       OR EXISTS (SELECT 1 FROM supplier_payment_attempts)
       OR EXISTS (SELECT 1 FROM supplier_advances)
       OR EXISTS (SELECT 1 FROM supplier_advance_applications)
       OR EXISTS (SELECT 1 FROM ap_control_reconciliations)
       OR EXISTS (SELECT 1 FROM ap_control_reconciliation_events) THEN
        RAISE EXCEPTION 'Cannot roll back AP payment runs while payment, advance, or reconciliation records exist.';
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_supplier_payment_runs ON supplier_payment_runs;
DROP TRIGGER IF EXISTS trg_audit_supplier_payment_run_items ON supplier_payment_run_items;
DROP TRIGGER IF EXISTS journal_entries_ap_subledger_posted ON journal_entries;
DROP FUNCTION IF EXISTS record_ap_subledger_movement_for_journal();
DROP FUNCTION IF EXISTS prevent_ap_append_only_mutation();
DROP TRIGGER IF EXISTS procurement_account_mappings_validate ON procurement_account_mappings;

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'ap_control_reconciliation_events',
        'ap_control_reconciliation_lines',
        'ap_control_reconciliations',
        'supplier_advance_applications',
        'supplier_advances',
        'supplier_payment_attempt_events',
        'supplier_payment_attempts',
        'supplier_payment_run_items',
        'supplier_payment_runs',
        'ap_subledger_movements'
    ]
    LOOP
        EXECUTE format('DROP TABLE IF EXISTS %I CASCADE', table_name);
    END LOOP;
END;
$$;

DROP INDEX IF EXISTS bank_accounts_payment_run_scope_uq;
DROP INDEX IF EXISTS venues_payment_run_scope_uq;
DROP INDEX IF EXISTS user_accounts_payment_run_scope_uq;
DROP INDEX IF EXISTS chart_of_accounts_payment_run_scope_uq;
DROP INDEX IF EXISTS journal_entries_payment_run_scope_uq;
DROP INDEX IF EXISTS suppliers_payment_run_scope_uq;
DROP INDEX IF EXISTS ap_invoices_payment_run_scope_uq;
DROP INDEX IF EXISTS supplier_payment_beneficiaries_payment_run_scope_uq;
DROP INDEX IF EXISTS ap_subledger_movements_tenant_account_date_idx;
DROP INDEX IF EXISTS ap_subledger_movements_tenant_source_idx;
DROP INDEX IF EXISTS bank_transactions_tenant_id_id_uq;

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

ALTER TABLE procurement_account_mappings
    DROP COLUMN IF EXISTS withholding_liability_account_id,
    DROP COLUMN IF EXISTS supplier_advance_account_id;
ALTER TABLE ap_payments
    DROP CONSTRAINT IF EXISTS ap_payments_withholding_account_scope_fkey,
    DROP CONSTRAINT IF EXISTS ap_payments_withholding_amount_check,
    DROP COLUMN IF EXISTS withholding_account_id,
    DROP COLUMN IF EXISTS withholding_amount;
