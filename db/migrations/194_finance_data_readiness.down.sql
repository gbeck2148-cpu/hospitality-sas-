DROP TRIGGER IF EXISTS bank_reconciliations_signoff_guard ON bank_reconciliations;
DROP FUNCTION IF EXISTS enforce_bank_reconciliation_signoff();

DROP TABLE IF EXISTS bank_reconciliation_signoffs;

DROP TRIGGER IF EXISTS finance_data_readiness_assessments_immutable
    ON finance_data_readiness_assessments;
DROP TRIGGER IF EXISTS finance_data_readiness_evidence_immutable
    ON finance_data_readiness_evidence;
DROP TRIGGER IF EXISTS finance_data_readiness_overrides_immutable
    ON finance_data_readiness_overrides;

DROP TABLE IF EXISTS finance_data_readiness_overrides;
DROP TABLE IF EXISTS finance_data_readiness_evidence;
DROP TABLE IF EXISTS finance_data_readiness_assessments;

ALTER TABLE bank_reconciliations
    DROP CONSTRAINT IF EXISTS bank_reconciliations_signoff_user_fk,
    DROP CONSTRAINT IF EXISTS bank_reconciliations_signoff_pair_check,
    DROP CONSTRAINT IF EXISTS bank_reconciliations_signoff_note_length_check,
    DROP COLUMN IF EXISTS signed_off_by_user_id,
    DROP COLUMN IF EXISTS signed_off_at,
    DROP COLUMN IF EXISTS signoff_note;

DROP INDEX IF EXISTS bank_reconciliations_tenant_id_uq;
DROP FUNCTION IF EXISTS prevent_finance_readiness_history_mutation();

DROP INDEX IF EXISTS ledger_health_runs_period_scope_idx;
ALTER TABLE ledger_health_runs
    DROP CONSTRAINT IF EXISTS ledger_health_runs_period_fk,
    DROP CONSTRAINT IF EXISTS ledger_health_runs_venue_fk,
    DROP COLUMN IF EXISTS period_id,
    DROP COLUMN IF EXISTS venue_id;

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
