DROP TRIGGER IF EXISTS trg_audit_accounting_posting_requests ON accounting_posting_requests;
DROP TRIGGER IF EXISTS trg_audit_accounting_posting_rules ON accounting_posting_rules;
DROP TRIGGER IF EXISTS trg_audit_accounting_posting_rule_lines ON accounting_posting_rule_lines;
DROP TRIGGER IF EXISTS accounting_posting_rule_lines_validate ON accounting_posting_rule_lines;
DROP TRIGGER IF EXISTS accounting_source_journal_links_immutable ON accounting_source_journal_links;

DROP TABLE IF EXISTS accounting_source_journal_links;
DROP TABLE IF EXISTS accounting_posting_requests;
DROP TABLE IF EXISTS accounting_posting_rule_lines;
DROP TABLE IF EXISTS accounting_posting_rules;

DROP FUNCTION IF EXISTS validate_accounting_posting_rule_line();
DROP FUNCTION IF EXISTS prevent_accounting_source_link_mutation();
