INSERT INTO platform_modules
    (module_key, display_name, description, category, is_addon, is_active, sort_order, metadata)
VALUES
    ('tourism_erp', 'Tourism ERP', 'Tour products, bookings, departures and operations', 'vertical', TRUE, TRUE, 90,
     '{"featureFlag":"tourism_erp","supportsMixedVerticalTenants":true}'::jsonb)
ON CONFLICT (module_key) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    description = EXCLUDED.description,
    category = EXCLUDED.category,
    is_addon = EXCLUDED.is_addon,
    is_active = EXCLUDED.is_active,
    metadata = EXCLUDED.metadata,
    updated_at = NOW();

CREATE UNIQUE INDEX IF NOT EXISTS uq_user_accounts_tenant_id
    ON user_accounts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_staff_members_tenant_id
    ON staff_members (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_suppliers_tenant_id
    ON suppliers (tenant_id, id);

ALTER TABLE user_account_job_roles
    DROP CONSTRAINT IF EXISTS user_account_job_roles_role_key_check;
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

ALTER TABLE tenant_job_role_permissions
    DROP CONSTRAINT IF EXISTS tenant_job_role_permissions_builtin_or_custom;
ALTER TABLE tenant_job_role_permissions
    ADD CONSTRAINT tenant_job_role_permissions_builtin_or_custom
    CHECK (role_key IN (
        'Manager', 'GeneralStaff', 'FrontDesk', 'Housekeeping', 'Finance', 'Auditor', 'PayrollHr',
        'RestaurantOperations', 'KitchenManager', 'KitchenStaff', 'InventoryPurchasing',
        'Server', 'Host', 'Bartender', 'Cashier',
        'TourismReservationsAgent', 'TourismSalesManager', 'TourismProductDesigner',
        'TourismProcurementOfficer', 'TourismOperationsCoordinator', 'TourismGuideDriver',
        'TourismCustomerService', 'TourismFleetManager', 'TourismExternalPartner'
    ) OR role_key ~ '^custom:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

CREATE TABLE tourism_tenant_settings (
    tenant_id uuid PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
    base_currency_code text NOT NULL CHECK (base_currency_code ~ '^[A-Z]{3}$'),
    supported_currencies_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    default_deposit_percentage numeric(5,2) NOT NULL DEFAULT 30 CHECK (default_deposit_percentage BETWEEN 0 AND 100),
    quote_expiry_days integer NOT NULL DEFAULT 7 CHECK (quote_expiry_days BETWEEN 1 AND 365),
    cancellation_tiers_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    discount_approval_percentage numeric(5,2) NOT NULL DEFAULT 10 CHECK (discount_approval_percentage BETWEEN 0 AND 100),
    gm_discount_approval_percentage numeric(5,2) CHECK (gm_discount_approval_percentage BETWEEN 0 AND 100),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE tourism_destinations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    country_code text CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    description text,
    is_active boolean NOT NULL DEFAULT TRUE,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, name)
);

CREATE TABLE tourism_packages (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    destination_id uuid NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    description text,
    status text NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Published','Retired')),
    duration_days integer NOT NULL CHECK (duration_days > 0),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, code),
    FOREIGN KEY (tenant_id, destination_id) REFERENCES tourism_destinations(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_itinerary_days (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    package_id uuid NOT NULL,
    day_number integer NOT NULL CHECK (day_number > 0),
    title text NOT NULL,
    description text,
    activities_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, package_id, day_number),
    FOREIGN KEY (tenant_id, package_id) REFERENCES tourism_packages(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE tourism_package_rates (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    package_id uuid NOT NULL,
    season_name text NOT NULL,
    effective_from date NOT NULL,
    effective_to date NOT NULL,
    minimum_travelers integer NOT NULL DEFAULT 1 CHECK (minimum_travelers > 0),
    maximum_travelers integer CHECK (maximum_travelers IS NULL OR maximum_travelers >= minimum_travelers),
    price_per_traveler numeric(12,2) NOT NULL CHECK (price_per_traveler >= 0),
    cost_per_traveler numeric(12,2) NOT NULL CHECK (cost_per_traveler >= 0),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    CHECK (effective_to >= effective_from),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, package_id) REFERENCES tourism_packages(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE tourism_departures (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    package_id uuid NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    minimum_travelers integer NOT NULL DEFAULT 0 CHECK (minimum_travelers >= 0),
    capacity integer NOT NULL CHECK (capacity > 0),
    reserved_travelers integer NOT NULL DEFAULT 0 CHECK (reserved_travelers >= 0 AND reserved_travelers <= capacity),
    status text NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Open','Confirmed','InOperation','Completed','Closed','Cancelled')),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    price_per_traveler numeric(12,2) NOT NULL CHECK (price_per_traveler >= 0),
    cost_budget numeric(12,2) NOT NULL DEFAULT 0 CHECK (cost_budget >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (ends_on >= starts_on),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, package_id) REFERENCES tourism_packages(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_leads (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    owner_user_id uuid,
    destination_id uuid,
    contact_name text NOT NULL,
    email text,
    phone text,
    traveler_count integer NOT NULL DEFAULT 1 CHECK (traveler_count > 0),
    preferred_start_date date,
    stage text NOT NULL DEFAULT 'Open' CHECK (stage IN ('Open','Qualified','Quoted','Won','Lost')),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, owner_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, destination_id) REFERENCES tourism_destinations(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_quotes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id uuid NOT NULL,
    departure_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    gross_amount numeric(12,2) NOT NULL CHECK (gross_amount >= 0),
    discount_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0 AND discount_amount <= gross_amount),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    status text NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','PendingApproval','Sent','Accepted','Rejected','Expired')),
    expires_at timestamptz NOT NULL,
    discount_approved_by_user_id uuid,
    discount_approved_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, lead_id) REFERENCES tourism_leads(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, owner_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, discount_approved_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_partners (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    name text NOT NULL,
    contact_email text,
    contact_phone text,
    commission_percentage numeric(5,2) NOT NULL DEFAULT 0 CHECK (commission_percentage BETWEEN 0 AND 100),
    may_view_net_rates boolean NOT NULL DEFAULT FALSE,
    is_active boolean NOT NULL DEFAULT TRUE,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id)
);

CREATE TABLE tourism_bookings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    quote_id uuid,
    departure_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    partner_id uuid,
    booking_reference text NOT NULL,
    status text NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending','Confirmed','FullyPaid','Amended','Cancelled','Completed','NoShow')),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    total_amount numeric(12,2) NOT NULL CHECK (total_amount >= 0),
    deposit_required_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (deposit_required_amount >= 0),
    amount_paid numeric(12,2) NOT NULL DEFAULT 0 CHECK (amount_paid >= 0 AND amount_paid <= total_amount),
    cancellation_policy_snapshot_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    cancellation_reason text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, booking_reference),
    FOREIGN KEY (tenant_id, quote_id) REFERENCES tourism_quotes(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, owner_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, partner_id) REFERENCES tourism_partners(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_travelers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    first_name text NOT NULL,
    last_name text NOT NULL,
    date_of_birth date,
    email text,
    phone text,
    passport_number text,
    identity_document_number text,
    nationality text,
    emergency_contact_name text,
    emergency_contact_phone text,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE tourism_supplier_contracts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_id uuid NOT NULL,
    name text NOT NULL,
    effective_from date NOT NULL,
    effective_to date NOT NULL,
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    status text NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Active','Expired','Terminated')),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, supplier_id) REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    CHECK (effective_to >= effective_from)
);

CREATE TABLE tourism_allotments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_contract_id uuid NOT NULL,
    departure_id uuid,
    description text NOT NULL,
    service_date date NOT NULL,
    allocated_quantity integer NOT NULL CHECK (allocated_quantity >= 0),
    used_quantity integer NOT NULL DEFAULT 0 CHECK (used_quantity >= 0 AND used_quantity <= allocated_quantity),
    release_at timestamptz,
    status text NOT NULL DEFAULT 'Active' CHECK (status IN ('Active','Released','Expired')),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, supplier_contract_id) REFERENCES tourism_supplier_contracts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_departure_supplier_lines (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    supplier_contract_id uuid NOT NULL,
    allotment_id uuid,
    status text NOT NULL DEFAULT 'Requested' CHECK (status IN ('Requested','Confirmed','Released')),
    confirmation_reference text,
    confirmed_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, supplier_contract_id) REFERENCES tourism_supplier_contracts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, allotment_id) REFERENCES tourism_allotments(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_vehicles (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    registration_number text NOT NULL,
    capacity integer NOT NULL CHECK (capacity > 0),
    status text NOT NULL DEFAULT 'Available' CHECK (status IN ('Available','Blocked','Maintenance','Retired')),
    service_due_on date,
    documents_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, registration_number)
);

CREATE TABLE tourism_staff_certifications (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    staff_member_id uuid NOT NULL,
    certification_type text NOT NULL,
    reference text,
    expires_on date,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, staff_member_id) REFERENCES staff_members(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE tourism_resource_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    staff_member_id uuid,
    vehicle_id uuid,
    resource_role text NOT NULL CHECK (resource_role IN ('Guide','Driver','Vehicle')),
    assigned_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    CHECK (staff_member_id IS NOT NULL OR vehicle_id IS NOT NULL),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, staff_member_id) REFERENCES staff_members(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES tourism_vehicles(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_vouchers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    voucher_number text NOT NULL,
    status text NOT NULL DEFAULT 'Issued' CHECK (status IN ('Issued','Revoked','Redeemed')),
    issued_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, voucher_number),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE tourism_incidents (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    booking_id uuid,
    reported_by_user_id uuid NOT NULL,
    severity text NOT NULL DEFAULT 'Low' CHECK (severity IN ('Low','Medium','High','Critical')),
    status text NOT NULL DEFAULT 'Open' CHECK (status IN ('Open','Investigating','Resolved','Closed')),
    description text NOT NULL,
    reported_at timestamptz NOT NULL DEFAULT now(),
    resolved_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reported_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_on_trip_expenses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    reported_by_user_id uuid NOT NULL,
    amount numeric(12,2) NOT NULL CHECK (amount > 0),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    description text NOT NULL,
    status text NOT NULL DEFAULT 'Submitted' CHECK (status IN ('Submitted','Approved','Rejected','Paid')),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reported_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_feedback (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    traveler_id uuid,
    rating integer NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment text,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, traveler_id) REFERENCES tourism_travelers(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX tourism_departures_tenant_start_status_idx ON tourism_departures(tenant_id, starts_on, status);
CREATE INDEX tourism_leads_owner_stage_idx ON tourism_leads(tenant_id, owner_user_id, stage, updated_at DESC);
CREATE INDEX tourism_quotes_owner_expiry_idx ON tourism_quotes(tenant_id, owner_user_id, status, expires_at);
CREATE INDEX tourism_bookings_owner_departure_idx ON tourism_bookings(tenant_id, owner_user_id, departure_id, status);
CREATE INDEX tourism_assignments_departure_staff_idx ON tourism_resource_assignments(tenant_id, departure_id, staff_member_id);
CREATE INDEX tourism_supplier_lines_departure_status_idx ON tourism_departure_supplier_lines(tenant_id, departure_id, status);
CREATE UNIQUE INDEX tourism_bookings_quote_once_idx
    ON tourism_bookings(tenant_id, quote_id) WHERE quote_id IS NOT NULL;

CREATE OR REPLACE FUNCTION write_tourism_settings_audit_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_actor_user uuid;
    v_actor_ip inet;
BEGIN
    BEGIN v_actor_user := NULLIF(current_setting('app.current_user_id', TRUE), '')::uuid;
    EXCEPTION WHEN OTHERS THEN v_actor_user := NULL; END;
    BEGIN v_actor_ip := NULLIF(current_setting('app.current_ip', TRUE), '')::inet;
    EXCEPTION WHEN OTHERS THEN v_actor_ip := NULL; END;
    IF TG_OP = 'DELETE' THEN
        INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip, old_data)
        VALUES (OLD.tenant_id, TG_TABLE_NAME, OLD.tenant_id, TG_OP, v_actor_user, v_actor_ip, to_jsonb(OLD));
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip, old_data, new_data)
        VALUES (NEW.tenant_id, TG_TABLE_NAME, NEW.tenant_id, TG_OP, v_actor_user, v_actor_ip, to_jsonb(OLD), to_jsonb(NEW));
        RETURN NEW;
    END IF;
    INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip, new_data)
    VALUES (NEW.tenant_id, TG_TABLE_NAME, NEW.tenant_id, TG_OP, v_actor_user, v_actor_ip, to_jsonb(NEW));
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION write_tourism_traveler_audit_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_actor_user uuid;
    v_actor_ip inet;
    v_old jsonb;
    v_new jsonb;
BEGIN
    BEGIN v_actor_user := NULLIF(current_setting('app.current_user_id', TRUE), '')::uuid;
    EXCEPTION WHEN OTHERS THEN v_actor_user := NULL; END;
    BEGIN v_actor_ip := NULLIF(current_setting('app.current_ip', TRUE), '')::inet;
    EXCEPTION WHEN OTHERS THEN v_actor_ip := NULL; END;
    IF TG_OP <> 'INSERT' THEN
        v_old := to_jsonb(OLD) - ARRAY['date_of_birth','email','phone','passport_number',
            'identity_document_number','emergency_contact_name','emergency_contact_phone'];
    END IF;
    IF TG_OP <> 'DELETE' THEN
        v_new := to_jsonb(NEW) - ARRAY['date_of_birth','email','phone','passport_number',
            'identity_document_number','emergency_contact_name','emergency_contact_phone'];
    END IF;
    INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip, old_data, new_data)
    VALUES (COALESCE(NEW.tenant_id, OLD.tenant_id), TG_TABLE_NAME,
        COALESCE(NEW.id, OLD.id), TG_OP, v_actor_user, v_actor_ip, v_old, v_new);
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

DO $$
DECLARE
    table_name text;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'tourism_tenant_settings','tourism_destinations','tourism_packages','tourism_itinerary_days',
        'tourism_package_rates','tourism_departures','tourism_leads','tourism_quotes','tourism_partners',
        'tourism_bookings','tourism_travelers','tourism_supplier_contracts','tourism_allotments',
        'tourism_departure_supplier_lines','tourism_vehicles','tourism_staff_certifications',
        'tourism_resource_assignments','tourism_vouchers','tourism_incidents',
        'tourism_on_trip_expenses','tourism_feedback'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %I TO app_user', table_name);
        IF table_name = 'tourism_tenant_settings' THEN
            EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_tourism_settings_audit_log()', 'trg_audit_' || table_name, table_name);
        ELSIF table_name = 'tourism_travelers' THEN
            EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_tourism_traveler_audit_log()', 'trg_audit_' || table_name, table_name);
        ELSE
            EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()', 'trg_audit_' || table_name, table_name);
        END IF;
    END LOOP;
END;
$$;
