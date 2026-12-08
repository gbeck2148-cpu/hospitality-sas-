DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM control_account_reconciliations) THEN
        RAISE EXCEPTION 'Cannot remove control-account reconciliation tables while reconciliation data exists.';
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS control_account_reconciliation_events_immutable
    ON control_account_reconciliation_events;
DROP TRIGGER IF EXISTS control_account_reconciliation_lines_immutable
    ON control_account_reconciliation_lines;
DROP FUNCTION IF EXISTS prevent_control_reconciliation_history_mutation();
DROP TABLE IF EXISTS control_account_reconciliation_events;
DROP TABLE IF EXISTS control_account_reconciliation_lines;
DROP TABLE IF EXISTS control_account_reconciliations;
