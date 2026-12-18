
-- Run after test transactions:
-- 1) No posted journal entry should be unbalanced.
SELECT je.id, je.entry_no,
       SUM(jl.base_debit) AS debit, SUM(jl.base_credit) AS credit
FROM journal_entries je
JOIN journal_lines jl ON jl.journal_entry_id = je.id
WHERE je.status = 'posted'
GROUP BY je.id
HAVING ABS(SUM(jl.base_debit) - SUM(jl.base_credit)) > 0.0001;

-- 2) Transactions linked to missing journal entries (should return no rows).
SELECT t.id, t.description
FROM transactions t
LEFT JOIN journal_entries je ON je.id = t.journal_entry_id
WHERE t.journal_entry_id IS NOT NULL AND je.id IS NULL;

-- 3) Foreign key violations (should return no rows).
PRAGMA foreign_key_check;
