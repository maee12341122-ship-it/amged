import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/app_database.dart';

class SyncResult {
  final int pushed;
  final int pulled;
  final int failed;
  final List<String> errors;

  const SyncResult({
    required this.pushed,
    required this.pulled,
    required this.failed,
    required this.errors,
  });
}

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const List<String> _pushOrder = [
    'projects',
    'accounts',
    'journal_entries',
    'transactions',
    'journal_lines',
  ];

  // Columns allowed in Supabase public tables (prevents PGRST204 / column errors)
  static const Map<String, Set<String>> _allowedColumns = {
    'projects': {
      'id',
      'name',
      'base_currency_code',
      'updated_at',
      'device_id',
      'is_deleted',
    },
    'accounts': {
      'id',
      'code',
      'name_ar',
      'account_type',
      'updated_at',
      'device_id',
      'is_deleted',
    },
    'journal_entries': {
      'id',
      'project_id',
      'phase_id',
      'period_id',
      'entry_no',
      'entry_date',
      'description',
      'source_type',
      'source_id',
      'status',
      'posted_at',
      'updated_at',
      'device_id',
      'is_deleted',
    },
    'transactions': {
      'id',
      'project_id',
      'phase_id',
      'period_id',
      'transaction_date',
      'transaction_type',
      'description',
      'party_id',
      'currency_code',
      'amount',
      'exchange_rate',
      'base_amount',
      'payment_account_id',
      'expense_account_id',
      'journal_entry_id',
      'reference_no',
      'updated_at',
      'device_id',
      'is_deleted',
    },
    'journal_lines': {
      'id',
      'journal_entry_id',
      'line_no',
      'account_id',
      'party_id',
      'description',
      'currency_code',
      'debit',
      'credit',
      'exchange_rate',
      'base_debit',
      'base_credit',
      'updated_at',
      'device_id',
      'is_deleted',
    },
  };

  bool get isConfigured {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> enqueue({
    required String tableName,
    required String recordId,
    required String operation,
    required Map<String, Object?> payload,
  }) async {
    final db = await AppDatabase.instance.database;
    final enriched = <String, Object?>{
      ...payload,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'is_deleted': operation == 'delete' ? 1 : 0,
    };

    await db.insert('sync_queue', {
      'table_name': tableName,
      'record_id': recordId,
      'operation': operation,
      'payload_json': jsonEncode(enriched),
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'attempts': 0,
    });
  }

  Map<String, dynamic> _sanitizePayload(
    String table,
    Map<String, dynamic> raw,
    String recordId,
    bool isDeleted,
  ) {
    final allowed = _allowedColumns[table];
    final cleaned = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (allowed != null && !allowed.contains(entry.key)) continue;
      cleaned[entry.key] = entry.value;
    }
    cleaned['id'] = recordId;
    cleaned['is_deleted'] = isDeleted;
    cleaned['updated_at'] = DateTime.now().toUtc().toIso8601String();
    return cleaned;
  }

  Future<SyncResult> syncNow({String? lastPulledIso}) async {
    if (!isConfigured) {
      return const SyncResult(
        pushed: 0,
        pulled: 0,
        failed: 0,
        errors: ['Supabase غير مهيأ بعد (تحقق من --dart-define)'],
      );
    }

    final client = Supabase.instance.client;
    final db = await AppDatabase.instance.database;

    int pushed = 0;
    int pulled = 0;
    int failed = 0;
    final errors = <String>[];

    // 1) Push pending items in FK-safe order.
    for (final table in _pushOrder) {
      final rows = await db.query(
        'sync_queue',
        where: 'table_name = ?',
        whereArgs: [table],
        orderBy: 'id ASC',
      );

      for (final row in rows) {
        final queueId = row['id'] as int;
        final operation = row['operation'] as String;
        final recordId = row['record_id'] as String;
        final attempts = (row['attempts'] as int?) ?? 0;

        try {
          final decoded =
              jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
          final payload = _sanitizePayload(
            table,
            decoded,
            recordId,
            operation == 'delete',
          );

          await client.from(table).upsert(payload, onConflict: 'id');

          await db.delete('sync_queue', where: 'id = ?', whereArgs: [queueId]);
          pushed++;
        } catch (e) {
          failed++;
          errors.add('$table/$recordId: $e');
          await db.update(
            'sync_queue',
            {
              'attempts': attempts + 1,
              'last_error': e.toString(),
            },
            where: 'id = ?',
            whereArgs: [queueId],
          );
        }
      }
    }

    // 2) Pull remote updates in FK-safe order.
    for (final table in _pushOrder) {
      try {
        final query = client.from(table).select();
        final List<dynamic> remoteRows = lastPulledIso != null
            ? await query.gt('updated_at', lastPulledIso)
            : await query;

        for (final item in remoteRows) {
          final map = Map<String, dynamic>.from(item as Map);
          final isDeleted = map['is_deleted'] == true;
          final recordId = map['id']?.toString();
          if (recordId == null || recordId.isEmpty) continue;

          if (isDeleted) {
            await db.delete(table, where: 'id = ?', whereArgs: [recordId]);
          } else {
            await _upsertLocalRow(db, table, map);
          }
          pulled++;
        }
      } catch (e) {
        failed++;
        errors.add('pull $table: $e');
      }
    }

    return SyncResult(
      pushed: pushed,
      pulled: pulled,
      failed: failed,
      errors: errors,
    );
  }

  Future<void> _upsertLocalRow(
    Database db,
    String table,
    Map<String, dynamic> remoteRow,
  ) async {
    final tableInfo = await db.rawQuery('PRAGMA table_info($table)');
    final validColumns = tableInfo
        .map((col) => col['name']?.toString())
        .whereType<String>()
        .toSet();

    final localRow = <String, Object?>{};
    for (final entry in remoteRow.entries) {
      if (!validColumns.contains(entry.key)) continue;
      if (entry.value is bool) {
        localRow[entry.key] = (entry.value as bool) ? 1 : 0;
      } else {
        localRow[entry.key] = entry.value as Object?;
      }
    }

    if (localRow.isNotEmpty) {
      await db.insert(
        table,
        localRow,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}
