ALTER TABLE tourism_partners
    ADD COLUMN supplier_id uuid;

ALTER TABLE tourism_partners
    ADD CONSTRAINT tourism_partners_supplier_fk
        FOREIGN KEY (tenant_id, supplier_id) REFERENCES suppliers(tenant_id, id) ON DELETE RESTRICT;

ALTER TABLE tourism_bookings
    ADD COLUMN traveler_count integer NOT NULL DEFAULT 1,
    ADD COLUMN partner_commission_percentage_snapshot numeric(5,2),
    ADD COLUMN idempotency_key uuid,
    ADD COLUMN request_hash text;

UPDATE tourism_bookings booking
SET traveler_count = GREATEST(COALESCE(lead.traveler_count, 1), 1),
    partner_commission_percentage_snapshot = NULL
FROM tourism_quotes quote
JOIN tourism_leads lead
    ON lead.tenant_id = quote.tenant_id
   AND lead.id = quote.lead_id
WHERE booking.tenant_id = quote.tenant_id
  AND booking.quote_id = quote.id;

UPDATE tourism_bookings booking
SET partner_commission_percentage_snapshot = partner.commission_percentage
FROM tourism_partners partner
WHERE partner.tenant_id = booking.tenant_id
  AND partner.id = booking.partner_id;

ALTER TABLE tourism_bookings
    ADD CONSTRAINT tourism_bookings_traveler_count_check
        CHECK (traveler_count BETWEEN 1 AND 100),
    ADD CONSTRAINT tourism_bookings_partner_commission_snapshot_check
        CHECK (partner_commission_percentage_snapshot IS NULL
            OR partner_commission_percentage_snapshot BETWEEN 0 AND 100),
    ADD CONSTRAINT tourism_bookings_idempotency_pair_check
        CHECK ((idempotency_key IS NULL) = (request_hash IS NULL));

CREATE UNIQUE INDEX tourism_bookings_tenant_idempotency_uq
    ON tourism_bookings(tenant_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

ALTER TABLE tourism_staff_certifications
    ADD COLUMN created_by_user_id uuid,
    ADD COLUMN revoked_by_user_id uuid,
    ADD COLUMN revoked_at timestamptz,
    ADD CONSTRAINT tourism_staff_certifications_created_by_fk
        FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT tourism_staff_certifications_revoked_by_fk
        FOREIGN KEY (tenant_id, revoked_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT;

ALTER TABLE tourism_on_trip_expenses
    ADD COLUMN base_amount numeric(18,4),
    ADD COLUMN finance_note text,
    ADD COLUMN reviewed_by_user_id uuid,
    ADD COLUMN reviewed_at timestamptz,
    ADD COLUMN journal_entry_id uuid;

ALTER TABLE tourism_on_trip_expenses
    DROP CONSTRAINT tourism_on_trip_expenses_status_check,
    ADD CONSTRAINT tourism_on_trip_expenses_status_check
        CHECK (status IN ('Submitted','Reviewing','Approved','Rejected','Paid')),
    ADD CONSTRAINT tourism_on_trip_expenses_reviewed_by_fk
        FOREIGN KEY (tenant_id, reviewed_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT tourism_on_trip_expenses_journal_fk
        FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT tourism_on_trip_expenses_base_amount_check
        CHECK (base_amount IS NULL OR base_amount > 0),
    ADD CONSTRAINT tourism_on_trip_expenses_finance_note_check
        CHECK (finance_note IS NULL OR char_length(finance_note) <= 500);

CREATE TABLE tourism_partner_users (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    partner_id uuid NOT NULL,
    user_account_id uuid NOT NULL,
    created_by_user_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, partner_id) REFERENCES tourism_partners(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, user_account_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE UNIQUE INDEX tourism_partner_users_active_user_uq
    ON tourism_partner_users(tenant_id, user_account_id)
    WHERE revoked_at IS NULL;
CREATE INDEX tourism_partner_users_partner_active_idx
    ON tourism_partner_users(tenant_id, partner_id, user_account_id)
    WHERE revoked_at IS NULL;

CREATE TABLE tourism_supplier_payables (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    supplier_line_id uuid NOT NULL,
    ap_invoice_id uuid NOT NULL,
    idempotency_key uuid NOT NULL,
    request_hash text NOT NULL,
    created_by_user_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, ap_invoice_id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, supplier_line_id)
        REFERENCES tourism_departure_supplier_lines(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, ap_invoice_id)
        REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (char_length(request_hash) = 64)
);

CREATE INDEX tourism_supplier_payables_line_idx
    ON tourism_supplier_payables(tenant_id, supplier_line_id);

CREATE TABLE tourism_commission_statements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    partner_id uuid NOT NULL,
    departure_id uuid NOT NULL,
    ap_invoice_id uuid NOT NULL,
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    commissionable_amount numeric(18,4) NOT NULL CHECK (commissionable_amount > 0),
    commission_amount numeric(18,4) NOT NULL CHECK (commission_amount > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, partner_id, departure_id),
    UNIQUE (tenant_id, ap_invoice_id),
    FOREIGN KEY (tenant_id, partner_id) REFERENCES tourism_partners(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, ap_invoice_id) REFERENCES ap_invoices(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_commission_lines (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    statement_id uuid NOT NULL,
    booking_id uuid NOT NULL,
    commissionable_amount numeric(18,4) NOT NULL CHECK (commissionable_amount > 0),
    commission_percentage numeric(5,2) NOT NULL CHECK (commission_percentage BETWEEN 0 AND 100),
    commission_amount numeric(18,4) NOT NULL CHECK (commission_amount > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, statement_id, booking_id),
    FOREIGN KEY (tenant_id, statement_id)
        REFERENCES tourism_commission_statements(tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, booking_id)
        REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_accounting_settings (
    tenant_id uuid PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
    revenue_account_id uuid NOT NULL,
    deposit_liability_account_id uuid NOT NULL,
    supplier_expense_account_id uuid NOT NULL,
    commission_expense_account_id uuid NOT NULL,
    payable_account_id uuid NOT NULL,
    on_trip_expense_account_id uuid NOT NULL,
    on_trip_expense_payable_account_id uuid NOT NULL,
    updated_by_user_id uuid NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (tenant_id, revenue_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, deposit_liability_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, supplier_expense_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, commission_expense_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, payable_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, on_trip_expense_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, on_trip_expense_payable_account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, updated_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE tourism_departure_closes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    departure_id uuid NOT NULL,
    journal_entry_id uuid NOT NULL,
    idempotency_key uuid NOT NULL,
    request_hash text NOT NULL,
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    revenue_recognized numeric(18,4) NOT NULL CHECK (revenue_recognized > 0),
    supplier_costs numeric(18,4) NOT NULL DEFAULT 0 CHECK (supplier_costs >= 0),
    commission_costs numeric(18,4) NOT NULL DEFAULT 0 CHECK (commission_costs >= 0),
    on_trip_expenses numeric(18,4) NOT NULL DEFAULT 0 CHECK (on_trip_expenses >= 0),
    net_margin numeric(18,4) NOT NULL,
    closed_by_user_id uuid NOT NULL,
    closed_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, departure_id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, departure_id) REFERENCES tourism_departures(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, closed_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (char_length(request_hash) = 64)
);

CREATE INDEX tourism_commission_lines_booking_idx
    ON tourism_commission_lines(tenant_id, booking_id);
CREATE INDEX tourism_departure_closes_closed_at_idx
    ON tourism_departure_closes(tenant_id, closed_at DESC);

DO $$
DECLARE
    table_name text;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'tourism_partner_users',
        'tourism_supplier_payables',
        'tourism_commission_statements',
        'tourism_commission_lines',
        'tourism_accounting_settings',
        'tourism_departure_closes'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %I TO app_user', table_name);
        EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION write_audit_log()',
            'trg_audit_' || table_name, table_name);
    END LOOP;
END;
$$;
