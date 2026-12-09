CREATE TABLE storefront_channel_oauth_sessions (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('pending', 'exchanging', 'authorized', 'activated', 'failed')),
    protected_access_token TEXT,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_storefront_channel_oauth_session_tenant_id UNIQUE (tenant_id, id),
    CONSTRAINT fk_storefront_channel_oauth_session_venue
        FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id)
        ON DELETE CASCADE
);

CREATE INDEX idx_storefront_channel_oauth_sessions_tenant_status_expiry
    ON storefront_channel_oauth_sessions (tenant_id, status, expires_at);

ALTER TABLE storefront_channel_oauth_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE storefront_channel_oauth_sessions FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation_select ON storefront_channel_oauth_sessions
    FOR SELECT USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_insert ON storefront_channel_oauth_sessions
    FOR INSERT WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_update ON storefront_channel_oauth_sessions
    FOR UPDATE USING (tenant_id = current_tenant_id())
    WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_delete ON storefront_channel_oauth_sessions
    FOR DELETE USING (tenant_id = current_tenant_id());
GRANT SELECT, INSERT, UPDATE, DELETE ON storefront_channel_oauth_sessions TO app_user;
GRANT SELECT (external_account_id)
    ON storefront_channel_connections TO app_worker;
