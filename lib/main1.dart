import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/database/database_factory.dart';
import 'features/towers/presentation/towers_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDatabaseFactory();
  runApp(const TowerMonitorApp());
}

class TowerMonitorApp extends StatelessWidget {
  const TowerMonitorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF18A999);

    return MaterialApp(
      title: 'مراقبة الأبراج',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: ThemeMode.dark,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seedColor),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const TowersScreen(),
    );
  }
}
