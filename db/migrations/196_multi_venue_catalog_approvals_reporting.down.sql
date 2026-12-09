ALTER TABLE procurement_approval_requests
    DROP COLUMN IF EXISTS legal_entity_id,
    DROP COLUMN IF EXISTS venue_id,
    DROP COLUMN IF EXISTS escalated_to_group,
    DROP COLUMN IF EXISTS decision_due_at;
ALTER TABLE procurement_approval_rules
    DROP COLUMN IF EXISTS legal_entity_id,
    DROP COLUMN IF EXISTS escalation_role,
    DROP COLUMN IF EXISTS escalation_venue_id;

DROP TABLE IF EXISTS kpi_definitions;
DROP TABLE IF EXISTS report_export_audit;
DROP TABLE IF EXISTS interentity_eliminations;
DROP TABLE IF EXISTS venue_stock_controls;
DROP TABLE IF EXISTS catalog_publication_conflicts;
DROP TABLE IF EXISTS venue_catalog_overrides;
DROP TABLE IF EXISTS group_catalog_items;

ALTER TABLE user_account_job_roles DROP CONSTRAINT IF EXISTS user_account_job_roles_role_key_check;
ALTER TABLE user_account_job_roles
    ADD CONSTRAINT user_account_job_roles_role_key_check
    CHECK (job_role IN (
        'GeneralStaff', 'FrontDesk', 'Housekeeping', 'Finance', 'Auditor', 'PayrollHr',
        'RestaurantOperations', 'KitchenManager', 'KitchenStaff', 'InventoryPurchasing',
        'Server', 'Host', 'Bartender', 'Cashier',
        'TourismReservationsAgent', 'TourismSalesManager', 'TourismProductDesigner',
        'TourismProcurementOfficer', 'TourismOperationsCoordinator', 'TourismGuideDriver',
        'TourismCustomerService', 'TourismFleetManager', 'TourismExternalPartner'
    ) OR job_role ~ '^custom:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
