DROP TABLE IF EXISTS inventory_interentity_account_mappings CASCADE;
DROP TABLE IF EXISTS inventory_entity_mappings CASCADE;
DROP TABLE IF EXISTS inventory_waste_lines CASCADE;
DROP TABLE IF EXISTS inventory_waste_documents CASCADE;
DROP TABLE IF EXISTS inventory_transfer_lines CASCADE;
DROP TABLE IF EXISTS inventory_transfers CASCADE;
DROP TABLE IF EXISTS inventory_cost_transactions CASCADE;
DROP TABLE IF EXISTS recipe_cost_history CASCADE;
DROP TABLE IF EXISTS inventory_item_unit_conversion_history CASCADE;
DROP TABLE IF EXISTS recipe_ingredients CASCADE;
DROP TABLE IF EXISTS recipe_versions CASCADE;
DROP TABLE IF EXISTS prep_items CASCADE;
DROP TABLE IF EXISTS inventory_cost_layers CASCADE;
DROP TABLE IF EXISTS inventory_lots CASCADE;
DROP TABLE IF EXISTS inventory_balances CASCADE;
DROP TABLE IF EXISTS inventory_item_unit_conversions CASCADE;
DROP TABLE IF EXISTS inventory_locations CASCADE;
DROP TABLE IF EXISTS inventory_cost_settings CASCADE;

ALTER TABLE inventory_counts
    DROP COLUMN IF EXISTS blind_count,
    DROP COLUMN IF EXISTS scheduled_for,
    DROP COLUMN IF EXISTS approved_by_user_id,
    DROP COLUMN IF EXISTS approved_at,
    DROP COLUMN IF EXISTS journal_entry_id;
ALTER TABLE inventory_count_lines
    DROP COLUMN IF EXISTS counted_by_user_id,
    DROP COLUMN IF EXISTS counted_at,
    DROP COLUMN IF EXISTS variance_quantity,
    DROP COLUMN IF EXISTS variance_value;

ALTER TABLE inventory_items
    DROP COLUMN IF EXISTS base_unit_code,
    DROP COLUMN IF EXISTS yield_factor,
    DROP COLUMN IF EXISTS trim_factor;
ALTER TABLE stock_movements
    DROP COLUMN IF EXISTS location_id,
    DROP COLUMN IF EXISTS lot_id,
    DROP COLUMN IF EXISTS unit_cost,
    DROP COLUMN IF EXISTS value_delta,
    DROP COLUMN IF EXISTS source_document_type,
    DROP COLUMN IF EXISTS source_document_id;
ALTER TABLE procurement_requisition_lines
    DROP COLUMN IF EXISTS preferred_supplier_id;
