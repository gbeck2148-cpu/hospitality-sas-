DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'legal_entities', 'venues', 'departments', 'cost_centres',
        'tenant_scoped_role_assignments'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_multi_venue ON %I', table_name);
    END LOOP;
END $$;
