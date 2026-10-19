/// Normalises Bangladeshi mobile numbers to E.164 (+8801XXXXXXXXX).
/// Accepts 01XXXXXXXXX, 8801XXXXXXXXX and +8801XXXXXXXXX, with spaces or dashes.
/// Returns null if the number is not a valid BD mobile number.
String? normalizeBdPhone(String input) {
  final digits = input.replaceAll(RegExp(r'[\s\-()]'), '');
  final m = RegExp(r'^(?:\+?88)?(01[3-9]\d{8})$').firstMatch(digits);
  return m == null ? null : '+88${m.group(1)}';
}
