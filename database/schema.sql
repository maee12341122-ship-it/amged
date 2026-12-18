
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS currencies (
  code TEXT PRIMARY KEY,
  name_ar TEXT NOT NULL,
  symbol TEXT,
  decimal_places INTEGER NOT NULL DEFAULT 2 CHECK(decimal_places BETWEEN 0 AND 6),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1))
);

CREATE TABLE IF NOT EXISTS projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  code TEXT,
  location TEXT,
  owner_name TEXT,
  start_date TEXT,
  end_date TEXT,
  base_currency_code TEXT NOT NULL REFERENCES currencies(code),
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','paused','completed','archived')),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS project_phases (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  phase_no INTEGER NOT NULL,
  start_date TEXT,
  end_date TEXT,
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','closed')),
  UNIQUE(project_id, phase_no)
);

CREATE TABLE IF NOT EXISTS project_periods (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE RESTRICT,
  phase_id TEXT REFERENCES project_phases(id) ON DELETE RESTRICT,
  period_no INTEGER NOT NULL,
  period_type TEXT NOT NULL DEFAULT 'weekly' CHECK(period_type IN ('weekly','monthly','custom')),
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','review','closed')),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(project_id, phase_id, period_no),
  CHECK(end_date >= start_date)
);

CREATE TABLE IF NOT EXISTS parties (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  party_type TEXT NOT NULL CHECK(party_type IN ('supplier','contractor','worker','customer','employee','other')),
  phone TEXT,
  address TEXT,
  tax_number TEXT,
  opening_balance REAL NOT NULL DEFAULT 0,
  opening_currency_code TEXT REFERENCES currencies(code),
  notes TEXT,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  account_type TEXT NOT NULL CHECK(account_type IN ('asset','liability','equity','revenue','expense')),
  parent_id TEXT REFERENCES accounts(id),
  normal_side TEXT NOT NULL CHECK(normal_side IN ('debit','credit')),
  is_control INTEGER NOT NULL DEFAULT 0 CHECK(is_control IN (0,1)),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1))
);

CREATE TABLE IF NOT EXISTS journal_entries (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE RESTRICT,
  phase_id TEXT REFERENCES project_phases(id),
  period_id TEXT REFERENCES project_periods(id),
  entry_no INTEGER NOT NULL,
  entry_date TEXT NOT NULL,
  description TEXT NOT NULL,
  source_type TEXT NOT NULL DEFAULT 'manual',
  source_id TEXT,
  status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','posted','reversed')),
  reversed_entry_id TEXT REFERENCES journal_entries(id),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  posted_at TEXT,
  UNIQUE(project_id, entry_no)
);

CREATE TABLE IF NOT EXISTS journal_lines (
  id TEXT PRIMARY KEY,
  journal_entry_id TEXT NOT NULL REFERENCES journal_entries(id) ON DELETE CASCADE,
  line_no INTEGER NOT NULL,
  account_id TEXT NOT NULL REFERENCES accounts(id),
  party_id TEXT REFERENCES parties(id),
  description TEXT,
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  debit REAL NOT NULL DEFAULT 0 CHECK(debit >= 0),
  credit REAL NOT NULL DEFAULT 0 CHECK(credit >= 0),
  exchange_rate REAL NOT NULL DEFAULT 1 CHECK(exchange_rate > 0),
  base_debit REAL NOT NULL DEFAULT 0 CHECK(base_debit >= 0),
  base_credit REAL NOT NULL DEFAULT 0 CHECK(base_credit >= 0),
  UNIQUE(journal_entry_id, line_no),
  CHECK(NOT (debit > 0 AND credit > 0))
);

CREATE TABLE IF NOT EXISTS transactions (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE RESTRICT,
  phase_id TEXT REFERENCES project_phases(id),
  period_id TEXT REFERENCES project_periods(id),
  transaction_date TEXT NOT NULL,
  transaction_type TEXT NOT NULL CHECK(transaction_type IN (
    'expense','purchase','income','receipt','payment','transfer',
    'supplier_invoice','supplier_payment','contractor_invoice',
    'contractor_payment','custody_issue','custody_return','adjustment'
  )),
  description TEXT NOT NULL,
  party_id TEXT REFERENCES parties(id),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  amount REAL NOT NULL CHECK(amount >= 0),
  exchange_rate REAL NOT NULL DEFAULT 1 CHECK(exchange_rate > 0),
  base_amount REAL NOT NULL CHECK(base_amount >= 0),
  payment_account_id TEXT REFERENCES accounts(id),
  expense_account_id TEXT REFERENCES accounts(id),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  reference_no TEXT,
  is_reversal INTEGER NOT NULL DEFAULT 0 CHECK(is_reversal IN (0,1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS transaction_items (
  id TEXT PRIMARY KEY,
  transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
  item_name TEXT NOT NULL,
  category TEXT,
  quantity REAL NOT NULL DEFAULT 1,
  unit TEXT,
  unit_price REAL NOT NULL DEFAULT 0,
  line_total REAL NOT NULL DEFAULT 0,
  notes TEXT
);

CREATE TABLE IF NOT EXISTS vouchers (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  voucher_no INTEGER NOT NULL,
  voucher_type TEXT NOT NULL CHECK(voucher_type IN ('receipt','payment','journal')),
  voucher_date TEXT NOT NULL,
  party_id TEXT REFERENCES parties(id),
  amount REAL NOT NULL CHECK(amount >= 0),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  description TEXT NOT NULL,
  transaction_id TEXT REFERENCES transactions(id),
  journal_entry_id TEXT REFERENCES journal_entries(id),
  status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','posted','cancelled')),
  UNIQUE(project_id, voucher_no)
);

CREATE TABLE IF NOT EXISTS custodies (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  phase_id TEXT REFERENCES project_phases(id),
  custodian_party_id TEXT NOT NULL REFERENCES parties(id),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  issued_amount REAL NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','settled','closed')),
  issue_date TEXT NOT NULL,
  notes TEXT
);

CREATE TABLE IF NOT EXISTS custody_movements (
  id TEXT PRIMARY KEY,
  custody_id TEXT NOT NULL REFERENCES custodies(id) ON DELETE RESTRICT,
  movement_date TEXT NOT NULL,
  movement_type TEXT NOT NULL CHECK(movement_type IN ('issue','top_up','spend','return','settlement')),
  amount REAL NOT NULL CHECK(amount >= 0),
  description TEXT NOT NULL,
  transaction_id TEXT REFERENCES transactions(id),
  journal_entry_id TEXT REFERENCES journal_entries(id)
);

CREATE TABLE IF NOT EXISTS certificates (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  phase_id TEXT REFERENCES project_phases(id),
  certificate_no INTEGER NOT NULL,
  certificate_date TEXT NOT NULL,
  description TEXT NOT NULL,
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  gross_amount REAL NOT NULL DEFAULT 0,
  deductions REAL NOT NULL DEFAULT 0,
  net_amount REAL NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','submitted','approved','part_paid','paid')),
  UNIQUE(project_id, certificate_no)
);

CREATE TABLE IF NOT EXISTS certificate_items (
  id TEXT PRIMARY KEY,
  certificate_id TEXT NOT NULL REFERENCES certificates(id) ON DELETE CASCADE,
  description TEXT NOT NULL,
  quantity REAL NOT NULL DEFAULT 1,
  unit TEXT,
  unit_price REAL NOT NULL DEFAULT 0,
  amount REAL NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS certificate_payments (
  id TEXT PRIMARY KEY,
  certificate_id TEXT NOT NULL REFERENCES certificates(id) ON DELETE RESTRICT,
  payment_date TEXT NOT NULL,
  amount REAL NOT NULL CHECK(amount > 0),
  currency_code TEXT NOT NULL REFERENCES currencies(code),
  exchange_rate REAL NOT NULL DEFAULT 1 CHECK(exchange_rate > 0),
  transaction_id TEXT REFERENCES transactions(id),
  notes TEXT
);

CREATE TABLE IF NOT EXISTS exchange_rates (
  id TEXT PRIMARY KEY,
  from_currency_code TEXT NOT NULL REFERENCES currencies(code),
  to_currency_code TEXT NOT NULL REFERENCES currencies(code),
  rate REAL NOT NULL CHECK(rate > 0),
  effective_date TEXT NOT NULL,
  source TEXT,
  UNIQUE(from_currency_code, to_currency_code, effective_date)
);

CREATE TABLE IF NOT EXISTS attachments (
  id TEXT PRIMARY KEY,
  parent_type TEXT NOT NULL,
  parent_id TEXT NOT NULL,
  file_name TEXT NOT NULL,
  local_path TEXT NOT NULL,
  mime_type TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  table_name TEXT NOT NULL,
  record_id TEXT NOT NULL,
  action TEXT NOT NULL CHECK(action IN ('insert','update','delete','post','reverse')),
  before_json TEXT,
  after_json TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS app_settings (
  setting_key TEXT PRIMARY KEY,
  setting_value TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_transactions_project_date ON transactions(project_id, transaction_date);
CREATE INDEX IF NOT EXISTS idx_transactions_period ON transactions(period_id);
CREATE INDEX IF NOT EXISTS idx_journal_project_date ON journal_entries(project_id, entry_date);
CREATE INDEX IF NOT EXISTS idx_journal_lines_account ON journal_lines(account_id);
CREATE INDEX IF NOT EXISTS idx_journal_lines_party ON journal_lines(party_id);
CREATE INDEX IF NOT EXISTS idx_periods_dates ON project_periods(project_id, start_date, end_date);
CREATE INDEX IF NOT EXISTS idx_custody_movements_custody ON custody_movements(custody_id, movement_date);

CREATE TRIGGER IF NOT EXISTS prevent_post_unbalanced_journal
BEFORE UPDATE OF status ON journal_entries
WHEN NEW.status = 'posted'
BEGIN
  SELECT CASE
    WHEN (SELECT COUNT(*) FROM journal_lines WHERE journal_entry_id = NEW.id) < 2
    THEN RAISE(ABORT, 'القيد يجب أن يحتوي على سطرين على الأقل')
    WHEN ABS(
      COALESCE((SELECT SUM(base_debit) FROM journal_lines WHERE journal_entry_id = NEW.id),0) -
      COALESCE((SELECT SUM(base_credit) FROM journal_lines WHERE journal_entry_id = NEW.id),0)
    ) > 0.0001
    THEN RAISE(ABORT, 'القيد غير متوازن: إجمالي المدين لا يساوي الدائن')
  END;
END;

CREATE TRIGGER IF NOT EXISTS prevent_edit_posted_journal
BEFORE UPDATE ON journal_entries
WHEN OLD.status = 'posted' AND NEW.status = 'posted'
BEGIN
  SELECT RAISE(ABORT, 'القيد المرحّل لا يعدّل مباشرة؛ أنشئ قيداً عكسياً');
END;

INSERT OR IGNORE INTO currencies(code,name_ar,symbol,decimal_places) VALUES
('YER','ريال يمني','ر.ي',0),
('SAR','ريال سعودي','ر.س',2),
('USD','دولار أمريكي','$',2);

INSERT OR IGNORE INTO accounts(id,code,name_ar,account_type,parent_id,normal_side,is_control) VALUES
('a100','1000','الأصول','asset',NULL,'debit',1),
('a110','1100','الصندوق','asset','a100','debit',0),
('a120','1200','البنوك','asset','a100','debit',0),
('a130','1300','عهد الموظفين','asset','a100','debit',0),
('a200','2000','الالتزامات','liability',NULL,'credit',1),
('a210','2100','الموردون والمقاولون','liability','a200','credit',1),
('a300','3000','حقوق الملكية','equity',NULL,'credit',1),
('a400','4000','الإيرادات','revenue',NULL,'credit',1),
('a410','4100','مستخلصات ومبيعات المشاريع','revenue','a400','credit',0),
('a500','5000','المصروفات والتكاليف','expense',NULL,'debit',1),
('a510','5100','مواد ومشتريات البناء','expense','a500','debit',0),
('a520','5200','أجور العمال','expense','a500','debit',0),
('a530','5300','نقل ومعدات','expense','a500','debit',0),
('a540','5400','خدمات ومصاريف أخرى','expense','a500','debit',0);
