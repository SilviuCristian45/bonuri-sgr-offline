import 'dart:async';

import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'providers/app_provider.dart';
import 'screens/home_screen.dart';
import 'screens/terms_screen.dart';
import 'services/notification_service.dart';
import 'widgets/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ro_RO');
  await NotificationService.instance.initialize();

  final provider = AppProvider();
  await provider.initialize();

  // Resincronizare ușoară a notificărilor pentru bonurile active la pornire
  // (utilă după restart telefon sau actualizări ale sistemului).
  unawaited(
    NotificationService.instance.rescheduleAll(
      provider.allVouchers,
      provider.settings,
    ),
  );

  runApp(
    ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: const BonuriSgrApp(),
    ),
  );
}

class BonuriSgrApp extends StatelessWidget {
  const BonuriSgrApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.select<AppProvider, ThemeMode>(
      (p) => p.settings.themeMode,
    );

    const seedColor = Color(0xFF0F766E);

    return MaterialApp(
      title: 'Bonuri Garanție',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ro', 'RO'),
      supportedLocales: const [
        Locale('ro', 'RO'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      themeMode: themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: const AuthGate(
        child: TermsConsentGate(
          child: HomeScreen(),
        ),
      ),
    );
  }
}
