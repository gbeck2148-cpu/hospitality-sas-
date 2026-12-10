ALTER TABLE outbox_events
    ADD COLUMN claim_token UUID,
    ADD COLUMN claim_expires_at TIMESTAMPTZ,
    ADD CONSTRAINT ck_outbox_claim_fields
        CHECK ((claim_token IS NULL) = (claim_expires_at IS NULL));

DROP INDEX idx_outbox_unprocessed;

CREATE INDEX idx_outbox_unprocessed
    ON outbox_events (created_at, id)
    WHERE processed_at IS NULL AND dead_lettered_at IS NULL;
 