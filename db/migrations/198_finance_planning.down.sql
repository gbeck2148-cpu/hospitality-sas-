DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM finance_data_readiness_evidence WHERE result = 'NotApplicable'
    ) THEN
        RAISE EXCEPTION 'Cannot roll back migration 198 while NotApplicable readiness evidence exists.';
    END IF;
END;
$$;

DROP TABLE finance_planning_scenarios;
DROP TABLE finance_forecast_points;
DROP TABLE finance_forecasts;
DROP TABLE finance_budget_approvals;
DROP TABLE finance_budget_events;
DROP TABLE finance_budget_lines;
DROP TABLE finance_budget_versions;

DROP FUNCTION validate_finance_budget_approval();
DROP FUNCTION guard_finance_budget_version_mutation();
DROP FUNCTION guard_finance_budget_line_mutation();
DROP FUNCTION prevent_finance_budget_history_mutation();

ALTER TABLE finance_data_readiness_evidence
    DROP CONSTRAINT finance_data_readiness_evidence_result_check;
ALTER TABLE finance_data_readiness_evidence
    ADD CONSTRAINT finance_data_readiness_evidence_result_check
    CHECK (result IN ('Pass', 'Fail', 'Warning'));
