CREATE TABLE IF NOT EXISTS control_account_reconciliations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    reconciliation_type TEXT NOT NULL CHECK (reconciliation_type IN ('AR', 'Inventory', 'PayrollLiability', 'Deposits', 'ProviderSettlement')),
    venue_id UUID,
    as_of_date DATE NOT NULL,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    status TEXT NOT NULL DEFAULT 'Open' CHECK (status IN ('Open', 'Variance', 'SignedOff')),
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS control_account_reconciliation_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    reconciliation_id UUID NOT NULL,
    account_id UUID NOT NULL,
    source_reference TEXT,
    subledger_balance NUMERIC(19,4) NOT NULL,
    general_ledger_balance NUMERIC(19,4) NOT NULL,
    variance NUMERIC(19,4) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, reconciliation_id)
        REFERENCES control_account_reconciliations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, account_id)
        REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (variance = general_ledger_balance - subledger_balance)
);

CREATE TABLE IF NOT EXISTS control_account_reconciliation_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    reconciliation_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    event_type TEXT NOT NULL CHECK (event_type IN ('Created', 'SignedOff')),
    note TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, reconciliation_id)
        REFERENCES control_account_reconciliations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS control_account_reconciliations_lookup_idx
    ON control_account_reconciliations (tenant_id, reconciliation_type, as_of_date DESC);
CREATE INDEX IF NOT EXISTS control_account_reconciliation_lines_run_idx
    ON control_account_reconciliation_lines (tenant_id, reconciliation_id, account_id);
CREATE INDEX IF NOT EXISTS control_account_reconciliation_events_run_idx
    ON control_account_reconciliation_events (tenant_id, reconciliation_id, created_at);

CREATE OR REPLACE FUNCTION prevent_control_reconciliation_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Control-account reconciliation lines and events are append-only.';
END;
$$;

DROP TRIGGER IF EXISTS control_account_reconciliation_lines_immutable
    ON control_account_reconciliation_lines;
CREATE TRIGGER control_account_reconciliation_lines_immutable
    BEFORE UPDATE OR DELETE ON control_account_reconciliation_lines
    FOR EACH ROW EXECUTE FUNCTION prevent_control_reconciliation_history_mutation();

DROP TRIGGER IF EXISTS control_account_reconciliation_events_immutable
    ON control_account_reconciliation_events;
CREATE TRIGGER control_account_reconciliation_events_immutable
    BEFORE UPDATE OR DELETE ON control_account_reconciliation_events
    FOR EACH ROW EXECUTE FUNCTION prevent_control_reconciliation_history_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'control_account_reconciliations',
        'control_account_reconciliation_lines',
        'control_account_reconciliation_events'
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

GRANT SELECT, INSERT, UPDATE, DELETE ON
    control_account_reconciliations,
    control_account_reconciliation_lines,
    control_account_reconciliation_events
TO app_user;

