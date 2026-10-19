/// Build-time configuration. Pass values with `--dart-define`, e.g.
///
///   flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=https://api.example.com
///
/// Nothing financial is configured here: contribution amounts, charges and
/// provider numbers always come from the backend.
class AppConfig {
  static const apiBaseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:3000/api/v1');

  /// When true the app runs against an in-memory mock backend with seed data.
  static const useMock = bool.fromEnvironment('USE_MOCK', defaultValue: false);

  /// When true the app runs against Firebase Authentication and Firestore.
  static const useFirebase = bool.fromEnvironment('USE_FIREBASE', defaultValue: true);

  /// Client-side guard only; the server enforces its own limits.
  static const maxProofBytes = 5 * 1024 * 1024;
  static const allowedProofExtensions = ['jpg', 'jpeg', 'png', 'webp'];
}
