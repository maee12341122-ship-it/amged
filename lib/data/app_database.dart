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
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        final sql = await rootBundle.loadString('database/schema.sql');
        for (final statement in _splitSql(sql)) {
          await db.execute(statement);
        }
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
