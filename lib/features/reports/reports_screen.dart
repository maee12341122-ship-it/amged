import 'package:flutter/material.dart';
import '../../data/app_database.dart';
import '../../services/reports_service.dart';
import '../../services/export_service.dart';
import '../../services/backup_service.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _sarRateController = TextEditingController(text: '410');
  List<Map<String, Object?>> projects = [];
  String? projectId;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sarRateController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final list = await db.query('projects', orderBy: 'created_at DESC');
    if (!mounted) return;
    setState(() {
      projects = list;
      projectId ??= list.isNotEmpty ? list.first['id'] as String : null;
    });
  }

  Future<void> _exportWeeklyExcel() async {
    if (projectId == null) return;
    setState(() => busy = true);
    try {
      final db = await AppDatabase.instance.database;
      final project = projects.firstWhere((p) => p['id'] == projectId);
      final projectName = project['name']?.toString() ?? 'المشروع';

      final periods = await db.query(
        'project_periods',
        where: 'project_id = ?',
        whereArgs: [projectId],
        orderBy: 'period_no ASC',
      );
      final transactions = await db.query(
        'transactions',
        where: 'project_id = ?',
        whereArgs: [projectId],
        orderBy: 'transaction_date ASC, id ASC',
      );

      if (periods.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لا توجد تصفيات أسبوعية مسجلة لهذا المشروع بعد.'),
          ),
        );
        return;
      }

      final sarRate = double.tryParse(_sarRateController.text.trim()) ?? 410.0;
      final service = ExportService();
      final safeName = projectName.replaceAll(RegExp(r'\s+'), '_');
      final file = await service.exportProjectExcelReport(
        fileName: 'كشف_مصروفات_$safeName',
        projectName: projectName,
        periods: periods,
        transactions: transactions,
        sarExchangeRate: sarRate > 0 ? sarRate : 410.0,
      );
      await service.share(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل تصدير الكشف الأسبوعي: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _export(String type) async {
    if (projectId == null) return;
    setState(() => busy = true);
    try {
      final rows = await ReportsService().trialBalance(projectId!);
      final headers = [
        'رقم الحساب',
        'اسم الحساب',
        'نوع الحساب',
        'مدين',
        'دائن',
        'الرصيد',
      ];
      final data = rows
          .map((r) => [
                r['code'],
                r['name_ar'],
                r['account_type'],
                r['debit'],
                r['credit'],
                r['net_balance'],
              ])
          .toList();
      final service = ExportService();
      final file = switch (type) {
        'xlsx' => await service.exportExcel('ميزان_المراجعة', headers, data),
        'docx' => await service.exportWord(
            'ميزان_المراجعة',
            'ميزان المراجعة',
            headers,
            data,
          ),
        _ => await service.exportPdf(
            'ميزان_المراجعة',
            'ميزان المراجعة',
            headers,
            data,
          ),
      };
      await service.share(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل التصدير: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('التقارير والنسخ الاحتياطي')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (projects.isEmpty)
              const Text('أنشئ مشروعاً أولاً لعرض تقاريره.')
            else
              DropdownButtonFormField<String>(
                value: projectId,
                decoration: const InputDecoration(
                  labelText: 'المشروع',
                  border: OutlineInputBorder(),
                ),
                items: projects
                    .map(
                      (p) => DropdownMenuItem(
                        value: p['id'] as String,
                        child: Text('${p['name']}'),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => projectId = v),
              ),
            const SizedBox(height: 16),
            Text(
              'الكشف الأسبوعي وملخص المرحلة (مطابق للإكسل)',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _sarRateController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'سعر الصرف المعتمد (ريال يمني / ريال سعودي)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: busy || projectId == null ? null : _exportWeeklyExcel,
              icon: const Icon(Icons.table_view),
              label: const Text('تصدير الكشف الأسبوعي (Excel)'),
            ),
            const Divider(height: 32),
            Text(
              'ميزان المراجعة',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _export('pdf'),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _export('xlsx'),
                  icon: const Icon(Icons.table_chart),
                  label: const Text('Excel'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _export('docx'),
                  icon: const Icon(Icons.description),
                  label: const Text('Word'),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            const Divider(height: 32),
            Text(
              'النسخ الاحتياطي',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ListTile(
              leading: const Icon(Icons.backup),
              title: const Text('تصدير نسخة احتياطية'),
              onTap: () async {
                try {
                  await BackupService().exportBackup();
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$e')),
                    );
                  }
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore),
              title: const Text('استعادة نسخة احتياطية'),
              subtitle: const Text(
                'سيتم استبدال قاعدة البيانات الحالية بعد اختيار الملف',
              ),
              onTap: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('تأكيد الاستعادة'),
                    content: const Text(
                      'خذ نسخة احتياطية من بياناتك الحالية قبل الاستعادة. هل تريد المتابعة؟',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('متابعة'),
                      ),
                    ],
                  ),
                );
                if (yes == true) {
                  try {
                    await BackupService().restoreBackup();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تمت الاستعادة. أعد تشغيل التطبيق.'),
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('$e')),
                      );
                    }
                  }
                }
              },
            ),
          ],
        ),
      );
}
