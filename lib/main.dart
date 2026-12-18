import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data/app_database.dart';
import 'features/dashboard/dashboard_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDatabase.instance.database;
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
  runApp(const MuqawalaApp());
}

class MuqawalaApp extends StatelessWidget {
  const MuqawalaApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFFB8872B);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'إدارة المقاولات',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        fontFamily: 'Arial',
        scaffoldBackgroundColor: const Color(0xFFF7F7F5),
        appBarTheme: const AppBarTheme(centerTitle: true),
      ),
      home: const DashboardScreen(),
    );
  }
}
