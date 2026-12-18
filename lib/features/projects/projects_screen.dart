
import 'package:flutter/material.dart';
import '../../services/project_repository.dart';
import 'project_detail_screen.dart';

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});
  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  final repo = ProjectRepository();
  late Future<List<Map<String, Object?>>> future;

  @override
  void initState() { super.initState(); future = repo.getProjects(); }
  void refresh() => setState(() => future = repo.getProjects());

  Future<void> _newProject() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => const _NewProjectDialog(),
    );
    if (created == true) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المشاريع')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _newProject, icon: const Icon(Icons.add), label: const Text('مشروع جديد'),
    ),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Text('تعذر تحميل المشاريع: ${snapshot.error}'));
        final projects = snapshot.data ?? [];
        if (projects.isEmpty) return const Center(child: Text('لا توجد مشاريع بعد. اضغط «مشروع جديد».'));
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: projects.length,
          itemBuilder: (_, i) {
            final p = projects[i];
            return Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.apartment)),
              title: Text('${p['name']}'),
              subtitle: Text('العملة: ${p['base_currency_code']}  •  المراحل: ${p['phase_count']}  •  الفترات: ${p['period_count']}'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => ProjectDetailScreen(project: p),
              )).then((_) => refresh()),
            ));
          },
        );
      },
    ),
  );
}

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog();
  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final code = TextEditingController();
  final location = TextEditingController();
  final owner = TextEditingController();
  final phase = TextEditingController(text: 'المرحلة الأولى');
  final start = TextEditingController(text: DateTime.now().toIso8601String().substring(0,10));
  String currency = 'YER';
  bool saving = false;

  @override
  void dispose() {
    name.dispose(); code.dispose(); location.dispose(); owner.dispose(); phase.dispose(); start.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await ProjectRepository().createProject(
        name: name.text, code: code.text, baseCurrency: currency,
        startDate: start.text, location: location.text, ownerName: owner.text,
        firstPhaseName: phase.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('إنشاء مشروع'),
    content: SizedBox(width: 480, child: Form(
      key: form,
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _field(name, 'اسم المشروع', required: true),
        _field(code, 'رمز المشروع (اختياري)'),
        _field(location, 'الموقع'),
        _field(owner, 'المالك / صاحب المشروع'),
        _field(start, 'تاريخ البداية YYYY-MM-DD', required: true),
        _field(phase, 'اسم المرحلة الأولى', required: true),
        DropdownButtonFormField<String>(
          value: currency,
          decoration: const InputDecoration(labelText: 'العملة الأساسية', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'YER', child: Text('ريال يمني')),
            DropdownMenuItem(value: 'SAR', child: Text('ريال سعودي')),
            DropdownMenuItem(value: 'USD', child: Text('دولار أمريكي')),
          ],
          onChanged: (v) => setState(() => currency = v ?? 'YER'),
        ),
      ])),
    )),
    actions: [
      TextButton(onPressed: saving ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
      FilledButton(onPressed: saving ? null : save, child: Text(saving ? 'جارٍ الحفظ' : 'حفظ المشروع')),
    ],
  );

  Widget _field(TextEditingController c, String label, {bool required = false}) =>
    Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(
      controller: c,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: required ? (v) => (v == null || v.trim().isEmpty) ? 'هذا الحقل مطلوب' : null : null,
    ));
}
