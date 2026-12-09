DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM tourism_resource_assignments
        WHERE fleet_driver_id IS NOT NULL
            OR fleet_vehicle_id IS NOT NULL
            OR fleet_reservation_id IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Cannot roll back tourism Fleet integration while assignments reference Fleet resources.';
    END IF;
END;
$$;

DROP INDEX IF EXISTS tourism_assignment_fleet_reservation_once_idx;
ALTER TABLE tourism_resource_assignments
    DROP CONSTRAINT IF EXISTS tourism_assignments_fleet_reservation_fk,
    DROP CONSTRAINT IF EXISTS tourism_assignments_fleet_vehicle_fk,
    DROP CONSTRAINT IF EXISTS tourism_assignments_fleet_driver_fk,
    DROP CONSTRAINT IF EXISTS tourism_resource_assignments_resource_check;
ALTER TABLE tourism_resource_assignments
    ADD CONSTRAINT tourism_resource_assignments_check
    CHECK (staff_member_id IS NOT NULL OR vehicle_id IS NOT NULL);
ALTER TABLE tourism_resource_assignments
    DROP COLUMN IF EXISTS fleet_reservation_id,
    DROP COLUMN IF EXISTS fleet_vehicle_id,
    DROP COLUMN IF EXISTS fleet_driver_id;
