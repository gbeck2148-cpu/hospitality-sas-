ALTER TABLE oauth_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE oauth_accounts FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tenant_isolation_select ON oauth_accounts;
CREATE POLICY tenant_isolation_select ON oauth_accounts
    FOR SELECT USING (tenant_id = current_tenant_id());

DROP POLICY IF EXISTS tenant_isolation_insert ON oauth_accounts;
CREATE POLICY tenant_isolation_insert ON oauth_accounts
    FOR INSERT WITH CHECK (tenant_id = current_tenant_id());

DROP POLICY IF EXISTS tenant_isolation_update ON oauth_accounts;
CREATE POLICY tenant_isolation_update ON oauth_accounts
    FOR UPDATE USING (tenant_id = current_tenant_id())
    WITH CHECK (tenant_id = current_tenant_id());

DROP POLICY IF EXISTS tenant_isolation_delete ON oauth_accounts;
CREATE POLICY tenant_isolation_delete ON oauth_accounts
    FOR DELETE USING (tenant_id = current_tenant_id());

COMMENT ON TABLE oauth_accounts IS
    'Links tenant users to stable external provider subjects (Google, Apple, or Keycloak). provider_user_id is always the provider sub claim, never email.';

