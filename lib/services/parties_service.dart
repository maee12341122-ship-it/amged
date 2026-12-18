
import '../data/app_database.dart';

class PartiesService {
  Future<List<Map<String,Object?>>> list({String? type, String? search}) async {
    final db = await AppDatabase.instance.database;
    final where = <String>['is_active = 1'];
    final args = <Object?>[];
    if (type != null && type.isNotEmpty) { where.add('party_type = ?'); args.add(type); }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(name LIKE ? OR phone LIKE ?)');
      args..add('%${search.trim()}%')..add('%${search.trim()}%');
    }
    return db.query('parties', where: where.join(' AND '), whereArgs: args, orderBy: 'name COLLATE NOCASE');
  }

  Future<void> save({
    String? id, required String name, required String type,
    String? phone, String? address, String? notes,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('اسم الطرف مطلوب');
    const allowed = {'supplier','contractor','worker','customer','employee','other'};
    if (!allowed.contains(type)) throw ArgumentError('نوع الطرف غير صحيح');
    final db = await AppDatabase.instance.database;
    final key = id ?? DateTime.now().microsecondsSinceEpoch.toString();
    final values = {
      'name': name.trim(), 'party_type': type,
      'phone': phone?.trim(), 'address': address?.trim(), 'notes': notes?.trim(),
      'is_active': 1,
    };
    if (id == null) {
      await db.insert('parties', {'id': key, ...values});
    } else {
      final changed = await db.update('parties', values, where: 'id = ?', whereArgs: [id]);
      if (changed == 0) throw StateError('الطرف المطلوب تعديله غير موجود');
    }
  }

  Future<void> deactivate(String id) async {
    final db = await AppDatabase.instance.database;
    await db.update('parties', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
  }
}
