import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Configuration and initializer for Supabase client
class SupabaseConfig {
  SupabaseConfig._();

  // You can inject these at compile/runtime using:
  // --dart-define-from-file=config/supabase.json
  // Database setup: supabase/migrations/
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  /// Checks if valid Supabase credentials have been configured
  static bool get isConfigured =>
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      !supabaseUrl.contains('YOUR_PROJECT') &&
      supabaseUrl.startsWith('https://');

  /// Initialize Supabase if configured, otherwise logs notice
  static Future<bool> initialize() async {
    if (!isConfigured) {
      debugPrint(
        'ℹ️ [InsideTeam] Supabase is not yet configured. Running in Development Mock Mode.\n'
        '   To connect real Supabase, supply SUPABASE_URL and SUPABASE_ANON_KEY.',
      );
      return false;
    }

    try {
      await Supabase.initialize(
        url: supabaseUrl,
        // ignore: deprecated_member_use
        anonKey: supabaseAnonKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      debugPrint('✅ [InsideTeam] Supabase initialized successfully.');
      return true;
    } catch (e) {
      debugPrint('⚠️ [InsideTeam] Failed to initialize Supabase: $e');
      return false;
    }
  }
}
