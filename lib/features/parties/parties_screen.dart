import 'package:flutter/material.dart';
import '../../services/parties_service.dart';

class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key});
  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  final service = PartiesService();
  String type = '';
  String search = '';
  late Future<List<Map<String, Object?>>> future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = service.list(
        type: type.isEmpty ? null : type,
        search: search,
      );

  Future<void> _add() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => const _PartyDialog(),
    );
    if (result == true) setState(_load);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الموردون والمقاولون والعمال')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.person_add),
          label: const Text('إضافة طرف'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'بحث بالاسم أو الهاتف',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() {
                  search = v;
                  _load();
                }),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in const [
                    ('', 'الكل'),
                    ('supplier', 'مورد'),
                    ('contractor', 'مقاول'),
                    ('worker', 'عامل'),
                    ('customer', 'عميل'),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(item.$2),
                        selected: type == item.$1,
                        onSelected: (_) => setState(() {
                          type = item.$1;
                          _load();
                        }),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, Object?>>>(
                future: future,
                builder: (_, s) {
                  if (!s.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (s.data!.isEmpty) {
                    return const Center(child: Text('لا توجد بيانات'));
                  }
                  return ListView.builder(
                    itemCount: s.data!.length,
                    itemBuilder: (_, i) {
                      final p = s.data![i];
                      final label = switch (p['party_type']) {
                        'supplier' => 'مورد',
                        'contractor' => 'مقاول',
                        'worker' => 'عامل',
                        'customer' => 'عميل',
                        'employee' => 'موظف',
                        _ => 'أخرى',
                      };
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.person)),
                          title: Text('${p['name']}'),
                          subtitle:
                              Text('$label • ${p['phone'] ?? 'بدون هاتف'}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.archive_outlined),
                            onPressed: () async {
                              await service.deactivate('${p['id']}');
                              if (!mounted) return;
                              setState(_load);
                            },
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
}

class _PartyDialog extends StatefulWidget {
  const _PartyDialog();
  @override
  State<_PartyDialog> createState() => _PartyDialogState();
}

class _PartyDialogState extends State<_PartyDialog> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      phone = TextEditingController(),
      address = TextEditingController(),
      notes = TextEditingController();
  String type = 'supplier';
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    address.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await PartiesService().save(
        name: name.text,
        type: type,
        phone: phone.text,
        address: address.text,
        notes: notes.text,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة طرف'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'الاسم'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'الاسم مطلوب' : null,
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'النوع'),
                  items: const [
                    DropdownMenuItem(value: 'supplier', child: Text('مورد')),
                    DropdownMenuItem(value: 'contractor', child: Text('مقاول')),
                    DropdownMenuItem(value: 'worker', child: Text('عامل')),
                    DropdownMenuItem(value: 'customer', child: Text('عميل')),
                    DropdownMenuItem(value: 'employee', child: Text('موظف')),
                    DropdownMenuItem(value: 'other', child: Text('أخرى')),
                  ],
                  onChanged: (v) => setState(() => type = v ?? 'supplier'),
                ),
                TextFormField(
                  controller: phone,
                  decoration: const InputDecoration(labelText: 'الهاتف'),
                ),
                TextFormField(
                  controller: address,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                TextFormField(
                  controller: notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'جارٍ الحفظ' : 'حفظ'),
        ),
      ],
    );
  }
}
