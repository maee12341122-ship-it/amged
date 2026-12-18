import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();
  Database? _db;

  static const String _syncQueueSql = '''
    CREATE TABLE IF NOT EXISTS sync_queue (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      table_name TEXT NOT NULL,
      record_id TEXT NOT NULL,
      operation TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      created_at TEXT NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0,
      last_error TEXT
    );
  ''';

  static const String _syncQueueIndexSql = '''
    CREATE INDEX IF NOT EXISTS idx_sync_queue_table_record
      ON sync_queue (table_name, record_id);
  ''';

  Future<Database> get database async {
    if (_db != null) return _db!;

    late final String dbPath;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      dbPath = 'muqawala_accounting.db';
    } else {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }
      final dir = await getApplicationDocumentsDirectory();
      dbPath = p.join(dir.path, 'muqawala_accounting.db');
    }

    _db = await openDatabase(
      dbPath,
      version: 2,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        final sql = await rootBundle.loadString('database/schema.sql');
        for (final statement in _splitSql(sql)) {
          await db.execute(statement);
        }
        await db.execute(_syncQueueSql);
        await db.execute(_syncQueueIndexSql);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(_syncQueueSql);
          await db.execute(_syncQueueIndexSql);
        }
      },
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute(_syncQueueSql);
        await db.execute(_syncQueueIndexSql);
      },
    );
    return _db!;
  }

  List<String> _splitSql(String sql) {
    final statements = <String>[];
    final lines = sql.split(RegExp(r'\r?\n'));
    final buffer = StringBuffer();
    var inTrigger = false;
    var inSingle = false;
    var inDouble = false;

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('--')) continue;
      if (trimmed.toUpperCase().startsWith('CREATE TRIGGER')) {
        inTrigger = true;
      }
      buffer.writeln(line);

      if (inTrigger) {
        if (line == 'END;') {
          statements.add(buffer.toString().trim());
          buffer.clear();
          inTrigger = false;
        }
        continue;
      }

      for (var i = 0; i < line.length; i++) {
        final c = line[i];
        if (c == "'" && !inDouble) inSingle = !inSingle;
        if (c == '"' && !inSingle) inDouble = !inDouble;
        if (c == ';' && !inSingle && !inDouble) {
          final value = buffer.toString().trim();
          if (value.isNotEmpty) statements.add(value);
          buffer.clear();
          inSingle = false;
          inDouble = false;
          break;
        }
      }
    }
    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) statements.add(tail);
    return statements;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
