ALTER TABLE chart_of_accounts
    ADD COLUMN IF NOT EXISTS cash_flow_classification TEXT;
ALTER TABLE chart_of_accounts
    DROP CONSTRAINT IF EXISTS chart_of_accounts_cash_flow_classification_check;
ALTER TABLE chart_of_accounts
    ADD CONSTRAINT chart_of_accounts_cash_flow_classification_check
    CHECK (cash_flow_classification IS NULL OR cash_flow_classification IN (
        'OperatingAsset',
        'OperatingLiability',
        'InvestingAsset',
        'FinancingLiabilityEquity',
        'NonCashExpense',
        'Cash'
    )) NOT VALID;
ALTER TABLE chart_of_accounts
    VALIDATE CONSTRAINT chart_of_accounts_cash_flow_classification_check;

CREATE TABLE IF NOT EXISTS accounting_backfill_batches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'Prepared' CHECK (status IN ('Prepared', 'Approved', 'Posted')),
    created_by_user_id UUID NOT NULL,
    approved_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    approved_at TIMESTAMPTZ,
    posted_at TIMESTAMPTZ,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approved_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (
        (status = 'Prepared' AND approved_by_user_id IS NULL AND approved_at IS NULL) OR
        (status IN ('Approved', 'Posted') AND approved_by_user_id IS NOT NULL AND approved_at IS NOT NULL)
    ),
    CHECK ((status = 'Posted') = (posted_at IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS accounting_backfill_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    batch_id UUID NOT NULL,
    source_type TEXT NOT NULL,
    source_id UUID NOT NULL,
    idempotency_key UUID NOT NULL,
    journal_date DATE NOT NULL,
    venue_id UUID,
    description TEXT,
    lines_json JSONB NOT NULL,
    journal_entry_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    UNIQUE (tenant_id, source_type, source_id),
    FOREIGN KEY (tenant_id, batch_id) REFERENCES accounting_backfill_batches(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS accounting_backfill_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    batch_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    event_type TEXT NOT NULL CHECK (event_type IN ('Prepared', 'Approved', 'Posted')),
    note TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, batch_id) REFERENCES accounting_backfill_batches(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS accounting_backfill_batches_status_idx
    ON accounting_backfill_batches (tenant_id, status, created_at);
CREATE INDEX IF NOT EXISTS accounting_backfill_items_batch_idx
    ON accounting_backfill_items (tenant_id, batch_id);
CREATE INDEX IF NOT EXISTS accounting_backfill_events_batch_idx
    ON accounting_backfill_events (tenant_id, batch_id, created_at);

CREATE OR REPLACE FUNCTION prevent_accounting_backfill_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_TABLE_NAME = 'accounting_backfill_items'
       AND TG_OP = 'UPDATE'
       AND OLD.journal_entry_id IS NULL
       AND NEW.journal_entry_id IS NOT NULL
       AND ROW(
           NEW.tenant_id, NEW.batch_id, NEW.source_type, NEW.source_id,
           NEW.idempotency_key, NEW.journal_date, NEW.venue_id,
           NEW.description, NEW.lines_json, NEW.created_at
       ) IS NOT DISTINCT FROM ROW(
           OLD.tenant_id, OLD.batch_id, OLD.source_type, OLD.source_id,
           OLD.idempotency_key, OLD.journal_date, OLD.venue_id,
           OLD.description, OLD.lines_json, OLD.created_at
       ) THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Accounting backfill approval history is append-only.';
END;
$$;

DROP TRIGGER IF EXISTS accounting_backfill_events_immutable ON accounting_backfill_events;
CREATE TRIGGER accounting_backfill_events_immutable
    BEFORE UPDATE OR DELETE ON accounting_backfill_events
    FOR EACH ROW EXECUTE FUNCTION prevent_accounting_backfill_history_mutation();
DROP TRIGGER IF EXISTS accounting_backfill_items_immutable ON accounting_backfill_items;
CREATE TRIGGER accounting_backfill_items_immutable
    BEFORE UPDATE OR DELETE ON accounting_backfill_items
    FOR EACH ROW EXECUTE FUNCTION prevent_accounting_backfill_history_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'accounting_backfill_batches',
        'accounting_backfill_items',
        'accounting_backfill_events'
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

GRANT SELECT, INSERT, UPDATE ON accounting_backfill_batches TO app_user;
GRANT SELECT, INSERT, UPDATE ON accounting_backfill_items TO app_user;
GRANT SELECT, INSERT ON accounting_backfill_events TO app_user;
REVOKE DELETE ON accounting_backfill_items, accounting_backfill_events FROM app_user;
