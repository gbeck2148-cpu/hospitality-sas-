CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_venues_tenant_id_uq ON venues (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_staff_members_tenant_id_uq ON staff_members (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_file_uploads_tenant_id_uq ON file_uploads (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_user_accounts_tenant_id_uq ON user_accounts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_hotel_reservations_tenant_id_uq ON hotel_reservations (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_purchase_orders_tenant_id_uq ON purchase_orders (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_receipts_tenant_id_uq ON purchase_order_receipts (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_shift_assignments_tenant_id_uq ON shift_assignments (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_folio_charges_tenant_id_uq ON folio_charges (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_suppliers_tenant_id_uq ON suppliers (tenant_id, id);
CREATE UNIQUE INDEX IF NOT EXISTS fleet_ref_inventory_items_tenant_id_uq ON inventory_items (tenant_id, id);

CREATE TABLE fleet_vehicles (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    home_venue_id UUID NULL,
    registration TEXT NOT NULL,
    vin TEXT NULL,
    make TEXT NOT NULL,
    model TEXT NOT NULL,
    model_year SMALLINT NULL CHECK (model_year BETWEEN 1886 AND 2200),
    vehicle_type TEXT NOT NULL CHECK (vehicle_type IN ('Shuttle','Van','Car','Truck','Motorbike','Other')),
    fuel_type TEXT NOT NULL CHECK (fuel_type IN ('Petrol','Diesel','Electric','Hybrid','Other')),
    ownership TEXT NOT NULL CHECK (ownership IN ('Owned','Leased','Rented','ThirdParty')),
    status TEXT NOT NULL DEFAULT 'Active' CHECK (status IN ('Active','InMaintenance','OutOfService','Disposed')),
    seating_capacity SMALLINT NULL CHECK (seating_capacity >= 0),
    load_capacity_kg NUMERIC(12,3) NULL CHECK (load_capacity_kg >= 0),
    odometer_km NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (odometer_km >= 0),
    engine_hours NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (engine_hours >= 0),
    tank_capacity_litres NUMERIC(12,3) NULL CHECK (tank_capacity_litres > 0),
    acquisition_cost NUMERIC(18,2) NULL CHECK (acquisition_cost >= 0),
    acquired_on DATE NULL,
    fixed_asset_id UUID NULL,
    telematics_device_id TEXT NULL,
    cost_centre_code TEXT NULL,
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, home_venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    UNIQUE (tenant_id, registration),
    CHECK (vin IS NULL OR length(vin) BETWEEN 1 AND 64)
);

CREATE UNIQUE INDEX fleet_vehicles_tenant_vin_uq
    ON fleet_vehicles (tenant_id, vin) WHERE vin IS NOT NULL;
CREATE UNIQUE INDEX fleet_vehicles_tenant_registration_normalized_uq
    ON fleet_vehicles (tenant_id, UPPER(BTRIM(registration)));
CREATE INDEX fleet_vehicles_tenant_venue_status_idx
    ON fleet_vehicles (tenant_id, home_venue_id, status);

CREATE TABLE fleet_drivers (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    staff_member_id UUID NULL,
    external_name TEXT NULL,
    external_contractor_reference TEXT NULL,
    licence_class TEXT NOT NULL,
    licence_number_ciphertext TEXT NOT NULL,
    licence_expires_on DATE NOT NULL,
    endorsements_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    vehicle_qualifications_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    status TEXT NOT NULL DEFAULT 'Active' CHECK (status IN ('Active','Suspended','Inactive')),
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, staff_member_id) REFERENCES staff_members(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    UNIQUE (tenant_id, staff_member_id),
    CHECK ((staff_member_id IS NOT NULL AND external_name IS NULL)
        OR (staff_member_id IS NULL AND NULLIF(BTRIM(external_name), '') IS NOT NULL))
);
CREATE INDEX fleet_drivers_tenant_expiry_idx
    ON fleet_drivers (tenant_id, licence_expires_on, status);

CREATE TABLE fleet_compliance_documents (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NULL,
    driver_id UUID NULL,
    document_type TEXT NOT NULL CHECK (document_type IN ('Insurance','Registration','Inspection','Permit','DriverLicence','Medical','Training','Other')),
    issuer TEXT NOT NULL,
    document_number TEXT NOT NULL,
    effective_on DATE NOT NULL,
    expires_on DATE NOT NULL,
    file_upload_id UUID NULL,
    renewal_status TEXT NOT NULL DEFAULT 'Current' CHECK (renewal_status IN ('Current','Due','Expired','Renewed')),
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (expires_on >= effective_on),
    CHECK ((vehicle_id IS NOT NULL) <> (driver_id IS NOT NULL)),
    FOREIGN KEY (tenant_id, file_upload_id) REFERENCES file_uploads(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE CASCADE
);
CREATE INDEX fleet_documents_vehicle_expiry_idx ON fleet_compliance_documents (tenant_id, vehicle_id, expires_on);
CREATE INDEX fleet_documents_driver_expiry_idx ON fleet_compliance_documents (tenant_id, driver_id, expires_on);

CREATE TABLE fleet_vehicle_reservations (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    driver_id UUID NULL,
    venue_id UUID NULL,
    department TEXT NOT NULL DEFAULT '',
    purpose TEXT NOT NULL,
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'Reserved' CHECK (status IN ('Reserved','Cancelled','Completed')),
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (ends_at > starts_at),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key)
);
ALTER TABLE fleet_vehicle_reservations
    ADD CONSTRAINT fleet_reservations_vehicle_no_overlap
    EXCLUDE USING gist (tenant_id WITH =, vehicle_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&)
    WHERE (status = 'Reserved');
ALTER TABLE fleet_vehicle_reservations
    ADD CONSTRAINT fleet_reservations_driver_no_overlap
    EXCLUDE USING gist (tenant_id WITH =, driver_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&)
    WHERE (status = 'Reserved' AND driver_id IS NOT NULL);
CREATE INDEX fleet_reservations_tenant_time_idx ON fleet_vehicle_reservations (tenant_id, starts_at, ends_at);

CREATE TABLE fleet_trips (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID NULL,
    vehicle_id UUID NOT NULL,
    driver_id UUID NOT NULL,
    reservation_id UUID NULL,
    purpose TEXT NOT NULL CHECK (purpose IN ('GuestTransfer','Delivery','SupplierPickup','StaffTransport','Maintenance','Other')),
    origin TEXT NOT NULL,
    destination TEXT NOT NULL,
    planned_start_at TIMESTAMPTZ NOT NULL,
    planned_end_at TIMESTAMPTZ NULL,
    actual_start_at TIMESTAMPTZ NULL,
    actual_end_at TIMESTAMPTZ NULL,
    start_odometer_km NUMERIC(14,3) NOT NULL CHECK (start_odometer_km >= 0),
    end_odometer_km NUMERIC(14,3) NULL CHECK (end_odometer_km >= start_odometer_km),
    passenger_count NUMERIC(8,2) NULL CHECK (passenger_count >= 0),
    load_kg NUMERIC(12,3) NULL CHECK (load_kg >= 0),
    hotel_reservation_id UUID NULL,
    purchase_order_id UUID NULL,
    goods_receipt_id UUID NULL,
    shift_assignment_id UUID NULL,
    is_complimentary BOOLEAN NOT NULL DEFAULT FALSE,
    folio_charge_id UUID NULL,
    status TEXT NOT NULL DEFAULT 'Planned' CHECK (status IN ('Planned','Dispatched','Completed','Cancelled')),
    idempotency_key UUID NOT NULL,
    request_hash CHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, reservation_id) REFERENCES fleet_vehicle_reservations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, hotel_reservation_id) REFERENCES hotel_reservations(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, purchase_order_id) REFERENCES purchase_orders(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, goods_receipt_id) REFERENCES purchase_order_receipts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, shift_assignment_id) REFERENCES shift_assignments(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, folio_charge_id) REFERENCES folio_charges(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    CHECK (planned_end_at IS NULL OR planned_end_at > planned_start_at),
    CHECK (actual_end_at IS NULL OR actual_start_at IS NOT NULL AND actual_end_at >= actual_start_at)
);
CREATE INDEX fleet_trips_vehicle_start_idx ON fleet_trips (tenant_id, vehicle_id, planned_start_at);
CREATE INDEX fleet_trips_driver_start_idx ON fleet_trips (tenant_id, driver_id, planned_start_at);
CREATE INDEX fleet_trips_source_refs_idx ON fleet_trips (tenant_id, hotel_reservation_id, purchase_order_id);

CREATE TABLE fleet_maintenance_schedules (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    name TEXT NOT NULL,
    interval_days INTEGER NULL CHECK (interval_days > 0),
    interval_km NUMERIC(14,3) NULL CHECK (interval_km > 0),
    interval_engine_hours NUMERIC(14,3) NULL CHECK (interval_engine_hours > 0),
    next_due_on DATE NULL,
    next_due_odometer_km NUMERIC(14,3) NULL CHECK (next_due_odometer_km >= 0),
    next_due_engine_hours NUMERIC(14,3) NULL CHECK (next_due_engine_hours >= 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    idempotency_key UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE CASCADE,
    UNIQUE (tenant_id, idempotency_key),
    CHECK (interval_days IS NOT NULL OR interval_km IS NOT NULL OR interval_engine_hours IS NOT NULL)
);
CREATE INDEX fleet_maintenance_schedule_due_idx
    ON fleet_maintenance_schedules (tenant_id, next_due_on, next_due_odometer_km, next_due_engine_hours)
    WHERE is_active;

CREATE TABLE fleet_odometer_readings (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    trip_id UUID NULL,
    odometer_km NUMERIC(14,3) NOT NULL CHECK (odometer_km >= 0),
    engine_hours NUMERIC(14,3) NOT NULL CHECK (engine_hours >= 0),
    source TEXT NOT NULL,
    idempotency_key UUID NULL,
    recorded_by_user_id UUID NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_correction BOOLEAN NOT NULL DEFAULT FALSE,
    approval_request_id UUID NULL,
    correction_reason TEXT NULL,
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, trip_id) REFERENCES fleet_trips(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, recorded_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (NOT is_correction OR (approval_request_id IS NOT NULL AND NULLIF(BTRIM(correction_reason), '') IS NOT NULL))
);
CREATE UNIQUE INDEX fleet_odometer_readings_idempotency_uq
    ON fleet_odometer_readings (tenant_id, idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE INDEX fleet_odometer_vehicle_recorded_idx ON fleet_odometer_readings (tenant_id, vehicle_id, recorded_at DESC);

CREATE TABLE fleet_fuel_transactions (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    driver_id UUID NULL,
    trip_id UUID NULL,
    purchased_at TIMESTAMPTZ NOT NULL,
    station TEXT NOT NULL,
    card_reference TEXT NULL,
    litres NUMERIC(12,3) NOT NULL CHECK (litres > 0),
    unit_price NUMERIC(18,4) NOT NULL CHECK (unit_price >= 0),
    total_cost NUMERIC(18,2) NOT NULL CHECK (total_cost >= 0),
    odometer_km NUMERIC(14,3) NOT NULL CHECK (odometer_km >= 0),
    currency_code CHAR(3) NOT NULL,
    anomaly_flags_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    idempotency_key UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, trip_id) REFERENCES fleet_trips(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, idempotency_key)
);
CREATE INDEX fleet_fuel_vehicle_date_idx ON fleet_fuel_transactions (tenant_id, vehicle_id, purchased_at DESC);

CREATE TABLE fleet_work_orders (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    supplier_id UUID NULL,
    work_order_type TEXT NOT NULL CHECK (work_order_type IN ('Preventive','Corrective','Inspection','AccidentRepair','Tyre','Service')),
    status TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN ('Draft','Submitted','Approved','InProgress','Completed','Cancelled')),
    description TEXT NOT NULL,
    downtime_started_at TIMESTAMPTZ NULL,
    downtime_ended_at TIMESTAMPTZ NULL,
    parts_cost NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (parts_cost >= 0),
    labour_cost NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (labour_cost >= 0),
    purchase_order_id UUID NULL,
    approval_request_id UUID NULL,
    idempotency_key UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, supplier_id) REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, purchase_order_id) REFERENCES purchase_orders(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    CHECK (downtime_ended_at IS NULL OR downtime_started_at IS NOT NULL AND downtime_ended_at >= downtime_started_at)
);
CREATE INDEX fleet_work_orders_vehicle_status_idx ON fleet_work_orders (tenant_id, vehicle_id, status);

CREATE TABLE fleet_work_order_lines (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    work_order_id UUID NOT NULL,
    inventory_item_id UUID NULL,
    line_type TEXT NOT NULL CHECK (line_type IN ('Part','Labour','Other')),
    description TEXT NOT NULL,
    quantity NUMERIC(12,3) NOT NULL CHECK (quantity > 0),
    unit_cost NUMERIC(18,4) NOT NULL CHECK (unit_cost >= 0),
    line_total NUMERIC(18,2) NOT NULL CHECK (line_total >= 0),
    FOREIGN KEY (tenant_id, work_order_id) REFERENCES fleet_work_orders(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, inventory_item_id) REFERENCES inventory_items(tenant_id, id) ON DELETE RESTRICT
);
CREATE INDEX fleet_work_order_lines_order_idx ON fleet_work_order_lines (tenant_id, work_order_id);

CREATE TABLE fleet_defect_reports (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    driver_id UUID NOT NULL,
    trip_id UUID NULL,
    severity TEXT NOT NULL DEFAULT 'Normal' CHECK (severity IN ('Low','Normal','High','Critical')),
    description TEXT NOT NULL,
    work_order_id UUID NULL,
    idempotency_key UUID NOT NULL,
    reported_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, trip_id) REFERENCES fleet_trips(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, work_order_id) REFERENCES fleet_work_orders(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, idempotency_key)
);

CREATE TABLE fleet_incidents (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    vehicle_id UUID NOT NULL,
    driver_id UUID NULL,
    trip_id UUID NULL,
    incident_type TEXT NOT NULL,
    description TEXT NOT NULL,
    cost NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (cost >= 0),
    recovery_policy TEXT NOT NULL DEFAULT 'NoRecovery' CHECK (recovery_policy IN ('NoRecovery','InsuranceClaim','PayrollRecoveryPendingApproval')),
    status TEXT NOT NULL DEFAULT 'Open' CHECK (status IN ('Open','UnderReview','Resolved','Closed')),
    approval_request_id UUID NULL,
    idempotency_key UUID NOT NULL,
    occurred_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, trip_id) REFERENCES fleet_trips(tenant_id, id) ON DELETE RESTRICT,
    UNIQUE (tenant_id, idempotency_key)
);

CREATE TABLE fleet_audit_events (
    id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    actor_user_id UUID NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id UUID NOT NULL,
    action TEXT NOT NULL,
    before_values JSONB NULL,
    after_values JSONB NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (tenant_id, actor_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);
CREATE INDEX fleet_audit_entity_idx ON fleet_audit_events (tenant_id, entity_type, entity_id, created_at);

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'fleet_vehicles','fleet_drivers','fleet_compliance_documents',
        'fleet_vehicle_reservations','fleet_trips','fleet_odometer_readings',
        'fleet_maintenance_schedules','fleet_fuel_transactions','fleet_work_orders',
        'fleet_work_order_lines','fleet_defect_reports',
        'fleet_incidents','fleet_audit_events'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION prevent_fleet_audit_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Fleet audit and reading history records are append-only';
END;
$$;
CREATE TRIGGER fleet_audit_events_append_only
    BEFORE UPDATE OR DELETE ON fleet_audit_events
    FOR EACH ROW EXECUTE FUNCTION prevent_fleet_audit_mutation();

CREATE OR REPLACE FUNCTION prevent_fleet_odometer_regression()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.odometer_km < OLD.odometer_km OR NEW.engine_hours < OLD.engine_hours THEN
        RAISE EXCEPTION 'Fleet odometer and engine-hour readings cannot decrease without an approved correction';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER fleet_vehicles_monotonic_readings
    BEFORE UPDATE OF odometer_km, engine_hours ON fleet_vehicles
    FOR EACH ROW EXECUTE FUNCTION prevent_fleet_odometer_regression();

CREATE TRIGGER fleet_odometer_readings_append_only
    BEFORE UPDATE OR DELETE ON fleet_odometer_readings
    FOR EACH ROW EXECUTE FUNCTION prevent_fleet_audit_mutation();
