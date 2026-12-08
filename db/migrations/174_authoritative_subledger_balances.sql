CREATE UNIQUE INDEX IF NOT EXISTS inventory_items_tenant_id_id_key
    ON inventory_items (tenant_id, id);

CREATE TABLE IF NOT EXISTS inventory_valuation_opening_balances (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    effective_at TIMESTAMPTZ NOT NULL,
    quantity NUMERIC(18,4) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, inventory_item_id),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);

INSERT INTO inventory_valuation_opening_balances
    (tenant_id, inventory_item_id, effective_at, quantity)
SELECT tenant_id, id, clock_timestamp(), current_quantity
FROM inventory_items
ON CONFLICT (tenant_id, inventory_item_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS inventory_standard_cost_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    standard_cost NUMERIC(18,4) NOT NULL CHECK (standard_cost >= 0),
    effective_from DATE NOT NULL,
    change_type TEXT NOT NULL DEFAULT 'Change' CHECK (change_type IN ('Opening', 'Change')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, inventory_item_id, effective_from, standard_cost, change_type),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);

INSERT INTO inventory_standard_cost_history
    (tenant_id, inventory_item_id, standard_cost, effective_from, change_type)
SELECT tenant_id, id, unit_cost, CURRENT_DATE, 'Opening'
FROM inventory_items
WHERE unit_cost IS NOT NULL
ON CONFLICT (tenant_id, inventory_item_id, effective_from, standard_cost, change_type) DO NOTHING;

CREATE INDEX IF NOT EXISTS inventory_standard_cost_history_asof_idx
    ON inventory_standard_cost_history (tenant_id, inventory_item_id, effective_from DESC, created_at DESC);

CREATE OR REPLACE FUNCTION prevent_inventory_valuation_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Inventory valuation opening balances and standard-cost history are append-only.';
END;
$$;

DROP TRIGGER IF EXISTS inventory_valuation_opening_balances_immutable
    ON inventory_valuation_opening_balances;
CREATE TRIGGER inventory_valuation_opening_balances_immutable
    BEFORE UPDATE OR DELETE ON inventory_valuation_opening_balances
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_valuation_history_mutation();

DROP TRIGGER IF EXISTS inventory_standard_cost_history_immutable
    ON inventory_standard_cost_history;
CREATE TRIGGER inventory_standard_cost_history_immutable
    BEFORE UPDATE OR DELETE ON inventory_standard_cost_history
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_valuation_history_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'inventory_valuation_opening_balances',
        'inventory_standard_cost_history'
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

GRANT SELECT, INSERT ON inventory_valuation_opening_balances TO app_user;
GRANT SELECT, INSERT ON inventory_standard_cost_history TO app_user;
