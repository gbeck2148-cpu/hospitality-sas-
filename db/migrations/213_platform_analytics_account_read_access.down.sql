REVOKE SELECT (is_active, created_at) ON user_accounts FROM app_worker;
REVOKE SELECT (id, tenant_id) ON inventory_items FROM app_worker;
