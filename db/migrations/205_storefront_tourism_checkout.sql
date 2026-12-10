ALTER TABLE tourism_bookings
    ADD COLUMN customer_account_id uuid,
    ADD CONSTRAINT tourism_bookings_customer_account_fk
        FOREIGN KEY (tenant_id, customer_account_id)
        REFERENCES customer_accounts(tenant_id, id) ON DELETE RESTRICT;

CREATE INDEX tourism_bookings_tenant_customer_created_idx
    ON tourism_bookings (tenant_id, customer_account_id, created_at DESC)
    WHERE customer_account_id IS NOT NULL;

ALTER TABLE booking_payment_attempts
    ADD COLUMN tourism_booking_id uuid,
    ADD CONSTRAINT booking_payment_attempts_tourism_booking_fk
        FOREIGN KEY (tenant_id, tourism_booking_id)
        REFERENCES tourism_bookings(tenant_id, id) ON DELETE RESTRICT;

ALTER TABLE booking_payment_attempts
    DROP CONSTRAINT ck_booking_payment_attempt_booking_reference,
    ADD CONSTRAINT ck_booking_payment_attempt_booking_reference CHECK (
        (booking_type = 'TableReservation'
            AND reservation_id IS NOT NULL
            AND hotel_reservation_id IS NULL
            AND tourism_booking_id IS NULL)
        OR (booking_type = 'HotelReservation'
            AND reservation_id IS NULL
            AND hotel_reservation_id IS NOT NULL
            AND tourism_booking_id IS NULL)
        OR (booking_type = 'TourismBooking'
            AND reservation_id IS NULL
            AND hotel_reservation_id IS NULL
            AND tourism_booking_id IS NOT NULL)
    );

CREATE INDEX idx_booking_payment_attempts_tourism_booking
    ON booking_payment_attempts (tenant_id, tourism_booking_id)
    WHERE tourism_booking_id IS NOT NULL;
