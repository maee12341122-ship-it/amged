
-- Migration v3: reporting views and bookkeeping safeguards.
CREATE TABLE IF NOT EXISTS app_migrations (
  version INTEGER PRIMARY KEY,
  applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE VIEW IF NOT EXISTS v_project_transaction_totals AS
SELECT project_id, currency_code,
       SUM(CASE WHEN transaction_type IN ('expense','purchase','supplier_invoice','contractor_invoice') THEN base_amount ELSE 0 END) AS cost_base,
       SUM(CASE WHEN transaction_type IN ('income','receipt') THEN base_amount ELSE 0 END) AS income_base,
       COUNT(*) AS transaction_count
FROM transactions
GROUP BY project_id, currency_code;

CREATE VIEW IF NOT EXISTS v_period_totals AS
SELECT pp.id AS period_id, pp.project_id, pp.period_no, pp.start_date, pp.end_date, pp.status,
       COUNT(t.id) AS transaction_count,
       COALESCE(SUM(CASE WHEN t.transaction_type IN ('expense','purchase') THEN t.base_amount ELSE 0 END),0) AS expense_base
FROM project_periods pp
LEFT JOIN transactions t ON t.period_id = pp.id
GROUP BY pp.id;

CREATE VIEW IF NOT EXISTS v_party_balances AS
SELECT p.id AS party_id, p.name, p.party_type,
       COALESCE(SUM(jl.base_credit - jl.base_debit),0) AS credit_balance,
       COALESCE(SUM(jl.base_debit - jl.base_credit),0) AS debit_balance
FROM parties p
LEFT JOIN journal_lines jl ON jl.party_id = p.id
LEFT JOIN journal_entries je ON je.id = jl.journal_entry_id AND je.status = 'posted'
GROUP BY p.id;

CREATE TRIGGER IF NOT EXISTS prevent_delete_posted_journal
BEFORE DELETE ON journal_entries
WHEN OLD.status = 'posted'
BEGIN
  SELECT RAISE(ABORT, 'لا يمكن حذف قيد مرحّل؛ استخدم قيداً عكسياً');
END;

INSERT OR IGNORE INTO app_migrations(version) VALUES (3);
