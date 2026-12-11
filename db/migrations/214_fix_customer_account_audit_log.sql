CREATE OR REPLACE FUNCTION write_audit_log_customer_accounts()
RETURNS TRIGGER AS $$
DECLARE
    v_actor_user UUID;
    v_actor_ip INET;
    v_correlation_id UUID;
    v_request_id UUID;
    v_device TEXT;
    v_old_redacted JSONB;
    v_new_redacted JSONB;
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
        v_old_redacted := to_jsonb(OLD) - 'password_hash' - 'kyc_kyb_data';
        INSERT INTO audit_logs (
            tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
            correlation_id, request_id, device_info, old_data, new_data)
        VALUES (
            OLD.tenant_id, 'customer_accounts', OLD.id, 'DELETE', v_actor_user, v_actor_ip,
            v_correlation_id, v_request_id, v_device, v_old_redacted, NULL);
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        v_old_redacted := to_jsonb(OLD) - 'password_hash' - 'kyc_kyb_data';
        v_new_redacted := to_jsonb(NEW) - 'password_hash' - 'kyc_kyb_data';
        INSERT INTO audit_logs (
            tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
            correlation_id, request_id, device_info, old_data, new_data)
        VALUES (
            NEW.tenant_id, 'customer_accounts', NEW.id, 'UPDATE', v_actor_user, v_actor_ip,
            v_correlation_id, v_request_id, v_device, v_old_redacted, v_new_redacted);
        RETURN NEW;
    ELSE
        v_new_redacted := to_jsonb(NEW) - 'password_hash' - 'kyc_kyb_data';
        INSERT INTO audit_logs (
            tenant_id, table_name, row_id, operation, actor_user_id, actor_ip,
            correlation_id, request_id, device_info, old_data, new_data)
        VALUES (
            NEW.tenant_id, 'customer_accounts', NEW.id, 'INSERT', v_actor_user, v_actor_ip,
            v_correlation_id, v_request_id, v_device, NULL, v_new_redacted);
        RETURN NEW;
    END IF;
END;
$$ LANGUAGE plpgsql;
