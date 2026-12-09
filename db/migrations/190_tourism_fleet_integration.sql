ALTER TABLE tourism_resource_assignments
    ADD COLUMN fleet_driver_id uuid,
    ADD COLUMN fleet_vehicle_id uuid,
    ADD COLUMN fleet_reservation_id uuid;

ALTER TABLE tourism_resource_assignments
    DROP CONSTRAINT tourism_resource_assignments_check;
ALTER TABLE tourism_resource_assignments
    ADD CONSTRAINT tourism_resource_assignments_resource_check
    CHECK ((
        (resource_role = 'Guide'
            AND staff_member_id IS NOT NULL
            AND vehicle_id IS NULL
            AND fleet_driver_id IS NULL
            AND fleet_vehicle_id IS NULL)
        OR (resource_role = 'Driver'
            AND vehicle_id IS NULL
            AND fleet_vehicle_id IS NULL
            AND ((staff_member_id IS NOT NULL AND fleet_driver_id IS NULL)
                OR (staff_member_id IS NULL AND fleet_driver_id IS NOT NULL)))
        OR (resource_role = 'Vehicle'
            AND staff_member_id IS NULL
            AND fleet_driver_id IS NULL
            AND ((vehicle_id IS NOT NULL AND fleet_vehicle_id IS NULL)
                OR (vehicle_id IS NULL AND fleet_vehicle_id IS NOT NULL))))
        AND (fleet_reservation_id IS NULL
            OR (resource_role = 'Vehicle' AND fleet_vehicle_id IS NOT NULL))
    );

ALTER TABLE tourism_resource_assignments
    ADD CONSTRAINT tourism_assignments_fleet_driver_fk
        FOREIGN KEY (tenant_id, fleet_driver_id) REFERENCES fleet_drivers(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT tourism_assignments_fleet_vehicle_fk
        FOREIGN KEY (tenant_id, fleet_vehicle_id) REFERENCES fleet_vehicles(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT tourism_assignments_fleet_reservation_fk
        FOREIGN KEY (tenant_id, fleet_reservation_id) REFERENCES fleet_vehicle_reservations(tenant_id, id) ON DELETE RESTRICT;

CREATE UNIQUE INDEX tourism_assignment_fleet_reservation_once_idx
    ON tourism_resource_assignments(tenant_id, fleet_reservation_id)
    WHERE fleet_reservation_id IS NOT NULL;
