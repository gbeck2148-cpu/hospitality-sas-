CREATE UNIQUE INDEX uq_journal_entries_tenant_id
    ON journal_entries(tenant_id, id);

CREATE TABLE tourism_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    booking_id uuid NOT NULL,
    original_payment_id uuid,
    idempotency_key uuid NOT NULL,
    journal_entry_id uuid,
    amount numeric(12,2) NOT NULL CHECK (amount > 0),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    payment_type text NOT NULL CHECK (payment_type IN ('Collection','Refund')),
    payment_method text NOT NULL CHECK (payment_method IN ('cash','bank_transfer')),
    reference text,
    status text NOT NULL DEFAULT 'PendingAccounting'
        CHECK (status IN ('PendingAccounting','Recorded')),
    created_at timestamptz NOT NULL DEFAULT now(),
    recorded_at timestamptz,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, booking_id) REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, original_payment_id) REFERENCES tourism_payments(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id) REFERENCES journal_entries(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((payment_type = 'Collection' AND original_payment_id IS NULL)
        OR (payment_type = 'Refund' AND original_payment_id IS NOT NULL)),
    CHECK (payment_method <> 'bank_transfer' OR NULLIF(trim(reference), '') IS NOT NULL)
);

CREATE INDEX tourism_payments_booking_created_idx
    ON tourism_payments(tenant_id, booking_id, created_at);
CREATE INDEX tourism_payments_original_type_status_idx
    ON tourism_payments(tenant_id, original_payment_id, payment_type, status);

ALTER TABLE tourism_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE tourism_payments FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation_select ON tourism_payments
    FOR SELECT USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_insert ON tourism_payments
    FOR INSERT WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_update ON tourism_payments
    FOR UPDATE USING (tenant_id = current_tenant_id())
    WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_delete ON tourism_payments
    FOR DELETE USING (tenant_id = current_tenant_id());
GRANT SELECT, INSERT, UPDATE, DELETE ON tourism_payments TO app_user;

CREATE TRIGGER trg_audit_tourism_payments
    AFTER INSERT OR UPDATE OR DELETE ON tourism_payments
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
