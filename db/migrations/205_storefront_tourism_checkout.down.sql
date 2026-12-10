DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM booking_payment_attempts WHERE tourism_booking_id IS NOT NULL)
        OR EXISTS (SELECT 1 FROM tourism_bookings WHERE customer_account_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Cannot roll back storefront tourism checkout while customer bookings or payments exist';
    END IF;
END;
$$;

ALTER TABLE booking_payment_attempts
    DROP CONSTRAINT ck_booking_payment_attempt_booking_reference,
    ADD CONSTRAINT ck_booking_payment_attempt_booking_reference CHECK (
        (booking_type = 'TableReservation' AND reservation_id IS NOT NULL AND hotel_reservation_id IS NULL)
        OR (booking_type = 'HotelReservation' AND hotel_reservation_id IS NOT NULL AND reservation_id IS NULL)
    );
ALTER TABLE booking_payment_attempts
    DROP CONSTRAINT booking_payment_attempts_tourism_booking_fk,
    DROP COLUMN tourism_booking_id;
DROP INDEX tourism_bookings_tenant_customer_created_idx;
ALTER TABLE tourism_bookings
    DROP CONSTRAINT tourism_bookings_customer_account_fk,
    DROP COLUMN customer_account_id;
