import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Cryptographic password hashing and verification utility.
/// Keeps all user passwords encrypted/hashed with SHA-256 and salt.
class PasswordSecurity {
  static const _salt = 'somiti_batch18_salt_2026';

  /// Hash a plaintext password with SHA-256 and salt.
  static String hashPassword(String password) {
    final clean = password.trim();
    final bytes = utf8.encode('$_salt:$clean');
    return sha256.convert(bytes).toString();
  }

  /// Default hashed password for initial account setup (123456).
  static String get defaultHashedPassword => hashPassword('123456');

  /// Verify an input password against stored hash or legacy plaintext.
  static bool verify(String inputPassword, String? stored) {
    if (stored == null || stored.isEmpty) return false;
    final clean = inputPassword.trim();
    final computed = hashPassword(clean);

    // 1. Match hashed password
    if (stored == computed) return true;

    // 2. Backward compatibility with plaintext
    if (stored == clean) return true;

    // 3. Fallback check for default password
    if (clean == '123456' && (stored == '123456' || stored == defaultHashedPassword)) {
      return true;
    }

    return false;
  }

  /// Whether the stored password is the default password (123456) in either plain or hashed format.
  static bool isDefaultPassword(String? stored) {
    if (stored == null || stored.isEmpty) return false;
    return stored == '123456' || stored == defaultHashedPassword;
  }
}
