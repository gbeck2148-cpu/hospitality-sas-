CREATE TABLE IF NOT EXISTS financial_audit_plans (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    scope TEXT NOT NULL DEFAULT '',
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    due_date DATE,
    status TEXT NOT NULL DEFAULT 'Draft',
    created_by_user_id UUID NOT NULL,
    sign_off_by_user_id UUID,
    sign_off_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    CHECK (period_end >= period_start),
    CHECK (status IN ('Draft','InProgress','Completed','SignedOff')),
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, sign_off_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS financial_audit_findings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    plan_id UUID,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    severity TEXT NOT NULL DEFAULT 'Medium',
    status TEXT NOT NULL DEFAULT 'Open',
    management_owner_user_id UUID,
    due_date DATE,
    management_response TEXT,
    created_by_user_id UUID NOT NULL,
    sign_off_by_user_id UUID,
    sign_off_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    CHECK (severity IN ('Low','Medium','High','Critical')),
    CHECK (status IN ('Open','ManagementResponse','Resolved','Closed')),
    FOREIGN KEY (tenant_id, plan_id) REFERENCES financial_audit_plans(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, management_owner_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, sign_off_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS financial_audit_evidence (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    plan_id UUID,
    finding_id UUID,
    title TEXT NOT NULL,
    description TEXT,
    reference TEXT NOT NULL,
    uploaded_by_user_id UUID NOT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, plan_id) REFERENCES financial_audit_plans(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, finding_id) REFERENCES financial_audit_findings(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, uploaded_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS financial_audit_plans_tenant_due_idx
    ON financial_audit_plans (tenant_id, due_date, status);
CREATE INDEX IF NOT EXISTS financial_audit_findings_tenant_status_idx
    ON financial_audit_findings (tenant_id, status, due_date);
CREATE INDEX IF NOT EXISTS financial_audit_evidence_tenant_finding_idx
    ON financial_audit_evidence (tenant_id, finding_id);

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY['financial_audit_plans','financial_audit_findings','financial_audit_evidence'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation ON %I', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation ON %I USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE ON %I TO app_user', table_name);
    END LOOP;
END;
$$;

CREATE TRIGGER trg_audit_financial_audit_plans
    AFTER INSERT OR UPDATE OR DELETE ON financial_audit_plans
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER trg_audit_financial_audit_findings
    AFTER INSERT OR UPDATE OR DELETE ON financial_audit_findings
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER trg_audit_financial_audit_evidence
    AFTER INSERT OR UPDATE OR DELETE ON financial_audit_evidence
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

REVOKE DELETE ON financial_audit_plans, financial_audit_findings, financial_audit_evidence FROM app_user;
