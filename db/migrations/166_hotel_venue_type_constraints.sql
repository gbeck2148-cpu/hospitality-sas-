ALTER TABLE tenants
    DROP CONSTRAINT IF EXISTS tenants_venue_type_default_check,
    ADD CONSTRAINT tenants_venue_type_default_check
        CHECK (venue_type_default IN ('Restaurant', 'Bar', 'Spot', 'Lounge', 'Hotel'));

ALTER TABLE venues
    DROP CONSTRAINT IF EXISTS venues_venue_type_check,
    ADD CONSTRAINT venues_venue_type_check
        CHECK (venue_type IN ('Restaurant', 'Bar', 'Spot', 'Lounge', 'Hotel'));
