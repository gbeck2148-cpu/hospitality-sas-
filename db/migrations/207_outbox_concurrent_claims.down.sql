DROP INDEX idx_outbox_unprocessed;

CREATE INDEX idx_outbox_unprocessed
    ON outbox_events (created_at)
    WHERE processed_at IS NULL AND dead_lettered_at IS NULL;

ALTER TABLE outbox_events
    DROP CONSTRAINT ck_outbox_claim_fields,
    DROP COLUMN claim_token,
    DROP COLUMN claim_expires_at;
