ALTER TABLE refresh_tokens
    DROP CONSTRAINT refresh_tokens_replaced_by_token_id_fkey;

ALTER TABLE refresh_tokens
    ADD CONSTRAINT refresh_tokens_replaced_by_token_id_fkey
    FOREIGN KEY (replaced_by_token_id)
    REFERENCES refresh_tokens(id)
    ON DELETE SET NULL;
