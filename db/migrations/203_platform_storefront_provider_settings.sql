-- Global provider settings are platform-wide (not tenant-scoped). The API
-- stores a Data Protection-encrypted payload and restricts writes to
-- PlatformAdminAccess; app_user needs access to activate live configuration
-- and app_worker only reads it when refreshing its provider configuration.
CREATE TABLE platform_storefront_provider_settings (
    settings_key TEXT PRIMARY KEY CHECK (settings_key = 'storefront-channels'),
    protected_settings_json TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

GRANT SELECT, INSERT, UPDATE, DELETE
    ON platform_storefront_provider_settings TO app_user;
GRANT SELECT
    ON platform_storefront_provider_settings TO app_worker;
