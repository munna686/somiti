/// Money is always an integer number of paisa (1 BDT = 100 paisa).
/// The app never does floating-point arithmetic on amounts.
library;

/// Formats paisa as BDT with South Asian digit grouping: ৳ 1,25,000.00
String formatBdt(int paisa, {bool decimals = true, String symbol = '৳'}) {
  final negative = paisa < 0;
  final abs = paisa.abs();
  final taka = (abs ~/ 100).toString();
  final fraction = (abs % 100).toString().padLeft(2, '0');

  final String grouped;
  if (taka.length <= 3) {
    grouped = taka;
  } else {
    final last3 = taka.substring(taka.length - 3);
    var rest = taka.substring(0, taka.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }

  final sign = negative ? '-' : '';
  return decimals ? '$sign$symbol $grouped.$fraction' : '$sign$symbol $grouped';
}

/// Parses user input like "2040", "2,040.5" or "2040.50" into paisa without
/// using doubles. Returns null for invalid input or more than 2 decimals.
int? parseBdtToPaisa(String input) {
  final cleaned = input.replaceAll(',', '').replaceAll('৳', '').trim();
  final match = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(cleaned);
  if (match == null) return null;
  final taka = int.parse(match.group(1)!);
  final frac = (match.group(2) ?? '').padRight(2, '0');
  return taka * 100 + int.parse(frac);
}

/// Plain decimal string for input fields: 204000 -> "2040", 204050 -> "2040.50".
String paisaToInput(int paisa) {
  final taka = paisa ~/ 100;
  final frac = paisa % 100;
  return frac == 0 ? '$taka' : '$taka.${frac.toString().padLeft(2, '0')}';
}
