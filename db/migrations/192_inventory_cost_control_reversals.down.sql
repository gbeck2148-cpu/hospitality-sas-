DROP TABLE IF EXISTS inventory_waste_reversals;
DROP TABLE IF EXISTS inventory_transfer_reversals;

ALTER TABLE inventory_waste_documents
    DROP CONSTRAINT IF EXISTS inventory_waste_documents_status_check,
    ADD CONSTRAINT inventory_waste_documents_status_check
        CHECK (status IN ('Draft', 'PendingApproval', 'Approved', 'Rejected', 'Posted'));

ALTER TABLE inventory_transfers
    DROP CONSTRAINT IF EXISTS inventory_transfers_status_check,
    ADD CONSTRAINT inventory_transfers_status_check
        CHECK (status IN ('Requested', 'Dispatched', 'InTransit', 'Received', 'Cancelled'));

DROP INDEX IF EXISTS journal_entries_tenant_id_unique;
DROP INDEX IF EXISTS inventory_waste_documents_tenant_id_unique;
DROP INDEX IF EXISTS inventory_transfers_tenant_id_unique;
