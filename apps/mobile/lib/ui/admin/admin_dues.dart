import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../screens/payment_screens.dart' show CycleBreakdownCard;
import '../widgets/common.dart';
import '../widgets/images.dart';
import '../widgets/paged_list.dart';
import 'admin_common.dart';

class AdminDuesScreen extends ConsumerStatefulWidget {
  const AdminDuesScreen({super.key});

  @override
  ConsumerState<AdminDuesScreen> createState() => _AdminDuesScreenState();
}

class _AdminDuesScreenState extends ConsumerState<AdminDuesScreen> {
  String? _month;
  DueFilter _filter = DueFilter.all;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final repo = ref.watch(repositoryProvider);
    final months = monthsBack(ref.watch(nowProvider), 12);
    final month = _month != null && months.contains(_month) ? _month! : months.first;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.dues),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DropdownButton<String>(
              value: month,
              underline: const SizedBox.shrink(),
              items: [for (final m in months) DropdownMenuItem(value: m, child: Text(formatCycleMonth(m, s.locale)))],
              onChanged: (m) => setState(() => _month = m),
            ),
          ),
        ],
      ),
      body: Column(children: [
        _SummaryStrip(month: month),
        ChoiceChips<DueFilter>(
          value: _filter,
          onSelected: (f) => setState(() => _filter = f),
          options: [for (final f in DueFilter.values) (f, s.dueFilter(f))],
        ),
        const Divider(height: 1),
        Expanded(
          child: PagedList<MemberDue>(
            reloadToken: (month, _filter, ref.watch(adminRevisionProvider), ref.watch(financialRevisionProvider)),
            fetch: (cursor) => repo.memberDues(month, filter: _filter, cursor: cursor),
            empty: EmptyView(icon: Icons.event_available, message: s.noDues),
            padding: const EdgeInsets.all(12),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, d) => _DueTile(due: d),
          ),
        ),
      ]),
    );
  }
}

class _SummaryStrip extends ConsumerWidget {
  final String month;
  const _SummaryStrip({required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final summary = ref.watch(duesSummaryProvider(month)).valueOrNull;
    if (summary == null) return const SizedBox(height: 4, child: LinearProgressIndicator());
    Widget cell(String label, String value, Color color) => Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: Theme.of(context).textTheme.labelSmall),
            Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          ]),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        cell(s.expected, formatBdt(summary.expected, decimals: false), AppColors.neutral),
        cell(s.collected, formatBdt(summary.collected, decimals: false), AppColors.success),
        cell(s.outstanding, formatBdt(summary.outstanding, decimals: false), AppColors.warning),
        cell(s.paidMembers, '${summary.paidCount}/${summary.members}', AppColors.success),
        cell(s.lateFees, '${summary.lateCount} · ${formatBdt(summary.lateFees, decimals: false)}', AppColors.danger),
        cell(s.waivedFees, formatBdt(summary.waivedFees, decimals: false), AppColors.info),
      ]),
    );
  }
}

class _DueTile extends ConsumerWidget {
  final MemberDue due;
  const _DueTile({required this.due});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = due.cycle;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: MemberAvatar(name: due.memberName, photoUrl: due.memberPhotoUrl),
        title: Text(due.memberName),
        subtitle: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${due.memberNumber} · ${s.accountsCount(c.accountCount)}'),
          if (c.lateFee > 0) StatusChip(label: '${s.late} ${formatBdt(c.lateFee, decimals: false)}', color: AppColors.danger),
          if (c.waiverStatus.isPending) StatusChip(label: s.t('মওকুফ আবেদন', 'Waiver Req'), color: AppColors.info),
          if (c.waivedLateFee > 0) StatusChip(label: s.waivedFees, color: AppColors.info),
        ]),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatBdt(c.status.isSettled ? c.paidAmount : c.outstanding, decimals: false),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          StatusChip(label: s.cycleStatus(c.status), color: AppColors.cycle(c.status)),
        ]),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _DueSheet(due: due),
        ),
      ),
    );
  }
}

class _DueSheet extends ConsumerWidget {
  final MemberDue due;
  const _DueSheet({required this.due});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = due.cycle;
    final canWaive = c.lateFee > 0 && c.paidAmount <= c.baseDue && useCan(ref, Permission.waiveLateFee);
    final hasRequest = c.waiverStatus.isPending && c.waiverRequestReason != null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: MemberAvatar(name: due.memberName, photoUrl: due.memberPhotoUrl),
            title: Text(due.memberName, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(due.memberNumber),
          ),
          CycleBreakdownCard(cycle: c),
          if (c.waiverRequestReason != null && c.waiverRequestReason!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: AppColors.info.withValues(alpha: 0.1),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.request_quote_outlined, color: AppColors.info, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(s.t('সদস্যের মওকুফ আবেদনের কারণ:', 'Member Waiver Request Reason:'),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(c.waiverRequestReason!),
                ]),
              ),
            ),
          ],
          if (c.waiverReason != null) ...[
            const SizedBox(height: 8),
            Text('${s.lateFeeWaived}: ${c.waiverReason}', style: Theme.of(context).textTheme.bodySmall),
          ],
          if (canWaive) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.money_off),
              label: Text(hasRequest ? s.t('মওকুফ অনুমোদন করুন', 'Approve Waiver') : s.waiveLateFee),
              onPressed: () async {
                final why = await askText(
                  context,
                  title: s.waiveLateFee,
                  label: s.reason,
                  initial: c.waiverRequestReason,
                  message: s.waiveConfirm(formatBdt(c.lateFee, decimals: false), due.memberName),
                );
                if (why == null || !context.mounted) return;
                await Future<void>.delayed(const Duration(milliseconds: 300));
                if (!context.mounted) return;
                final ok = await runAdminAction(
                    context, ref, () => ref.read(repositoryProvider).waiveLateFee(c.id, why),
                    success: s.lateFeeWaivedDone);
                if (ok && context.mounted) Navigator.pop(context);
              },
            ),
            if (hasRequest) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(s.t('আবেদন প্রত্যাখ্যান করুন', 'Reject Waiver Request')),
                onPressed: () async {
                  final why = await askText(
                    context,
                    title: s.t('আবেদন প্রত্যাখ্যান', 'Reject Waiver'),
                    label: s.reason,
                    destructive: true,
                    confirmLabel: s.reject,
                  );
                  if (why == null || !context.mounted) return;
                  final ok = await runAdminAction(
                      context, ref, () => ref.read(repositoryProvider).rejectLateFeeWaiver(c.id, why),
                      success: s.t('মওকুফ আবেদন প্রত্যাখ্যাত হয়েছে', 'Waiver request rejected'));
                  if (ok && context.mounted) Navigator.pop(context);
                },
              ),
            ],
          ],
        ]),
      ),
    );
  }
}
