DROP TABLE tourism_departure_closes;
DROP TABLE tourism_accounting_settings;
DROP TABLE tourism_commission_lines;
DROP TABLE tourism_commission_statements;
DROP TABLE tourism_supplier_payables;
DROP TABLE tourism_partner_users;

ALTER TABLE tourism_on_trip_expenses
    DROP CONSTRAINT tourism_on_trip_expenses_finance_note_check,
    DROP CONSTRAINT tourism_on_trip_expenses_base_amount_check,
    DROP CONSTRAINT tourism_on_trip_expenses_journal_fk,
    DROP CONSTRAINT tourism_on_trip_expenses_reviewed_by_fk,
    DROP CONSTRAINT tourism_on_trip_expenses_status_check;

UPDATE tourism_on_trip_expenses
SET status = 'Submitted'
WHERE status = 'Reviewing';

ALTER TABLE tourism_on_trip_expenses
    ADD CONSTRAINT tourism_on_trip_expenses_status_check
        CHECK (status IN ('Submitted','Approved','Rejected','Paid'));

ALTER TABLE tourism_on_trip_expenses
    DROP COLUMN journal_entry_id,
    DROP COLUMN reviewed_at,
    DROP COLUMN reviewed_by_user_id,
    DROP COLUMN finance_note,
    DROP COLUMN base_amount;

ALTER TABLE tourism_staff_certifications
    DROP CONSTRAINT tourism_staff_certifications_revoked_by_fk,
    DROP CONSTRAINT tourism_staff_certifications_created_by_fk,
    DROP COLUMN revoked_at,
    DROP COLUMN revoked_by_user_id,
    DROP COLUMN created_by_user_id;

DROP INDEX tourism_bookings_tenant_idempotency_uq;
ALTER TABLE tourism_bookings
    DROP CONSTRAINT tourism_bookings_idempotency_pair_check,
    DROP CONSTRAINT tourism_bookings_partner_commission_snapshot_check,
    DROP CONSTRAINT tourism_bookings_traveler_count_check,
    DROP COLUMN request_hash,
    DROP COLUMN idempotency_key,
    DROP COLUMN partner_commission_percentage_snapshot,
    DROP COLUMN traveler_count;

ALTER TABLE tourism_partners
    DROP CONSTRAINT tourism_partners_supplier_fk,
    DROP COLUMN supplier_id;
