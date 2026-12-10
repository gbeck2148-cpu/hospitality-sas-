INSERT INTO platform_bundles
    (bundle_key, display_name, description, is_active, sort_order, metadata)
VALUES
    ('tourism', 'TOURISM', 'Tourism operations package', TRUE, 50, '{}'::jsonb)
ON CONFLICT (bundle_key) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    description = EXCLUDED.description,
    is_active = TRUE,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

INSERT INTO platform_bundle_modules (bundle_id, module_id, included_by_default)
SELECT bundle.id, module.id,
    CASE
        WHEN module.module_key IN ('staff_hr_access', 'reporting_analytics', 'tourism_erp') THEN TRUE
        ELSE FALSE
    END
FROM platform_bundles bundle
CROSS JOIN platform_modules module
WHERE bundle.bundle_key = 'tourism'
  AND module.is_active = TRUE
ON CONFLICT (bundle_id, module_id) DO UPDATE SET
    included_by_default = EXCLUDED.included_by_default;
