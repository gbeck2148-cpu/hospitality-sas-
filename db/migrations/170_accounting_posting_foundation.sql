CREATE TABLE IF NOT EXISTS accounting_posting_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    event_type TEXT NOT NULL CHECK (length(trim(event_type)) BETWEEN 1 AND 100),
    venue_id UUID,
    department_code TEXT,
    tax_code TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE UNIQUE INDEX IF NOT EXISTS accounting_posting_rules_scope_uq
    ON accounting_posting_rules (
        tenant_id,
        lower(event_type),
        COALESCE(venue_id, '00000000-0000-0000-0000-000000000000'::UUID),
        COALESCE(upper(department_code), ''),
        COALESCE(upper(tax_code), '')
    );

CREATE TABLE IF NOT EXISTS accounting_posting_rule_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    rule_id UUID NOT NULL,
    account_id UUID NOT NULL,
    side TEXT NOT NULL CHECK (side IN ('Debit', 'Credit')),
    allocation_percent NUMERIC(9,6) NOT NULL CHECK (allocation_percent > 0 AND allocation_percent <= 100),
    line_order SMALLINT NOT NULL DEFAULT 0 CHECK (line_order >= 0),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, rule_id, side, line_order),
    FOREIGN KEY (tenant_id, rule_id) REFERENCES accounting_posting_rules(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS accounting_posting_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    event_type TEXT NOT NULL CHECK (length(trim(event_type)) BETWEEN 1 AND 100),
    source_type TEXT NOT NULL CHECK (length(trim(source_type)) BETWEEN 1 AND 100),
    source_id UUID NOT NULL,
    idempotency_key UUID NOT NULL,
    request_hash TEXT NOT NULL,
    journal_date DATE NOT NULL,
    venue_id UUID,
    department_code TEXT,
    tax_code TEXT,
    currency_code TEXT NOT NULL REFERENCES iso_currencies(code),
    amount NUMERIC(18,4) NOT NULL CHECK (amount > 0),
    description TEXT,
    status TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending', 'Failed', 'Posted')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    last_error TEXT,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    journal_entry_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    UNIQUE (tenant_id, event_type, source_type, source_id),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status = 'Posted') = (journal_entry_id IS NOT NULL AND completed_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS accounting_posting_requests_recovery_idx
    ON accounting_posting_requests (tenant_id, next_attempt_at, created_at)
    WHERE status IN ('Pending', 'Failed');

CREATE TABLE IF NOT EXISTS accounting_source_journal_links (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    source_type TEXT NOT NULL,
    source_id UUID NOT NULL,
    journal_entry_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, source_type, source_id, journal_entry_id),
    FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS accounting_source_journal_links_source_idx
    ON accounting_source_journal_links (tenant_id, source_type, source_id);

INSERT INTO accounting_source_journal_links
    (tenant_id, source_type, source_id, journal_entry_id)
SELECT tenant_id, source_type, source_id, id
FROM journal_entries
WHERE source_id IS NOT NULL
ON CONFLICT (tenant_id, source_type, source_id, journal_entry_id) DO NOTHING;

CREATE OR REPLACE FUNCTION validate_accounting_posting_rule_line()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    rule_tenant UUID;
    rule_venue UUID;
    account_tenant UUID;
    account_venue UUID;
    account_active BOOLEAN;
BEGIN
    SELECT tenant_id, venue_id INTO rule_tenant, rule_venue
    FROM accounting_posting_rules
    WHERE tenant_id = NEW.tenant_id AND id = NEW.rule_id;
    SELECT tenant_id, venue_id, is_active INTO account_tenant, account_venue, account_active
    FROM chart_of_accounts WHERE tenant_id = NEW.tenant_id AND id = NEW.account_id;
    IF rule_tenant IS NULL OR account_tenant IS NULL OR account_active IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'Posting rule lines must reference a rule and active account in the same tenant.';
    END IF;
    IF account_venue IS NOT NULL AND account_venue IS DISTINCT FROM rule_venue THEN
        RAISE EXCEPTION 'Posting rule account venue scope must match its rule.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION prevent_accounting_source_link_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Accounting source-to-journal links are append-only.';
END;
$$;

DROP TRIGGER IF EXISTS accounting_posting_rule_lines_validate ON accounting_posting_rule_lines;
CREATE TRIGGER accounting_posting_rule_lines_validate
    BEFORE INSERT OR UPDATE ON accounting_posting_rule_lines
    FOR EACH ROW EXECUTE FUNCTION validate_accounting_posting_rule_line();

DROP TRIGGER IF EXISTS accounting_source_journal_links_immutable ON accounting_source_journal_links;
CREATE TRIGGER accounting_source_journal_links_immutable
    BEFORE UPDATE OR DELETE ON accounting_source_journal_links
    FOR EACH ROW EXECUTE FUNCTION prevent_accounting_source_link_mutation();

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'accounting_posting_rules',
        'accounting_posting_rule_lines',
        'accounting_posting_requests',
        'accounting_source_journal_links'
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

REVOKE UPDATE, DELETE ON accounting_source_journal_links FROM app_user;
GRANT SELECT, INSERT ON accounting_source_journal_links TO app_user;
GRANT SELECT, INSERT, UPDATE ON
    accounting_posting_rules,
    accounting_posting_rule_lines,
    accounting_posting_requests
TO app_user;

GRANT SELECT ON accounting_posting_requests TO app_worker;

DROP TRIGGER IF EXISTS trg_audit_accounting_posting_rules ON accounting_posting_rules;
CREATE TRIGGER trg_audit_accounting_posting_rules
    AFTER INSERT OR UPDATE ON accounting_posting_rules
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

DROP TRIGGER IF EXISTS trg_audit_accounting_posting_rule_lines ON accounting_posting_rule_lines;
CREATE TRIGGER trg_audit_accounting_posting_rule_lines
    AFTER INSERT OR UPDATE OR DELETE ON accounting_posting_rule_lines
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

DROP TRIGGER IF EXISTS trg_audit_accounting_posting_requests ON accounting_posting_requests;
CREATE TRIGGER trg_audit_accounting_posting_requests
    AFTER INSERT OR UPDATE ON accounting_posting_requests
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
