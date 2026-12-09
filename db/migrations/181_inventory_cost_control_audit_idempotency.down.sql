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
        END IF;
    END LOOP;
END;
$$;

DROP TRIGGER IF EXISTS inventory_action_idempotency_immutable ON inventory_action_idempotency;
DROP TABLE IF EXISTS inventory_action_idempotency;
DROP FUNCTION IF EXISTS prevent_inventory_action_idempotency_mutation();
