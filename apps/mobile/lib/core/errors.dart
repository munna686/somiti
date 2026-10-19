/// Error codes shared with the backend's standard error envelope:
/// `{ "success": false, "error": { "code", "message", "details" } }`.
class ErrorCodes {
  static const authInvalidCredentials = 'AUTH_INVALID_CREDENTIALS';
  static const authSessionExpired = 'AUTH_SESSION_EXPIRED';
  static const authInvalidOtp = 'AUTH_INVALID_OTP';
  static const authAccountDisabled = 'AUTH_ACCOUNT_DISABLED';
  static const authTooManyAttempts = 'AUTH_TOO_MANY_ATTEMPTS';
  static const authUseEmail = 'AUTH_USE_EMAIL';
  static const authNoEmail = 'AUTH_NO_EMAIL';
  static const emailInUse = 'EMAIL_IN_USE';
  static const applicationDuplicate = 'APPLICATION_DUPLICATE';
  static const lateFeeNotWaivable = 'LATE_FEE_NOT_WAIVABLE';
  static const paymentDuplicateTransaction = 'PAYMENT_DUPLICATE_TRANSACTION';
  static const paymentAmountMismatch = 'PAYMENT_AMOUNT_MISMATCH';
  static const paymentAlreadyVerified = 'PAYMENT_ALREADY_VERIFIED';
  static const paymentMethodDisabled = 'PAYMENT_METHOD_DISABLED';
  static const accountNotActive = 'ACCOUNT_NOT_ACTIVE';
  static const permissionDenied = 'PERMISSION_DENIED';
  static const validationError = 'VALIDATION_ERROR';
  static const notFound = 'NOT_FOUND';
  static const network = 'NETWORK_ERROR';
  static const settingsNotConfigured = 'SETTINGS_NOT_CONFIGURED';
  static const featureUnavailable = 'FEATURE_UNAVAILABLE';
  static const unknown = 'UNKNOWN_ERROR';
}

class AppException implements Exception {
  final String code;
  final String message;
  final Map<String, dynamic>? details;

  const AppException(this.code, this.message, [this.details]);

  @override
  String toString() => '$code: $message';
}
