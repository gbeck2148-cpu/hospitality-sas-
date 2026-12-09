ALTER TABLE finance_budget_versions
    ADD COLUMN baseline_from DATE,
    ADD COLUMN baseline_to DATE,
    ADD COLUMN data_trust_json JSONB NOT NULL DEFAULT '[]'::JSONB,
    ADD COLUMN provisional_acknowledgement TEXT;

ALTER TABLE finance_budget_versions
    ADD CONSTRAINT finance_budget_baseline_range_check
        CHECK ((baseline_from IS NULL AND baseline_to IS NULL) OR
               (baseline_from IS NOT NULL AND baseline_to IS NOT NULL AND baseline_to >= baseline_from)),
    ADD CONSTRAINT finance_budget_acknowledgement_check
        CHECK (provisional_acknowledgement IS NULL OR
               length(trim(provisional_acknowledgement)) BETWEEN 1 AND 1000);

ALTER TABLE finance_planning_scenarios
    ADD COLUMN report_json JSONB NOT NULL DEFAULT '{}'::JSONB;

ALTER TABLE finance_forecasts
    DROP CONSTRAINT IF EXISTS finance_forecasts_method_check,
    DROP CONSTRAINT IF EXISTS finance_forecasts_measure_check,
    ADD CONSTRAINT finance_forecasts_method_check
        CHECK (method IN ('MovingAverage', 'SeasonalTrend', 'BookingPace')),
    ADD CONSTRAINT finance_forecasts_measure_check
        CHECK (measure IN ('Revenue', 'Expense', 'Account', 'Occupancy', 'Covers', 'Purchasing', 'CashFlow'));

ALTER TABLE journal_lines
    ADD COLUMN venue_id UUID,
    ADD COLUMN department_id UUID;

ALTER TABLE journal_lines
    ADD CONSTRAINT journal_lines_tenant_venue_fk
        FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT journal_lines_tenant_department_fk
        FOREIGN KEY (tenant_id, department_id)
        REFERENCES departments(tenant_id, id) ON DELETE RESTRICT;

ALTER TABLE staff_members
        ADD COLUMN department_id UUID,
        ADD CONSTRAINT staff_members_tenant_department_fk
            FOREIGN KEY (tenant_id, department_id)
            REFERENCES departments(tenant_id, id) ON DELETE RESTRICT;

CREATE OR REPLACE FUNCTION validate_staff_department_scope()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE department_venue UUID;
BEGIN
        IF NEW.department_id IS NULL THEN
            RETURN NEW;
        END IF;
        SELECT venue_id INTO department_venue
        FROM departments
        WHERE tenant_id = NEW.tenant_id AND id = NEW.department_id;
        IF department_venue IS NOT NULL AND department_venue <> NEW.venue_id THEN
            RAISE EXCEPTION 'Staff department must belong to the staff member venue.';
        END IF;
        RETURN NEW;
END;
$$;

CREATE TRIGGER staff_members_department_scope_guard
        BEFORE INSERT OR UPDATE OF department_id, venue_id, tenant_id ON staff_members
        FOR EACH ROW EXECUTE FUNCTION validate_staff_department_scope();

ALTER TABLE payroll_line_items
        ADD COLUMN venue_id_snapshot UUID,
        ADD COLUMN department_id_snapshot UUID,
        ADD CONSTRAINT payroll_line_items_tenant_venue_snapshot_fk
            FOREIGN KEY (tenant_id, venue_id_snapshot)
            REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
        ADD CONSTRAINT payroll_line_items_tenant_department_snapshot_fk
            FOREIGN KEY (tenant_id, department_id_snapshot)
            REFERENCES departments(tenant_id, id) ON DELETE RESTRICT;

CREATE OR REPLACE FUNCTION validate_payroll_line_attribution_scope()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE department_venue UUID;
BEGIN
        IF NEW.department_id_snapshot IS NULL THEN
            RETURN NEW;
        END IF;
        SELECT venue_id INTO department_venue
        FROM departments
        WHERE tenant_id = NEW.tenant_id AND id = NEW.department_id_snapshot;
        IF department_venue IS NOT NULL AND NEW.venue_id_snapshot IS DISTINCT FROM department_venue THEN
            RAISE EXCEPTION 'Payroll department snapshot must belong to the payroll venue snapshot.';
        END IF;
        RETURN NEW;
END;
$$;

CREATE TRIGGER payroll_line_items_attribution_scope_guard
        BEFORE INSERT OR UPDATE OF venue_id_snapshot, department_id_snapshot, tenant_id
        ON payroll_line_items
        FOR EACH ROW EXECUTE FUNCTION validate_payroll_line_attribution_scope();

CREATE INDEX journal_lines_department_account_idx
    ON journal_lines (tenant_id, department_id, account_id);
CREATE INDEX journal_lines_venue_account_idx
    ON journal_lines (tenant_id, venue_id, account_id);

CREATE OR REPLACE FUNCTION validate_journal_line_department_scope()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE journal_venue UUID;
DECLARE department_venue UUID;
DECLARE target_venue UUID;
BEGIN
    SELECT venue_id INTO journal_venue
    FROM journal_entries
    WHERE tenant_id = NEW.tenant_id AND id = NEW.journal_entry_id;
    IF NEW.department_id IS NOT NULL THEN
        SELECT venue_id INTO department_venue
        FROM departments
        WHERE tenant_id = NEW.tenant_id AND id = NEW.department_id;
    END IF;
    target_venue := COALESCE(NEW.venue_id, department_venue, journal_venue);
    IF journal_venue IS NOT NULL AND target_venue IS DISTINCT FROM journal_venue THEN
        RAISE EXCEPTION 'Journal line venue must match the journal venue.';
    END IF;
    IF department_venue IS NOT NULL AND department_venue IS DISTINCT FROM target_venue THEN
        RAISE EXCEPTION 'Journal line department must belong to the journal venue.';
    END IF;
    NEW.venue_id := target_venue;
    RETURN NEW;
END;
$$;

CREATE TRIGGER journal_lines_department_scope_guard
    BEFORE INSERT OR UPDATE OF venue_id, department_id, journal_entry_id, tenant_id ON journal_lines
    FOR EACH ROW EXECUTE FUNCTION validate_journal_line_department_scope();
