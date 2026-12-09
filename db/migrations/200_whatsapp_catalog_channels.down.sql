ALTER TABLE storefront_channel_connections
    DROP CONSTRAINT IF EXISTS storefront_channel_connections_provider_check;

ALTER TABLE storefront_channel_connections
    ADD CONSTRAINT storefront_channel_connections_provider_check
    CHECK (provider IN ('meta', 'jumia', 'bolt_food', 'uber_eats'));

ALTER TABLE storefront_channel_connections
    DROP COLUMN IF EXISTS external_metadata_json;
