ALTER TABLE accounting_posting_requests
    ADD COLUMN request_kind TEXT NOT NULL DEFAULT 'Event';

ALTER TABLE accounting_posting_requests
    ADD CONSTRAINT accounting_posting_requests_request_kind_check
    CHECK (request_kind IN ('Event', 'Journal')) NOT VALID;

ALTER TABLE accounting_posting_requests
    VALIDATE CONSTRAINT accounting_posting_requests_request_kind_check;

CREATE OR REPLACE FUNCTION require_operational_posting_request()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'Posted'
       AND NEW.source_id IS NOT NULL
       AND NEW.source_type NOT IN ('manual', 'reversal', 'backfill')
       AND NOT EXISTS (
           SELECT 1
           FROM accounting_posting_requests request
           WHERE request.tenant_id = NEW.tenant_id
             AND request.idempotency_key = NEW.idempotency_key
             AND request.source_type = NEW.source_type
             AND request.source_id = NEW.source_id
             AND request.status = 'Posted'
             AND request.journal_entry_id = NEW.id
       )
       AND NOT EXISTS (
           SELECT 1
           FROM accounting_backfill_items item
           WHERE item.tenant_id = NEW.tenant_id
             AND item.idempotency_key = NEW.idempotency_key
             AND item.source_type = NEW.source_type
             AND item.source_id = NEW.source_id
             AND item.journal_entry_id = NEW.id
       )
    THEN
        RAISE EXCEPTION 'Posted operational journal % must have a matching posting request.', NEW.id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS journal_entries_require_posting_request ON journal_entries;
CREATE TRIGGER journal_entries_require_posting_request
    BEFORE UPDATE OF status ON journal_entries
    FOR EACH ROW EXECUTE FUNCTION require_operational_posting_request();
