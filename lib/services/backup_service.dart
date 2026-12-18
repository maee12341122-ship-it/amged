import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import '../data/app_database.dart';

class BackupService {
  Future<File> createBackup() async {
    final db = await AppDatabase.instance.database;
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final dir = await getApplicationDocumentsDirectory();
    final source = File(p.join(dir.path, 'muqawala_accounting.db'));
    if (!await source.exists()) throw StateError('ملف قاعدة البيانات غير موجود');
    final backupDir = Directory(p.join(dir.path, 'backups'));
    await backupDir.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    return source.copy(p.join(backupDir.path, 'muqawala_backup_$stamp.db'));
  }

  Future<void> exportBackup() async {
    final file = await createBackup();
    await FilePicker.saveFile(
      dialogTitle: 'حفظ النسخة الاحتياطية',
      fileName: p.basename(file.path),
      bytes: await file.readAsBytes(),
    );
  }

  Future<void> restoreBackup() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['db'],
    );
    if (picked.isEmpty) return;
    final platformFile = picked.first;
    final bytes = platformFile.bytes ??
        (platformFile.path != null
            ? await File(platformFile.path!).readAsBytes()
            : null);
    if (bytes == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final target = File(p.join(dir.path, 'muqawala_accounting.db'));
    await AppDatabase.instance.close();
    final temp = File('${target.path}.restore');
    await temp.writeAsBytes(bytes, flush: true);
    // Validate SQLite file before replacing current database.
    final header = await temp.open(mode: FileMode.read);
    final signature = await header.read(16);
    await header.close();
    if (String.fromCharCodes(signature) != 'SQLite format 3\u0000') {
      await temp.delete();
      throw FormatException('الملف المحدد ليس قاعدة SQLite صحيحة');
    }
    if (await target.exists()) {
      await target.copy('${target.path}.before_restore');
    }
    await temp.rename(target.path);
  }
}
