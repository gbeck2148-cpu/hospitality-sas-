CREATE TABLE IF NOT EXISTS finance_data_readiness_assessments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    period_id UUID NOT NULL,
    venue_id UUID,
    status TEXT NOT NULL CHECK (status IN ('Trusted', 'Provisional')),
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    evaluated_by_user_id UUID NOT NULL,
    evidence_fingerprint TEXT NOT NULL,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, period_id)
        REFERENCES accounting_periods(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, evaluated_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS finance_data_readiness_evidence (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    assessment_id UUID NOT NULL,
    check_key TEXT NOT NULL,
    result TEXT NOT NULL CHECK (result IN ('Pass', 'Fail', 'Warning')),
    reason TEXT NOT NULL,
    evidence_json JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, assessment_id, check_key),
    FOREIGN KEY (tenant_id, assessment_id)
        REFERENCES finance_data_readiness_assessments(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS finance_data_readiness_overrides (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    assessment_id UUID NOT NULL,
    action_type TEXT NOT NULL,
    source_document_type TEXT NOT NULL,
    source_document_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 1000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, assessment_id)
        REFERENCES finance_data_readiness_assessments(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE UNIQUE INDEX IF NOT EXISTS finance_data_readiness_latest_scope_idx
    ON finance_data_readiness_assessments (
        tenant_id, period_id, COALESCE(venue_id, '00000000-0000-0000-0000-000000000000'::UUID),
        evaluated_at DESC
    );
CREATE INDEX IF NOT EXISTS finance_data_readiness_evidence_assessment_idx
    ON finance_data_readiness_evidence (tenant_id, assessment_id, check_key);
CREATE INDEX IF NOT EXISTS finance_data_readiness_override_source_idx
    ON finance_data_readiness_overrides (tenant_id, source_document_type, source_document_id);

ALTER TABLE ledger_health_runs
    ADD COLUMN IF NOT EXISTS period_id UUID,
    ADD COLUMN IF NOT EXISTS venue_id UUID;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'ledger_health_runs'::regclass
          AND conname = 'ledger_health_runs_period_fk'
    ) THEN
        ALTER TABLE ledger_health_runs
            ADD CONSTRAINT ledger_health_runs_period_fk
            FOREIGN KEY (tenant_id, period_id)
            REFERENCES accounting_periods(tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'ledger_health_runs'::regclass
          AND conname = 'ledger_health_runs_venue_fk'
    ) THEN
        ALTER TABLE ledger_health_runs
            ADD CONSTRAINT ledger_health_runs_venue_fk
            FOREIGN KEY (tenant_id, venue_id)
            REFERENCES venues(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;
CREATE INDEX IF NOT EXISTS ledger_health_runs_period_scope_idx
    ON ledger_health_runs (tenant_id, period_id, venue_id, run_at DESC)
    WHERE period_id IS NOT NULL;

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
       OR ROW(NEW.id, NEW.tenant_id, NEW.run_at, NEW.created_by_user_id, NEW.period_id, NEW.venue_id)
          IS DISTINCT FROM
          ROW(OLD.id, OLD.tenant_id, OLD.run_at, OLD.created_by_user_id, OLD.period_id, OLD.venue_id) THEN
        RAISE EXCEPTION 'Only a running ledger-health run may transition to a final status.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS bank_reconciliations_tenant_id_uq
    ON bank_reconciliations (tenant_id, id);

ALTER TABLE bank_reconciliations
    ADD COLUMN IF NOT EXISTS signed_off_by_user_id UUID,
    ADD COLUMN IF NOT EXISTS signed_off_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS signoff_note TEXT;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'bank_reconciliations'::regclass
          AND conname = 'bank_reconciliations_signoff_pair_check'
    ) THEN
        ALTER TABLE bank_reconciliations
            ADD CONSTRAINT bank_reconciliations_signoff_pair_check
            CHECK ((signed_off_by_user_id IS NULL) = (signed_off_at IS NULL));
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'bank_reconciliations'::regclass
          AND conname = 'bank_reconciliations_signoff_note_length_check'
    ) THEN
        ALTER TABLE bank_reconciliations
            ADD CONSTRAINT bank_reconciliations_signoff_note_length_check
            CHECK (signoff_note IS NULL OR length(signoff_note) <= 500);
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'bank_reconciliations'::regclass
          AND conname = 'bank_reconciliations_signoff_user_fk'
    ) THEN
        ALTER TABLE bank_reconciliations
            ADD CONSTRAINT bank_reconciliations_signoff_user_fk
            FOREIGN KEY (tenant_id, signed_off_by_user_id)
            REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS bank_reconciliation_signoffs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    bank_reconciliation_id UUID NOT NULL,
    signed_off_by_user_id UUID NOT NULL,
    note TEXT,
    signed_off_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, bank_reconciliation_id),
    FOREIGN KEY (tenant_id, bank_reconciliation_id)
        REFERENCES bank_reconciliations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, signed_off_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (note IS NULL OR length(note) <= 500)
);

CREATE OR REPLACE FUNCTION prevent_finance_readiness_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Finance readiness assessments, evidence, overrides, and sign-offs are append-only.';
END;
$$;

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'finance_data_readiness_assessments',
        'finance_data_readiness_evidence',
        'finance_data_readiness_overrides',
        'bank_reconciliation_signoffs'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I',
            table_name || '_immutable', table_name);
        EXECUTE format(
            'CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION prevent_finance_readiness_history_mutation()',
            table_name || '_immutable', table_name);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_select ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_insert ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_update ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())',
            table_name);
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION enforce_bank_reconciliation_signoff()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.signed_off_at IS NOT NULL AND (
        NEW.signed_off_at IS DISTINCT FROM OLD.signed_off_at
        OR NEW.signed_off_by_user_id IS DISTINCT FROM OLD.signed_off_by_user_id
        OR NEW.signoff_note IS DISTINCT FROM OLD.signoff_note
    ) THEN
        RAISE EXCEPTION 'Bank reconciliation sign-off is immutable.';
    END IF;
    IF NEW.signed_off_at IS NOT NULL AND (
        NEW.status <> 'Completed'
        OR NEW.completed_by_user_id IS NULL
        OR NEW.signed_off_by_user_id = NEW.completed_by_user_id
    ) THEN
        RAISE EXCEPTION 'Bank reconciliation requires completion and independent sign-off.';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS bank_reconciliations_signoff_guard ON bank_reconciliations;
CREATE TRIGGER bank_reconciliations_signoff_guard
    BEFORE UPDATE OF signed_off_by_user_id, signed_off_at, signoff_note, status
    ON bank_reconciliations
    FOR EACH ROW EXECUTE FUNCTION enforce_bank_reconciliation_signoff();

GRANT SELECT, INSERT ON
    finance_data_readiness_assessments,
    finance_data_readiness_evidence,
    finance_data_readiness_overrides,
    bank_reconciliation_signoffs
TO app_user;
GRANT UPDATE (signed_off_by_user_id, signed_off_at, signoff_note)
    ON bank_reconciliations TO app_user;
REVOKE UPDATE, DELETE ON
    finance_data_readiness_assessments,
    finance_data_readiness_evidence,
    finance_data_readiness_overrides,
    bank_reconciliation_signoffs
FROM app_user;
