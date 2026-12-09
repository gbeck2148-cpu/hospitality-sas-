DROP TRIGGER journal_lines_department_scope_guard ON journal_lines;
DROP FUNCTION validate_journal_line_department_scope();
DROP INDEX journal_lines_department_account_idx;
DROP INDEX journal_lines_venue_account_idx;
DROP TRIGGER staff_members_department_scope_guard ON staff_members;
DROP FUNCTION validate_staff_department_scope();
DROP TRIGGER payroll_line_items_attribution_scope_guard ON payroll_line_items;
DROP FUNCTION validate_payroll_line_attribution_scope();
ALTER TABLE payroll_line_items
    DROP CONSTRAINT payroll_line_items_tenant_venue_snapshot_fk,
    DROP CONSTRAINT payroll_line_items_tenant_department_snapshot_fk,
    DROP COLUMN venue_id_snapshot,
    DROP COLUMN department_id_snapshot;
ALTER TABLE staff_members
    DROP CONSTRAINT staff_members_tenant_department_fk,
    DROP COLUMN department_id;
ALTER TABLE journal_lines
    DROP CONSTRAINT journal_lines_tenant_department_fk,
    DROP CONSTRAINT journal_lines_tenant_venue_fk,
    DROP COLUMN department_id,
    DROP COLUMN venue_id;

ALTER TABLE finance_forecasts
    DROP CONSTRAINT finance_forecasts_method_check,
    DROP CONSTRAINT finance_forecasts_measure_check,
    ADD CONSTRAINT finance_forecasts_method_check
        CHECK (method IN ('MovingAverage', 'SeasonalTrend')),
    ADD CONSTRAINT finance_forecasts_measure_check
        CHECK (length(trim(measure)) BETWEEN 1 AND 60);

ALTER TABLE finance_planning_scenarios DROP COLUMN report_json;
ALTER TABLE finance_budget_versions
    DROP CONSTRAINT finance_budget_baseline_range_check,
    DROP CONSTRAINT finance_budget_acknowledgement_check,
    DROP COLUMN baseline_from,
    DROP COLUMN baseline_to,
    DROP COLUMN data_trust_json,
    DROP COLUMN provisional_acknowledgement;
