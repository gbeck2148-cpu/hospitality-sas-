CREATE OR REPLACE FUNCTION write_audit_log()
RETURNS TRIGGER AS $$
DECLARE
    v_actor_user UUID;
    v_actor_ip INET;
    v_correlation_id UUID;
    v_request_id UUID;
    v_device TEXT;
    v_row JSONB;
    v_tenant_id UUID;
    v_row_id UUID;
BEGIN
    BEGIN v_actor_user := NULLIF(current_setting('app.current_user_id', TRUE), '')::UUID;
    EXCEPTION WHEN OTHERS THEN v_actor_user := NULL; END;
    BEGIN v_actor_ip := NULLIF(current_setting('app.current_ip', TRUE), '')::INET;
    EXCEPTION WHEN OTHERS THEN v_actor_ip := NULL; END;
    BEGIN v_correlation_id := NULLIF(current_setting('app.correlation_id', TRUE), '')::UUID;
    EXCEPTION WHEN OTHERS THEN v_correlation_id := NULL; END;
    BEGIN v_request_id := NULLIF(current_setting('app.request_id', TRUE), '')::UUID;
    EXCEPTION WHEN OTHERS THEN v_request_id := NULL; END;
    BEGIN v_device := NULLIF(current_setting('app.device_info', TRUE), '');
    EXCEPTION WHEN OTHERS THEN v_device := NULL; END;

    IF TG_OP = 'DELETE' THEN
        v_row := to_jsonb(OLD);
        v_tenant_id := NULLIF(v_row ->> 'tenant_id', '')::UUID;
        v_row_id := COALESCE(NULLIF(v_row ->> 'id', '')::UUID, v_tenant_id);
        INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
                                 correlation_id, request_id, device_info, old_data)
        VALUES (v_tenant_id, TG_TABLE_NAME, v_row_id, TG_OP, v_actor_user, v_actor_ip,
                v_correlation_id, v_request_id, v_device, v_row);
        RETURN OLD;
    END IF;

    v_row := to_jsonb(NEW);
    v_tenant_id := NULLIF(v_row ->> 'tenant_id', '')::UUID;
    v_row_id := COALESCE(NULLIF(v_row ->> 'id', '')::UUID, v_tenant_id);

    IF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
                                 correlation_id, request_id, device_info, old_data, new_data)
        VALUES (v_tenant_id, TG_TABLE_NAME, v_row_id, TG_OP, v_actor_user, v_actor_ip,
                v_correlation_id, v_request_id, v_device, to_jsonb(OLD), v_row);
        RETURN NEW;
    END IF;

    INSERT INTO audit_logs (tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
                             correlation_id, request_id, device_info, new_data)
    VALUES (v_tenant_id, TG_TABLE_NAME, v_row_id, TG_OP, v_actor_user, v_actor_ip,
            v_correlation_id, v_request_id, v_device, v_row);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
