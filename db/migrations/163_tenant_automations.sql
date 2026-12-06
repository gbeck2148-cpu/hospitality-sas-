CREATE TABLE automation_agents (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    created_by_user_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 100),
    trigger_type text NOT NULL CHECK (trigger_type IN ('Event', 'Scheduled', 'Manual')),
    event_type text CHECK (event_type IS NULL OR event_type IN ('Order.Placed', 'Inventory.LowStock')),
    schedule_interval_minutes integer CHECK (
        schedule_interval_minutes IS NULL
        OR schedule_interval_minutes BETWEEN 15 AND 10080
    ),
    next_run_at timestamptz,
    action_type text NOT NULL CHECK (
        action_type IN ('MonitorOrders', 'DraftSupplierOrders', 'AdjustInventory', 'AssignTask')
    ),
    venue_id uuid REFERENCES venues(id) ON DELETE RESTRICT,
    inventory_item_id uuid REFERENCES inventory_items(id) ON DELETE RESTRICT,
    quantity_delta numeric(18, 4),
    notes text,
    task_title text NOT NULL DEFAULT '',
    task_description text NOT NULL DEFAULT '',
    is_enabled boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, id),
    CHECK (
        (trigger_type = 'Event' AND event_type IS NOT NULL AND schedule_interval_minutes IS NULL AND next_run_at IS NULL)
        OR (trigger_type = 'Scheduled' AND event_type IS NULL AND schedule_interval_minutes IS NOT NULL AND next_run_at IS NOT NULL)
        OR (trigger_type = 'Manual' AND event_type IS NULL AND schedule_interval_minutes IS NULL AND next_run_at IS NULL)
    ),
    CHECK ((inventory_item_id IS NULL AND quantity_delta IS NULL) OR (inventory_item_id IS NOT NULL AND quantity_delta IS NOT NULL))
);

CREATE INDEX idx_automation_agents_scheduled_due
    ON automation_agents (next_run_at)
    WHERE is_enabled AND trigger_type = 'Scheduled';

CREATE TABLE automation_agent_recipients (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    automation_agent_id uuid NOT NULL,
    user_account_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
    UNIQUE (automation_agent_id, user_account_id),
    FOREIGN KEY (tenant_id, automation_agent_id)
        REFERENCES automation_agents (tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE automation_runs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    automation_agent_id uuid NOT NULL,
    source_outbox_event_id uuid,
    scheduled_for timestamptz,
    triggered_by_user_id uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
    trigger_source text NOT NULL CHECK (trigger_source IN ('Event', 'Scheduled', 'Manual')),
    status text NOT NULL CHECK (status IN ('Completed', 'Blocked', 'Failed')),
    summary text,
    error text,
    started_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, automation_agent_id)
        REFERENCES automation_agents (tenant_id, id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX idx_automation_runs_event_dedupe
    ON automation_runs (automation_agent_id, source_outbox_event_id)
    WHERE source_outbox_event_id IS NOT NULL;
CREATE UNIQUE INDEX idx_automation_runs_schedule_dedupe
    ON automation_runs (automation_agent_id, scheduled_for)
    WHERE scheduled_for IS NOT NULL;

CREATE TABLE automation_tasks (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    automation_agent_id uuid NOT NULL,
    automation_run_id uuid NOT NULL,
    source_entity_id uuid,
    task_type text NOT NULL CHECK (task_type IN ('FollowUp', 'SupplierOrderDraft', 'InventoryAdjustment')),
    status text NOT NULL CHECK (status IN ('Open', 'AwaitingApproval', 'Completed', 'Rejected')),
    title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 160),
    description text NOT NULL DEFAULT '',
    data_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    completed_by_user_id uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    UNIQUE (tenant_id, id),
    FOREIGN KEY (tenant_id, automation_agent_id)
        REFERENCES automation_agents (tenant_id, id) ON DELETE CASCADE,
    FOREIGN KEY (tenant_id, automation_run_id)
        REFERENCES automation_runs (tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_automation_tasks_tenant_status_created
    ON automation_tasks (tenant_id, status, created_at DESC);
CREATE UNIQUE INDEX idx_automation_tasks_agent_source_entity
    ON automation_tasks (automation_agent_id, source_entity_id)
    WHERE source_entity_id IS NOT NULL;
CREATE UNIQUE INDEX idx_automation_tasks_one_open_reorder_approval
    ON automation_tasks (automation_agent_id)
    WHERE task_type = 'SupplierOrderDraft' AND status = 'AwaitingApproval';

CREATE TABLE automation_task_assignees (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    automation_task_id uuid NOT NULL,
    user_account_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
    UNIQUE (automation_task_id, user_account_id),
    FOREIGN KEY (tenant_id, automation_task_id)
        REFERENCES automation_tasks (tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_automation_task_assignees_tenant_user
    ON automation_task_assignees (tenant_id, user_account_id);

CREATE FUNCTION assert_automation_agent_same_tenant()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM user_accounts
        WHERE id = NEW.created_by_user_id AND tenant_id = NEW.tenant_id AND is_active
    ) THEN
        RAISE EXCEPTION 'automation creator must be an active user in the same tenant';
    END IF;
    IF NEW.venue_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM venues WHERE id = NEW.venue_id AND tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'automation venue must belong to the same tenant';
    END IF;
    IF NEW.inventory_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM inventory_items WHERE id = NEW.inventory_item_id AND tenant_id = NEW.tenant_id
    ) THEN
        RAISE EXCEPTION 'automation inventory item must belong to the same tenant';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_automation_agent_tenant_check
    BEFORE INSERT OR UPDATE ON automation_agents
    FOR EACH ROW EXECUTE FUNCTION assert_automation_agent_same_tenant();

CREATE FUNCTION assert_automation_recipient_same_tenant()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM user_accounts
        WHERE id = NEW.user_account_id AND tenant_id = NEW.tenant_id AND is_active
    ) THEN
        RAISE EXCEPTION 'automation recipient must be an active user in the same tenant';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_automation_agent_recipient_tenant_check
    BEFORE INSERT OR UPDATE ON automation_agent_recipients
    FOR EACH ROW EXECUTE FUNCTION assert_automation_recipient_same_tenant();

CREATE TRIGGER trg_automation_task_assignee_tenant_check
    BEFORE INSERT OR UPDATE ON automation_task_assignees
    FOR EACH ROW EXECUTE FUNCTION assert_automation_recipient_same_tenant();

CREATE TRIGGER trg_audit_automation_agents
    AFTER INSERT OR UPDATE OR DELETE ON automation_agents
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER trg_audit_automation_runs
    AFTER INSERT OR UPDATE OR DELETE ON automation_runs
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER trg_audit_automation_tasks
    AFTER INSERT OR UPDATE OR DELETE ON automation_tasks
    FOR EACH ROW EXECUTE FUNCTION write_audit_log();

DO $$
DECLARE table_name text;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'automation_agents',
        'automation_agent_recipients',
        'automation_runs',
        'automation_tasks',
        'automation_task_assignees'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', table_name);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_select ON %I FOR SELECT USING (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_insert ON %I FOR INSERT WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_update ON %I FOR UPDATE USING (tenant_id = current_tenant_id()) WITH CHECK (tenant_id = current_tenant_id())',
            table_name);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_delete ON %I FOR DELETE USING (tenant_id = current_tenant_id())',
            table_name);
    END LOOP;
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON automation_agents,
    automation_agent_recipients, automation_runs, automation_tasks,
    automation_task_assignees TO app_user;
GRANT SELECT, UPDATE (next_run_at) ON automation_agents TO app_worker;
