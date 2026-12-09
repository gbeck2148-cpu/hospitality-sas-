CREATE TABLE IF NOT EXISTS tenant_action_approval_policies (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id uuid,
    action_type text NOT NULL CHECK (length(trim(action_type)) BETWEEN 1 AND 100),
    currency_code text NOT NULL DEFAULT 'USD'
        CHECK (length(trim(currency_code)) BETWEEN 3 AND 12),
    threshold_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (threshold_amount >= 0),
    approver_roles_json jsonb NOT NULL DEFAULT '["Owner","Manager"]'::jsonb,
    require_maker_checker boolean NOT NULL DEFAULT true,
    is_active boolean NOT NULL DEFAULT true,
    updated_by_user_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE NULLS NOT DISTINCT (tenant_id, venue_id, action_type, currency_code),
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, updated_by_user_id)
        REFERENCES user_accounts (tenant_id, id) ON DELETE RESTRICT
);

ALTER TABLE tenant_action_approval_policies ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tenant_isolation_select ON tenant_action_approval_policies;
CREATE POLICY tenant_isolation_select ON tenant_action_approval_policies
    FOR SELECT USING (tenant_id = current_tenant_id());
DROP POLICY IF EXISTS tenant_isolation_insert ON tenant_action_approval_policies;
CREATE POLICY tenant_isolation_insert ON tenant_action_approval_policies
    FOR INSERT WITH CHECK (tenant_id = current_tenant_id());
DROP POLICY IF EXISTS tenant_isolation_update ON tenant_action_approval_policies;
CREATE POLICY tenant_isolation_update ON tenant_action_approval_policies
    FOR UPDATE USING (tenant_id = current_tenant_id())
    WITH CHECK (tenant_id = current_tenant_id());
DROP POLICY IF EXISTS tenant_isolation_delete ON tenant_action_approval_policies;
CREATE POLICY tenant_isolation_delete ON tenant_action_approval_policies
    FOR DELETE USING (tenant_id = current_tenant_id());

DROP TRIGGER IF EXISTS trg_audit_tenant_action_approval_policies ON tenant_action_approval_policies;
CREATE TRIGGER trg_audit_tenant_action_approval_policies
    AFTER INSERT OR UPDATE OR DELETE ON tenant_action_approval_policies
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
