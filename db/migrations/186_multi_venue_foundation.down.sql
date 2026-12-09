-- Version 186 rollback.
ALTER TABLE accounting_posting_requests
    DROP CONSTRAINT IF EXISTS accounting_posting_request_department_same_scope_fk,
    DROP COLUMN IF EXISTS department_id;
ALTER TABLE accounting_posting_rules
    DROP CONSTRAINT IF EXISTS accounting_posting_rule_department_same_scope_fk,
    DROP COLUMN IF EXISTS department_id;
ALTER TABLE procurement_approval_rules
    DROP CONSTRAINT IF EXISTS procurement_approval_department_same_scope_fk,
    DROP COLUMN IF EXISTS department_id;
ALTER TABLE procurement_requisition_lines
    DROP CONSTRAINT IF EXISTS procurement_line_cost_centre_fk,
    DROP COLUMN IF EXISTS cost_centre_id;
ALTER TABLE procurement_requisitions
    DROP CONSTRAINT IF EXISTS procurement_requisition_department_same_scope_fk,
    DROP CONSTRAINT IF EXISTS procurement_requisition_cost_centre_fk,
    DROP COLUMN IF EXISTS department_id,
    DROP COLUMN IF EXISTS cost_centre_id;
ALTER TABLE inventory_locations
    DROP CONSTRAINT IF EXISTS inventory_locations_department_same_scope_fk,
    DROP COLUMN IF EXISTS department_id;
ALTER TABLE venues
    DROP CONSTRAINT IF EXISTS venues_legal_entity_same_tenant_fk,
    DROP COLUMN IF EXISTS legal_entity_id;
DROP TABLE IF EXISTS tenant_scoped_role_assignments;
DROP TABLE IF EXISTS cost_centres;
DROP TABLE IF EXISTS departments;
DROP TABLE IF EXISTS legal_entities;
