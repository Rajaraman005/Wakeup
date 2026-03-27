/// Main entry point for the Wake Up app.
/// Sets up ProviderScope, initializes services, and launches the app.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:wakeup/config/supabase_config.dart';
import 'package:wakeup/services/background_service.dart';
import 'package:wakeup/services/alarm_service.dart';
import 'package:wakeup/providers/journey_provider.dart';
import 'package:wakeup/screens/auth/auth_gate.dart';
import 'package:wakeup/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait mode
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  // Set system UI overlay style for light theme
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: AppTheme.primaryLight,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));

  // Load environment variables
  await dotenv.load(fileName: ".env");

  // Initialize Supabase before anything else
  await SupabaseConfig.initialize();

  // Initialize background service in main isolate BEFORE runApp.
  // This MUST happen here (not in a widget) to avoid the isolate error.
  await BackgroundService.initialize();

  // Initialize notification system early — creates channels + requests permission
  await AlarmService().initialize();

  runApp(const ProviderScope(child: WakeUpApp()));
}

class WakeUpApp extends ConsumerStatefulWidget {
  const WakeUpApp({super.key});

  @override
  ConsumerState<WakeUpApp> createState() => _WakeUpAppState();
}

class _WakeUpAppState extends ConsumerState<WakeUpApp> {
  @override
  void initState() {
    super.initState();
    // Initialize remaining services (alarm, recovery) after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(journeyProvider.notifier).initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wake Up',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const AuthGate(),
    );
  }
}
