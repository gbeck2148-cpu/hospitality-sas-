ALTER TABLE automation_runs
    ADD COLUMN decision_reason text NOT NULL DEFAULT '';

ALTER TABLE automation_tasks
    ADD COLUMN decision_reason text NOT NULL DEFAULT '';

UPDATE automation_runs run
SET decision_reason = CASE
    WHEN run.trigger_source = 'Event'
        THEN 'The ' || COALESCE(agent.event_type, 'configured') || ' event triggered this run.'
    WHEN run.trigger_source = 'Scheduled'
        THEN 'The scheduled check was due at its configured interval of ' ||
             COALESCE(agent.schedule_interval_minutes::text, 'unknown') || ' minutes.'
    ELSE 'A tenant user manually started the configured ' || agent.action_type || ' action.'
END
FROM automation_agents agent
WHERE agent.id = run.automation_agent_id
  AND run.decision_reason = '';

UPDATE automation_tasks
SET decision_reason = CASE task_type
    WHEN 'SupplierOrderDraft' THEN 'A low-stock check identified this venue for supplier-order review. Approval rechecks current stock; resulting purchase orders remain drafts.'
    WHEN 'InventoryAdjustment' THEN 'This inventory adjustment was staged for human approval before stock can change.'
    ELSE 'This task was created by the configured automation.'
END
WHERE decision_reason = '';

CREATE TABLE automation_task_feedback (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    automation_task_id uuid NOT NULL,
    user_account_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
    category text NOT NULL CHECK (
        category IN ('Helpful', 'IncorrectTrigger', 'Duplicate', 'MissingContext', 'NotUseful', 'Other')
    ),
    notes text CHECK (notes IS NULL OR length(notes) <= 500),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (automation_task_id, user_account_id),
    FOREIGN KEY (tenant_id, automation_task_id)
        REFERENCES automation_tasks (tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_automation_task_feedback_tenant_category_created
    ON automation_task_feedback (tenant_id, category, created_at DESC);
CREATE INDEX idx_automation_task_feedback_task
    ON automation_task_feedback (tenant_id, automation_task_id);

CREATE FUNCTION assert_automation_feedback_same_tenant()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM user_accounts
        WHERE id = NEW.user_account_id AND tenant_id = NEW.tenant_id AND is_active
    ) THEN
        RAISE EXCEPTION 'automation feedback author must be an active user in the same tenant';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_automation_feedback_tenant_check
    BEFORE INSERT OR UPDATE ON automation_task_feedback
    FOR EACH ROW EXECUTE FUNCTION assert_automation_feedback_same_tenant();
CREATE TRIGGER trg_audit_automation_task_feedback
    AFTER INSERT OR UPDATE OR DELETE ON automation_task_feedback
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

ALTER TABLE automation_task_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE automation_task_feedback FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation_select ON automation_task_feedback
    FOR SELECT USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_insert ON automation_task_feedback
    FOR INSERT WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_update ON automation_task_feedback
    FOR UPDATE USING (tenant_id = current_tenant_id())
    WITH CHECK (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_delete ON automation_task_feedback
    FOR DELETE USING (tenant_id = current_tenant_id());

GRANT SELECT, INSERT, UPDATE, DELETE ON automation_task_feedback TO app_user;
