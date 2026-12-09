CREATE UNIQUE INDEX tourism_supplier_lines_active_contract_idx
    ON tourism_departure_supplier_lines(tenant_id, departure_id, supplier_contract_id)
    WHERE status IN ('Requested', 'Confirmed');
