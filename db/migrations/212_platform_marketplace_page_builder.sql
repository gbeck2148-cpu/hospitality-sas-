CREATE TABLE IF NOT EXISTS platform_marketplace_page_settings (
    settings_key varchar(80) PRIMARY KEY,
    page_builder jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON platform_marketplace_page_settings TO app_user;
