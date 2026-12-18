
import '../data/app_database.dart';

class ReportsService {
  Future<List<Map<String,Object?>>> projectSummary(String projectId) async {
    final db = await AppDatabase.instance.database;
    return db.rawQuery('''
      SELECT currency_code,
        SUM(CASE WHEN transaction_type IN ('expense','purchase') THEN base_amount ELSE 0 END) AS expenses,
        SUM(CASE WHEN transaction_type IN ('income','receipt') THEN base_amount ELSE 0 END) AS income,
        COUNT(*) AS operations
      FROM transactions
      WHERE project_id = ?
      GROUP BY currency_code
      ORDER BY currency_code
    ''', [projectId]);
  }

  Future<List<Map<String,Object?>>> ledger(String projectId, {String? accountId}) async {
    final db = await AppDatabase.instance.database;
    final filter = accountId == null ? '' : ' AND jl.account_id = ?';
    final args = <Object?>[projectId];
    if (accountId != null) args.add(accountId);
    return db.rawQuery('''
      SELECT je.entry_no, je.entry_date, je.description AS entry_description,
        a.code AS account_code, a.name_ar AS account_name,
        jl.description, jl.currency_code, jl.debit, jl.credit,
        jl.base_debit, jl.base_credit, p.name AS party_name
      FROM journal_entries je
      JOIN journal_lines jl ON jl.journal_entry_id = je.id
      JOIN accounts a ON a.id = jl.account_id
      LEFT JOIN parties p ON p.id = jl.party_id
      WHERE je.project_id = ? AND je.status = 'posted' $filter
      ORDER BY je.entry_date, je.entry_no, jl.line_no
    ''', args);
  }

  Future<List<Map<String,Object?>>> periods(String projectId) async {
    final db = await AppDatabase.instance.database;
    return db.rawQuery('''
      SELECT pp.period_no, pp.start_date, pp.end_date, pp.status,
        COUNT(t.id) AS movements,
        COALESCE(SUM(CASE WHEN t.transaction_type IN ('expense','purchase') THEN t.base_amount ELSE 0 END),0) AS expenses
      FROM project_periods pp
      LEFT JOIN transactions t ON t.period_id = pp.id
      WHERE pp.project_id = ?
      GROUP BY pp.id ORDER BY pp.period_no
    ''', [projectId]);
  }

  Future<List<Map<String,Object?>>> trialBalance(String projectId) async {
    final db = await AppDatabase.instance.database;
    return db.rawQuery('''
      SELECT a.code, a.name_ar, a.account_type,
        COALESCE(SUM(jl.base_debit),0) AS debit,
        COALESCE(SUM(jl.base_credit),0) AS credit,
        COALESCE(SUM(jl.base_debit-jl.base_credit),0) AS net_balance
      FROM accounts a
      LEFT JOIN journal_lines jl ON jl.account_id = a.id
      LEFT JOIN journal_entries je ON je.id = jl.journal_entry_id
      WHERE je.project_id = ? AND je.status = 'posted'
      GROUP BY a.id ORDER BY a.code
    ''', [projectId]);
  }
}
