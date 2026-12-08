DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM inventory_standard_cost_history
        WHERE change_type = 'Change'
    ) THEN
        RAISE EXCEPTION 'Cannot remove inventory standard-cost history after standard-cost changes have been recorded.';
    END IF;
END;
$$;

DROP TABLE IF EXISTS inventory_standard_cost_history;
DROP TABLE IF EXISTS inventory_valuation_opening_balances;
DROP INDEX IF EXISTS inventory_items_tenant_id_id_key;
DROP FUNCTION IF EXISTS prevent_inventory_valuation_history_mutation();
