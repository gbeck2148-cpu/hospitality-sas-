DO $$
BEGIN
    RAISE NOTICE 'Migration 176 down restores the migration 175 trigger function; use migration 175 down if reversing that behavior.';
END;
$$;
