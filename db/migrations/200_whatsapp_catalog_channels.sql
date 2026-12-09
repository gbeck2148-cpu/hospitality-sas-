ALTER TABLE storefront_channel_connections
    ADD COLUMN IF NOT EXISTS external_metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE storefront_channel_connections
    DROP CONSTRAINT IF EXISTS storefront_channel_connections_provider_check;

ALTER TABLE storefront_channel_connections
    ADD CONSTRAINT storefront_channel_connections_provider_check
    CHECK (provider IN ('meta', 'whatsapp', 'jumia', 'bolt_food', 'uber_eats'));
