DROP TABLE IF EXISTS tourism_stop_completions;
DROP TABLE IF EXISTS tourism_traveler_checkins;
ALTER TABLE tourism_payments DROP CONSTRAINT IF EXISTS tourism_refund_cancellation_link_check;
ALTER TABLE tourism_payments DROP CONSTRAINT IF EXISTS tourism_payments_cancellation_request_fk;
ALTER TABLE tourism_payments DROP COLUMN IF EXISTS cancellation_request_id;
ALTER TABLE tourism_bookings DROP CONSTRAINT IF EXISTS tourism_bookings_status_check;
ALTER TABLE tourism_bookings ADD CONSTRAINT tourism_bookings_status_check
    CHECK (status IN ('Pending','Confirmed','FullyPaid','Amended','Cancelled','Completed','NoShow'));
DROP TABLE IF EXISTS tourism_booking_amendments;
DROP TABLE IF EXISTS tourism_booking_cancellation_requests;
