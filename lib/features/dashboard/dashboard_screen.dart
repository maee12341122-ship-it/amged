
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../data/app_database.dart';
import '../transactions/transaction_entry_screen.dart';
import '../projects/projects_screen.dart';
import '../parties/parties_screen.dart';
import '../reports/reports_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int projectCount = 0;
  int transactionCount = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final p = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM projects')) ?? 0;
    final t = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM transactions')) ?? 0;
    if (!mounted) return;
    setState(() { projectCount = p; transactionCount = t; loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المقاولات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionEntryScreen()));
          _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('إضافة حركة'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('لوحة التحكم', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _stat('المشاريع', '$projectCount', Icons.apartment)),
                  const SizedBox(width: 12),
                  Expanded(child: _stat('الحركات', '$transactionCount', Icons.receipt_long)),
                ]),
                const SizedBox(height: 20),
                Card(child: ListTile(
                  leading: const Icon(Icons.business),
                  title: const Text('المشاريع والمراحل'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProjectsScreen())).then((_) => _load()),
                )),
                _menu(context, 'الحسابات ودليل الحسابات', Icons.account_balance, 'دليل الحسابات الأساسي موجود في قاعدة البيانات.'),
                _menu(context, 'التصفية الأسبوعية', Icons.calendar_view_week, 'إنشاء وإقفال التصفية الأسبوعية ضمن وحدة الفترات.'),
                Card(child: ListTile(leading: const Icon(Icons.groups), title: const Text('الموردون والمقاولون والعمال'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PartiesScreen())))),
                _menu(context, 'العهد والمستخلصات', Icons.assignment, 'الجداول والعلاقات الأساسية جاهزة في قاعدة البيانات.'),
                Card(child: ListTile(leading: const Icon(Icons.file_download), title: const Text('التقارير والتصدير والنسخ الاحتياطي'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportsScreen())))),
                const SizedBox(height: 80),
              ],
            ),
    );
  }

  Widget _stat(String title, String value, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 28), const SizedBox(height: 10),
        Text(value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        Text(title),
      ]),
    ),
  );

  Widget _menu(BuildContext context, String title, IconData icon, String message) => Card(
    child: ListTile(
      leading: Icon(icon), title: Text(title),
      trailing: const Icon(Icons.chevron_left),
      onTap: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))),
    ),
  );
}
