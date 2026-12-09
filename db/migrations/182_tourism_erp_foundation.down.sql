DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM user_account_job_roles WHERE job_role LIKE 'Tourism%' OR job_role = 'Auditor'
    ) OR EXISTS (
        SELECT 1 FROM tenant_job_role_permissions WHERE role_key LIKE 'Tourism%' OR role_key = 'Auditor'
    ) THEN
        RAISE EXCEPTION 'Cannot remove tourism role support while tourism or Auditor roles are assigned or overridden.';
    END IF;
END $$;

DROP TABLE IF EXISTS tourism_feedback;
DROP TABLE IF EXISTS tourism_on_trip_expenses;
DROP TABLE IF EXISTS tourism_incidents;
DROP TABLE IF EXISTS tourism_vouchers;
DROP TABLE IF EXISTS tourism_resource_assignments;
DROP TABLE IF EXISTS tourism_staff_certifications;
DROP TABLE IF EXISTS tourism_vehicles;
DROP TABLE IF EXISTS tourism_departure_supplier_lines;
DROP TABLE IF EXISTS tourism_allotments;
DROP TABLE IF EXISTS tourism_supplier_contracts;
DROP TABLE IF EXISTS tourism_travelers;
DROP TABLE IF EXISTS tourism_bookings;
DROP TABLE IF EXISTS tourism_partners;
DROP TABLE IF EXISTS tourism_quotes;
DROP TABLE IF EXISTS tourism_leads;
DROP TABLE IF EXISTS tourism_departures;
DROP TABLE IF EXISTS tourism_package_rates;
DROP TABLE IF EXISTS tourism_itinerary_days;
DROP TABLE IF EXISTS tourism_packages;
DROP TABLE IF EXISTS tourism_destinations;
DROP TABLE IF EXISTS tourism_tenant_settings;
DROP FUNCTION IF EXISTS write_tourism_settings_audit_log();
DROP FUNCTION IF EXISTS write_tourism_traveler_audit_log();

ALTER TABLE tenant_job_role_permissions
    DROP CONSTRAINT IF EXISTS tenant_job_role_permissions_builtin_or_custom;
ALTER TABLE tenant_job_role_permissions
    ADD CONSTRAINT tenant_job_role_permissions_builtin_or_custom
    CHECK (role_key IN (
        'Manager',
        'GeneralStaff', 'FrontDesk', 'Housekeeping', 'Finance', 'PayrollHr',
        'RestaurantOperations', 'KitchenManager', 'KitchenStaff',
        'InventoryPurchasing', 'Server', 'Host', 'Bartender', 'Cashier'
    ) OR role_key ~ '^custom:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

ALTER TABLE user_account_job_roles
    DROP CONSTRAINT IF EXISTS user_account_job_roles_role_key_check;
ALTER TABLE user_account_job_roles
    ADD CONSTRAINT user_account_job_roles_role_key_check
    CHECK (
        job_role IN (
            'GeneralStaff', 'FrontDesk', 'Housekeeping', 'Finance', 'PayrollHr',
            'RestaurantOperations', 'KitchenManager', 'KitchenStaff',
            'InventoryPurchasing', 'Server', 'Host', 'Bartender', 'Cashier'
        )
        OR job_role ~ '^custom:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    );

DELETE FROM platform_modules WHERE module_key = 'tourism_erp';
DROP INDEX IF EXISTS uq_suppliers_tenant_id;
DROP INDEX IF EXISTS uq_staff_members_tenant_id;
DROP INDEX IF EXISTS uq_user_accounts_tenant_id;
