DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM accounting_backfill_batches) OR
       EXISTS (SELECT 1 FROM chart_of_accounts WHERE cash_flow_classification IS NOT NULL) THEN
        RAISE EXCEPTION 'Cannot remove statement metadata while classifications or backfill history exists.';
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS accounting_backfill_items_immutable ON accounting_backfill_items;
DROP TRIGGER IF EXISTS accounting_backfill_events_immutable ON accounting_backfill_events;
DROP FUNCTION IF EXISTS prevent_accounting_backfill_history_mutation();
DROP TABLE IF EXISTS accounting_backfill_events;
DROP TABLE IF EXISTS accounting_backfill_items;
DROP TABLE IF EXISTS accounting_backfill_batches;
ALTER TABLE chart_of_accounts
    DROP CONSTRAINT IF EXISTS chart_of_accounts_cash_flow_classification_check;
ALTER TABLE chart_of_accounts
    DROP COLUMN IF EXISTS cash_flow_classification;
