ALTER TABLE incentive_eligibilities
    DROP CONSTRAINT IF EXISTS incentive_eligibilities_incentive_type_check;

ALTER TABLE incentive_eligibilities
    ADD CONSTRAINT incentive_eligibilities_incentive_type_check
    CHECK (
        (incentive_type = 'Promotion' AND incentive_id IS NOT NULL)
        OR (incentive_type = 'LoyaltyProgram' AND incentive_id IS NOT NULL)
        OR (incentive_type = 'Policy' AND incentive_id IS NULL)
        OR (incentive_type IN ('GiftCard', 'GiftCardDisabled') AND incentive_id IS NULL)
    );
