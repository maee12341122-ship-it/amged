import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data/app_database.dart';
import 'features/dashboard/dashboard_screen.dart';

const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: _supabaseUrl,
        anonKey: _supabaseAnonKey,
      ).timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('Supabase init skipped: $e');
    }
  }

  try {
    await AppDatabase.instance.database.timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('Database init warning: $e');
  }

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
