CREATE UNIQUE INDEX IF NOT EXISTS inventory_transfers_tenant_id_unique
    ON inventory_transfers (tenant_id, id);

CREATE UNIQUE INDEX IF NOT EXISTS inventory_waste_documents_tenant_id_unique
    ON inventory_waste_documents (tenant_id, id);

CREATE UNIQUE INDEX IF NOT EXISTS journal_entries_tenant_id_unique
    ON journal_entries (tenant_id, id);

ALTER TABLE inventory_transfers
    DROP CONSTRAINT IF EXISTS inventory_transfers_status_check,
    ADD CONSTRAINT inventory_transfers_status_check
        CHECK (status IN ('Requested', 'Dispatched', 'InTransit', 'Received', 'Cancelled', 'Reversed'));

ALTER TABLE inventory_waste_documents
    DROP CONSTRAINT IF EXISTS inventory_waste_documents_status_check,
    ADD CONSTRAINT inventory_waste_documents_status_check
        CHECK (status IN ('Draft', 'PendingApproval', 'Approved', 'Rejected', 'Posted', 'Reversed'));

CREATE TABLE IF NOT EXISTS inventory_transfer_reversals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    transfer_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 500),
    idempotency_key UUID NOT NULL,
    reversal_journal_entry_id UUID,
    lines JSONB NOT NULL CHECK (jsonb_typeof(lines) = 'array'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, transfer_id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, transfer_id)
        REFERENCES inventory_transfers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reversal_journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS inventory_waste_reversals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    waste_document_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 500),
    idempotency_key UUID NOT NULL,
    reversal_journal_entry_id UUID,
    lines JSONB NOT NULL CHECK (jsonb_typeof(lines) = 'array'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, waste_document_id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, waste_document_id)
        REFERENCES inventory_waste_documents(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reversal_journal_entry_id)
        REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'inventory_transfer_reversals',
        'inventory_waste_reversals'
    ] LOOP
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
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format('GRANT SELECT, INSERT ON %I TO app_user', table_name);
        EXECUTE format('REVOKE UPDATE, DELETE ON %I FROM app_user', table_name);
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_cost_control ON %I', table_name);
        EXECUTE format(
            'CREATE TRIGGER trg_audit_cost_control AFTER INSERT ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()',
            table_name);
    END LOOP;
END;
$$;
