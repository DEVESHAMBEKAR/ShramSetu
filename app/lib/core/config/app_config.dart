import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AppConfig {
  static const String defaultSupabaseUrl = 'https://epcevntwhwyrrexlezco.supabase.co';
  static const String defaultSupabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImVwY2V2bnR3aHd5cnJleGxlemNvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODg0NTY4NDAsImV4cCI6MjEwNDAzMjg0MH0.m9gDAC3owCym6DMOlqKHAK2YJAUpaJ7UEzGEpBJroHo';

  static String? _configurationError;

  static String? get configurationError => _configurationError;
  static bool get hasConfigurationError => _configurationError != null;

  static String get resolvedSupabaseUrl {
    final envUrl = dotenv.isInitialized ? (dotenv.env['SUPABASE_URL'] ?? '') : '';
    if (envUrl.isNotEmpty) return envUrl;
    const def = String.fromEnvironment('SUPABASE_URL', defaultValue: defaultSupabaseUrl);
    return def.isNotEmpty ? def : defaultSupabaseUrl;
  }

  static String get resolvedSupabaseAnonKey {
    final envKey = dotenv.isInitialized ? (dotenv.env['SUPABASE_ANON_KEY'] ?? '') : '';
    if (envKey.isNotEmpty) return envKey;
    const def = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: defaultSupabaseAnonKey);
    return def.isNotEmpty ? def : defaultSupabaseAnonKey;
  }

  static Future<void> initialize() async {
    _configurationError = null;
    try {
      await dotenv.load(fileName: ".env");
    } catch (e) {
      debugPrint('[AppConfig] .env not loaded from root, trying fallback: $e');
      try {
        await dotenv.load(fileName: "assets/.env");
      } catch (_) {}
    }

    String supabaseUrl = dotenv.isInitialized ? (dotenv.env['SUPABASE_URL'] ?? '') : '';
    if (supabaseUrl.isEmpty) {
      supabaseUrl = const String.fromEnvironment('SUPABASE_URL', defaultValue: defaultSupabaseUrl);
    }

    String supabaseAnonKey = dotenv.isInitialized ? (dotenv.env['SUPABASE_ANON_KEY'] ?? '') : '';
    if (supabaseAnonKey.isEmpty) {
      supabaseAnonKey = const String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: defaultSupabaseAnonKey);
    }

    final envMockValue = dotenv.isInitialized ? dotenv.env['USE_MOCK_DATA'] : null;
    const dartDefineMock = String.fromEnvironment('USE_MOCK_DATA', defaultValue: 'false');
    final bool requestedMock = (envMockValue == 'true') || (dartDefineMock == 'true');

    if (!requestedMock) {
      if (supabaseUrl.isEmpty || !supabaseUrl.startsWith('https://') || supabaseUrl.contains('your-project-id')) {
        _configurationError = 'Invalid or missing SUPABASE_URL for LIVE mode.';
        debugPrint('[AppConfig] ERROR: $_configurationError');
        return;
      }

      if (supabaseAnonKey.isEmpty || supabaseAnonKey.contains('your-publishable-anon-key')) {
        _configurationError = 'Invalid or missing SUPABASE_ANON_KEY for LIVE mode.';
        debugPrint('[AppConfig] ERROR: $_configurationError');
        return;
      }

      try {
        // Prevent re-initialization error if client is already active
        try {
          final _ = Supabase.instance.client;
          debugPrint('[AppConfig] Supabase already initialized.');
          return;
        } catch (_) {}

        await Supabase.initialize(
          url: supabaseUrl,
          publishableKey: supabaseAnonKey,
        );
        debugPrint('[AppConfig] Connected to Supabase LIVE backend successfully.');
      } catch (e) {
        _configurationError = 'Failed to connect to Supabase: $e';
        debugPrint('[AppConfig] ERROR: $_configurationError');
      }
    } else {
      debugPrint('[AppConfig] Operating in MOCK / TESTING MODE.');
    }
  }

  static bool get isSupabaseInitialized {
    try {
      final _ = Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool get useMockData {
    // In unit tests (no Supabase initialized), always use mock
    if (!isSupabaseInitialized) return true;
    if (dotenv.isInitialized && dotenv.env['USE_MOCK_DATA'] != null) {
      return dotenv.env['USE_MOCK_DATA'] == 'true';
    }
    const envMock = String.fromEnvironment('USE_MOCK_DATA', defaultValue: 'false');
    return envMock == 'true';
  }

  static String get environmentName {
    return useMockData ? 'MOCK / TESTING' : 'LIVE';
  }

  static String get otpProvider {
    if (dotenv.isInitialized && dotenv.env['OTP_PROVIDER'] != null) {
      return dotenv.env['OTP_PROVIDER']!.toLowerCase().trim();
    }
    const envVal = String.fromEnvironment('OTP_PROVIDER', defaultValue: 'firebase');
    return envVal.toLowerCase().trim();
  }

  static bool get isFirebaseOtpEnabled => otpProvider == 'firebase';

  /// Public Razorpay Checkout Key ID (never store or expose RAZORPAY_KEY_SECRET in client app)
  static String get razorpayKeyId {
    if (dotenv.isInitialized && (dotenv.env['RAZORPAY_KEY_ID'] ?? '').trim().isNotEmpty) {
      return dotenv.env['RAZORPAY_KEY_ID']!.trim();
    }
    const envVal = String.fromEnvironment('RAZORPAY_KEY_ID', defaultValue: '');
    return envVal.trim();
  }

  static bool _isPlaceholderValue(String value) {
    final lower = value.trim().toLowerCase();
    return lower.isEmpty ||
        lower.startsWith('your_') ||
        lower.startsWith('your-') ||
        lower.contains('your_carto') ||
        lower.contains('placeholder') ||
        lower == 'changeme' ||
        lower == 'replace_me' ||
        lower == 'none' ||
        lower == 'null';
  }

  /// CARTO Basemaps API key loaded from runtime .env or --dart-define.
  /// Returns empty string when unset or placeholder so OSM tiles are used cleanly.
  static String get cartoApiKey {
    final envKey = dotenv.isInitialized ? (dotenv.env['CARTO_API_KEY'] ?? '').trim() : '';
    if (!_isPlaceholderValue(envKey)) {
      return envKey;
    }
    const defVal = String.fromEnvironment('CARTO_API_KEY', defaultValue: '');
    final trimmedDef = defVal.trim();
    if (!_isPlaceholderValue(trimmedDef)) {
      return trimmedDef;
    }
    return '';
  }

  /// Returns an authenticated CARTO Voyager tile URL when configured, or falls
  /// back to OpenStreetMap standard tiles so the "API KEY REQUIRED" tile never shows.
  static String cartoVoyagerTileUrl(int z, int x, int y, {String subdomain = 'a'}) {
    final key = cartoApiKey;
    if (key.isEmpty) {
      return 'https://tile.openstreetmap.org/$z/$x/$y.png';
    }
    return 'https://$subdomain.basemaps.cartocdn.com/rastertiles/voyager/$z/$x/$y.png?key=${Uri.encodeQueryComponent(key)}';
  }

  /// Whether to disable reCAPTCHA app verification on Web (uses Firebase Test Phone Numbers)
  static bool get disableFirebaseRecaptcha {
    if (dotenv.isInitialized && dotenv.env['FIREBASE_DISABLE_RECAPTCHA'] != null) {
      return dotenv.env['FIREBASE_DISABLE_RECAPTCHA'] == 'true';
    }
    const envVal = String.fromEnvironment('FIREBASE_DISABLE_RECAPTCHA', defaultValue: 'true');
    return envVal == 'true' || kDebugMode;
  }

  static SupabaseClient get supabaseClient {
    return Supabase.instance.client;
  }
}
