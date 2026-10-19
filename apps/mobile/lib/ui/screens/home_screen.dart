import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../widgets/common.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    refreshFinancialData(ref);
    ref.invalidate(societyProvider);
    ref.invalidate(dpsProvider);
    await ref.read(meProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider);
    final settings = ref.watch(settingsProvider).valueOrNull;
    final unread = ref.watch(unreadCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(settings?.org.displayName(s.bn) ?? s.appName),
        actions: [
          const ThemeToggle(),
          IconButton(
            tooltip: s.notifications,
            onPressed: () => context.push('/notifications'),
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
        ],
      ),
      body: AsyncView<Me>(
        value: me,
        onRetry: () => ref.invalidate(meProvider),
        builder: (me) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Text(s.greeting(me.name.split(' ').first),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(me.memberNumber, style: Theme.of(context).textTheme.bodySmall),
              if (me.isStaff) const _StaffBanner(),
              const SizedBox(height: 16),
              const _DueCard(),
              const SizedBox(height: 12),
              _SummaryGrid(summary: me.summary),
              SectionHeader(s.myAccounts, action: s.viewAll, onAction: () => context.go('/accounts')),
              const _AccountsPreview(),
              const _DpsAndSociety(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Staff see a shortcut to the admin panel with the verification backlog.
class _StaffBanner extends ConsumerWidget {
  const _StaffBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final pending = ref.watch(adminDashboardProvider).valueOrNull?.pendingPayments ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        color: AppColors.info.withValues(alpha: 0.08),
        child: ListTile(
          leading: const Icon(Icons.admin_panel_settings_outlined, color: AppColors.info),
          title: Text(s.openAdminPanel, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: pending > 0 ? Text(s.adminPendingBanner(pending)) : null,
          trailing: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: const Icon(Icons.chevron_right)),
          onTap: () => context.go('/admin'),
        ),
      ),
    );
  }
}

class _DueCard extends ConsumerWidget {
  const _DueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cycle = ref.watch(currentCycleProvider);
    final summary = ref.watch(meProvider).valueOrNull?.summary;
    final lateFee = ref.watch(settingsProvider).valueOrNull?.lateFee ?? 0;

    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.dueCardGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand.withValues(alpha: 0.35),
            blurRadius: 20,
            spreadRadius: 1,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: cycle.when(
                skipLoadingOnRefresh: true,
                loading: () => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator(color: Colors.white))),
                error: (e, _) => Text(s.error(e), style: const TextStyle(color: Colors.white)),
                data: (c) {
                  const white = TextStyle(color: Colors.white);
                  if (c == null) {
                    return Text(s.noDueThisMonth, style: white);
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(
                            '${c.month == cycleMonthOf(ref.watch(nowProvider)) ? s.thisMonthDue : s.outstanding} · '
                            '${formatCycleMonth(c.month, s.locale)}',
                            style: white.copyWith(color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 1),
                        ),
                        child: Text(s.cycleStatus(c.status), style: white.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Text(formatBdt(c.status.isSettled ? c.baseDue : c.outstanding),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.0,
                        )),
                    const SizedBox(height: 6),
                    Text(
                        '${s.accountsCount(c.accountCount)} × ${formatBdt(c.contributionPerAccount, decimals: false)}'
                        '${c.lateFee > 0 ? ' + ${s.lateFee} ${formatBdt(c.lateFee, decimals: false)}' : ''}',
                        style: white.copyWith(color: Colors.white.withValues(alpha: 0.8))),
                    if (!c.status.isSettled && summary != null && summary.arrearMonths > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(s.arrearsShort(summary.arrearMonths, formatBdt(summary.totalOutstanding, decimals: false)),
                            style: white.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    if (!c.status.isSettled)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          c.lateFee > 0
                              ? s.lateNotice(formatDate(c.graceUntil ?? c.dueDate, s.locale), formatBdt(c.lateFee, decimals: false))
                              : s.dueNotice(formatDate(c.graceUntil ?? c.dueDate, s.locale), formatBdt(lateFee, decimals: false)),
                          style: white.copyWith(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.85)),
                        ),
                      ),
                    const SizedBox(height: 18),
                    if (c.status.isSettled)
                      Row(children: [
                        const Icon(Icons.check_circle, color: Colors.white, size: 22),
                        const SizedBox(width: 8),
                        Expanded(child: Text(s.monthSettled, style: white.copyWith(fontWeight: FontWeight.w600))),
                      ])
                    else
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.brand,
                          minimumSize: const Size.fromHeight(48),
                          elevation: 3,
                          shadowColor: Colors.black26,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => context.push('/pay'),
                        icon: const Icon(Icons.payments_rounded),
                        label: Text(s.payNow, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                  ]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  final MemberSummary summary;
  const _SummaryGrid({required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cards = [
      StatCard(title: s.paid, value: formatBdt(summary.paidThisMonth, decimals: false), icon: Icons.task_alt, color: AppColors.success),
      StatCard(
          title: s.pendingVerification,
          value: formatBdt(summary.pendingVerification, decimals: false),
          icon: Icons.hourglass_top,
          color: AppColors.warning),
      StatCard(title: s.totalDeposited, value: formatBdt(summary.totalDeposited, decimals: false), icon: Icons.savings_outlined),
      StatCard(title: s.totalAccounts, value: '${summary.totalAccounts}', icon: Icons.account_balance_wallet_outlined, color: AppColors.info),
      StatCard(title: s.currentBalance, value: formatBdt(summary.currentBalance, decimals: false), icon: Icons.account_balance),
      StatCard(title: s.nextDue, value: formatBdt(summary.nextDue, decimals: false), icon: Icons.event_outlined, color: AppColors.neutral),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 600 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final card in cards) SizedBox(width: w, child: card)]);
    });
  }
}

class _AccountsPreview extends ConsumerWidget {
  const _AccountsPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return AsyncView<List<Account>>(
      value: ref.watch(accountsProvider),
      onRetry: () => ref.invalidate(accountsProvider),
      builder: (accounts) => Card(
        child: Column(children: [
          for (final a in accounts)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.account(a.status).withValues(alpha: 0.12),
                child: Icon(Icons.account_balance_wallet_outlined, color: AppColors.account(a.status)),
              ),
              title: Text(a.label ?? a.accountNumber),
              subtitle: Text('${a.accountNumber} · ${s.accountStatus(a.status)}'),
              trailing: Text(formatBdt(a.currentBalance, decimals: false),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => context.go('/accounts/${a.id}'),
            ),
        ]),
      ),
    );
  }
}

class _DpsAndSociety extends ConsumerWidget {
  const _DpsAndSociety();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final society = ref.watch(societyProvider).valueOrNull;
    final dps = ref.watch(dpsProvider).valueOrNull;
    final showSociety = society != null && society.hasAnything;
    final showDps = dps != null && dps.visible;
    if (!showSociety && !showDps) return const SizedBox.shrink();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(s.societyOverview, action: s.viewAll, onAction: () => context.push('/society')),
      Card(
        child: Column(children: [
          if (society?.totalSavings != null)
            ListTile(
              leading: const Icon(Icons.account_balance_outlined),
              title: Text(s.totalSocietySavings),
              trailing: Text(formatBdt(society!.totalSavings!, decimals: false),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => context.push('/society'),
            ),
          if (showDps)
            ListTile(
              leading: const Icon(Icons.trending_up),
              title: Text(s.dps),
              trailing: Text(formatBdt(dps.currentValue, decimals: false),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => context.push('/dps'),
            ),
        ]),
      ),
    ]);
  }
}
