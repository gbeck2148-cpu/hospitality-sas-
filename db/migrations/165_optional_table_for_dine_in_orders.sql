DO $$
DECLARE
    constraint_record RECORD;
    dropped_count INTEGER := 0;
BEGIN
    FOR constraint_record IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'public.orders'::regclass
          AND contype = 'c'
          AND position('DineIn' IN pg_get_constraintdef(oid)) > 0
          AND position('dining_table_id' IN pg_get_constraintdef(oid)) > 0
          AND position('IS NOT NULL' IN pg_get_constraintdef(oid)) > 0
    LOOP
        EXECUTE format('ALTER TABLE public.orders DROP CONSTRAINT %I', constraint_record.conname);
        dropped_count := dropped_count + 1;
    END LOOP;

    IF dropped_count <> 1 THEN
        RAISE EXCEPTION 'Expected to drop one dine-in table-required constraint, dropped %', dropped_count;
    END IF;
END;
$$;
