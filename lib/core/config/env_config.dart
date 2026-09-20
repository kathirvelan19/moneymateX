import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Centralized Environment Configuration Manager
///
/// Security contract:
///  - GEMINI_API_KEY is NEVER embedded in Flutter Web or Dart source.
///  - Gemini API calls are made exclusively by the Spring Boot backend on Render.
///  - The Flutter app only needs API_BASE_URL to reach the backend.
///  - No client-side .env file is required in production (Vercel uses --dart-define).
abstract class EnvConfig {
  /// Base URL for the Spring Boot backend API.
  /// Priority:
  ///  1. Compile-time --dart-define=API_BASE_URL=...
  ///  2. .env file (local development only)
  ///  3. Default production Render backend URL
  static String get apiBaseUrl {
    const fromEnv = String.fromEnvironment('API_BASE_URL');
    if (fromEnv.isNotEmpty) {
      return fromEnv;
    }
    try {
      if (dotenv.isInitialized) {
        final dotenvUrl = dotenv.env['API_BASE_URL'];
        if (dotenvUrl != null && dotenvUrl.trim().isNotEmpty) {
          return dotenvUrl.trim();
        }
      }
    } catch (_) {}
    return 'https://moneymatex-backend.onrender.com/api/v1';
  }

  /// Initialize environment configuration gracefully.
  /// Silently handles missing .env in production web builds.
  static Future<void> init() async {
    try {
      await dotenv.load(fileName: '.env');
      if (kDebugMode) {
        debugPrint('[EnvConfig] Loaded local .env asset.');
      }
    } catch (_) {
      // In production Flutter Web (Vercel), .env is intentionally not bundled.
      // Configuration is provided via --dart-define (e.g. API_BASE_URL).
      if (kDebugMode) {
        debugPrint('[EnvConfig] Production mode: using build-time environment defines.');
      }
    }
  }
}
