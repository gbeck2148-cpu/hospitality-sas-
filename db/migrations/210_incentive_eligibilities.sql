CREATE TABLE incentive_eligibilities (
    id uuid PRIMARY KEY,
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    target_type varchar(40) NOT NULL,
    target_id uuid NOT NULL,
    incentive_type varchar(24) NOT NULL,
    incentive_id uuid NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT incentive_eligibilities_target_type_check
        CHECK (target_type IN ('MenuItem', 'ReservationPackage', 'TourismPackage')),
    CONSTRAINT incentive_eligibilities_incentive_type_check
        CHECK (
            (incentive_type = 'Promotion' AND incentive_id IS NOT NULL)
            OR (incentive_type = 'LoyaltyProgram' AND incentive_id IS NOT NULL)
            OR (incentive_type = 'Policy' AND incentive_id IS NULL)
            OR (incentive_type IN ('GiftCard', 'GiftCardDisabled') AND incentive_id IS NULL)
        )
);

CREATE UNIQUE INDEX ux_incentive_eligibilities_target_incentive
    ON incentive_eligibilities (tenant_id, target_type, target_id, incentive_type, incentive_id)
    NULLS NOT DISTINCT;

CREATE INDEX ix_incentive_eligibilities_incentive
    ON incentive_eligibilities (tenant_id, incentive_type, incentive_id);
