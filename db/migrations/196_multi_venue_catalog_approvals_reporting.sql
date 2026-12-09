-- Version 196: shared catalogs, location controls, scoped approvals, consolidations and KPI definitions.

ALTER TABLE user_account_job_roles DROP CONSTRAINT IF EXISTS user_account_job_roles_role_key_check;
ALTER TABLE user_account_job_roles
    ADD CONSTRAINT user_account_job_roles_role_key_check
    CHECK (job_role IN (
        'GeneralStaff', 'FrontDesk', 'Housekeeping', 'Finance', 'Auditor', 'PayrollHr',
        'RestaurantOperations', 'KitchenManager', 'KitchenStaff', 'InventoryPurchasing',
        'Server', 'Host', 'Bartender', 'Cashier',
        'TourismReservationsAgent', 'TourismSalesManager', 'TourismProductDesigner',
        'TourismProcurementOfficer', 'TourismOperationsCoordinator', 'TourismGuideDriver',
        'TourismCustomerService', 'TourismFleetManager', 'TourismExternalPartner',
        'FleetManager', 'VenueTransportCoordinator', 'FleetDriver'
    ) OR job_role ~ '^custom:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

CREATE TABLE IF NOT EXISTS group_catalog_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    sku TEXT,
    name TEXT NOT NULL,
    item_type TEXT NOT NULL CHECK (item_type IN ('Inventory','Recipe','Menu','Supplier','PriceList')),
    default_payload JSONB NOT NULL DEFAULT '{}'::JSONB,
    published_revision INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id)
);
CREATE UNIQUE INDEX IF NOT EXISTS group_catalog_items_tenant_type_sku_uq
    ON group_catalog_items (tenant_id, item_type, lower(sku))
    WHERE sku IS NOT NULL;

CREATE TABLE IF NOT EXISTS venue_catalog_overrides (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    catalog_item_id UUID NOT NULL,
    venue_id UUID NOT NULL,
    override_payload JSONB NOT NULL DEFAULT '{}'::JSONB,
    source_revision INTEGER NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, catalog_item_id, venue_id),
    FOREIGN KEY (tenant_id, catalog_item_id) REFERENCES group_catalog_items(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS catalog_publication_conflicts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    catalog_item_id UUID NOT NULL,
    venue_id UUID NOT NULL,
    revision INTEGER NOT NULL,
    conflict_fields TEXT[] NOT NULL,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, catalog_item_id) REFERENCES group_catalog_items(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS venue_stock_controls (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    inventory_item_id UUID NOT NULL,
    venue_id UUID NOT NULL,
    location_id UUID,
    par_level NUMERIC(18,4),
    reorder_point NUMERIC(18,4) NOT NULL DEFAULT 0,
    lead_time_days INTEGER NOT NULL DEFAULT 0,
    preferred_supplier_id UUID,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, inventory_item_id, venue_id, location_id),
    FOREIGN KEY (tenant_id, inventory_item_id) REFERENCES inventory_items(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, location_id) REFERENCES inventory_locations(tenant_id, id) ON DELETE CASCADE
);

ALTER TABLE procurement_approval_rules
    ADD COLUMN IF NOT EXISTS legal_entity_id UUID,
    ADD COLUMN IF NOT EXISTS escalation_role TEXT,
    ADD COLUMN IF NOT EXISTS escalation_venue_id UUID;

ALTER TABLE procurement_approval_requests
    ADD COLUMN IF NOT EXISTS legal_entity_id UUID,
    ADD COLUMN IF NOT EXISTS venue_id UUID,
    ADD COLUMN IF NOT EXISTS escalated_to_group BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS decision_due_at TIMESTAMPTZ;

CREATE TABLE IF NOT EXISTS interentity_eliminations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    source_entity_id UUID,
    target_entity_id UUID,
    venue_id UUID,
    elimination_type TEXT NOT NULL CHECK (elimination_type IN (
        'IntercompanyBalance','Transfer','Recharge','RevenueCost','Other'
    )),
    source_document_type TEXT NOT NULL,
    source_document_id UUID NOT NULL,
    amount NUMERIC(18,4) NOT NULL,
    currency_code CHAR(3) NOT NULL REFERENCES iso_currencies(code),
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    journal_entry_id UUID,
    reversal_of_id UUID,
    status TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Posted','Reversed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id)
);

CREATE TABLE IF NOT EXISTS report_export_audit (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    actor_user_id UUID,
    report_type TEXT NOT NULL,
    export_format TEXT,
    venue_id UUID,
    legal_entity_id UUID,
    scope_json JSONB NOT NULL DEFAULT '{}'::JSONB,
    accessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS kpi_definitions (
    kpi_key TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    formula TEXT NOT NULL,
    unit TEXT NOT NULL,
    definition TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO kpi_definitions (kpi_key, name, formula, unit, definition) VALUES
    ('revenue_per_available_room', 'Revenue per Available Room', 'room revenue / available room-nights', 'currency',
     'Room revenue divided by the number of available room-nights in the period.'),
    ('revenue_per_seat', 'Revenue per Seat', 'completed order revenue / available seats', 'currency',
     'Completed, non-refunded order revenue divided by available seats for the venue.'),
    ('food_cost_percent', 'Food Cost Percent', 'food cost / food revenue * 100', 'percent',
     'Formula cost or inventory COGS for food divided by food revenue, multiplied by 100.'),
    ('labor_cost_percent', 'Labor Cost Percent', 'labor cost / revenue * 100', 'percent',
     'Gross payroll cost for venue staff divided by realized venue revenue, multiplied by 100.'),
    ('average_check', 'Average Check', 'realized revenue / completed order count', 'currency',
     'Realized revenue from completed, non-refunded orders divided by completed order count.'),
    ('occupancy_percent', 'Occupancy Percent', 'occupied room-nights / available room-nights * 100', 'percent',
     'Occupied room-nights divided by available room-nights, multiplied by 100.'),
    ('waste_percent', 'Wastage Percent', 'waste write-off value / COGS base * 100', 'percent',
     'Waste write-off value divided by the applicable COGS base, multiplied by 100.'),
    ('supplier_price_variance', 'Supplier Price Variance', 'actual purchase price - expected purchase price', 'currency',
     'Actual supplier invoice or receipt price less the expected purchase price for the quantity received.')
ON CONFLICT (kpi_key) DO UPDATE SET
    name = EXCLUDED.name,
    formula = EXCLUDED.formula,
    unit = EXCLUDED.unit,
    definition = EXCLUDED.definition,
    updated_at = NOW();

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'group_catalog_items','venue_catalog_overrides','catalog_publication_conflicts',
        'venue_stock_controls','interentity_eliminations','report_export_audit'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_select ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_insert ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_update ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_multi_venue ON %I', table_name);
        EXECUTE format('CREATE TRIGGER trg_audit_multi_venue AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()', table_name);
    END LOOP;
END $$;
