ALTER TABLE suppliers
    ADD COLUMN IF NOT EXISTS payment_terms_days SMALLINT NOT NULL DEFAULT 0
        CHECK (payment_terms_days BETWEEN 0 AND 365),
    ADD COLUMN IF NOT EXISTS tax_registration_number TEXT,
    ADD COLUMN IF NOT EXISTS default_tax_code TEXT,
    ADD COLUMN IF NOT EXISTS default_tax_rate NUMERIC(9, 6) NOT NULL DEFAULT 0
        CHECK (default_tax_rate BETWEEN 0 AND 100),
    ADD COLUMN IF NOT EXISTS withholding_tax_rate NUMERIC(9, 6) NOT NULL DEFAULT 0
        CHECK (withholding_tax_rate BETWEEN 0 AND 100),
    ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'Active'
        CHECK (status IN ('Active', 'Blocked'));

UPDATE suppliers
SET status = CASE WHEN is_active THEN 'Active' ELSE 'Blocked' END;

CREATE OR REPLACE FUNCTION sync_supplier_active_status()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status = 'Blocked' OR NOT NEW.is_active THEN
            NEW.status := 'Blocked';
            NEW.is_active := FALSE;
        ELSE
            NEW.status := 'Active';
            NEW.is_active := TRUE;
        END IF;
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        NEW.is_active := NEW.status = 'Active';
    ELSIF NEW.is_active IS DISTINCT FROM OLD.is_active THEN
        NEW.status := CASE WHEN NEW.is_active THEN 'Active' ELSE 'Blocked' END;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS suppliers_sync_active_status ON suppliers;
CREATE TRIGGER suppliers_sync_active_status
    BEFORE INSERT OR UPDATE OF status, is_active ON suppliers
    FOR EACH ROW EXECUTE FUNCTION sync_supplier_active_status();

CREATE UNIQUE INDEX IF NOT EXISTS suppliers_tenant_id_uq
    ON suppliers (tenant_id, id);

ALTER TABLE purchase_orders
    ADD COLUMN IF NOT EXISTS currency_code TEXT,
    ADD COLUMN IF NOT EXISTS requisition_id UUID,
    ADD COLUMN IF NOT EXISTS current_version INTEGER NOT NULL DEFAULT 1
        CHECK (current_version >= 1),
    ADD COLUMN IF NOT EXISTS created_by_user_id UUID;

UPDATE purchase_orders purchase_order
SET currency_code = COALESCE(
    UPPER(NULLIF(settings.base_currency_code, '')),
    UPPER(tenant.currency_code)
)
FROM tenants tenant
LEFT JOIN tenant_finance_settings settings ON settings.tenant_id = tenant.id
WHERE purchase_order.tenant_id = tenant.id
  AND purchase_order.currency_code IS NULL;

ALTER TABLE purchase_orders
    ALTER COLUMN total_cost TYPE NUMERIC(18, 4);
ALTER TABLE purchase_order_lines
    ALTER COLUMN line_total TYPE NUMERIC(18, 4);

ALTER TABLE purchase_orders
    ALTER COLUMN currency_code SET NOT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'purchase_orders_currency_code_fkey'
          AND conrelid = 'purchase_orders'::regclass
    ) THEN
        ALTER TABLE purchase_orders
            ADD CONSTRAINT purchase_orders_currency_code_fkey
            FOREIGN KEY (currency_code) REFERENCES iso_currencies(code);
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'purchase_orders_created_by_user_scope_fkey'
          AND conrelid = 'purchase_orders'::regclass
    ) THEN
        ALTER TABLE purchase_orders
            ADD CONSTRAINT purchase_orders_created_by_user_scope_fkey
            FOREIGN KEY (tenant_id, created_by_user_id)
            REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS purchase_orders_tenant_id_uq
    ON purchase_orders (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS purchase_orders_tenant_requisition_uq
    ON purchase_orders (tenant_id, requisition_id)
    WHERE requisition_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS procurement_requisitions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE RESTRICT,
    requested_by_user_id UUID NOT NULL,
    department_code TEXT,
    cost_center_code TEXT,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    estimated_total NUMERIC(18, 4) NOT NULL DEFAULT 0 CHECK (estimated_total >= 0),
    title TEXT NOT NULL,
    notes TEXT,
    status TEXT NOT NULL DEFAULT 'Draft'
        CHECK (status IN ('Draft', 'PendingApproval', 'Approved', 'Rejected', 'ConvertedToPurchaseOrder', 'Cancelled')),
    submitted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, requested_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id)
);

CREATE TABLE IF NOT EXISTS procurement_requisition_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    requisition_id UUID NOT NULL,
    inventory_item_id UUID REFERENCES inventory_items(id) ON DELETE RESTRICT,
    description TEXT NOT NULL,
    quantity NUMERIC(18, 4) NOT NULL CHECK (quantity > 0),
    unit TEXT,
    estimated_unit_cost NUMERIC(18, 4) NOT NULL CHECK (estimated_unit_cost >= 0),
    estimated_line_total NUMERIC(18, 4) NOT NULL CHECK (estimated_line_total >= 0),
    budget_code TEXT,
    cost_center_code TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, requisition_id)
        REFERENCES procurement_requisitions(tenant_id, id) ON DELETE CASCADE
);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'purchase_orders_requisition_scope_fkey'
          AND conrelid = 'purchase_orders'::regclass
    ) THEN
        ALTER TABLE purchase_orders
            ADD CONSTRAINT purchase_orders_requisition_scope_fkey
            FOREIGN KEY (tenant_id, requisition_id)
            REFERENCES procurement_requisitions(tenant_id, id)
            ON DELETE RESTRICT;
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS procurement_approval_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID REFERENCES venues(id) ON DELETE RESTRICT,
    department_code TEXT,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    minimum_amount NUMERIC(18, 4) NOT NULL DEFAULT 0 CHECK (minimum_amount >= 0),
    maximum_amount NUMERIC(18, 4) CHECK (maximum_amount > minimum_amount),
    priority INTEGER NOT NULL DEFAULT 0,
    approval_step INTEGER NOT NULL CHECK (approval_step > 0),
    approver_role TEXT NOT NULL CHECK (length(trim(approver_role)) > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id)
);

CREATE TABLE IF NOT EXISTS procurement_approval_delegations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    delegator_user_id UUID NOT NULL,
    delegate_user_id UUID NOT NULL,
    valid_from TIMESTAMPTZ NOT NULL,
    valid_to TIMESTAMPTZ,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, delegator_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, delegate_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (delegator_user_id <> delegate_user_id),
    CHECK (valid_to IS NULL OR valid_to > valid_from)
);

CREATE TABLE IF NOT EXISTS purchase_order_amendments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    purchase_order_id UUID NOT NULL,
    version INTEGER NOT NULL CHECK (version > 1),
    changed_by_user_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (length(trim(reason)) > 0),
    snapshot JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, purchase_order_id)
        REFERENCES purchase_orders(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, changed_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, purchase_order_id, version)
);

CREATE TABLE IF NOT EXISTS purchase_order_commitments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    purchase_order_id UUID NOT NULL,
    movement_type TEXT NOT NULL CHECK (movement_type IN ('Commit', 'Receive', 'Release')),
    amount NUMERIC(18, 4) NOT NULL CHECK (amount > 0),
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    source_type TEXT NOT NULL,
    source_id UUID NOT NULL,
    idempotency_key UUID NOT NULL,
    created_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, purchase_order_id)
        REFERENCES purchase_orders(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, idempotency_key),
    UNIQUE (tenant_id, source_type, source_id, movement_type)
);

CREATE TABLE IF NOT EXISTS supplier_payment_beneficiaries (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_id UUID NOT NULL,
    label TEXT NOT NULL,
    provider TEXT NOT NULL,
    partner_code TEXT NOT NULL,
    account_type TEXT NOT NULL,
    account_name TEXT NOT NULL,
    account_number_protected TEXT NOT NULL,
    account_number_masked TEXT NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    approved_change_request_id UUID NOT NULL,
    approved_by_user_id UUID NOT NULL,
    approved_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, supplier_id)
        REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approved_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, supplier_id, id),
    UNIQUE (tenant_id, approved_change_request_id)
);

CREATE TABLE IF NOT EXISTS supplier_beneficiary_change_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_id UUID NOT NULL,
    beneficiary_id UUID NOT NULL,
    requested_action TEXT NOT NULL CHECK (requested_action IN ('Create', 'Update', 'Deactivate')),
    label TEXT NOT NULL,
    provider TEXT NOT NULL,
    partner_code TEXT NOT NULL,
    account_type TEXT NOT NULL,
    account_name TEXT NOT NULL,
    account_number_protected TEXT NOT NULL,
    account_number_masked TEXT NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    is_active BOOLEAN NOT NULL,
    request_snapshot_protected TEXT NOT NULL,
    idempotency_key UUID NOT NULL,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, supplier_id)
        REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key)
);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'supplier_payment_beneficiaries_change_request_fkey'
          AND conrelid = 'supplier_payment_beneficiaries'::regclass
    ) THEN
        ALTER TABLE supplier_payment_beneficiaries
            ADD CONSTRAINT supplier_payment_beneficiaries_change_request_fkey
            FOREIGN KEY (tenant_id, approved_change_request_id)
            REFERENCES supplier_beneficiary_change_requests(tenant_id, id)
            DEFERRABLE INITIALLY DEFERRED;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION assert_procurement_venue_scope()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.venue_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM venues venue
        WHERE venue.id = NEW.venue_id
          AND venue.tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'Procurement venue must belong to the same tenant.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS procurement_requisitions_venue_scope ON procurement_requisitions;
CREATE TRIGGER procurement_requisitions_venue_scope
    BEFORE INSERT OR UPDATE OF tenant_id, venue_id ON procurement_requisitions
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_venue_scope();
DROP TRIGGER IF EXISTS procurement_approval_rules_venue_scope ON procurement_approval_rules;
CREATE TRIGGER procurement_approval_rules_venue_scope
    BEFORE INSERT OR UPDATE OF tenant_id, venue_id ON procurement_approval_rules
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_venue_scope();

CREATE OR REPLACE FUNCTION assert_procurement_requisition_line_scope()
RETURNS TRIGGER AS $$
DECLARE
    requisition_tenant_id UUID;
    requisition_venue_id UUID;
BEGIN
    SELECT tenant_id, venue_id
      INTO requisition_tenant_id, requisition_venue_id
      FROM procurement_requisitions
     WHERE id = NEW.requisition_id;
    IF requisition_tenant_id IS DISTINCT FROM NEW.tenant_id THEN
        RAISE EXCEPTION 'Procurement requisition line and requisition must belong to the same tenant.'
            USING ERRCODE = '23514';
    END IF;
    IF NEW.inventory_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM inventory_items item
        WHERE item.id = NEW.inventory_item_id
          AND item.tenant_id = NEW.tenant_id
          AND item.venue_id = requisition_venue_id
    ) THEN
        RAISE EXCEPTION 'Requisition inventory item must belong to the same tenant and venue.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS procurement_requisition_lines_scope ON procurement_requisition_lines;
CREATE TRIGGER procurement_requisition_lines_scope
    BEFORE INSERT OR UPDATE OF tenant_id, requisition_id, inventory_item_id ON procurement_requisition_lines
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_requisition_line_scope();

CREATE OR REPLACE FUNCTION assert_purchase_order_requisition_scope()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.requisition_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM procurement_requisitions requisition
        WHERE requisition.id = NEW.requisition_id
          AND requisition.tenant_id = NEW.tenant_id
          AND requisition.venue_id = NEW.venue_id
    ) THEN
        RAISE EXCEPTION 'Purchase order requisition must belong to the same tenant and venue.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS purchase_orders_requisition_scope ON purchase_orders;
CREATE TRIGGER purchase_orders_requisition_scope
    BEFORE INSERT OR UPDATE OF tenant_id, venue_id, requisition_id ON purchase_orders
    FOR EACH ROW EXECUTE FUNCTION assert_purchase_order_requisition_scope();

CREATE OR REPLACE FUNCTION assert_purchase_order_line_scope()
RETURNS TRIGGER AS $$
DECLARE
    order_tenant_id UUID;
    order_venue_id UUID;
BEGIN
    SELECT tenant_id, venue_id
      INTO order_tenant_id, order_venue_id
      FROM purchase_orders
     WHERE id = NEW.purchase_order_id;
    IF order_tenant_id IS DISTINCT FROM NEW.tenant_id OR NOT EXISTS (
        SELECT 1 FROM inventory_items item
        WHERE item.id = NEW.inventory_item_id
          AND item.tenant_id = NEW.tenant_id
          AND item.venue_id = order_venue_id
    ) THEN
        RAISE EXCEPTION 'Purchase order line and inventory item must belong to the same tenant and venue.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS purchase_order_lines_scope ON purchase_order_lines;
CREATE TRIGGER purchase_order_lines_scope
    BEFORE INSERT OR UPDATE OF tenant_id, purchase_order_id, inventory_item_id ON purchase_order_lines
    FOR EACH ROW EXECUTE FUNCTION assert_purchase_order_line_scope();

CREATE TABLE IF NOT EXISTS procurement_approval_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    document_type TEXT NOT NULL CHECK (document_type IN ('Requisition', 'PurchaseOrder', 'SupplierBeneficiaryChange')),
    document_id UUID NOT NULL,
    approval_step INTEGER NOT NULL CHECK (approval_step > 0),
    approver_role TEXT NOT NULL CHECK (length(trim(approver_role)) > 0),
    approver_user_id UUID,
    requested_by_user_id UUID NOT NULL,
    idempotency_key UUID NOT NULL,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, requested_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approver_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, document_type, document_id, approval_step),
    UNIQUE (tenant_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS procurement_approval_decisions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    approval_request_id UUID NOT NULL,
    decision TEXT NOT NULL CHECK (decision IN ('Approved', 'Rejected')),
    decided_by_user_id UUID NOT NULL,
    reason TEXT,
    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, approval_request_id)
        REFERENCES procurement_approval_requests(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, decided_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (decision <> 'Rejected' OR length(trim(COALESCE(reason, ''))) > 0),
    UNIQUE (tenant_id, approval_request_id)
);

CREATE OR REPLACE FUNCTION assert_procurement_approval_request_scope()
RETURNS TRIGGER AS $$
DECLARE
    source_tenant_id UUID;
    source_creator_id UUID;
BEGIN
    IF NEW.document_type = 'Requisition' THEN
        SELECT tenant_id, requested_by_user_id
          INTO source_tenant_id, source_creator_id
          FROM procurement_requisitions WHERE id = NEW.document_id;
    ELSIF NEW.document_type = 'PurchaseOrder' THEN
        SELECT tenant_id, created_by_user_id
          INTO source_tenant_id, source_creator_id
          FROM purchase_orders WHERE id = NEW.document_id;
    ELSE
        SELECT tenant_id, created_by_user_id
          INTO source_tenant_id, source_creator_id
          FROM supplier_beneficiary_change_requests WHERE id = NEW.document_id;
    END IF;

    IF source_tenant_id IS DISTINCT FROM NEW.tenant_id OR
       source_creator_id IS DISTINCT FROM NEW.requested_by_user_id THEN
        RAISE EXCEPTION 'Procurement approval request source and creator must belong to the same tenant and match.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS procurement_approval_requests_scope ON procurement_approval_requests;
CREATE TRIGGER procurement_approval_requests_scope
    BEFORE INSERT ON procurement_approval_requests
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_approval_request_scope();

CREATE OR REPLACE FUNCTION assert_procurement_approval_decision()
RETURNS TRIGGER AS $$
DECLARE
    approval_request procurement_approval_requests%ROWTYPE;
BEGIN
    SELECT * INTO approval_request
    FROM procurement_approval_requests
    WHERE id = NEW.approval_request_id
      AND tenant_id = NEW.tenant_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Approval request not found in the decision tenant.'
            USING ERRCODE = '23503';
    END IF;
    IF NEW.decided_by_user_id = approval_request.requested_by_user_id THEN
        RAISE EXCEPTION 'A document creator cannot approve or reject their own procurement request.'
            USING ERRCODE = '23514';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM user_accounts account
        WHERE account.id = NEW.decided_by_user_id
          AND account.tenant_id = NEW.tenant_id
          AND (
              account.role = approval_request.approver_role
              OR EXISTS (
                  SELECT 1 FROM user_account_job_roles job_role
                  WHERE job_role.tenant_id = NEW.tenant_id
                    AND job_role.user_account_id = account.id
                    AND job_role.job_role = approval_request.approver_role
              )
          )
    ) THEN
        RAISE EXCEPTION 'Decision actor does not hold the role required by this approval request.'
            USING ERRCODE = '23514';
    END IF;
    IF approval_request.approver_user_id IS NOT NULL
       AND NEW.decided_by_user_id <> approval_request.approver_user_id
       AND NOT EXISTS (
           SELECT 1 FROM procurement_approval_delegations delegation
           WHERE delegation.tenant_id = NEW.tenant_id
             AND delegation.delegator_user_id = approval_request.approver_user_id
             AND delegation.delegate_user_id = NEW.decided_by_user_id
             AND delegation.valid_from <= NEW.decided_at
             AND (delegation.valid_to IS NULL OR NEW.decided_at < delegation.valid_to)
       ) THEN
        RAISE EXCEPTION 'Only the assigned approver or an active delegate may decide this request.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS procurement_approval_decisions_scope ON procurement_approval_decisions;
CREATE TRIGGER procurement_approval_decisions_scope
    BEFORE INSERT ON procurement_approval_decisions
    FOR EACH ROW EXECUTE FUNCTION assert_procurement_approval_decision();

CREATE OR REPLACE FUNCTION assert_supplier_beneficiary_change_scope()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM suppliers supplier
        WHERE supplier.id = NEW.supplier_id
          AND supplier.tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'Supplier beneficiary change must reference a supplier in the same tenant.'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.requested_action IN ('Update', 'Deactivate') AND NOT EXISTS (
        SELECT 1 FROM supplier_payment_beneficiaries beneficiary
        WHERE beneficiary.id = NEW.beneficiary_id
          AND beneficiary.tenant_id = NEW.tenant_id
          AND beneficiary.supplier_id = NEW.supplier_id
    ) THEN
        RAISE EXCEPTION 'Beneficiary change must reference an existing beneficiary in the same tenant and supplier.'
            USING ERRCODE = '23514';
    END IF;
    IF NEW.requested_action = 'Create' AND EXISTS (
        SELECT 1 FROM supplier_payment_beneficiaries beneficiary
        WHERE beneficiary.id = NEW.beneficiary_id
          AND beneficiary.tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'New beneficiary identifier is already in use.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS supplier_beneficiary_change_scope ON supplier_beneficiary_change_requests;
CREATE TRIGGER supplier_beneficiary_change_scope
    BEFORE INSERT ON supplier_beneficiary_change_requests
    FOR EACH ROW EXECUTE FUNCTION assert_supplier_beneficiary_change_scope();

CREATE OR REPLACE FUNCTION assert_supplier_beneficiary_approved_change()
RETURNS TRIGGER AS $$
DECLARE
    change_request supplier_beneficiary_change_requests%ROWTYPE;
    decision_record procurement_approval_decisions%ROWTYPE;
    approval_request_key UUID;
BEGIN
    SELECT id INTO approval_request_key
    FROM procurement_approval_requests
    WHERE tenant_id = NEW.tenant_id
      AND document_type = 'SupplierBeneficiaryChange'
      AND document_id = NEW.approved_change_request_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Supplier beneficiary update has no matching approval request.'
            USING ERRCODE = '23514';
    END IF;

    SELECT * INTO change_request
    FROM supplier_beneficiary_change_requests
    WHERE id = NEW.approved_change_request_id
      AND tenant_id = NEW.tenant_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Supplier beneficiary change request was not found in the current tenant.'
            USING ERRCODE = '23514';
    END IF;

    SELECT * INTO decision_record
    FROM procurement_approval_decisions
    WHERE tenant_id = NEW.tenant_id
      AND approval_request_id = approval_request_key;

    IF NOT FOUND
       OR change_request.supplier_id IS DISTINCT FROM NEW.supplier_id
       OR change_request.beneficiary_id IS DISTINCT FROM NEW.id
       OR decision_record.decision IS DISTINCT FROM 'Approved'
       OR decision_record.decided_by_user_id IS DISTINCT FROM NEW.approved_by_user_id
       OR decision_record.decided_at IS DISTINCT FROM NEW.approved_at
       OR change_request.label IS DISTINCT FROM NEW.label
       OR change_request.provider IS DISTINCT FROM NEW.provider
       OR change_request.partner_code IS DISTINCT FROM NEW.partner_code
       OR change_request.account_type IS DISTINCT FROM NEW.account_type
       OR change_request.account_name IS DISTINCT FROM NEW.account_name
       OR change_request.account_number_protected IS DISTINCT FROM NEW.account_number_protected
       OR change_request.account_number_masked IS DISTINCT FROM NEW.account_number_masked
       OR change_request.currency_code IS DISTINCT FROM NEW.currency_code
       OR change_request.is_active IS DISTINCT FROM NEW.is_active THEN
        RAISE EXCEPTION 'Supplier payment beneficiaries may only be changed from a matching approved request.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

DROP TRIGGER IF EXISTS supplier_payment_beneficiaries_approved_change ON supplier_payment_beneficiaries;
CREATE TRIGGER supplier_payment_beneficiaries_approved_change
    BEFORE INSERT OR UPDATE ON supplier_payment_beneficiaries
    FOR EACH ROW EXECUTE FUNCTION assert_supplier_beneficiary_approved_change();

CREATE OR REPLACE FUNCTION prevent_procurement_append_only_mutation()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Procurement approval and history records are append-only.'
        USING ERRCODE = '23514';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS procurement_approval_requests_immutable ON procurement_approval_requests;
CREATE TRIGGER procurement_approval_requests_immutable
    BEFORE UPDATE OR DELETE ON procurement_approval_requests
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_append_only_mutation();
DROP TRIGGER IF EXISTS procurement_approval_decisions_immutable ON procurement_approval_decisions;
CREATE TRIGGER procurement_approval_decisions_immutable
    BEFORE UPDATE OR DELETE ON procurement_approval_decisions
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_append_only_mutation();
DROP TRIGGER IF EXISTS procurement_approval_delegations_immutable ON procurement_approval_delegations;
CREATE OR REPLACE FUNCTION protect_procurement_approval_delegation_update()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.delegator_user_id IS DISTINCT FROM OLD.delegator_user_id
       OR NEW.delegate_user_id IS DISTINCT FROM OLD.delegate_user_id
       OR NEW.valid_from IS DISTINCT FROM OLD.valid_from
       OR NEW.created_by_user_id IS DISTINCT FROM OLD.created_by_user_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Delegation identity and start time cannot be changed.'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS procurement_approval_delegations_update ON procurement_approval_delegations;
CREATE TRIGGER procurement_approval_delegations_update
    BEFORE UPDATE ON procurement_approval_delegations
    FOR EACH ROW EXECUTE FUNCTION protect_procurement_approval_delegation_update();
DROP TRIGGER IF EXISTS purchase_order_amendments_immutable ON purchase_order_amendments;
CREATE TRIGGER purchase_order_amendments_immutable
    BEFORE UPDATE OR DELETE ON purchase_order_amendments
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_append_only_mutation();
DROP TRIGGER IF EXISTS purchase_order_commitments_immutable ON purchase_order_commitments;
CREATE TRIGGER purchase_order_commitments_immutable
    BEFORE UPDATE OR DELETE ON purchase_order_commitments
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_append_only_mutation();
DROP TRIGGER IF EXISTS supplier_beneficiary_change_requests_immutable ON supplier_beneficiary_change_requests;
CREATE TRIGGER supplier_beneficiary_change_requests_immutable
    BEFORE UPDATE OR DELETE ON supplier_beneficiary_change_requests
    FOR EACH ROW EXECUTE FUNCTION prevent_procurement_append_only_mutation();

INSERT INTO purchase_order_commitments (
    tenant_id, purchase_order_id, movement_type, amount, currency_code,
    source_type, source_id, idempotency_key, created_at
)
SELECT order_row.tenant_id, order_row.id, 'Commit', order_row.total_cost,
       order_row.currency_code, 'purchase_order_backfill', order_row.id,
       gen_random_uuid(), order_row.created_at
FROM purchase_orders order_row
WHERE order_row.status = 'Submitted'
  AND order_row.total_cost > 0
  AND NOT EXISTS (
      SELECT 1 FROM purchase_order_commitments commitment
      WHERE commitment.tenant_id = order_row.tenant_id
        AND commitment.purchase_order_id = order_row.id
        AND commitment.movement_type = 'Commit'
  );

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'procurement_requisitions',
        'procurement_requisition_lines',
        'procurement_approval_rules',
        'procurement_approval_delegations',
        'procurement_approval_requests',
        'procurement_approval_decisions',
        'purchase_order_amendments',
        'purchase_order_commitments',
        'supplier_payment_beneficiaries',
        'supplier_beneficiary_change_requests'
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
    procurement_approval_requests,
    procurement_approval_decisions,
    purchase_order_amendments,
    purchase_order_commitments,
    supplier_beneficiary_change_requests
FROM app_user;

GRANT SELECT, INSERT, UPDATE, DELETE ON
    procurement_requisitions,
    procurement_requisition_lines
TO app_user;
GRANT SELECT, INSERT, UPDATE ON procurement_approval_rules TO app_user;
GRANT SELECT, INSERT ON
    procurement_approval_delegations,
    procurement_approval_requests,
    procurement_approval_decisions,
    purchase_order_amendments,
    purchase_order_commitments,
    supplier_beneficiary_change_requests
TO app_user;
REVOKE DELETE ON procurement_approval_delegations FROM app_user;
GRANT SELECT, INSERT, UPDATE ON procurement_approval_delegations TO app_user;
GRANT SELECT, INSERT, UPDATE ON supplier_payment_beneficiaries TO app_user;

DROP TRIGGER IF EXISTS trg_audit_suppliers ON suppliers;
CREATE TRIGGER trg_audit_suppliers
    AFTER INSERT OR UPDATE OR DELETE ON suppliers
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_orders ON purchase_orders;
CREATE TRIGGER trg_audit_purchase_orders
    AFTER INSERT OR UPDATE OR DELETE ON purchase_orders
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_order_lines ON purchase_order_lines;
CREATE TRIGGER trg_audit_purchase_order_lines
    AFTER INSERT OR UPDATE OR DELETE ON purchase_order_lines
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_requisitions ON procurement_requisitions;
CREATE TRIGGER trg_audit_procurement_requisitions
    AFTER INSERT OR UPDATE OR DELETE ON procurement_requisitions
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_requisition_lines ON procurement_requisition_lines;
CREATE TRIGGER trg_audit_procurement_requisition_lines
    AFTER INSERT OR UPDATE OR DELETE ON procurement_requisition_lines
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_rules ON procurement_approval_rules;
CREATE TRIGGER trg_audit_procurement_approval_rules
    AFTER INSERT OR UPDATE OR DELETE ON procurement_approval_rules
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_delegations ON procurement_approval_delegations;
CREATE TRIGGER trg_audit_procurement_approval_delegations
    AFTER INSERT OR UPDATE OR DELETE ON procurement_approval_delegations
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_requests ON procurement_approval_requests;
CREATE TRIGGER trg_audit_procurement_approval_requests
    AFTER INSERT ON procurement_approval_requests
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_procurement_approval_decisions ON procurement_approval_decisions;
CREATE TRIGGER trg_audit_procurement_approval_decisions
    AFTER INSERT ON procurement_approval_decisions
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_order_amendments ON purchase_order_amendments;
CREATE TRIGGER trg_audit_purchase_order_amendments
    AFTER INSERT ON purchase_order_amendments
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_purchase_order_commitments ON purchase_order_commitments;
CREATE TRIGGER trg_audit_purchase_order_commitments
    AFTER INSERT ON purchase_order_commitments
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_supplier_payment_beneficiaries ON supplier_payment_beneficiaries;
CREATE TRIGGER trg_audit_supplier_payment_beneficiaries
    AFTER INSERT OR UPDATE ON supplier_payment_beneficiaries
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_supplier_beneficiary_change_requests ON supplier_beneficiary_change_requests;
CREATE TRIGGER trg_audit_supplier_beneficiary_change_requests
    AFTER INSERT ON supplier_beneficiary_change_requests
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
