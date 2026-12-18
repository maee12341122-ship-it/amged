import 'package:sqflite/sqflite.dart';
import '../data/app_database.dart';
import 'sync_service.dart';

class AccountingService {
  /// Creates a transaction and its double-entry journal in one SQLite transaction.
  /// The journal is posted only after debit and credit totals are proven equal.
  Future<String> recordCashTransaction({
    required String projectId,
    String? phaseId,
    String? periodId,
    required DateTime date,
    required String type, // expense | income
    required String description,
    required double amount,
    required String currencyCode,
    required double exchangeRateToBase,
    String? partyId,
    String? referenceNo,
    String? expenseAccountId,
    String? revenueAccountId,
    String? cashAccountId,
  }) async {
    if (amount <= 0) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    if (exchangeRateToBase <= 0) throw ArgumentError('سعر الصرف غير صحيح');
    if (type != 'expense' && type != 'income') {
      throw ArgumentError('هذه الدالة تدعم المصروف والإيراد النقدي فقط');
    }

    final db = await AppDatabase.instance.database;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final journalId = '${id}_je';
    final baseAmount = amount * exchangeRateToBase;
    final dateText = _date(date);
    final cashAccount = cashAccountId ?? 'a110';
    final counterAccount = type == 'expense'
        ? (expenseAccountId ?? 'a510')
        : (revenueAccountId ?? 'a410');
    final transactionType = type == 'expense' ? 'expense' : 'income';
    final debitAccount = type == 'expense' ? counterAccount : cashAccount;
    final creditAccount = type == 'expense' ? cashAccount : counterAccount;
    final trimmedDesc = description.trim();
    final postedAt = DateTime.now().toIso8601String();

    late final int entryNo;

    await db.transaction((txn) async {
      final project = await txn.query(
        'projects',
        columns: ['base_currency_code'],
        where: 'id = ?',
        whereArgs: [projectId],
        limit: 1,
      );
      if (project.isEmpty) throw StateError('المشروع غير موجود');
      final baseCurrency = project.first['base_currency_code'] as String;
      if (baseCurrency.isEmpty) {
        throw StateError('العملة الأساسية للمشروع غير محددة');
      }

      if (periodId != null) {
        final period = await txn.query(
          'project_periods',
          columns: ['status', 'start_date', 'end_date'],
          where: 'id = ? AND project_id = ?',
          whereArgs: [periodId, projectId],
          limit: 1,
        );
        if (period.isEmpty) {
          throw StateError('التصفية المحددة لا تتبع هذا المشروع');
        }
        if (period.first['status'] == 'closed') {
          throw StateError('هذه التصفية مقفلة ولا تقبل حركات جديدة');
        }
        final start = period.first['start_date'] as String;
        final end = period.first['end_date'] as String;
        if (dateText.compareTo(start) < 0 || dateText.compareTo(end) > 0) {
          throw StateError('تاريخ الحركة خارج فترة التصفية المختارة');
        }
      }

      final account = await txn.query(
        'accounts',
        where: 'id = ?',
        whereArgs: [cashAccount],
        limit: 1,
      );
      if (account.isEmpty) throw StateError('حساب الصندوق المحدد غير موجود');

      final offsetAccount = await txn.query(
        'accounts',
        where: 'id = ?',
        whereArgs: [counterAccount],
        limit: 1,
      );
      if (offsetAccount.isEmpty) {
        throw StateError('الحساب المقابل المحدد غير موجود');
      }

      // 1) Insert journal_entries FIRST so transactions.journal_entry_id FK is satisfied.
      final nextEntry = await txn.rawQuery(
        'SELECT COALESCE(MAX(entry_no), 0) + 1 AS n FROM journal_entries WHERE project_id = ?',
        [projectId],
      );
      entryNo = (nextEntry.first['n'] as int?) ?? 1;
      await txn.insert('journal_entries', {
        'id': journalId,
        'project_id': projectId,
        'phase_id': phaseId,
        'period_id': periodId,
        'entry_no': entryNo,
        'entry_date': dateText,
        'description': trimmedDesc,
        'source_type': 'transaction',
        'source_id': id,
        'status': 'draft',
      });

      // 2) Insert transactions after journal_entries exists.
      await txn.insert('transactions', {
        'id': id,
        'project_id': projectId,
        'phase_id': phaseId,
        'period_id': periodId,
        'transaction_date': dateText,
        'transaction_type': transactionType,
        'description': trimmedDesc,
        'party_id': partyId,
        'currency_code': currencyCode,
        'amount': amount,
        'exchange_rate': exchangeRateToBase,
        'base_amount': baseAmount,
        'payment_account_id': cashAccount,
        'expense_account_id': counterAccount,
        'journal_entry_id': journalId,
        'reference_no': referenceNo,
      });

      // 3) Insert double-entry lines.
      await txn.insert('journal_lines', {
        'id': '${journalId}_1',
        'journal_entry_id': journalId,
        'line_no': 1,
        'account_id': debitAccount,
        'party_id': partyId,
        'description': trimmedDesc,
        'currency_code': currencyCode,
        'debit': type == 'expense' ? amount : 0,
        'credit': type == 'income' ? amount : 0,
        'exchange_rate': exchangeRateToBase,
        'base_debit': type == 'expense' ? baseAmount : 0,
        'base_credit': type == 'income' ? baseAmount : 0,
      });
      await txn.insert('journal_lines', {
        'id': '${journalId}_2',
        'journal_entry_id': journalId,
        'line_no': 2,
        'account_id': creditAccount,
        'party_id': partyId,
        'description': trimmedDesc,
        'currency_code': currencyCode,
        'debit': type == 'income' ? amount : 0,
        'credit': type == 'expense' ? amount : 0,
        'exchange_rate': exchangeRateToBase,
        'base_debit': type == 'income' ? baseAmount : 0,
        'base_credit': type == 'expense' ? baseAmount : 0,
      });

      // 4) Verify balance before posting.
      final totals = await txn.rawQuery('''
        SELECT COALESCE(SUM(base_debit),0) AS d,
               COALESCE(SUM(base_credit),0) AS c
        FROM journal_lines WHERE journal_entry_id = ?
      ''', [journalId]);
      final debit = (totals.first['d'] as num).toDouble();
      final credit = (totals.first['c'] as num).toDouble();
      if ((debit - credit).abs() > 0.0001) {
        throw StateError('القيد غير متوازن؛ تم إلغاء العملية بالكامل');
      }

      await txn.update(
        'journal_entries',
        {
          'status': 'posted',
          'posted_at': postedAt,
        },
        where: 'id = ?',
        whereArgs: [journalId],
      );

      await txn.insert('audit_logs', {
        'id': '${journalId}_audit',
        'table_name': 'transactions',
        'record_id': id,
        'action': 'post',
        'after_json':
            '{"type":"$transactionType","amount":$amount,"currency":"$currencyCode","baseAmount":$baseAmount}',
      });
    });

    // Enqueue for Offline-First sync in FK-safe order after local commit.
    try {
      await SyncService.instance.enqueue(
        tableName: 'journal_entries',
        recordId: journalId,
        operation: 'upsert',
        payload: {
          'id': journalId,
          'project_id': projectId,
          'phase_id': phaseId,
          'period_id': periodId,
          'entry_no': entryNo,
          'entry_date': dateText,
          'description': trimmedDesc,
          'source_type': 'transaction',
          'source_id': id,
          'status': 'posted',
          'posted_at': postedAt,
        },
      );

      await SyncService.instance.enqueue(
        tableName: 'transactions',
        recordId: id,
        operation: 'upsert',
        payload: {
          'id': id,
          'project_id': projectId,
          'phase_id': phaseId,
          'period_id': periodId,
          'transaction_date': dateText,
          'transaction_type': transactionType,
          'description': trimmedDesc,
          'party_id': partyId,
          'currency_code': currencyCode,
          'amount': amount,
          'exchange_rate': exchangeRateToBase,
          'base_amount': baseAmount,
          'payment_account_id': cashAccount,
          'expense_account_id': counterAccount,
          'journal_entry_id': journalId,
          'reference_no': referenceNo,
        },
      );

      await SyncService.instance.enqueue(
        tableName: 'journal_lines',
        recordId: '${journalId}_1',
        operation: 'upsert',
        payload: {
          'id': '${journalId}_1',
          'journal_entry_id': journalId,
          'line_no': 1,
          'account_id': debitAccount,
          'party_id': partyId,
          'description': trimmedDesc,
          'currency_code': currencyCode,
          'debit': type == 'expense' ? amount : 0,
          'credit': type == 'income' ? amount : 0,
          'exchange_rate': exchangeRateToBase,
          'base_debit': type == 'expense' ? baseAmount : 0,
          'base_credit': type == 'income' ? baseAmount : 0,
        },
      );

      await SyncService.instance.enqueue(
        tableName: 'journal_lines',
        recordId: '${journalId}_2',
        operation: 'upsert',
        payload: {
          'id': '${journalId}_2',
          'journal_entry_id': journalId,
          'line_no': 2,
          'account_id': creditAccount,
          'party_id': partyId,
          'description': trimmedDesc,
          'currency_code': currencyCode,
          'debit': type == 'income' ? amount : 0,
          'credit': type == 'expense' ? amount : 0,
          'exchange_rate': exchangeRateToBase,
          'base_debit': type == 'income' ? baseAmount : 0,
          'base_credit': type == 'expense' ? baseAmount : 0,
        },
      );
    } catch (_) {
      // Keep local commit intact; queue retries on next sync.
    }

    return id;
  }

  Future<List<Map<String, Object?>>> trialBalance(
    String projectId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await AppDatabase.instance.database;
    final where = StringBuffer("je.project_id = ? AND je.status = 'posted'");
    final args = <Object?>[projectId];
    if (from != null) {
      where.write(' AND je.entry_date >= ?');
      args.add(_date(from));
    }
    if (to != null) {
      where.write(' AND je.entry_date <= ?');
      args.add(_date(to));
    }
    return db.rawQuery('''
      SELECT a.code, a.name_ar, a.account_type,
        COALESCE(SUM(jl.base_debit),0) AS debit,
        COALESCE(SUM(jl.base_credit),0) AS credit,
        COALESCE(SUM(jl.base_debit - jl.base_credit),0) AS balance
      FROM journal_lines jl
      JOIN journal_entries je ON je.id = jl.journal_entry_id
      JOIN accounts a ON a.id = jl.account_id
      WHERE $where
      GROUP BY a.id, a.code, a.name_ar, a.account_type
      ORDER BY a.code
    ''', args);
  }

  Future<Map<String, double>> journalTotals(String projectId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(jl.base_debit),0) AS debit,
             COALESCE(SUM(jl.base_credit),0) AS credit
      FROM journal_lines jl
      JOIN journal_entries je ON je.id = jl.journal_entry_id
      WHERE je.project_id = ? AND je.status = 'posted'
    ''', [projectId]);
    return {
      'debit': (rows.first['debit'] as num).toDouble(),
      'credit': (rows.first['credit'] as num).toDouble(),
    };
  }

  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
