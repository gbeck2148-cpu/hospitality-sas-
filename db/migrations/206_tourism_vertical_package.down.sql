DO $$
DECLARE
    tourism_bundle_id UUID;
BEGIN
    SELECT id INTO tourism_bundle_id
    FROM platform_bundles
    WHERE bundle_key = 'tourism';

    IF tourism_bundle_id IS NULL THEN
        RETURN;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM platform_plan_bundles
        WHERE bundle_id = tourism_bundle_id
    ) THEN
        RAISE EXCEPTION 'Cannot remove the tourism package while subscription plans include it';
    END IF;

    DELETE FROM platform_bundle_modules
    WHERE bundle_id = tourism_bundle_id;
    DELETE FROM platform_bundles
    WHERE id = tourism_bundle_id;
END;
$$;
