-- RefreshAsync updates the existing token before inserting its replacement
-- in the same transaction. Defer the self-reference check until commit.
ALTER TABLE refresh_tokens
    DROP CONSTRAINT refresh_tokens_replaced_by_token_id_fkey;

ALTER TABLE refresh_tokens
    ADD CONSTRAINT refresh_tokens_replaced_by_token_id_fkey
    FOREIGN KEY (replaced_by_token_id)
    REFERENCES refresh_tokens(id)
    ON DELETE SET NULL
    DEFERRABLE INITIALLY DEFERRED;
