ALTER TABLE ledger_health_runs
    DROP CONSTRAINT IF EXISTS ledger_health_runs_status_check;
ALTER TABLE ledger_health_runs
    ADD CONSTRAINT ledger_health_runs_status_check
    CHECK (status IN ('Running', 'Healthy', 'Findings', 'Failed')) NOT VALID;
ALTER TABLE ledger_health_runs
    VALIDATE CONSTRAINT ledger_health_runs_status_check;

ALTER TABLE ledger_health_runs
    ADD COLUMN IF NOT EXISTS failure_reason TEXT;

ALTER TABLE ledger_health_findings
    DROP CONSTRAINT IF EXISTS ledger_health_findings_category_check;
ALTER TABLE ledger_health_findings
    ADD CONSTRAINT ledger_health_findings_category_check
    CHECK (category IN (
        'UnbalancedJournal',
        'MissingSourceLink',
        'PendingPosting',
        'ControlVariance',
        'OrphanSource',
        'UnverifiableSource',
        'MissingPosting'
    )) NOT VALID;
ALTER TABLE ledger_health_findings
    VALIDATE CONSTRAINT ledger_health_findings_category_check;

CREATE OR REPLACE FUNCTION guard_ledger_health_run_lifecycle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'Running' OR NEW.finding_count <> 0 OR NEW.failure_reason IS NOT NULL THEN
            RAISE EXCEPTION 'Ledger-health runs must be inserted in the running state.';
        END IF;
        RETURN NEW;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Ledger-health run history is append-only.';
    END IF;

    IF OLD.status <> 'Running'
       OR NEW.status NOT IN ('Healthy', 'Findings', 'Failed')
       OR ROW(NEW.id, NEW.tenant_id, NEW.run_at, NEW.created_by_user_id)
          IS DISTINCT FROM
          ROW(OLD.id, OLD.tenant_id, OLD.run_at, OLD.created_by_user_id) THEN
        RAISE EXCEPTION 'Only a running ledger-health run may transition to a final status.';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS ledger_health_runs_immutable ON ledger_health_runs;
CREATE TRIGGER ledger_health_runs_immutable
    BEFORE INSERT OR UPDATE OR DELETE ON ledger_health_runs
    FOR EACH ROW EXECUTE FUNCTION guard_ledger_health_run_lifecycle();

REVOKE UPDATE, DELETE ON ledger_health_runs FROM app_user;
GRANT UPDATE (status, finding_count, failure_reason) ON ledger_health_runs TO app_user;
