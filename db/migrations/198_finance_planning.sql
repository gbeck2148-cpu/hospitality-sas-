ALTER TABLE finance_data_readiness_evidence
    DROP CONSTRAINT IF EXISTS finance_data_readiness_evidence_result_check;
ALTER TABLE finance_data_readiness_evidence
    ADD CONSTRAINT finance_data_readiness_evidence_result_check
    CHECK (result IN ('Pass', 'Fail', 'Warning', 'NotApplicable'));

CREATE TABLE finance_budget_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID,
    based_on_version_id UUID,
    fiscal_year INTEGER NOT NULL CHECK (fiscal_year BETWEEN 2000 AND 2200),
    version_number INTEGER NOT NULL CHECK (version_number > 0),
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    status TEXT NOT NULL DEFAULT 'Draft'
        CHECK (status IN ('Draft', 'PendingApproval', 'Approved', 'Locked')),
    drivers_json JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_by_user_id UUID NOT NULL,
    approved_by_user_id UUID,
    locked_by_user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    submitted_at TIMESTAMPTZ,
    approved_at TIMESTAMPTZ,
    locked_at TIMESTAMPTZ,
    UNIQUE (tenant_id, id),
    UNIQUE NULLS NOT DISTINCT (tenant_id, venue_id, fiscal_year, version_number),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, based_on_version_id)
        REFERENCES finance_budget_versions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approved_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, locked_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK ((status IN ('Approved', 'Locked')) = (approved_at IS NOT NULL AND approved_by_user_id IS NOT NULL)),
    CHECK ((status = 'Locked') = (locked_at IS NOT NULL AND locked_by_user_id IS NOT NULL))
);

CREATE TABLE finance_budget_lines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    budget_version_id UUID NOT NULL,
    period_start DATE NOT NULL,
    account_id UUID NOT NULL,
    department_id UUID,
    amount NUMERIC(19,4) NOT NULL,
    driver_type TEXT NOT NULL DEFAULT 'Manual'
        CHECK (driver_type IN ('Manual', 'CoversAverageCheck', 'OccupancyAverageRate', 'HoursWageRate')),
    driver_inputs_json JSONB NOT NULL DEFAULT '{}'::JSONB,
    commentary TEXT,
    UNIQUE (tenant_id, id),
    UNIQUE NULLS NOT DISTINCT (tenant_id, budget_version_id, period_start, account_id, department_id),
    FOREIGN KEY (tenant_id, budget_version_id)
        REFERENCES finance_budget_versions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, account_id)
        REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, department_id)
        REFERENCES departments(tenant_id, id) ON DELETE RESTRICT,
    CHECK (EXTRACT(DAY FROM period_start) = 1),
    CHECK (commentary IS NULL OR length(commentary) <= 1000)
);

CREATE TABLE finance_budget_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    budget_version_id UUID NOT NULL,
    actor_user_id UUID NOT NULL,
    event_type TEXT NOT NULL CHECK (length(trim(event_type)) BETWEEN 1 AND 40),
    comment TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, budget_version_id)
        REFERENCES finance_budget_versions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, actor_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE finance_budget_approvals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    budget_version_id UUID NOT NULL,
    approver_user_id UUID NOT NULL,
    decision TEXT NOT NULL CHECK (decision IN ('Approved', 'Rejected')),
    comment TEXT NOT NULL CHECK (length(trim(comment)) BETWEEN 1 AND 1000),
    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, budget_version_id)
        REFERENCES finance_budget_versions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approver_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE finance_forecasts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID,
    account_id UUID,
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    measure TEXT NOT NULL CHECK (length(trim(measure)) BETWEEN 1 AND 60),
    method TEXT NOT NULL CHECK (method IN ('MovingAverage', 'SeasonalTrend')),
    window_size INTEGER NOT NULL CHECK (window_size >= 2),
    horizon INTEGER NOT NULL CHECK (horizon BETWEEN 1 AND 36),
    data_from DATE NOT NULL,
    data_to DATE NOT NULL,
    data_trust_json JSONB NOT NULL,
    method_details_json JSONB NOT NULL,
    accuracy_json JSONB NOT NULL,
    provisional_acknowledgement TEXT,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, account_id) REFERENCES chart_of_accounts(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id) REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (data_to >= data_from),
    CHECK (provisional_acknowledgement IS NULL OR
        length(trim(provisional_acknowledgement)) BETWEEN 1 AND 1000)
);

CREATE TABLE finance_forecast_points (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    forecast_id UUID NOT NULL,
    period_start DATE NOT NULL,
    estimate NUMERIC(19,4) NOT NULL,
    lower_bound NUMERIC(19,4) NOT NULL,
    upper_bound NUMERIC(19,4) NOT NULL,
    backtest_actual NUMERIC(19,4),
    backtest_estimate NUMERIC(19,4),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, forecast_id, period_start),
    FOREIGN KEY (tenant_id, forecast_id)
        REFERENCES finance_forecasts(tenant_id, id) ON DELETE RESTRICT,
    CHECK (lower_bound <= estimate AND estimate <= upper_bound)
);

CREATE TABLE finance_planning_scenarios (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id UUID,
    base_budget_version_id UUID NOT NULL,
    name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 160),
    assumptions_json JSONB NOT NULL,
    created_by_user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, venue_id) REFERENCES venues(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, base_budget_version_id)
        REFERENCES finance_budget_versions(tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX finance_budget_versions_scope_idx
    ON finance_budget_versions(tenant_id, fiscal_year, venue_id, status);
CREATE INDEX finance_budget_lines_period_idx
    ON finance_budget_lines(tenant_id, budget_version_id, period_start, account_id);
CREATE INDEX finance_forecasts_scope_idx
    ON finance_forecasts(tenant_id, venue_id, created_at DESC);

CREATE OR REPLACE FUNCTION prevent_finance_budget_history_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Finance budget events and approvals are append-only.';
END;
$$;

CREATE TRIGGER finance_budget_events_immutable
    BEFORE UPDATE OR DELETE ON finance_budget_events
    FOR EACH ROW EXECUTE FUNCTION prevent_finance_budget_history_mutation();
CREATE TRIGGER finance_budget_approvals_immutable
    BEFORE UPDATE OR DELETE ON finance_budget_approvals
    FOR EACH ROW EXECUTE FUNCTION prevent_finance_budget_history_mutation();

CREATE OR REPLACE FUNCTION guard_finance_budget_line_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE version_status TEXT;
DECLARE target_tenant UUID;
DECLARE target_id UUID;
BEGIN
    target_tenant := CASE WHEN TG_OP = 'DELETE' THEN OLD.tenant_id ELSE NEW.tenant_id END;
    target_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.budget_version_id ELSE NEW.budget_version_id END;
    SELECT status INTO version_status FROM finance_budget_versions
    WHERE tenant_id = target_tenant AND id = target_id FOR UPDATE;
    IF version_status IS DISTINCT FROM 'Draft' THEN
        RAISE EXCEPTION 'Budget lines can only be changed while the version is Draft.';
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER finance_budget_lines_draft_only
    BEFORE INSERT OR UPDATE OR DELETE ON finance_budget_lines
    FOR EACH ROW EXECUTE FUNCTION guard_finance_budget_line_mutation();

CREATE OR REPLACE FUNCTION guard_finance_budget_version_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Budget versions are retained; create a new version instead.';
    END IF;
    IF (NEW.tenant_id, NEW.venue_id, NEW.based_on_version_id, NEW.fiscal_year,
        NEW.version_number, NEW.name, NEW.drivers_json, NEW.created_by_user_id, NEW.created_at)
       IS DISTINCT FROM
       (OLD.tenant_id, OLD.venue_id, OLD.based_on_version_id, OLD.fiscal_year,
        OLD.version_number, OLD.name, OLD.drivers_json, OLD.created_by_user_id, OLD.created_at) THEN
        RAISE EXCEPTION 'Budget version identity and assumptions cannot be changed after creation.';
    END IF;
    IF NEW.status = OLD.status AND OLD.status = 'Draft' THEN
        RETURN NEW;
    END IF;
    IF OLD.status = 'Draft' AND NEW.status = 'PendingApproval' THEN
        RETURN NEW;
    END IF;
    IF OLD.status = 'PendingApproval' AND NEW.status IN ('Draft', 'Approved') THEN
        IF NEW.status = 'Draft' AND NOT EXISTS (
            SELECT 1 FROM finance_budget_approvals approval
            WHERE approval.tenant_id = OLD.tenant_id
              AND approval.budget_version_id = OLD.id
              AND approval.decision = 'Rejected'
        ) THEN
            RAISE EXCEPTION 'A pending budget can return to Draft only after rejection.';
        END IF;
        IF NEW.status = 'Approved' AND NOT EXISTS (
            SELECT 1 FROM finance_budget_approvals approval
            WHERE approval.tenant_id = OLD.tenant_id
              AND approval.budget_version_id = OLD.id
              AND approval.decision = 'Approved'
        ) THEN
            RAISE EXCEPTION 'Approval record is required before approving a budget.';
        END IF;
        RETURN NEW;
    END IF;
    IF OLD.status = 'Approved' AND NEW.status = 'Locked' THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Invalid finance budget version status transition.';
END;
$$;
CREATE TRIGGER finance_budget_versions_state_guard
    BEFORE UPDATE OR DELETE ON finance_budget_versions
    FOR EACH ROW EXECUTE FUNCTION guard_finance_budget_version_mutation();

CREATE OR REPLACE FUNCTION validate_finance_budget_approval()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE budget_creator UUID;
DECLARE budget_status TEXT;
BEGIN
    SELECT created_by_user_id, status INTO budget_creator, budget_status
    FROM finance_budget_versions
    WHERE tenant_id = NEW.tenant_id AND id = NEW.budget_version_id
    FOR UPDATE;
    IF budget_status IS DISTINCT FROM 'PendingApproval' THEN
        RAISE EXCEPTION 'Only a pending budget can be approved or rejected.';
    END IF;
    IF budget_creator = NEW.approver_user_id THEN
        RAISE EXCEPTION 'The budget preparer cannot approve their own budget.';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER finance_budget_approvals_validate
    BEFORE INSERT ON finance_budget_approvals
    FOR EACH ROW EXECUTE FUNCTION validate_finance_budget_approval();

DO $$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'finance_budget_versions',
        'finance_budget_lines',
        'finance_budget_events',
        'finance_budget_approvals',
        'finance_forecasts',
        'finance_forecast_points',
        'finance_planning_scenarios'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())', table_name);
        EXECUTE format('CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())', table_name);
    END LOOP;
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON
    finance_budget_versions, finance_budget_lines TO app_user;
GRANT SELECT, INSERT ON
    finance_forecasts, finance_forecast_points, finance_planning_scenarios TO app_user;
GRANT SELECT, INSERT ON finance_budget_events, finance_budget_approvals TO app_user;
REVOKE UPDATE, DELETE ON finance_budget_events, finance_budget_approvals FROM app_user;
REVOKE UPDATE, DELETE ON finance_forecasts, finance_forecast_points, finance_planning_scenarios FROM app_user;
