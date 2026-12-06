REVOKE SELECT, UPDATE (next_run_at) ON automation_agents FROM app_worker;
REVOKE SELECT, INSERT, UPDATE, DELETE ON automation_agents,
    automation_agent_recipients, automation_runs, automation_tasks,
    automation_task_assignees FROM app_user;

DROP TRIGGER IF EXISTS trg_audit_automation_tasks ON automation_tasks;
DROP TRIGGER IF EXISTS trg_audit_automation_runs ON automation_runs;
DROP TRIGGER IF EXISTS trg_audit_automation_agents ON automation_agents;
DROP TRIGGER IF EXISTS trg_automation_task_assignee_tenant_check ON automation_task_assignees;
DROP TRIGGER IF EXISTS trg_automation_agent_recipient_tenant_check ON automation_agent_recipients;
DROP TRIGGER IF EXISTS trg_automation_agent_tenant_check ON automation_agents;
DROP FUNCTION IF EXISTS assert_automation_recipient_same_tenant();
DROP FUNCTION IF EXISTS assert_automation_agent_same_tenant();

DROP TABLE IF EXISTS automation_task_assignees;
DROP TABLE IF EXISTS automation_tasks;
DROP TABLE IF EXISTS automation_runs;
DROP TABLE IF EXISTS automation_agent_recipients;
DROP TABLE IF EXISTS automation_agents;
