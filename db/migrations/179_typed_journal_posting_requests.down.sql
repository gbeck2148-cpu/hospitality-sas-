DROP TRIGGER IF EXISTS journal_entries_require_posting_request ON journal_entries;
DROP FUNCTION IF EXISTS require_operational_posting_request();

ALTER TABLE accounting_posting_requests
    DROP CONSTRAINT IF EXISTS accounting_posting_requests_request_kind_check;

ALTER TABLE accounting_posting_requests
    DROP COLUMN IF EXISTS request_kind;
