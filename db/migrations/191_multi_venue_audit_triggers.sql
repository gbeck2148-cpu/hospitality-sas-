-- Version 191: record before/after changes to organization hierarchy and access assignments.
DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'legal_entities', 'venues', 'departments', 'cost_centres',
        'tenant_scoped_role_assignments'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_multi_venue ON %I', table_name);
        EXECUTE format(
            'CREATE TRIGGER trg_audit_multi_venue AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()',
            table_name);
    END LOOP;
END $$;
