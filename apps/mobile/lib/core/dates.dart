import 'package:intl/intl.dart';

/// Bangladesh has no DST, so Asia/Dhaka is a fixed UTC+06:00 offset.
const dhakaOffset = Duration(hours: 6);

/// Converts any instant to Dhaka wall-clock time (returned as a UTC-flagged
/// DateTime whose fields read as Dhaka local time).
DateTime toDhaka(DateTime instant) => instant.toUtc().add(dhakaOffset);

String formatDate(DateTime instant, String locale) =>
    DateFormat('dd MMM yyyy', locale).format(toDhaka(instant));

String formatDateTime(DateTime instant, String locale) =>
    DateFormat('dd MMM yyyy, hh:mm a', locale).format(toDhaka(instant));

/// "2026-09" -> "September 2026" / "সেপ্টেম্বর ২০২৬".
String formatCycleMonth(String yyyyMm, String locale) {
  final parts = yyyyMm.split('-');
  if (parts.length != 2) return yyyyMm;
  final d = DateTime.utc(int.parse(parts[0]), int.parse(parts[1]));
  return DateFormat('MMMM yyyy', locale).format(d);
}

String cycleMonthOf(DateTime instant) {
  final d = toDhaka(instant);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}
