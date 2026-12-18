
import 'package:flutter/material.dart';
import '../../services/project_repository.dart';
import '../../services/accounting_service.dart';

class ProjectDetailScreen extends StatefulWidget {
  final Map<String, Object?> project;
  const ProjectDetailScreen({super.key, required this.project});
  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  final repo = ProjectRepository();
  late Future<List<Map<String, Object?>>> phasesFuture;
  late Future<List<Map<String, Object?>>> periodsFuture;
  late Future<Map<String, double>> totalsFuture;

  String get projectId => widget.project['id'] as String;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    phasesFuture = repo.getPhases(projectId);
    periodsFuture = repo.getPeriods(projectId);
    totalsFuture = AccountingService().journalTotals(projectId);
  }

  Future<void> _addPhase() async {
    final name = TextEditingController();
    final date = TextEditingController(text: DateTime.now().toIso8601String().substring(0,10));
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: const Text('إضافة مرحلة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المرحلة')),
        TextField(controller: date, decoration: const InputDecoration(labelText: 'تاريخ البداية')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إضافة')),
      ],
    ));
    if (ok == true && name.text.trim().isNotEmpty) {
      await repo.createPhase(projectId: projectId, name: name.text, startDate: date.text);
      if (mounted) setState(_reload);
    }
    name.dispose(); date.dispose();
  }

  Future<void> _generatePeriods(Map<String, Object?> phase) async {
    final start = DateTime.tryParse('${phase['start_date'] ?? widget.project['start_date']}');
    final endController = TextEditingController(text: DateTime.now().toIso8601String().substring(0,10));
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: Text('إنشاء تصفيات أسبوعية - ${phase['name']}'),
      content: TextField(controller: endController, decoration: const InputDecoration(labelText: 'تاريخ نهاية الفترة YYYY-MM-DD')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنشاء')),
      ],
    ));
    if (ok == true && start != null) {
      try {
        final end = DateTime.parse(endController.text);
        final count = await repo.generateWeeklyPeriods(
          projectId: projectId, phaseId: phase['id'] as String, start: start, end: end,
        );
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم إنشاء $count تصفية أسبوعية')));
        if (mounted) setState(_reload);
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    endController.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.project['name']}')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('ملخص المشروع', style: Theme.of(context).textTheme.titleLarge),
          Text('العملة الأساسية: ${widget.project['base_currency_code']}'),
          Text('تاريخ البداية: ${widget.project['start_date']}'),
          FutureBuilder<Map<String,double>>(future: totalsFuture, builder: (_, s) {
            if (!s.hasData) return const LinearProgressIndicator();
            return Text('إجمالي المدين: ${s.data!['debit']!.toStringAsFixed(2)}  |  إجمالي الدائن: ${s.data!['credit']!.toStringAsFixed(2)}');
          }),
        ],
      ))),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('المراحل', style: Theme.of(context).textTheme.titleLarge),
        TextButton.icon(onPressed: _addPhase, icon: const Icon(Icons.add), label: const Text('مرحلة')),
      ]),
      FutureBuilder<List<Map<String,Object?>>>(future: phasesFuture, builder: (_, s) {
        if (!s.hasData) return const LinearProgressIndicator();
        return Column(children: s.data!.map((ph) => Card(child: ListTile(
          title: Text('${ph['phase_no']}. ${ph['name']}'),
          subtitle: Text('البداية: ${ph['start_date'] ?? 'غير محدد'}'),
          trailing: IconButton(icon: const Icon(Icons.calendar_month), tooltip: 'إنشاء تصفيات أسبوعية',
            onPressed: () => _generatePeriods(ph)),
        ))).toList());
      }),
      const SizedBox(height: 12),
      Text('التصفيات الأسبوعية', style: Theme.of(context).textTheme.titleLarge),
      FutureBuilder<List<Map<String,Object?>>>(future: periodsFuture, builder: (_, s) {
        if (!s.hasData) return const LinearProgressIndicator();
        if (s.data!.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('لم تُنشأ تصفيات بعد.'));
        return Column(children: s.data!.map((p) => Card(child: ListTile(
          title: Text('التصفية رقم ${p['period_no']}'),
          subtitle: Text('${p['start_date']} إلى ${p['end_date']} • ${p['phase_name'] ?? ''}'),
          trailing: Chip(label: Text('${p['status']}')),
          onTap: () async {
            if (p['status'] == 'closed') return;
            final yes = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
              title: const Text('إقفال التصفية'),
              content: const Text('لن تقبل هذه التصفية حركات جديدة بعد الإقفال. هل تريد المتابعة؟'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إقفال')),
              ],
            ));
            if (yes == true) {
              try {
                await repo.closePeriod(p['id'] as String);
                if (mounted) setState(_reload);
              } catch (e) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
              }
            }
          },
        ))).toList());
      }),
    ]),
  );
}
