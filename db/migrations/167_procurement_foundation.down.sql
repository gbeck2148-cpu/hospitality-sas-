DROP TRIGGER IF EXISTS trg_audit_suppliers ON suppliers;
DROP TRIGGER IF EXISTS trg_audit_purchase_orders ON purchase_orders;
DROP TRIGGER IF EXISTS trg_audit_purchase_order_lines ON purchase_order_lines;
DROP TRIGGER IF EXISTS trg_audit_procurement_requisitions ON procurement_requisitions;
DROP TRIGGER IF EXISTS trg_audit_procurement_requisition_lines ON procurement_requisition_lines;
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_rules ON procurement_approval_rules;
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_delegations ON procurement_approval_delegations;
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_requests ON procurement_approval_requests;
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_decisions ON procurement_approval_decisions;
DROP TRIGGER IF EXISTS trg_audit_purchase_order_amendments ON purchase_order_amendments;
DROP TRIGGER IF EXISTS trg_audit_purchase_order_commitments ON purchase_order_commitments;
DROP TRIGGER IF EXISTS trg_audit_supplier_payment_beneficiaries ON supplier_payment_beneficiaries;
DROP TRIGGER IF EXISTS trg_audit_supplier_beneficiary_change_requests ON supplier_beneficiary_change_requests;
DROP TRIGGER IF EXISTS procurement_requisitions_venue_scope ON procurement_requisitions;
DROP TRIGGER IF EXISTS procurement_approval_rules_venue_scope ON procurement_approval_rules;
DROP TRIGGER IF EXISTS procurement_requisition_lines_scope ON procurement_requisition_lines;
DROP TRIGGER IF EXISTS purchase_orders_requisition_scope ON purchase_orders;
DROP TRIGGER IF EXISTS purchase_order_lines_scope ON purchase_order_lines;
DROP TRIGGER IF EXISTS procurement_approval_requests_scope ON procurement_approval_requests;
DROP TRIGGER IF EXISTS procurement_approval_decisions_scope ON procurement_approval_decisions;
DROP TRIGGER IF EXISTS supplier_beneficiary_change_scope ON supplier_beneficiary_change_requests;
DROP TRIGGER IF EXISTS supplier_payment_beneficiaries_approved_change ON supplier_payment_beneficiaries;
DROP TRIGGER IF EXISTS procurement_approval_requests_immutable ON procurement_approval_requests;
DROP TRIGGER IF EXISTS procurement_approval_decisions_immutable ON procurement_approval_decisions;
DROP TRIGGER IF EXISTS procurement_approval_delegations_immutable ON procurement_approval_delegations;
DROP TRIGGER IF EXISTS procurement_approval_delegations_update ON procurement_approval_delegations;
DROP TRIGGER IF EXISTS purchase_order_amendments_immutable ON purchase_order_amendments;
DROP TRIGGER IF EXISTS purchase_order_commitments_immutable ON purchase_order_commitments;
DROP TRIGGER IF EXISTS supplier_beneficiary_change_requests_immutable ON supplier_beneficiary_change_requests;
DROP TRIGGER IF EXISTS suppliers_sync_active_status ON suppliers;

DROP FUNCTION IF EXISTS sync_supplier_active_status();
DROP FUNCTION IF EXISTS assert_procurement_venue_scope();
DROP FUNCTION IF EXISTS assert_procurement_requisition_line_scope();
DROP FUNCTION IF EXISTS assert_purchase_order_requisition_scope();
DROP FUNCTION IF EXISTS assert_purchase_order_line_scope();
DROP FUNCTION IF EXISTS assert_procurement_approval_request_scope();
DROP FUNCTION IF EXISTS assert_procurement_approval_decision();
DROP FUNCTION IF EXISTS assert_supplier_beneficiary_change_scope();
DROP FUNCTION IF EXISTS assert_supplier_beneficiary_approved_change();
DROP FUNCTION IF EXISTS prevent_procurement_append_only_mutation();
DROP FUNCTION IF EXISTS protect_procurement_approval_delegation_update();

DROP TABLE IF EXISTS procurement_approval_decisions CASCADE;
DROP TABLE IF EXISTS procurement_approval_requests CASCADE;
DROP TABLE IF EXISTS supplier_beneficiary_change_requests CASCADE;
DROP TABLE IF EXISTS supplier_payment_beneficiaries CASCADE;
DROP TABLE IF EXISTS purchase_order_commitments CASCADE;
DROP TABLE IF EXISTS purchase_order_amendments CASCADE;
DROP TABLE IF EXISTS procurement_approval_delegations CASCADE;
DROP TABLE IF EXISTS procurement_approval_rules CASCADE;
DROP TABLE IF EXISTS procurement_requisition_lines CASCADE;
DROP TABLE IF EXISTS procurement_requisitions CASCADE;

ALTER TABLE purchase_orders DROP CONSTRAINT IF EXISTS purchase_orders_requisition_scope_fkey;
ALTER TABLE purchase_orders DROP CONSTRAINT IF EXISTS purchase_orders_currency_code_fkey;
ALTER TABLE purchase_orders DROP CONSTRAINT IF EXISTS purchase_orders_created_by_user_scope_fkey;
DROP INDEX IF EXISTS purchase_orders_tenant_id_uq;
DROP INDEX IF EXISTS purchase_orders_tenant_requisition_uq;
DROP INDEX IF EXISTS suppliers_tenant_id_uq;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM purchase_orders
        WHERE total_cost <> round(total_cost, 2)
           OR abs(total_cost) >= 10000000000
    ) OR EXISTS (
        SELECT 1 FROM purchase_order_lines
        WHERE line_total <> round(line_total, 2)
           OR abs(line_total) >= 10000000000
    ) THEN
        RAISE EXCEPTION 'Cannot downgrade purchase-order totals: values exceed the original numeric(12,2) precision.';
    END IF;
END;
$$;

ALTER TABLE purchase_orders ALTER COLUMN total_cost TYPE NUMERIC(12, 2);
ALTER TABLE purchase_order_lines ALTER COLUMN line_total TYPE NUMERIC(12, 2);

ALTER TABLE purchase_orders
    DROP COLUMN IF EXISTS currency_code,
    DROP COLUMN IF EXISTS requisition_id,
    DROP COLUMN IF EXISTS current_version,
    DROP COLUMN IF EXISTS created_by_user_id;

ALTER TABLE suppliers
    DROP COLUMN IF EXISTS payment_terms_days,
    DROP COLUMN IF EXISTS tax_registration_number,
    DROP COLUMN IF EXISTS default_tax_code,
    DROP COLUMN IF EXISTS default_tax_rate,
    DROP COLUMN IF EXISTS withholding_tax_rate,
    DROP COLUMN IF EXISTS status;
