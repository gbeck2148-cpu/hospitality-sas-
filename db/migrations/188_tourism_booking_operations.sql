CREATE TABLE tourism_booking_cancellation_requests (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    requested_by_user_id uuid NOT NULL,
    completed_by_user_id uuid,
    reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 1000),
    refund_amount numeric(12,2) NOT NULL CHECK (refund_amount >= 0),
    refund_percentage numeric(5,2) NOT NULL CHECK (refund_percentage BETWEEN 0 AND 100),
    policy_snapshot_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    prior_booking_status text NOT NULL CHECK (prior_booking_status IN ('Confirmed','FullyPaid','Amended')),
    status text NOT NULL DEFAULT 'PendingFinance'
        CHECK (status IN ('PendingFinance','Processing','Completed','Rejected')),
    finance_note text,
    requested_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, requested_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, completed_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);
CREATE INDEX tourism_cancellation_booking_status_idx
    ON tourism_booking_cancellation_requests(tenant_id, booking_id, status);

CREATE TABLE tourism_booking_amendments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    changed_by_user_id uuid NOT NULL,
    previous_departure_id uuid NOT NULL,
    new_departure_id uuid NOT NULL,
    previous_total_amount numeric(12,2) NOT NULL CHECK (previous_total_amount >= 0),
    new_total_amount numeric(12,2) NOT NULL CHECK (new_total_amount >= 0),
    traveler_count integer NOT NULL CHECK (traveler_count > 0),
    reason text NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 1000),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, changed_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, previous_departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, new_departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT
);
CREATE INDEX tourism_amendments_booking_created_idx
    ON tourism_booking_amendments(tenant_id, booking_id, created_at DESC);

ALTER TABLE tourism_bookings DROP CONSTRAINT tourism_bookings_status_check;
ALTER TABLE tourism_bookings ADD CONSTRAINT tourism_bookings_status_check
    CHECK (status IN ('Pending','Confirmed','FullyPaid','Amended','CancellationRequested','Cancelled','Completed','NoShow'));

ALTER TABLE tourism_payments ADD COLUMN cancellation_request_id uuid;
ALTER TABLE tourism_payments
    ADD CONSTRAINT tourism_payments_cancellation_request_fk
    FOREIGN KEY (tenant_id, cancellation_request_id)
    REFERENCES tourism_booking_cancellation_requests(tenant_id, id) ON DELETE RESTRICT;
ALTER TABLE tourism_payments
    ADD CONSTRAINT tourism_refund_cancellation_link_check
    CHECK ((payment_type = 'Collection' AND cancellation_request_id IS NULL)
        OR (payment_type = 'Refund' AND cancellation_request_id IS NOT NULL));

CREATE TABLE tourism_traveler_checkins (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    traveler_id uuid NOT NULL,
    departure_id uuid NOT NULL,
    recorded_by_user_id uuid NOT NULL,
    status text NOT NULL CHECK (status IN ('CheckedIn','NoShow')),
    recorded_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, traveler_id),
    FOREIGN KEY (tenant_id, traveler_id) REFERENCES tourism_travelers(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, recorded_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_stop_completions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    day_number integer NOT NULL CHECK (day_number > 0),
    activity_index integer NOT NULL CHECK (activity_index >= 0),
    completed_by_user_id uuid NOT NULL,
    completed_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, departure_id, day_number, activity_index),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, completed_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

DO $$
DECLARE table_name text;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'tourism_booking_cancellation_requests','tourism_booking_amendments',
        'tourism_traveler_checkins','tourism_stop_completions'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %I TO app_user', table_name);
        EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()', 'trg_audit_' || table_name, table_name);
    END LOOP;
END;
$$;
