CREATE TABLE IF NOT EXISTS automation_agent_principals (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id uuid,
    automation_agent_id uuid NOT NULL,
    agent_type text NOT NULL CHECK (length(trim(agent_type)) BETWEEN 1 AND 100),
    created_by_user_id uuid NOT NULL,
    is_enabled boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, automation_agent_id),
    FOREIGN KEY (tenant_id, automation_agent_id)
        REFERENCES automation_agents (tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, created_by_user_id)
        REFERENCES user_accounts (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT
);

INSERT INTO automation_agent_principals
    (tenant_id, automation_agent_id, venue_id, agent_type, created_by_user_id)
SELECT tenant_id, id, venue_id, action_type, created_by_user_id
FROM automation_agents
ON CONFLICT (tenant_id, automation_agent_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS tenant_agent_controls (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id uuid,
    agent_type text NOT NULL CHECK (length(trim(agent_type)) BETWEEN 1 AND 100),
    is_enabled boolean NOT NULL DEFAULT true,
    dry_run boolean NOT NULL DEFAULT false,
    max_runs_per_hour integer NOT NULL DEFAULT 60 CHECK (max_runs_per_hour BETWEEN 1 AND 10000),
    updated_by_user_id uuid NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE NULLS NOT DISTINCT (tenant_id, venue_id, agent_type),
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, updated_by_user_id)
        REFERENCES user_accounts (tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS automation_agent_run_logs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    principal_id uuid NOT NULL,
    automation_agent_id uuid NOT NULL,
    venue_id uuid,
    trigger_source text NOT NULL CHECK (trigger_source IN ('Event', 'Scheduled', 'Manual')),
    status text NOT NULL CHECK (status IN ('Completed', 'Blocked', 'Failed', 'DryRun')),
    inputs_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    outputs_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    rules_version text NOT NULL,
    started_at timestamptz NOT NULL,
    completed_at timestamptz NOT NULL,
    duration_ms bigint NOT NULL CHECK (duration_ms >= 0),
    error text,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, principal_id)
        REFERENCES automation_agent_principals (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, automation_agent_id)
        REFERENCES automation_agents (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT,
    CHECK (completed_at >= started_at)
);

CREATE INDEX IF NOT EXISTS automation_agent_run_logs_tenant_started_idx
    ON automation_agent_run_logs (tenant_id, started_at DESC);

CREATE TABLE IF NOT EXISTS erp_issues (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id uuid,
    issue_type text NOT NULL CHECK (length(trim(issue_type)) BETWEEN 1 AND 100),
    target_type text NOT NULL CHECK (length(trim(target_type)) BETWEEN 1 AND 100),
    target_id uuid,
    risk_level text NOT NULL CHECK (risk_level IN ('Low', 'Medium', 'High', 'Critical')),
    evidence_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    explanation text NOT NULL CHECK (length(trim(explanation)) > 0),
    suggested_next_step text NOT NULL CHECK (length(trim(suggested_next_step)) > 0),
    rules_version text NOT NULL,
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'dismissed', 'resolved')),
    proposal_id uuid,
    detected_at timestamptz NOT NULL DEFAULT now(),
    resolved_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS erp_issues_tenant_open_idx
    ON erp_issues (tenant_id, risk_level, detected_at DESC)
    WHERE status = 'open';

CREATE TABLE IF NOT EXISTS erp_proposals (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    venue_id uuid,
    proposal_type text NOT NULL CHECK (length(trim(proposal_type)) BETWEEN 1 AND 100),
    target_type text NOT NULL CHECK (length(trim(target_type)) BETWEEN 1 AND 100),
    target_id uuid,
    proposed_change_json jsonb NOT NULL,
    evidence_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    explanation_json jsonb NOT NULL,
    confidence numeric(5,4) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
    expected_impact_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    risk_level text NOT NULL CHECK (risk_level IN ('Low', 'Medium', 'High', 'Critical')),
    prepared_by_user_id uuid,
    prepared_by_agent_principal_id uuid,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'pending_approval', 'approved', 'rejected', 'expired', 'executed', 'failed')),
    expires_at timestamptz,
    idempotency_key uuid NOT NULL,
    execution_result_json jsonb,
    failure_reason text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    executed_at timestamptz,
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id, venue_id)
        REFERENCES venues (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, prepared_by_user_id)
        REFERENCES user_accounts (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, prepared_by_agent_principal_id)
        REFERENCES automation_agent_principals (tenant_id, id) ON DELETE RESTRICT,
    CHECK ((prepared_by_user_id IS NOT NULL) <> (prepared_by_agent_principal_id IS NOT NULL)),
    CHECK ((status = 'executed') = (executed_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS erp_proposals_tenant_inbox_idx
    ON erp_proposals (tenant_id, status, risk_level, created_at DESC);

CREATE TABLE IF NOT EXISTS erp_proposal_approvals (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    proposal_id uuid NOT NULL,
    approver_user_id uuid NOT NULL,
    decision text NOT NULL CHECK (decision IN ('approved', 'rejected')),
    comment text NOT NULL CHECK (length(trim(comment)) > 0),
    decided_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, proposal_id),
    FOREIGN KEY (tenant_id, proposal_id)
        REFERENCES erp_proposals (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, approver_user_id)
        REFERENCES user_accounts (tenant_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS erp_proposal_execution_links (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    proposal_id uuid NOT NULL,
    source_document_type text NOT NULL CHECK (length(trim(source_document_type)) BETWEEN 1 AND 100),
    source_document_id uuid NOT NULL,
    journal_entry_id uuid,
    payment_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    UNIQUE (tenant_id, proposal_id, source_document_type, source_document_id),
    FOREIGN KEY (tenant_id, proposal_id)
        REFERENCES erp_proposals (tenant_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (tenant_id, journal_entry_id)
        REFERENCES journal_entries (tenant_id, id) ON DELETE RESTRICT
);

ALTER TABLE automation_tasks
    ADD COLUMN IF NOT EXISTS erp_proposal_id uuid;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'erp_issues_proposal_scope_fk'
    ) THEN
        ALTER TABLE erp_issues
            ADD CONSTRAINT erp_issues_proposal_scope_fk
            FOREIGN KEY (tenant_id, proposal_id)
            REFERENCES erp_proposals (tenant_id, id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'automation_tasks_erp_proposal_scope_fk'
    ) THEN
        ALTER TABLE automation_tasks
            ADD CONSTRAINT automation_tasks_erp_proposal_scope_fk
            FOREIGN KEY (tenant_id, erp_proposal_id)
            REFERENCES erp_proposals (tenant_id, id) ON DELETE RESTRICT;
    END IF;
END;
$$;

INSERT INTO erp_proposals (
    id, tenant_id, venue_id, proposal_type, target_type, target_id,
    proposed_change_json, evidence_json, explanation_json, risk_level,
    prepared_by_agent_principal_id, status, expires_at, idempotency_key
)
SELECT
    task.id,
    task.tenant_id,
    agent.venue_id,
    task.task_type,
    'AutomationTask',
    task.id,
    task.data_json,
    jsonb_build_object('automationRunId', task.automation_run_id),
    jsonb_build_object('reason', task.decision_reason, 'description', task.description),
    CASE WHEN task.task_type = 'InventoryAdjustment' THEN 'High' ELSE 'Medium' END,
    principal.id,
    'pending_approval',
    task.created_at + interval '7 days',
    task.id
FROM automation_tasks task
JOIN automation_agents agent
    ON agent.tenant_id = task.tenant_id AND agent.id = task.automation_agent_id
JOIN automation_agent_principals principal
    ON principal.tenant_id = agent.tenant_id
   AND principal.automation_agent_id = agent.id
WHERE task.status = 'AwaitingApproval'
  AND task.task_type IN ('SupplierOrderDraft', 'InventoryAdjustment')
ON CONFLICT (tenant_id, idempotency_key) DO NOTHING;

UPDATE automation_tasks task
SET erp_proposal_id = proposal.id
FROM erp_proposals proposal
WHERE task.tenant_id = proposal.tenant_id
  AND task.id = proposal.id
  AND task.status = 'AwaitingApproval'
  AND task.erp_proposal_id IS NULL;

INSERT INTO erp_issues (
    id, tenant_id, venue_id, issue_type, target_type, target_id,
    risk_level, evidence_json, explanation, suggested_next_step,
    rules_version, proposal_id, detected_at
)
SELECT
    proposal.id,
    proposal.tenant_id,
    proposal.venue_id,
    proposal.proposal_type,
    proposal.target_type,
    proposal.target_id,
    proposal.risk_level,
    proposal.evidence_json,
    proposal.explanation_json ->> 'reason',
    proposal.explanation_json ->> 'description',
    'automation-v1',
    proposal.id,
    proposal.created_at
FROM erp_proposals proposal
WHERE proposal.target_type = 'AutomationTask'
ON CONFLICT (tenant_id, id) DO NOTHING;

CREATE OR REPLACE FUNCTION reject_automation_control_history_mutation()
RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'Automation run and approval history is append-only.';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS automation_agent_run_logs_immutable ON automation_agent_run_logs;
CREATE TRIGGER automation_agent_run_logs_immutable
    BEFORE UPDATE OR DELETE ON automation_agent_run_logs
    FOR EACH ROW EXECUTE FUNCTION reject_automation_control_history_mutation();

DROP TRIGGER IF EXISTS erp_proposal_approvals_immutable ON erp_proposal_approvals;
CREATE TRIGGER erp_proposal_approvals_immutable
    BEFORE UPDATE OR DELETE ON erp_proposal_approvals
    FOR EACH ROW EXECUTE FUNCTION reject_automation_control_history_mutation();

DROP TRIGGER IF EXISTS erp_proposal_execution_links_immutable ON erp_proposal_execution_links;
CREATE TRIGGER erp_proposal_execution_links_immutable
    BEFORE UPDATE OR DELETE ON erp_proposal_execution_links
    FOR EACH ROW EXECUTE FUNCTION reject_automation_control_history_mutation();

CREATE OR REPLACE FUNCTION validate_erp_proposal_approval()
RETURNS trigger AS $$
DECLARE proposal_row erp_proposals%ROWTYPE;
BEGIN
    SELECT * INTO proposal_row
    FROM erp_proposals
    WHERE tenant_id = NEW.tenant_id AND id = NEW.proposal_id
    FOR UPDATE;
    IF NOT FOUND OR proposal_row.status <> 'pending_approval' THEN
        RAISE EXCEPTION 'Only a pending proposal can be approved or rejected.';
    END IF;
    IF proposal_row.prepared_by_user_id = NEW.approver_user_id THEN
        RAISE EXCEPTION 'The proposal preparer cannot approve or reject it.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS erp_proposal_approvals_validate ON erp_proposal_approvals;
CREATE TRIGGER erp_proposal_approvals_validate
    BEFORE INSERT ON erp_proposal_approvals
    FOR EACH ROW EXECUTE FUNCTION validate_erp_proposal_approval();

DO $$
DECLARE table_name text;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'automation_agent_principals',
        'tenant_agent_controls',
        'automation_agent_run_logs',
        'erp_issues',
        'erp_proposals',
        'erp_proposal_approvals',
        'erp_proposal_execution_links'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_select ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_insert ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_update ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format('DROP POLICY IF EXISTS tenant_isolation_delete ON %I', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())',
            table_name);
    END LOOP;
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON automation_agent_principals,
    tenant_agent_controls, erp_issues, erp_proposals,
    erp_proposal_execution_links TO app_user;
GRANT SELECT, INSERT ON automation_agent_run_logs, erp_proposal_approvals TO app_user;
REVOKE UPDATE, DELETE ON automation_agent_run_logs, erp_proposal_approvals FROM app_user;

DROP TRIGGER IF EXISTS trg_audit_agent_principals ON automation_agent_principals;
CREATE TRIGGER trg_audit_agent_principals
    AFTER INSERT OR UPDATE OR DELETE ON automation_agent_principals
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_tenant_agent_controls ON tenant_agent_controls;
CREATE TRIGGER trg_audit_tenant_agent_controls
    AFTER INSERT OR UPDATE OR DELETE ON tenant_agent_controls
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_erp_issues ON erp_issues;
CREATE TRIGGER trg_audit_erp_issues
    AFTER INSERT OR UPDATE OR DELETE ON erp_issues
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_erp_proposals ON erp_proposals;
CREATE TRIGGER trg_audit_erp_proposals
    AFTER INSERT OR UPDATE OR DELETE ON erp_proposals
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_agent_run_logs ON automation_agent_run_logs;
CREATE TRIGGER trg_audit_agent_run_logs
    AFTER INSERT ON automation_agent_run_logs
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
DROP TRIGGER IF EXISTS trg_audit_erp_proposal_approvals ON erp_proposal_approvals;
CREATE TRIGGER trg_audit_erp_proposal_approvals
    AFTER INSERT ON erp_proposal_approvals
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
