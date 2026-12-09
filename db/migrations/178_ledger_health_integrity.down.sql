DROP TRIGGER IF EXISTS ledger_health_runs_immutable ON ledger_health_runs;
DROP FUNCTION IF EXISTS guard_ledger_health_run_lifecycle();

ALTER TABLE ledger_health_findings
    DROP CONSTRAINT IF EXISTS ledger_health_findings_category_check;
ALTER TABLE ledger_health_findings
    ADD CONSTRAINT ledger_health_findings_category_check
    CHECK (category IN ('UnbalancedJournal', 'MissingSourceLink', 'PendingPosting', 'ControlVariance'));

ALTER TABLE ledger_health_runs
    DROP CONSTRAINT IF EXISTS ledger_health_runs_status_check;
ALTER TABLE ledger_health_runs
    ADD CONSTRAINT ledger_health_runs_status_check
    CHECK (status IN ('Healthy', 'Findings'));
ALTER TABLE ledger_health_runs
    DROP COLUMN IF EXISTS failure_reason;

CREATE OR REPLACE FUNCTION prevent_ledger_health_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Ledger-health and period event history is append-only.';
END;
$$;

CREATE TRIGGER ledger_health_runs_immutable
    BEFORE UPDATE OR DELETE ON ledger_health_runs
    FOR EACH ROW EXECUTE FUNCTION prevent_ledger_health_history_mutation();

REVOKE UPDATE, DELETE ON ledger_health_runs FROM app_user;
