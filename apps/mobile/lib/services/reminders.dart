import 'dart:collection';
import 'dart:math';

import '../core/dates.dart';
import '../core/l10n.dart';
import '../core/money.dart';
import '../data/models.dart';

/// One reminder to show on the phone at [at] (an instant).
class Reminder {
  final DateTime at;
  final String title;
  final String body;
  const Reminder(this.at, this.title, this.body);

  @override
  String toString() => '$at $title — $body';
}

/// Contribution reminders for the next [horizonDays], worked out on the phone
/// from the member's month and the society settings:
///
/// * every day from `reminders.startDay` until the late-fee deadline
///   (due day + grace days), "N days left";
/// * after the deadline, "late fee added", then every `lateEveryDays`.
///
/// [cycle] is the month the member should pay next (see
/// `currentContribution`). Nothing is planned for a month already paid,
/// waived or waiting for verification; the next month is planned without an
/// amount, because its total is only known once it starts. The app replans
/// whenever it loads the member's month, so a payment clears what is left.
List<Reminder> reminderPlan({
  required ContributionCycle? cycle,
  required PublicSettings settings,
  required DateTime now,
  required S s,
  int horizonDays = 45,
}) {
  final r = settings.reminders;
  if (!r.enabled || cycle == null) return const [];

  final today = _day(toDhaka(now));
  final horizon = today.add(Duration(days: horizonDays));
  DateTime instant(DateTime day) => DateTime.utc(day.year, day.month, day.day, r.hour).subtract(dhakaOffset);

  final byDay = SplayTreeMap<DateTime, Reminder>();
  void put(DateTime day, String title, String body) {
    if (day.isAfter(horizon) || !instant(day).isAfter(now)) return;
    byDay[day] = Reminder(instant(day), title, body);
  }

  final accounts = max(1, cycle.accountCount);
  final fee = formatBdt(settings.lateFee * accounts, decimals: false);
  final hasFee = settings.lateFee > 0;
  final waiting = cycle.status.isSettled ||
      cycle.status == CycleStatus.paymentSubmitted ||
      cycle.status == CycleStatus.underReview;

  /// Daily "pay by" reminders for [month], then late notices after its deadline.
  void planMonth(String month, DateTime deadlineDay, {int? amount}) {
    final monthName = formatCycleMonth(month, s.locale);
    final deadline = formatDate(instant(deadlineDay), s.locale);
    final first = DateTime.utc(deadlineDay.year, deadlineDay.month, min(r.startDay, deadlineDay.day));
    final what = amount == null ? monthName : '$monthName (${formatBdt(amount, decimals: false)})';
    for (var d = first; !d.isAfter(deadlineDay); d = d.add(const Duration(days: 1))) {
      final left = deadlineDay.difference(d).inDays;
      put(
        d,
        left == 0 ? s.reminderLastDayTitle : s.reminderTitle,
        s.reminderBody(what, deadline, left, hasFee ? fee : null),
      );
    }
    if (!hasFee) return;
    final owed = amount == null ? null : formatBdt(amount + settings.lateFee * accounts, decimals: false);
    for (var d = deadlineDay.add(const Duration(days: 1)), n = 0;
        !d.isAfter(horizon) && (n == 0 || r.lateEveryDays > 0);
        d = d.add(Duration(days: max(1, r.lateEveryDays))), n++) {
      // A newer month's "pay by" reminder on the same day takes precedence.
      if (byDay.containsKey(d)) continue;
      put(d, s.reminderLateTitle, s.reminderLateBody(monthName, fee, owed));
    }
  }

  if (!waiting) {
    planMonth(cycle.month, _day(toDhaka(cycle.graceUntil ?? cycle.dueDate)), amount: cycle.outstanding);
  }
  // The months after it, up to next month. Planned later, so on a shared day
  // a newer month's reminder replaces an older month's late notice.
  final thisMonth = cycleMonthOf(now);
  final end = _addMonths(thisMonth, 2);
  for (var m = cycle.month.compareTo(thisMonth) < 0 ? thisMonth : _addMonths(cycle.month, 1);
      m.compareTo(end) < 0;
      m = _addMonths(m, 1)) {
    planMonth(m, _deadlineDay(m, settings.dueDay, settings.graceDays));
  }
  return byDay.values.toList();
}

DateTime _day(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day);

/// Last day without a late fee: due day (within the month) plus grace days.
DateTime _deadlineDay(String month, int dueDay, int graceDays) {
  final p = month.split('-');
  final y = int.parse(p[0]), m = int.parse(p[1]);
  final last = DateTime.utc(y, m + 1, 0).day;
  return DateTime.utc(y, m, min(dueDay, last)).add(Duration(days: graceDays));
}

String _addMonths(String month, int n) {
  final p = month.split('-');
  final d = DateTime.utc(int.parse(p[0]), int.parse(p[1]) + n);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}
