ALTER TABLE tourism_destinations
    ADD COLUMN image_url text;

ALTER TABLE tourism_destinations
    ADD CONSTRAINT tourism_destinations_image_url_length_check
        CHECK (image_url IS NULL OR length(image_url) <= 2048);
