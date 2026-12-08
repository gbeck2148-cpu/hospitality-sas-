DO $$
BEGIN
    RAISE NOTICE 'Migration 175 down intentionally restores migration 168 behavior only when no AR invoice journal-link exceptions exist.';
END;
$$;
