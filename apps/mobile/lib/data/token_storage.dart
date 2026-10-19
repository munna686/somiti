import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Tokens live only in the platform keystore (Keychain / EncryptedSharedPreferences).
class TokenStorage {
  static const _access = 'auth.access';
  static const _refresh = 'auth.refresh';
  static const _locale = 'app.locale';
  static const _themeMode = 'app.theme_mode';

  final FlutterSecureStorage _store;

  TokenStorage([FlutterSecureStorage? store])
      : _store = store ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
                resetOnError: true,
              ),
            );

  Future<AuthTokens?> read() async {
    try {
      final a = await _store.read(key: _access);
      final r = await _store.read(key: _refresh);
      if (a == null || r == null) return null;
      return AuthTokens(a, r);
    } catch (e) {
      debugPrint('TokenStorage read error: $e');
      return null;
    }
  }

  Future<void> write(AuthTokens t) async {
    try {
      await _store.write(key: _access, value: t.accessToken);
      await _store.write(key: _refresh, value: t.refreshToken);
    } catch (e) {
      debugPrint('TokenStorage write error: $e');
    }
  }

  Future<void> clear() async {
    try {
      await _store.delete(key: _access);
      await _store.delete(key: _refresh);
    } catch (e) {
      debugPrint('TokenStorage clear error: $e');
    }
  }

  Future<String?> readLocale() async {
    try {
      return await _store.read(key: _locale);
    } catch (e) {
      debugPrint('TokenStorage readLocale error: $e');
      return null;
    }
  }

  Future<void> writeLocale(String code) async {
    try {
      await _store.write(key: _locale, value: code);
    } catch (e) {
      debugPrint('TokenStorage writeLocale error: $e');
    }
  }

  Future<String?> readThemeMode() async {
    try {
      return await _store.read(key: _themeMode);
    } catch (e) {
      debugPrint('TokenStorage readThemeMode error: $e');
      return null;
    }
  }

  Future<void> writeThemeMode(String mode) async {
    try {
      await _store.write(key: _themeMode, value: mode);
    } catch (e) {
      debugPrint('TokenStorage writeThemeMode error: $e');
    }
  }
}
