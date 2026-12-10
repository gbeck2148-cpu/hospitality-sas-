ALTER TABLE tourism_destinations
    DROP CONSTRAINT IF EXISTS tourism_destinations_image_url_length_check,
    DROP COLUMN IF EXISTS image_url;
