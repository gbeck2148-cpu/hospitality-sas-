ALTER TABLE accounting_periods
    DROP CONSTRAINT IF EXISTS accounting_periods_status_check;
ALTER TABLE accounting_periods
    ADD CONSTRAINT accounting_periods_status_check
    CHECK (status IN ('Open', 'SoftClosed', 'Closed', 'Locked')) NOT VALID;
ALTER TABLE accounting_periods
    VALIDATE CONSTRAINT accounting_periods_status_check;
CREATE UNIQUE INDEX IF NOT EXISTS accounting_periods_tenant_id_uq
    ON accounting_periods (tenant_id, id);

CREATE TABLE IF NOT EXISTS accounting_period_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    period_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    old_status TEXT NOT NULL,
    new_status TEXT NOT NULL,
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, period_id) REFERENCES accounting_periods(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS ledger_health_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    run_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    status TEXT NOT NULL CHECK (status IN ('Healthy', 'Findings')),
    finding_count INTEGER NOT NULL CHECK (finding_count >= 0),
    created_by_user_id UUID,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS ledger_health_findings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    run_id UUID NOT NULL,
    category TEXT NOT NULL CHECK (category IN ('UnbalancedJournal', 'MissingSourceLink', 'PendingPosting', 'ControlVariance')),
    source_type TEXT,
    source_id UUID,
    details TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, run_id) REFERENCES ledger_health_runs(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS accounting_period_events_period_idx
    ON accounting_period_events (tenant_id, period_id, created_at);
CREATE INDEX IF NOT EXISTS ledger_health_runs_latest_idx
    ON ledger_health_runs (tenant_id, run_at DESC);
CREATE INDEX IF NOT EXISTS ledger_health_findings_run_idx
    ON ledger_health_findings (tenant_id, run_id, category);

CREATE OR REPLACE FUNCTION prevent_ledger_health_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Ledger-health and period event history is append-only.';
END;
$$;

DROP TRIGGER IF EXISTS accounting_period_events_immutable ON accounting_period_events;
CREATE TRIGGER accounting_period_events_immutable
    BEFORE UPDATE OR DELETE ON accounting_period_events
    FOR EACH ROW EXECUTE FUNCTION prevent_ledger_health_history_mutation();
DROP TRIGGER IF EXISTS ledger_health_runs_immutable ON ledger_health_runs;
CREATE TRIGGER ledger_health_runs_immutable
    BEFORE UPDATE OR DELETE ON ledger_health_runs
    FOR EACH ROW EXECUTE FUNCTION prevent_ledger_health_history_mutation();
DROP TRIGGER IF EXISTS ledger_health_findings_immutable ON ledger_health_findings;
CREATE TRIGGER ledger_health_findings_immutable
    BEFORE UPDATE OR DELETE ON ledger_health_findings
    FOR EACH ROW EXECUTE FUNCTION prevent_ledger_health_history_mutation();

CREATE OR REPLACE FUNCTION enforce_open_period_for_posted_journal()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'Posted' AND OLD.status IS DISTINCT FROM 'Posted'
       AND NOT EXISTS (
           SELECT 1
           FROM accounting_periods period
           WHERE period.tenant_id = NEW.tenant_id
             AND period.period_start <= NEW.journal_date
             AND period.period_end >= NEW.journal_date
             AND period.status = 'Open'
       ) THEN
        RAISE EXCEPTION 'Journal date must be in an open accounting period.';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS journal_entries_open_period_guard ON journal_entries;
CREATE TRIGGER journal_entries_open_period_guard
    BEFORE UPDATE OF status ON journal_entries
    FOR EACH ROW EXECUTE FUNCTION enforce_open_period_for_posted_journal();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'accounting_period_events',
        'ledger_health_runs',
        'ledger_health_findings'
    ] LOOP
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

GRANT SELECT, INSERT ON accounting_period_events, ledger_health_runs, ledger_health_findings TO app_user;
REVOKE UPDATE, DELETE ON accounting_period_events, ledger_health_runs, ledger_health_findings FROM app_user;
GRANT SELECT (id) ON tenants TO app_worker;
