CREATE TABLE inventory_cost_settings (
    tenant_id UUID PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
    valuation_method TEXT NOT NULL DEFAULT 'WeightedAverage'
        CHECK (valuation_method IN ('WeightedAverage', 'FIFO')),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO inventory_cost_settings (tenant_id)
SELECT id FROM tenants
ON CONFLICT (tenant_id) DO NOTHING;

ALTER TABLE procurement_requisition_lines
    ADD COLUMN preferred_supplier_id UUID REFERENCES suppliers(id) ON DELETE SET NULL;

CREATE TABLE inventory_locations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    code TEXT NOT NULL,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (venue_id, code)
);

INSERT INTO inventory_locations (tenant_id, venue_id, name, code, is_default)
SELECT tenant_id, id, 'Main Store Room', 'MAIN', TRUE
FROM venues
ON CONFLICT (venue_id, code) DO NOTHING;

CREATE UNIQUE INDEX inventory_locations_one_default_per_venue
    ON inventory_locations (venue_id) WHERE is_default;

ALTER TABLE inventory_items
    ADD COLUMN base_unit_code TEXT,
    ADD COLUMN yield_factor NUMERIC(10, 6) NOT NULL DEFAULT 1
        CHECK (yield_factor > 0 AND yield_factor <= 1),
    ADD COLUMN trim_factor NUMERIC(10, 6) NOT NULL DEFAULT 1
        CHECK (trim_factor > 0 AND trim_factor <= 1);

UPDATE inventory_items SET base_unit_code = unit WHERE base_unit_code IS NULL;

ALTER TABLE inventory_items
    ALTER COLUMN base_unit_code SET NOT NULL,
    ALTER COLUMN base_unit_code SET DEFAULT 'Each';

CREATE TABLE inventory_item_unit_conversions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    unit_code TEXT NOT NULL CHECK (length(trim(unit_code)) BETWEEN 1 AND 40),
    dimension TEXT NOT NULL CHECK (dimension IN ('Count', 'Mass', 'Volume')),
    base_units_per_unit NUMERIC(18, 8) NOT NULL
        CHECK (base_units_per_unit BETWEEN 0.00000001 AND 1000000000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE CASCADE,
    UNIQUE (tenant_id, inventory_item_id, unit_code)
);

CREATE TABLE inventory_balances (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    location_id UUID NOT NULL,
    quantity NUMERIC(18, 4) NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, inventory_item_id, location_id)
);

INSERT INTO inventory_balances (tenant_id, inventory_item_id, location_id, quantity)
SELECT item.tenant_id, item.id, location.id, item.current_quantity
FROM inventory_items item
JOIN inventory_locations location
  ON location.tenant_id = item.tenant_id
 AND location.venue_id = item.venue_id
 AND location.is_default
ON CONFLICT (tenant_id, inventory_item_id, location_id) DO NOTHING;

CREATE TABLE inventory_lots (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    location_id UUID NOT NULL,
    lot_code TEXT NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at DATE,
    received_quantity NUMERIC(18, 4) NOT NULL CHECK (received_quantity > 0),
    remaining_quantity NUMERIC(18, 4) NOT NULL CHECK (remaining_quantity >= 0),
    unit_cost NUMERIC(18, 4) NOT NULL CHECK (unit_cost >= 0),
    landed_cost NUMERIC(18, 4) NOT NULL DEFAULT 0 CHECK (landed_cost >= 0),
    supplier_id UUID REFERENCES suppliers(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, inventory_item_id, location_id, lot_code)
);

CREATE INDEX inventory_lots_fefo_idx
    ON inventory_lots (tenant_id, location_id, inventory_item_id, expires_at, received_at)
    WHERE remaining_quantity > 0;

CREATE TABLE inventory_cost_layers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    location_id UUID NOT NULL,
    lot_id UUID,
    source_type TEXT NOT NULL,
    source_id UUID,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    original_quantity NUMERIC(18, 4) NOT NULL CHECK (original_quantity > 0),
    remaining_quantity NUMERIC(18, 4) NOT NULL CHECK (remaining_quantity >= 0),
    unit_cost NUMERIC(18, 4) NOT NULL CHECK (unit_cost >= 0),
    landed_cost NUMERIC(18, 4) NOT NULL DEFAULT 0 CHECK (landed_cost >= 0),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (lot_id) REFERENCES inventory_lots(id) ON DELETE RESTRICT
);

CREATE INDEX inventory_cost_layers_open_idx
    ON inventory_cost_layers (tenant_id, location_id, inventory_item_id, received_at, id)
    WHERE remaining_quantity > 0;

INSERT INTO inventory_cost_layers (
    tenant_id, inventory_item_id, location_id, source_type, received_at,
    original_quantity, remaining_quantity, unit_cost
)
SELECT item.tenant_id, item.id, location.id,
       CASE WHEN item.unit_cost IS NULL THEN 'opening_unknown' ELSE 'opening_balance' END,
       NOW(),
       item.current_quantity, item.current_quantity, COALESCE(item.unit_cost, 0)
FROM inventory_items item
JOIN inventory_locations location
  ON location.tenant_id = item.tenant_id
 AND location.venue_id = item.venue_id
 AND location.is_default
WHERE item.current_quantity > 0;

ALTER TABLE stock_movements
    ADD COLUMN location_id UUID,
    ADD COLUMN lot_id UUID,
    ADD COLUMN unit_cost NUMERIC(18, 4),
    ADD COLUMN value_delta NUMERIC(18, 4),
    ADD COLUMN source_document_type TEXT,
    ADD COLUMN source_document_id UUID;

ALTER TABLE stock_movements
    ADD CONSTRAINT stock_movements_location_fk
        FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT stock_movements_lot_fk
        FOREIGN KEY (lot_id)
        REFERENCES inventory_lots(id) ON DELETE RESTRICT;

CREATE TABLE prep_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    output_unit_code TEXT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (venue_id, name)
);

CREATE UNIQUE INDEX menu_items_tenant_id_unique ON menu_items (tenant_id, id);

CREATE TABLE recipe_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    menu_item_id UUID,
    prep_item_id UUID,
    version_number INTEGER NOT NULL CHECK (version_number > 0),
    effective_from TIMESTAMPTZ NOT NULL,
    effective_to TIMESTAMPTZ,
    yield_quantity NUMERIC(18, 6) NOT NULL CHECK (yield_quantity > 0),
    portion_quantity NUMERIC(18, 6) NOT NULL DEFAULT 1 CHECK (portion_quantity > 0),
    allergens TEXT[] NOT NULL DEFAULT '{}',
    is_published BOOLEAN NOT NULL DEFAULT FALSE,
    created_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK ((menu_item_id IS NOT NULL) <> (prep_item_id IS NOT NULL)),
    CHECK (effective_to IS NULL OR effective_to > effective_from),
    FOREIGN KEY (tenant_id, menu_item_id)
        REFERENCES menu_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, prep_item_id)
        REFERENCES prep_items(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, menu_item_id, version_number),
    UNIQUE (tenant_id, prep_item_id, version_number)
);

CREATE INDEX recipe_versions_effective_menu_idx
    ON recipe_versions (tenant_id, menu_item_id, effective_from DESC)
    WHERE menu_item_id IS NOT NULL AND is_published;

CREATE INDEX recipe_versions_effective_prep_idx
    ON recipe_versions (tenant_id, prep_item_id, effective_from DESC)
    WHERE prep_item_id IS NOT NULL AND is_published;

CREATE TABLE recipe_ingredients (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    recipe_version_id UUID NOT NULL REFERENCES recipe_versions(id) ON DELETE CASCADE,
    inventory_item_id UUID,
    prep_item_id UUID,
    quantity NUMERIC(18, 6) NOT NULL CHECK (quantity > 0),
    unit_code TEXT NOT NULL,
    yield_factor NUMERIC(10, 6) NOT NULL DEFAULT 1 CHECK (yield_factor > 0 AND yield_factor <= 1),
    trim_factor NUMERIC(10, 6) NOT NULL DEFAULT 1 CHECK (trim_factor > 0 AND trim_factor <= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK ((inventory_item_id IS NOT NULL) <> (prep_item_id IS NOT NULL)),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, prep_item_id)
        REFERENCES prep_items(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX recipe_ingredients_version_idx ON recipe_ingredients (tenant_id, recipe_version_id);

INSERT INTO recipe_versions (
    tenant_id, menu_item_id, version_number, effective_from, yield_quantity,
    portion_quantity, is_published, created_at
)
SELECT DISTINCT menu_item.tenant_id, menu_item.id, 1, menu_item.created_at, 1, 1, TRUE, NOW()
FROM menu_items menu_item
JOIN menu_item_ingredients ingredient ON ingredient.menu_item_id = menu_item.id
ON CONFLICT DO NOTHING;

INSERT INTO recipe_ingredients (
    tenant_id, recipe_version_id, inventory_item_id, quantity, unit_code
)
SELECT ingredient.tenant_id, version.id, ingredient.inventory_item_id,
       ingredient.quantity_required, inventory_item.base_unit_code
FROM menu_item_ingredients ingredient
JOIN recipe_versions version
  ON version.tenant_id = ingredient.tenant_id
 AND version.menu_item_id = ingredient.menu_item_id
 AND version.version_number = 1
JOIN inventory_items inventory_item
  ON inventory_item.tenant_id = ingredient.tenant_id
 AND inventory_item.id = ingredient.inventory_item_id;

CREATE TABLE inventory_item_unit_conversion_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    unit_code TEXT NOT NULL,
    dimension TEXT NOT NULL CHECK (dimension IN ('Count', 'Mass', 'Volume')),
    base_units_per_unit NUMERIC(18, 8) NOT NULL
        CHECK (base_units_per_unit BETWEEN 0.00000001 AND 1000000000),
    effective_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX inventory_item_unit_conversion_history_idx
    ON inventory_item_unit_conversion_history (tenant_id, inventory_item_id, unit_code, effective_at DESC);

CREATE TABLE recipe_cost_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    recipe_version_id UUID NOT NULL REFERENCES recipe_versions(id) ON DELETE RESTRICT,
    cost_per_portion NUMERIC(18, 4) NOT NULL CHECK (cost_per_portion >= 0),
    input_fingerprint TEXT NOT NULL,
    effective_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, recipe_version_id, input_fingerprint)
);

CREATE INDEX recipe_cost_history_asof_idx
    ON recipe_cost_history (tenant_id, recipe_version_id, effective_at DESC);

CREATE TABLE inventory_cost_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    location_id UUID NOT NULL,
    stock_movement_id UUID REFERENCES stock_movements(id) ON DELETE RESTRICT,
    source_type TEXT NOT NULL,
    source_id UUID,
    quantity_delta NUMERIC(18, 4) NOT NULL,
    value_delta NUMERIC(18, 4) NOT NULL,
    unit_cost NUMERIC(18, 4) NOT NULL CHECK (unit_cost >= 0),
    journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX inventory_cost_transactions_item_time_idx
    ON inventory_cost_transactions (tenant_id, inventory_item_id, created_at);

CREATE TABLE inventory_transfers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    source_location_id UUID NOT NULL,
    destination_location_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'Requested'
        CHECK (status IN ('Requested', 'Dispatched', 'InTransit', 'Received', 'Cancelled')),
    requested_by_user_id UUID,
    dispatched_by_user_id UUID,
    received_by_user_id UUID,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    dispatched_at TIMESTAMPTZ,
    received_at TIMESTAMPTZ,
    notes TEXT,
    source_journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    destination_journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    CHECK (source_location_id <> destination_location_id),
    FOREIGN KEY (tenant_id, source_location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, destination_location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE inventory_transfer_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    transfer_id UUID NOT NULL REFERENCES inventory_transfers(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    lot_id UUID REFERENCES inventory_lots(id) ON DELETE RESTRICT,
    requested_quantity NUMERIC(18, 4) NOT NULL CHECK (requested_quantity > 0),
    dispatched_quantity NUMERIC(18, 4) CHECK (dispatched_quantity >= 0),
    received_quantity NUMERIC(18, 4) CHECK (received_quantity >= 0),
    unit_cost NUMERIC(18, 4) CHECK (unit_cost >= 0),
    variance_reason TEXT,
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE inventory_waste_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE RESTRICT,
    location_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'Draft'
        CHECK (status IN ('Draft', 'PendingApproval', 'Approved', 'Rejected', 'Posted')),
    reason_code TEXT NOT NULL,
    notes TEXT,
    photo_url TEXT,
    created_by_user_id UUID,
    approved_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    approved_at TIMESTAMPTZ,
    journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, location_id)
        REFERENCES inventory_locations(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE inventory_waste_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    waste_document_id UUID NOT NULL REFERENCES inventory_waste_documents(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    lot_id UUID REFERENCES inventory_lots(id) ON DELETE RESTRICT,
    quantity NUMERIC(18, 4) NOT NULL CHECK (quantity > 0),
    unit_cost NUMERIC(18, 4) CHECK (unit_cost >= 0),
    FOREIGN KEY (tenant_id, inventory_item_id)
        REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);

ALTER TABLE inventory_counts
    DROP CONSTRAINT IF EXISTS inventory_counts_status_check,
    ADD COLUMN blind_count BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN scheduled_for TIMESTAMPTZ,
    ADD COLUMN approved_by_user_id UUID,
    ADD COLUMN approved_at TIMESTAMPTZ,
    ADD COLUMN journal_entry_id UUID REFERENCES journal_entries(id) ON DELETE RESTRICT,
    ADD CONSTRAINT inventory_counts_status_check
        CHECK (status IN ('Draft', 'Counting', 'PendingApproval', 'Approved', 'Rejected', 'Completed'));

ALTER TABLE inventory_count_lines
    ADD COLUMN counted_by_user_id UUID,
    ADD COLUMN counted_at TIMESTAMPTZ,
    ADD COLUMN variance_quantity NUMERIC(18, 4),
    ADD COLUMN variance_value NUMERIC(18, 4);

CREATE TABLE inventory_interentity_account_mappings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    source_entity_code TEXT NOT NULL,
    destination_entity_code TEXT NOT NULL,
    due_from_account_id UUID NOT NULL REFERENCES chart_of_accounts(id) ON DELETE RESTRICT,
    due_to_account_id UUID NOT NULL REFERENCES chart_of_accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (source_entity_code <> destination_entity_code),
    UNIQUE (tenant_id, source_entity_code, destination_entity_code)
);

CREATE TABLE inventory_entity_mappings (
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
    entity_code TEXT NOT NULL,
    PRIMARY KEY (tenant_id, venue_id)
);

CREATE OR REPLACE FUNCTION prevent_inventory_cost_transaction_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Inventory cost transactions are append-only.';
END;
$$;

CREATE TRIGGER inventory_cost_transactions_immutable
    BEFORE UPDATE OR DELETE ON inventory_cost_transactions
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_cost_transaction_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'inventory_cost_settings',
        'inventory_locations',
        'inventory_item_unit_conversions',
        'inventory_balances',
        'inventory_lots',
        'inventory_cost_layers',
        'prep_items',
        'recipe_versions',
        'recipe_ingredients',
        'inventory_item_unit_conversion_history',
        'recipe_cost_history',
        'inventory_cost_transactions',
        'inventory_transfers',
        'inventory_transfer_lines',
        'inventory_waste_documents',
        'inventory_waste_lines',
        'inventory_interentity_account_mappings',
        'inventory_entity_mappings'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %I TO app_user', table_name);
    END LOOP;
END;
$$;

ALTER TABLE inventory_counts ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory_counts FORCE ROW LEVEL SECURITY;
ALTER TABLE inventory_count_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory_count_lines FORCE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE ON inventory_counts TO app_user;
GRANT SELECT, INSERT, UPDATE ON inventory_count_lines TO app_user;
GRANT SELECT, INSERT ON inventory_cost_transactions TO app_user;
GRANT SELECT, INSERT, UPDATE ON inventory_balances TO app_user;

CREATE OR REPLACE FUNCTION prevent_inventory_cost_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Inventory unit conversion and recipe cost history are append-only.';
END;
$$;

CREATE TRIGGER inventory_item_unit_conversion_history_immutable
    BEFORE UPDATE OR DELETE ON inventory_item_unit_conversion_history
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_cost_history_mutation();

CREATE TRIGGER recipe_cost_history_immutable
    BEFORE UPDATE OR DELETE ON recipe_cost_history
    FOR EACH ROW EXECUTE FUNCTION prevent_inventory_cost_history_mutation();
