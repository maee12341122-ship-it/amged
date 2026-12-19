import 'package:flutter/material.dart';
import '../../data/app_database.dart';
import '../../services/accounting_service.dart';

class TransactionEntryScreen extends StatefulWidget {
  const TransactionEntryScreen({super.key});
  @override
  State<TransactionEntryScreen> createState() => _TransactionEntryScreenState();
}

class _TransactionEntryScreenState extends State<TransactionEntryScreen> {
  final form = GlobalKey<FormState>();
  final description = TextEditingController();
  final amount = TextEditingController();
  final rate = TextEditingController(text: '1');
  final workerCount = TextEditingController(text: '1');
  final date = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );

  List<Map<String, Object?>> projects = [];
  List<Map<String, Object?>> periods = [];
  List<Map<String, Object?>> workerRates = [];

  String? projectId, periodId, selectedRoleId;
  String currency = 'YER';
  String entryMode = 'wages'; // wages | expense | income
  double shiftMultiplier = 1.0; // 1.0 = يوم كامل, 0.5 = نصف يوم
  bool loading = true, saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    rate.dispose();
    workerCount.dispose();
    date.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final data = await db.query(
      'projects',
      where: 'status = ?',
      whereArgs: ['active'],
      orderBy: 'name',
    );
    final ratesData = await db.query(
      'worker_rates',
      where: 'is_active = ?',
      whereArgs: [1],
      orderBy: 'role_name ASC',
    );
    if (!mounted) return;
    setState(() {
      projects = data;
      workerRates = ratesData;
      projectId = data.isNotEmpty ? data.first['id'] as String : null;
      if (projectId != null) {
        currency = data.first['base_currency_code'] as String;
      }
      if (workerRates.isNotEmpty) {
        selectedRoleId = workerRates.first['id'] as String;
        _recalculateWage();
      }
      loading = false;
    });
    await _loadPeriods();
  }

  Future<void> _loadPeriods() async {
    if (projectId == null) return;
    final db = await AppDatabase.instance.database;
    final data = await db.query(
      'project_periods',
      where: 'project_id = ? AND status != ?',
      whereArgs: [projectId, 'closed'],
      orderBy: 'period_no DESC',
    );
    if (!mounted) return;
    setState(() {
      periods = data;
      periodId = data.isNotEmpty ? data.first['id'] as String : null;
    });
  }

  void _recalculateWage() {
    if (entryMode != 'wages' || selectedRoleId == null) return;
    final role = workerRates.firstWhere(
      (r) => r['id'] == selectedRoleId,
      orElse: () => {},
    );
    if (role.isEmpty) return;

    final roleName = role['role_name']?.toString() ?? 'عامل';
    final dailyRate = (role['daily_rate'] as num?)?.toDouble() ?? 0;
    final roleCurrency = role['currency_code']?.toString() ?? 'YER';
    final count = double.tryParse(workerCount.text.trim()) ?? 0;

    final total = count * shiftMultiplier * dailyRate;
    final countText =
        count % 1 == 0 ? count.toInt().toString() : count.toString();
    final shiftLabel = shiftMultiplier == 1.0
        ? 'يوم كامل'
        : shiftMultiplier == 0.5
            ? 'نصف يوم'
            : '$shiftMultiplier يوم';

    currency = roleCurrency;
    if (projectId != null) {
      final baseCurr = projects
          .firstWhere((p) => p['id'] == projectId)['base_currency_code']
          ?.toString();
      if (currency == baseCurr) {
        rate.text = '1';
      }
    }

    amount.text = total % 1 == 0
        ? total.toInt().toString()
        : total.toStringAsFixed(2);
    description.text = 'أجرة $countText $roleName ($shiftLabel)';
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    if (projectId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أنشئ مشروعاً أولاً')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      final actualType = entryMode == 'income' ? 'income' : 'expense';
      await AccountingService().recordCashTransaction(
        projectId: projectId!,
        periodId: periodId,
        date: DateTime.parse(date.text.trim()),
        type: actualType,
        description: description.text.trim(),
        amount: double.parse(amount.text.trim()),
        currencyCode: currency,
        exchangeRateToBase: double.parse(rate.text.trim()),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الحركة وترحيل قيدها المحاسبي')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('لم يتم الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('تسجيل حركة مالية / يومية')),
      body: projects.isEmpty
          ? const Center(
              child: Text('لا يوجد مشروع. أنشئ مشروعاً أولاً من شاشة المشاريع.'),
            )
          : Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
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
                    onChanged: (v) async {
                      setState(() {
                        projectId = v;
                        periodId = null;
                        periods = [];
                      });
                      final selected = projects.firstWhere((p) => p['id'] == v);
                      setState(() {
                        currency = selected['base_currency_code'] as String;
                        rate.text = '1';
                      });
                      await _loadPeriods();
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: periodId,
                    decoration: const InputDecoration(
                      labelText: 'التصفية الأسبوعية (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                    items: periods
                        .map(
                          (p) => DropdownMenuItem(
                            value: p['id'] as String,
                            child: Text(
                              'رقم ${p['period_no']} • ${p['start_date']} إلى ${p['end_date']}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => periodId = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: date,
                    decoration: const InputDecoration(
                      labelText: 'التاريخ YYYY-MM-DD',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      if (v == null || DateTime.tryParse(v) == null) {
                        return 'أدخل تاريخاً صحيحاً';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: entryMode,
                    decoration: const InputDecoration(
                      labelText: 'نوع الحركة',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'wages',
                        child: Text('أجور وتيسير العمل (حاسبة سريعة)'),
                      ),
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('مشتريات / مصروف نقدي'),
                      ),
                      DropdownMenuItem(
                        value: 'income',
                        child: Text('إيراد / عهدة نقدية'),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() {
                        entryMode = v ?? 'wages';
                        if (entryMode == 'wages') {
                          _recalculateWage();
                        }
                      });
                    },
                  ),
                  if (entryMode == 'wages' && workerRates.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'حاسبة اليومية السريعة',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              value: selectedRoleId,
                              decoration: const InputDecoration(
                                labelText: 'الفئة / الوظيفة',
                                border: OutlineInputBorder(),
                              ),
                              items: workerRates.map((r) {
                                final rName = r['role_name']?.toString() ?? '';
                                final rRate =
                                    (r['daily_rate'] as num?)?.toDouble() ?? 0;
                                final rCurr =
                                    r['currency_code']?.toString() ?? 'YER';
                                return DropdownMenuItem(
                                  value: r['id'] as String,
                                  child: Text(
                                    '$rName (${rRate.toStringAsFixed(0)} $rCurr)',
                                  ),
                                );
                              }).toList(),
                              onChanged: (v) {
                                setState(() {
                                  selectedRoleId = v;
                                  _recalculateWage();
                                });
                              },
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: workerCount,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText: 'العدد',
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (_) => setState(_recalculateWage),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: DropdownButtonFormField<double>(
                                    value: shiftMultiplier,
                                    decoration: const InputDecoration(
                                      labelText: 'المدة',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: 1.0,
                                        child: Text('يوم كامل'),
                                      ),
                                      DropdownMenuItem(
                                        value: 0.5,
                                        child: Text('نصف يوم'),
                                      ),
                                      DropdownMenuItem(
                                        value: 1.5,
                                        child: Text('يوم ونصف'),
                                      ),
                                      DropdownMenuItem(
                                        value: 2.0,
                                        child: Text('يومين'),
                                      ),
                                    ],
                                    onChanged: (v) {
                                      setState(() {
                                        shiftMultiplier = v ?? 1.0;
                                        _recalculateWage();
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: description,
                    decoration: const InputDecoration(
                      labelText: 'البيان',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'البيان مطلوب' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      return n == null || n <= 0 ? 'أدخل مبلغاً صحيحاً' : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: currency,
                    decoration: const InputDecoration(
                      labelText: 'عملة الحركة',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'YER', child: Text('ريال يمني')),
                      DropdownMenuItem(value: 'SAR', child: Text('ريال سعودي')),
                      DropdownMenuItem(value: 'USD', child: Text('دولار أمريكي')),
                    ],
                    onChanged: (v) => setState(() {
                      currency = v ?? 'YER';
                      if (currency ==
                          projects.firstWhere(
                            (p) => p['id'] == projectId,
                          )['base_currency_code']) {
                        rate.text = '1';
                      }
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: rate,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'سعر الصرف إلى عملة المشروع الأساسية',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      return n == null || n <= 0
                          ? 'أدخل سعر صرف أكبر من صفر'
                          : null;
                    },
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: saving ? null : _save,
                    icon: const Icon(Icons.save),
                    label: Text(saving ? 'جارٍ الحفظ...' : 'حفظ وترحيل القيد'),
                  ),
                ],
              ),
            ),
    );
  }
}
