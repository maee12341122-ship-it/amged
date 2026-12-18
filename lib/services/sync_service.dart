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
          decoded['id'] = recordId;
          decoded['is_deleted'] = operation == 'delete';
          decoded['updated_at'] ??= DateTime.now().toUtc().toIso8601String();

          await client.from(table).upsert(decoded, onConflict: 'id');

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
