DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM accounting_periods WHERE status = 'SoftClosed') THEN
        RAISE EXCEPTION 'Cannot remove soft-close support while soft-closed periods exist.';
    END IF;
    IF EXISTS (SELECT 1 FROM accounting_period_events) OR
       EXISTS (SELECT 1 FROM ledger_health_runs) THEN
        RAISE EXCEPTION 'Cannot remove period-control history while audit or health data exists.';
    END IF;
END;
$$;

REVOKE SELECT (id) ON tenants FROM app_worker;
DROP TRIGGER IF EXISTS journal_entries_open_period_guard ON journal_entries;
DROP FUNCTION IF EXISTS enforce_open_period_for_posted_journal();
DROP TRIGGER IF EXISTS ledger_health_findings_immutable ON ledger_health_findings;
DROP TRIGGER IF EXISTS ledger_health_runs_immutable ON ledger_health_runs;
DROP TRIGGER IF EXISTS accounting_period_events_immutable ON accounting_period_events;
DROP FUNCTION IF EXISTS prevent_ledger_health_history_mutation();
DROP TABLE IF EXISTS ledger_health_findings;
DROP TABLE IF EXISTS ledger_health_runs;
DROP TABLE IF EXISTS accounting_period_events;
ALTER TABLE accounting_periods
    DROP CONSTRAINT IF EXISTS accounting_periods_status_check;
ALTER TABLE accounting_periods
    ADD CONSTRAINT accounting_periods_status_check
    CHECK (status IN ('Open', 'Closed', 'Locked')) NOT VALID;
ALTER TABLE accounting_periods
    VALIDATE CONSTRAINT accounting_periods_status_check;
DROP INDEX IF EXISTS accounting_periods_tenant_id_uq;
