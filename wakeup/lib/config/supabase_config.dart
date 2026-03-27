/// Supabase configuration — loads credentials securely.
///
/// IMPORTANT: Never hardcode keys. Use:
/// `--dart-define=SUPABASE_URL=your_url --dart-define=SUPABASE_ANON_KEY=your_key`
///
/// Build command:
/// ```
/// flutter run \
///   --dart-define=SUPABASE_URL=https://xxxxx.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=eyJ...
/// ```
library;

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakeup/core/app_logger.dart';

class SupabaseConfig {
  SupabaseConfig._();

  /// Supabase project URL from .env file
  static String get supabaseUrl => dotenv.env['SUPABASE_URL'] ?? '';

  /// Supabase anonymous key from .env file
  static String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY'] ?? '';

  /// Whether Supabase credentials are configured.
  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// The Supabase client singleton — available after [initialize].
  static SupabaseClient get client => Supabase.instance.client;

  /// Initialize Supabase. Must be called in main() before runApp().
  ///
  /// Gracefully skips initialization if credentials are missing,
  /// allowing development without Supabase keys.
  static Future<void> initialize() async {
    if (!isConfigured) {
      AppLogger.warning(
        'Supabase not configured. '
        'Pass --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...',
      );
      return;
    }

    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: supabaseAnonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );

    AppLogger.info('Supabase initialized ✅');
  }
}
