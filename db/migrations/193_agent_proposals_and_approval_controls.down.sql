REVOKE SELECT, INSERT ON automation_agent_run_logs, erp_proposal_approvals FROM app_user;
REVOKE SELECT, INSERT, UPDATE, DELETE ON automation_agent_principals,
    tenant_agent_controls, erp_issues, erp_proposals,
    erp_proposal_execution_links FROM app_user;

ALTER TABLE automation_tasks
    DROP CONSTRAINT IF EXISTS automation_tasks_erp_proposal_scope_fk,
    DROP COLUMN IF EXISTS erp_proposal_id;

DROP TRIGGER IF EXISTS trg_audit_erp_proposal_approvals ON erp_proposal_approvals;
DROP TRIGGER IF EXISTS trg_audit_agent_run_logs ON automation_agent_run_logs;
DROP TRIGGER IF EXISTS trg_audit_erp_proposals ON erp_proposals;
DROP TRIGGER IF EXISTS trg_audit_erp_issues ON erp_issues;
DROP TRIGGER IF EXISTS trg_audit_tenant_agent_controls ON tenant_agent_controls;
DROP TRIGGER IF EXISTS trg_audit_agent_principals ON automation_agent_principals;
DROP TRIGGER IF EXISTS erp_proposal_approvals_validate ON erp_proposal_approvals;
DROP FUNCTION IF EXISTS validate_erp_proposal_approval();
DROP TRIGGER IF EXISTS erp_proposal_execution_links_immutable ON erp_proposal_execution_links;
DROP TRIGGER IF EXISTS erp_proposal_approvals_immutable ON erp_proposal_approvals;
DROP TRIGGER IF EXISTS automation_agent_run_logs_immutable ON automation_agent_run_logs;
DROP FUNCTION IF EXISTS reject_automation_control_history_mutation();

DROP TABLE IF EXISTS erp_proposal_execution_links;
DROP TABLE IF EXISTS erp_proposal_approvals;
DROP TABLE IF EXISTS erp_issues;
DROP TABLE IF EXISTS erp_proposals;
DROP TABLE IF EXISTS automation_agent_run_logs;
DROP TABLE IF EXISTS tenant_agent_controls;
DROP TABLE IF EXISTS automation_agent_principals;
