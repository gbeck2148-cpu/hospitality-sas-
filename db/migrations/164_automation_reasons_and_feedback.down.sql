REVOKE SELECT, INSERT, UPDATE, DELETE ON automation_task_feedback FROM app_user;

DROP TRIGGER IF EXISTS trg_audit_automation_task_feedback ON automation_task_feedback;
DROP TRIGGER IF EXISTS trg_automation_feedback_tenant_check ON automation_task_feedback;
DROP TABLE IF EXISTS automation_task_feedback;
DROP FUNCTION IF EXISTS assert_automation_feedback_same_tenant();

ALTER TABLE automation_tasks DROP COLUMN IF EXISTS decision_reason;
ALTER TABLE automation_runs DROP COLUMN IF EXISTS decision_reason;
