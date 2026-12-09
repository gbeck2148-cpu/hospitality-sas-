CREATE TABLE IF NOT EXISTS inventory_action_idempotency (
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    idempotency_key UUID NOT NULL,
    action_type TEXT NOT NULL,
    request_hash TEXT NOT NULL,
    response_status_code INTEGER NOT NULL CHECK (response_status_code BETWEEN 200 AND 299),
    response_json JSONB NOT NULL,
    actor_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (tenant_id, idempotency_key)
);

ALTER TABLE inventory_action_idempotency ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory_action_idempotency FORCE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = current_schema()
          AND tablename = 'inventory_action_idempotency'
          AND policyname = 'tenant_isolation_select'
    ) THEN
        CREATE POLICY tenant_isolation_select ON inventory_action_idempotency
            FOR SELECT USING (tenant_id = current_tenant_id());
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = current_schema()
          AND tablename = 'inventory_action_idempotency'
          AND policyname = 'tenant_isolation_insert'
    ) THEN
        CREATE POLICY tenant_isolation_insert ON inventory_action_idempotency
            FOR INSERT WITH CHECK (tenant_id = current_tenant_id());
    END IF;
END;
$$;

REVOKE UPDATE, DELETE ON inventory_action_idempotency FROM app_user;
GRANT SELECT, INSERT ON inventory_action_idempotency TO app_user;

CREATE OR REPLACE FUNCTION prevent_inventory_action_idempotency_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Inventory action idempotency records are append-only.';
END;
$$;

DROP TRIGGER IF EXISTS inventory_action_idempotency_immutable ON inventory_action_idempotency;
CREATE TRIGGER inventory_action_idempotency_immutable
    BEFORE UPDATE OR DELETE ON inventory_action_idempotency
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_action_idempotency_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'inventory_items',
        'stock_movements',
        'inventory_cost_settings',
        'inventory_item_unit_conversions',
        'inventory_item_unit_conversion_history',
        'recipe_cost_history',
        'inventory_balances',
        'inventory_lots',
        'inventory_cost_layers',
        'prep_items',
        'recipe_versions',
        'recipe_ingredients',
        'inventory_cost_transactions',
        'inventory_transfers',
        'inventory_transfer_lines',
        'inventory_waste_documents',
        'inventory_waste_lines',
        'inventory_counts',
        'inventory_count_lines',
        'menu_items',
        'menu_item_ingredients'
    ] LOOP
        IF to_regclass(table_name) IS NOT NULL THEN
            EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_cost_control ON %I', table_name);
            EXECUTE format(
                'CREATE TRIGGER trg_audit_cost_control AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()',
                table_name);
        END IF;
    END LOOP;
END;
$$;
