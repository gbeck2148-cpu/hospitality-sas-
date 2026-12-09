-- Version 189: distinguish compatibility assignments from explicit scope grants.
ALTER TABLE tenant_scoped_role_assignments
    ADD COLUMN IF NOT EXISTS is_legacy BOOLEAN NOT NULL DEFAULT FALSE;

UPDATE tenant_scoped_role_assignments scoped
SET is_legacy = TRUE
WHERE scoped.scope_type = 'Tenant'
  AND EXISTS (
      SELECT 1
      FROM user_account_job_roles legacy
      WHERE legacy.tenant_id = scoped.tenant_id
        AND legacy.user_account_id = scoped.user_account_id
        AND legacy.job_role = scoped.job_role
  );
