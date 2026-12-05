DROP POLICY IF EXISTS tenant_isolation_select ON oauth_accounts;
DROP POLICY IF EXISTS tenant_isolation_insert ON oauth_accounts;
DROP POLICY IF EXISTS tenant_isolation_update ON oauth_accounts;
DROP POLICY IF EXISTS tenant_isolation_delete ON oauth_accounts;

ALTER TABLE oauth_accounts NO FORCE ROW LEVEL SECURITY;
ALTER TABLE oauth_accounts DISABLE ROW LEVEL SECURITY;
