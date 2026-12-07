DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM tenants WHERE venue_type_default = 'Hotel')
       OR EXISTS (SELECT 1 FROM venues WHERE venue_type = 'Hotel') THEN
        RAISE EXCEPTION 'Cannot remove Hotel venue support while Hotel tenants or venues exist.';
    END IF;
END;
$$;

ALTER TABLE tenants
    DROP CONSTRAINT IF EXISTS tenants_venue_type_default_check,
    ADD CONSTRAINT tenants_venue_type_default_check
        CHECK (venue_type_default IN ('Restaurant', 'Bar', 'Spot', 'Lounge'));

ALTER TABLE venues
    DROP CONSTRAINT IF EXISTS venues_venue_type_check,
    ADD CONSTRAINT venues_venue_type_check
        CHECK (venue_type IN ('Restaurant', 'Bar', 'Spot', 'Lounge'));
