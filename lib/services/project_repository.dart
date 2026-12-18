
import 'package:sqflite/sqflite.dart';
import '../data/app_database.dart';

class ProjectRepository {
  Future<List<Map<String, Object?>>> getProjects() async {
    final db = await AppDatabase.instance.database;
    return db.rawQuery('''
      SELECT p.*,
        (SELECT COUNT(*) FROM project_phases ph WHERE ph.project_id = p.id) AS phase_count,
        (SELECT COUNT(*) FROM project_periods pp WHERE pp.project_id = p.id) AS period_count
      FROM projects p
      ORDER BY p.created_at DESC
    ''');
  }

  Future<String> createProject({
    required String name,
    required String code,
    required String baseCurrency,
    required String startDate,
    String? location,
    String? ownerName,
    String? notes,
    required String firstPhaseName,
  }) async {
    final db = await AppDatabase.instance.database;
    final nowId = DateTime.now().microsecondsSinceEpoch.toString();
    final phaseId = '${nowId}_phase';
    await db.transaction((txn) async {
      await txn.insert('projects', {
        'id': nowId,
        'name': name.trim(),
        'code': code.trim().isEmpty ? null : code.trim(),
        'location': location?.trim(),
        'owner_name': ownerName?.trim(),
        'start_date': startDate,
        'base_currency_code': baseCurrency,
        'status': 'active',
        'notes': notes?.trim(),
      });
      await txn.insert('project_phases', {
        'id': phaseId,
        'project_id': nowId,
        'name': firstPhaseName.trim().isEmpty ? 'المرحلة الأولى' : firstPhaseName.trim(),
        'phase_no': 1,
        'start_date': startDate,
        'status': 'active',
      });
    });
    return nowId;
  }

  Future<List<Map<String, Object?>>> getPhases(String projectId) async {
    final db = await AppDatabase.instance.database;
    return db.query('project_phases',
      where: 'project_id = ?', whereArgs: [projectId],
      orderBy: 'phase_no ASC');
  }

  Future<String> createPhase({
    required String projectId,
    required String name,
    required String startDate,
  }) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(MAX(phase_no), 0) + 1 AS next_no FROM project_phases WHERE project_id = ?',
      [projectId],
    );
    final nextNo = (rows.first['next_no'] as int?) ?? 1;
    final id = '${DateTime.now().microsecondsSinceEpoch}_phase';
    await db.insert('project_phases', {
      'id': id, 'project_id': projectId, 'name': name.trim(),
      'phase_no': nextNo, 'start_date': startDate, 'status': 'active',
    });
    return id;
  }

  Future<List<Map<String, Object?>>> getPeriods(String projectId) async {
    final db = await AppDatabase.instance.database;
    return db.rawQuery('''
      SELECT pp.*, ph.name AS phase_name
      FROM project_periods pp
      LEFT JOIN project_phases ph ON ph.id = pp.phase_id
      WHERE pp.project_id = ?
      ORDER BY pp.period_no DESC
    ''', [projectId]);
  }

  Future<int> generateWeeklyPeriods({
    required String projectId,
    required String phaseId,
    required DateTime start,
    required DateTime end,
  }) async {
    if (end.isBefore(start)) throw ArgumentError('تاريخ النهاية يسبق البداية');
    final db = await AppDatabase.instance.database;
    final existing = await db.rawQuery(
      'SELECT COALESCE(MAX(period_no), 0) AS max_no FROM project_periods WHERE project_id = ?',
      [projectId],
    );
    var periodNo = ((existing.first['max_no'] as int?) ?? 0) + 1;
    var cursor = DateTime(start.year, start.month, start.day);
    final finalDate = DateTime(end.year, end.month, end.day);
    var created = 0;

    await db.transaction((txn) async {
      while (!cursor.isAfter(finalDate)) {
        final candidateEnd = cursor.add(const Duration(days: 6));
        final periodEnd = candidateEnd.isAfter(finalDate) ? finalDate : candidateEnd;
        final id = '${DateTime.now().microsecondsSinceEpoch}_${periodNo}';
        await txn.insert('project_periods', {
          'id': id,
          'project_id': projectId,
          'phase_id': phaseId,
          'period_no': periodNo,
          'period_type': 'weekly',
          'start_date': _date(cursor),
          'end_date': _date(periodEnd),
          'status': 'open',
        });
        periodNo++;
        created++;
        cursor = periodEnd.add(const Duration(days: 1));
      }
    });
    return created;
  }

  Future<void> closePeriod(String periodId) async {
    final db = await AppDatabase.instance.database;
    final drafts = await db.rawQuery('''
      SELECT COUNT(*) AS c FROM journal_entries
      WHERE period_id = ? AND status = 'draft'
    ''', [periodId]);
    if ((drafts.first['c'] as int? ?? 0) > 0) {
      throw StateError('لا يمكن إقفال التصفية وهناك قيود غير مرحلة. راجع القيود أولاً.');
    }
    await db.update('project_periods', {'status': 'closed'},
      where: 'id = ? AND status != ?', whereArgs: [periodId, 'closed']);
  }

  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
