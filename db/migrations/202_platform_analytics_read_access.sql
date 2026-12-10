-- Platform portfolio analytics runs through the app_worker connection
-- because app_user must remain subject to tenant RLS. Keep this grant
-- read-only and limited to the venue table required for aggregate counts.
GRANT SELECT ON venues TO app_worker;
