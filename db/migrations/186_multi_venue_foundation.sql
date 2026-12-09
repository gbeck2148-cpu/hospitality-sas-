-- Version 186: optional legal entities and scoped organization assignments.
CREATE TABLE IF NOT EXISTS legal_entities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    code TEXT NOT NULL CHECK (length(trim(code)) BETWEEN 1 AND 40),
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    functional_currency_code CHAR(3) NOT NULL REFERENCES iso_currencies(code),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, code)
);

ALTER TABLE venues ADD COLUMN IF NOT EXISTS legal_entity_id UUID;
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'venues_legal_entity_same_tenant_fk'
    ) THEN
        ALTER TABLE venues
            ADD CONSTRAINT venues_legal_entity_same_tenant_fk
            FOREIGN KEY (tenant_id, legal_entity_id)
            REFERENCES legal_entities(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END $$;

INSERT INTO legal_entities (tenant_id, code, name, functional_currency_code)
SELECT DISTINCT ON (mapping.tenant_id, upper(trim(mapping.entity_code)))
       mapping.tenant_id,
       upper(trim(mapping.entity_code)),
       trim(mapping.entity_code),
       tenant.currency_code
FROM inventory_entity_mappings mapping
JOIN tenants tenant ON tenant.id = mapping.tenant_id
WHERE NULLIF(trim(mapping.entity_code), '') IS NOT NULL
ORDER BY mapping.tenant_id, upper(trim(mapping.entity_code)), mapping.entity_code
ON CONFLICT (tenant_id, code) DO NOTHING;

UPDATE venues venue
SET legal_entity_id = entity.id
FROM inventory_entity_mappings mapping
JOIN legal_entities entity
  ON entity.tenant_id = mapping.tenant_id
 AND entity.code = upper(trim(mapping.entity_code))
WHERE venue.tenant_id = mapping.tenant_id
  AND venue.id = mapping.venue_id
  AND venue.legal_entity_id IS NULL;

CREATE TABLE IF NOT EXISTS departments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID,
    code TEXT NOT NULL CHECK (length(trim(code)) BETWEEN 1 AND 80),
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, venue_id, id)
);
CREATE UNIQUE INDEX IF NOT EXISTS departments_scope_code_uq
    ON departments (tenant_id, COALESCE(venue_id, '00000000-0000-0000-0000-000000000000'::UUID), lower(code));

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'departments_venue_same_tenant_fk') THEN
        ALTER TABLE departments
            ADD CONSTRAINT departments_venue_same_tenant_fk
            FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT;
    END IF;
END $$;

INSERT INTO departments (tenant_id, venue_id, code, name)
SELECT DISTINCT source.tenant_id, source.venue_id, trim(source.department_code), trim(source.department_code)
FROM (
    SELECT tenant_id, venue_id, department_code FROM procurement_requisitions
    UNION ALL
    SELECT tenant_id, venue_id, department_code FROM procurement_approval_rules
    UNION ALL
    SELECT tenant_id, venue_id, department_code FROM accounting_posting_rules
    UNION ALL
    SELECT tenant_id, venue_id, department_code FROM accounting_posting_requests
) source
WHERE NULLIF(trim(source.department_code), '') IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM departments department
      WHERE department.tenant_id = source.tenant_id
        AND department.venue_id IS NOT DISTINCT FROM source.venue_id
        AND lower(department.code) = lower(trim(source.department_code))
  )
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS cost_centres (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID,
    department_id UUID,
    code TEXT NOT NULL CHECK (length(trim(code)) BETWEEN 1 AND 80),
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, venue_id, id)
);
CREATE UNIQUE INDEX IF NOT EXISTS cost_centres_scope_code_uq
    ON cost_centres (
        tenant_id,
        COALESCE(venue_id, '00000000-0000-0000-0000-000000000000'::UUID),
        COALESCE(department_id, '00000000-0000-0000-0000-000000000000'::UUID),
        lower(code));

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cost_centres_venue_same_tenant_fk') THEN
        ALTER TABLE cost_centres
            ADD CONSTRAINT cost_centres_venue_same_tenant_fk
            FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cost_centres_department_same_scope_fk') THEN
        ALTER TABLE cost_centres
            ADD CONSTRAINT cost_centres_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
END $$;

INSERT INTO cost_centres (tenant_id, venue_id, department_id, code, name)
SELECT DISTINCT source.tenant_id, source.venue_id, department.id,
       trim(source.cost_center_code), trim(source.cost_center_code)
FROM (
    SELECT requisition.tenant_id, requisition.venue_id, requisition.department_code, requisition.cost_center_code
    FROM procurement_requisitions requisition
    UNION ALL
    SELECT requisition.tenant_id, requisition.venue_id, requisition.department_code, line.cost_center_code
    FROM procurement_requisition_lines line
    JOIN procurement_requisitions requisition
      ON requisition.tenant_id = line.tenant_id AND requisition.id = line.requisition_id
) source
LEFT JOIN departments department
  ON department.tenant_id = source.tenant_id
 AND department.venue_id IS NOT DISTINCT FROM source.venue_id
 AND lower(department.code) = lower(trim(source.department_code))
WHERE NULLIF(trim(source.cost_center_code), '') IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM cost_centres cost_centre
      WHERE cost_centre.tenant_id = source.tenant_id
        AND cost_centre.venue_id IS NOT DISTINCT FROM source.venue_id
        AND cost_centre.department_id IS NOT DISTINCT FROM department.id
        AND lower(cost_centre.code) = lower(trim(source.cost_center_code))
  )
ON CONFLICT DO NOTHING;

ALTER TABLE inventory_locations ADD COLUMN IF NOT EXISTS department_id UUID;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'inventory_locations_department_same_scope_fk') THEN
        ALTER TABLE inventory_locations
            ADD CONSTRAINT inventory_locations_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
END $$;

ALTER TABLE procurement_requisitions
    ADD COLUMN IF NOT EXISTS department_id UUID,
    ADD COLUMN IF NOT EXISTS cost_centre_id UUID;
ALTER TABLE procurement_requisition_lines
    ADD COLUMN IF NOT EXISTS cost_centre_id UUID;
ALTER TABLE procurement_approval_rules ADD COLUMN IF NOT EXISTS department_id UUID;
ALTER TABLE accounting_posting_rules ADD COLUMN IF NOT EXISTS department_id UUID;
ALTER TABLE accounting_posting_requests ADD COLUMN IF NOT EXISTS department_id UUID;

UPDATE procurement_requisitions requisition
SET department_id = department.id
FROM departments department
WHERE requisition.department_id IS NULL
  AND department.tenant_id = requisition.tenant_id
  AND department.venue_id IS NOT DISTINCT FROM requisition.venue_id
  AND lower(department.code) = lower(trim(requisition.department_code));
UPDATE procurement_approval_rules rule
SET department_id = department.id
FROM departments department
WHERE rule.department_id IS NULL
  AND department.tenant_id = rule.tenant_id
  AND department.venue_id IS NOT DISTINCT FROM rule.venue_id
  AND lower(department.code) = lower(trim(rule.department_code));
UPDATE accounting_posting_rules rule
SET department_id = department.id
FROM departments department
WHERE rule.department_id IS NULL
  AND department.tenant_id = rule.tenant_id
  AND department.venue_id IS NOT DISTINCT FROM rule.venue_id
  AND lower(department.code) = lower(trim(rule.department_code));
UPDATE accounting_posting_requests request
SET department_id = department.id
FROM departments department
WHERE request.department_id IS NULL
  AND department.tenant_id = request.tenant_id
  AND department.venue_id IS NOT DISTINCT FROM request.venue_id
  AND lower(department.code) = lower(trim(request.department_code));
UPDATE procurement_requisitions requisition
SET cost_centre_id = cost_centre.id
FROM cost_centres cost_centre
WHERE requisition.cost_centre_id IS NULL
  AND cost_centre.tenant_id = requisition.tenant_id
  AND cost_centre.venue_id = requisition.venue_id
  AND lower(cost_centre.code) = lower(trim(requisition.cost_center_code));
UPDATE procurement_requisition_lines line
SET cost_centre_id = cost_centre.id
FROM procurement_requisitions requisition, cost_centres cost_centre
WHERE line.cost_centre_id IS NULL
  AND requisition.tenant_id = line.tenant_id
  AND requisition.id = line.requisition_id
  AND cost_centre.tenant_id = line.tenant_id
  AND cost_centre.venue_id = requisition.venue_id
  AND lower(cost_centre.code) = lower(trim(line.cost_center_code));

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'procurement_requisition_department_same_scope_fk') THEN
        ALTER TABLE procurement_requisitions
            ADD CONSTRAINT procurement_requisition_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'procurement_requisition_cost_centre_fk') THEN
        ALTER TABLE procurement_requisitions
            ADD CONSTRAINT procurement_requisition_cost_centre_fk
            FOREIGN KEY (tenant_id, venue_id, cost_centre_id)
            REFERENCES cost_centres(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'procurement_line_cost_centre_fk') THEN
        ALTER TABLE procurement_requisition_lines
            ADD CONSTRAINT procurement_line_cost_centre_fk
            FOREIGN KEY (tenant_id, cost_centre_id) REFERENCES cost_centres(tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'procurement_approval_department_same_scope_fk') THEN
        ALTER TABLE procurement_approval_rules
            ADD CONSTRAINT procurement_approval_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'accounting_posting_rule_department_same_scope_fk') THEN
        ALTER TABLE accounting_posting_rules
            ADD CONSTRAINT accounting_posting_rule_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'accounting_posting_request_department_same_scope_fk') THEN
        ALTER TABLE accounting_posting_requests
            ADD CONSTRAINT accounting_posting_request_department_same_scope_fk
            FOREIGN KEY (tenant_id, venue_id, department_id)
            REFERENCES departments(tenant_id, venue_id, id) ON DELETE RESTRICT;
    END IF;
END $$;

CREATE TABLE IF NOT EXISTS tenant_scoped_role_assignments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    user_account_id UUID NOT NULL,
    job_role TEXT NOT NULL CHECK (length(trim(job_role)) BETWEEN 1 AND 100),
    scope_type TEXT NOT NULL CHECK (scope_type IN ('Tenant', 'LegalEntity', 'Venue', 'Department')),
    legal_entity_id UUID,
    venue_id UUID,
    department_id UUID,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (
        (scope_type = 'Tenant' AND legal_entity_id IS NULL AND venue_id IS NULL AND department_id IS NULL)
        OR (scope_type = 'LegalEntity' AND legal_entity_id IS NOT NULL AND venue_id IS NULL AND department_id IS NULL)
        OR (scope_type = 'Venue' AND legal_entity_id IS NULL AND venue_id IS NOT NULL AND department_id IS NULL)
        OR (scope_type = 'Department' AND legal_entity_id IS NULL AND venue_id IS NULL AND department_id IS NOT NULL)
    ),
    FOREIGN KEY (tenant_id, user_account_id) REFERENCES user_accounts(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, legal_entity_id) REFERENCES legal_entities(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, department_id) REFERENCES departments(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX IF NOT EXISTS tenant_scoped_role_assignments_scope_uq
    ON tenant_scoped_role_assignments (
        tenant_id, user_account_id, job_role, scope_type,
        COALESCE(legal_entity_id, '00000000-0000-0000-0000-000000000000'::UUID),
        COALESCE(venue_id, '00000000-0000-0000-0000-000000000000'::UUID),
        COALESCE(department_id, '00000000-0000-0000-0000-000000000000'::UUID));

INSERT INTO tenant_scoped_role_assignments (tenant_id, user_account_id, job_role, scope_type)
SELECT tenant_id, user_account_id, job_role, 'Tenant'
FROM user_account_job_roles
ON CONFLICT DO NOTHING;

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'legal_entities', 'departments', 'cost_centres', 'tenant_scoped_role_assignments'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_select ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_insert ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_update ON %I', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
    END LOOP;
END $$;
