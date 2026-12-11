-- Platform analytics aggregates account activity through app_worker, and
-- the scheduled automation trigger validates that its creator is active.
-- Grant only the referenced account columns; app_worker remains unable to
-- read unrelated account data.
GRANT SELECT (is_active, created_at) ON user_accounts TO app_worker;

-- Automation creator/venue/inventory consistency triggers also execute
-- under app_worker when the scheduler advances a scheduled agent.
GRANT SELECT (id, tenant_id) ON inventory_items TO app_worker;
