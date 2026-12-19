import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../data/app_database.dart';

class WorkerRatesScreen extends StatefulWidget {
  const WorkerRatesScreen({super.key});

  @override
  State<WorkerRatesScreen> createState() => _WorkerRatesScreenState();
}

class _WorkerRatesScreenState extends State<WorkerRatesScreen> {
  List<Map<String, Object?>> _rates = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadRates();
  }

  Future<void> _loadRates() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'worker_rates',
      orderBy: 'role_name ASC',
    );
    if (!mounted) return;
    setState(() {
      _rates = rows;
      _loading = false;
    });
  }

  Future<void> _showRateDialog({Map<String, Object?>? existing}) async {
    final nameController = TextEditingController(
      text: existing?['role_name']?.toString() ?? '',
    );
    final rateController = TextEditingController(
      text: existing != null
          ? ((existing['daily_rate'] as num?)?.toString() ?? '0')
          : '',
    );
    String currency = existing?['currency_code']?.toString() ?? 'YER';
    bool isActive = existing == null
        ? true
        : ((existing['is_active'] as int?) ?? 1) == 1;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'إضافة فئة عمل جديدة' : 'تعديل أجرة الفئة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الفئة (مثال: عامل، صباب، بناء)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rateController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'سعر اليومية',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: currency,
                  decoration: const InputDecoration(
                    labelText: 'العملة',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'YER', child: Text('ريال يمني (YER)')),
                    DropdownMenuItem(value: 'SAR', child: Text('ريال سعودي (SAR)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => currency = v);
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('مفعّلة في الإدخال اليومي'),
                  value: isActive,
                  onChanged: (v) => setDialogState(() => isActive = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;

    final roleName = nameController.text.trim();
    final dailyRate = double.tryParse(rateController.text.trim()) ?? -1;

    if (roleName.isEmpty || dailyRate < 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى إدخال اسم الفئة وسعر صحيح')),
      );
      return;
    }

    final db = await AppDatabase.instance.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final id = existing?['id']?.toString() ??
        'role_${DateTime.now().microsecondsSinceEpoch}';

    try {
      await db.insert(
        'worker_rates',
        {
          'id': id,
          'role_name': roleName,
          'daily_rate': dailyRate,
          'currency_code': currency,
          'is_active': isActive ? 1 : 0,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _loadRates();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر الحفظ: $e')),
      );
    }
  }

  Future<void> _deleteRate(String id, String roleName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الفئة'),
        content: Text('هل تريد حذف فئة "$roleName" من القائمة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final db = await AppDatabase.instance.database;
    await db.delete('worker_rates', where: 'id = ?', whereArgs: [id]);
    await _loadRates();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('أسعار اليومية (إعدادات المشرف)'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showRateDialog(),
        icon: const Icon(Icons.add),
        label: const Text('إضافة فئة'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rates.isEmpty
              ? const Center(child: Text('لا توجد فئات عمل بعد.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _rates.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _rates[index];
                    final id = item['id']?.toString() ?? '';
                    final name = item['role_name']?.toString() ?? '';
                    final rate = (item['daily_rate'] as num?)?.toDouble() ?? 0;
                    final currency = item['currency_code']?.toString() ?? 'YER';
                    final active = ((item['is_active'] as int?) ?? 1) == 1;

                    return Card(
                      child: ListTile(
                        leading: Icon(
                          active ? Icons.engineering : Icons.block,
                          color: active ? null : Colors.grey,
                        ),
                        title: Text(
                          name,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          'اليومية: ${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)} $currency'
                          '${active ? '' : ' (غير مفعّلة)'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'تعديل السعر',
                              icon: const Icon(Icons.edit),
                              onPressed: () => _showRateDialog(existing: item),
                            ),
                            IconButton(
                              tooltip: 'حذف',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteRate(id, name),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
