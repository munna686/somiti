import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';

/// One chip per DPS installment month: paid, awaiting approval, missed
/// (past and unpaid) or upcoming.
class DpsMonthsGrid extends StatelessWidget {
  final List<String> months;
  final Set<String> paid;
  final Set<String> pending;

  const DpsMonthsGrid({super.key, required this.months, required this.paid, this.pending = const {}});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final current = cycleMonthOf(DateTime.now());
    (Color, IconData) look(String m) {
      if (paid.contains(m)) return (AppColors.success, Icons.check_circle);
      if (pending.contains(m)) return (AppColors.warning, Icons.hourglass_top);
      if (m.compareTo(current) < 0) return (AppColors.danger, Icons.error_outline);
      return (AppColors.neutral, Icons.radio_button_unchecked);
    }

    Widget legend(Color c, IconData i, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 14, color: c),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final m in months)
          () {
            final (color, icon) = look(m);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
                Text(_short(m, s.locale), style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
              ]),
            );
          }(),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 14, runSpacing: 6, children: [
        legend(AppColors.success, Icons.check_circle, s.dpsPaidLegend),
        if (pending.isNotEmpty) legend(AppColors.warning, Icons.hourglass_top, s.dpsPendingLegend),
        legend(AppColors.danger, Icons.error_outline, s.dpsMissedLegend),
        legend(AppColors.neutral, Icons.radio_button_unchecked, s.dpsUpcomingLegend),
      ]),
    ]);
  }

  /// "Oct 26" / "অক্টো ২৬"-style compact label.
  static String _short(String ym, String locale) {
    final full = formatCycleMonth(ym, locale); // e.g. "October 2026"
    final parts = full.split(' ');
    if (parts.length < 2) return ym;
    final name = parts.first;
    final year = parts.last;
    final shortName = name.characters.length > 4 ? name.characters.take(4).toString() : name;
    final shortYear = year.characters.length >= 2 ? year.characters.skip(year.characters.length - 2).toString() : year;
    return '$shortName $shortYear';
  }
}
