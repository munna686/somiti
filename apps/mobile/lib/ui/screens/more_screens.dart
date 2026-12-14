import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/dates.dart';
import '../../core/l10n.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../services/push_service.dart';
import '../../state/providers.dart';
import '../admin/admin_shell.dart' show DevDateTile;
import '../widgets/common.dart';
import '../widgets/images.dart';
import '../widgets/dps_months.dart';

// ---------------------------------------------------------------------------
// DPS
// ---------------------------------------------------------------------------

class DpsScreen extends ConsumerWidget {
  const DpsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.dps)),
      body: AsyncView<DpsOverview>(
        value: ref.watch(dpsProvider),
        onRetry: () => ref.invalidate(dpsProvider),
        builder: (d) {
          if (!d.visible) return EmptyView(icon: Icons.visibility_off_outlined, message: s.dpsHidden);
          return RefreshIndicator(
            onRefresh: () => ref.refresh(dpsProvider.future),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              StatCard(title: s.dpsPrincipal, value: formatBdt(d.totalPrincipal), icon: Icons.account_balance),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: StatCard(
                      title: s.dpsProfit, value: formatBdt(d.totalProfit, decimals: false), icon: Icons.trending_up, color: AppColors.success),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatCard(
                      title: s.dpsCurrentValue, value: formatBdt(d.currentValue, decimals: false), icon: Icons.savings, color: AppColors.info),
                ),
              ]),
              for (final scheme in d.schemes) ...[
                const SizedBox(height: 16),
                _SchemeCard(scheme: scheme),
              ],
            ]),
          );
        },
      ),
    );
  }
}

class _SchemeCard extends StatelessWidget {
  final DpsScheme scheme;
  const _SchemeCard({required this.scheme});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final d = scheme;
    final progress = d.totalInstallments == 0 ? 0.0 : d.installmentsPaid / d.totalInstallments;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(d.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            StatusChip(label: d.status, color: d.status == 'ACTIVE' ? AppColors.success : AppColors.neutral),
          ]),
          Text(d.provider, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: progress, minHeight: 8, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 6),
          Text(s.installmentsProgress(d.installmentsPaid, d.totalInstallments),
              style: Theme.of(context).textTheme.bodySmall),
          if (d.months.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(s.dpsMonths, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            DpsMonthsGrid(months: d.months, paid: d.paidMonths.toSet()),
          ],
          const Divider(height: 24),
          InfoRow(s.reference, d.referenceMasked),
          MoneyRow(s.installment, d.installmentAmount),
          InfoRow(s.frequency, s.frequencyLabel(d.frequency)),
          InfoRow(s.startDate, formatDate(d.startDate, s.locale)),
          InfoRow(s.maturityDate, formatDate(d.maturityDate, s.locale)),
          if (d.expectedRateBps != null)
            InfoRow(s.expectedRate, '${d.expectedRateBps! ~/ 100}.${(d.expectedRateBps! % 100).toString().padLeft(2, '0')}%'),
          MoneyRow(s.dpsPrincipal, d.principal),
          MoneyRow(s.dpsProfit, d.profit),
          if (d.expectedMaturityAmount != null) MoneyRow(s.expectedMaturity, d.expectedMaturityAmount!, emphasize: true),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Society overview
// ---------------------------------------------------------------------------

class SocietyScreen extends ConsumerWidget {
  const SocietyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.societyOverview)),
      body: AsyncView<SocietyOverview>(
        value: ref.watch(societyProvider),
        onRetry: () => ref.invalidate(societyProvider),
        builder: (o) {
          if (!o.hasAnything) return EmptyView(icon: Icons.visibility_off_outlined, message: s.societyHidden);
          final cards = [
            if (o.totalSavings != null)
              StatCard(title: s.totalSocietySavings, value: formatBdt(o.totalSavings!, decimals: false), icon: Icons.account_balance),
            if (o.totalDps != null)
              StatCard(title: s.totalDps, value: formatBdt(o.totalDps!, decimals: false), icon: Icons.trending_up, color: AppColors.info),
            if (o.totalInvestments != null)
              StatCard(
                  title: s.totalInvestments,
                  value: formatBdt(o.totalInvestments!, decimals: false),
                  icon: Icons.business_center_outlined,
                  color: AppColors.warning),
            if (o.totalMemberDeposits != null)
              StatCard(
                  title: s.totalMemberDeposits,
                  value: formatBdt(o.totalMemberDeposits!, decimals: false),
                  icon: Icons.groups_outlined,
                  color: AppColors.success),
            if (o.totalMembers != null)
              StatCard(title: s.totalMembers, value: '${o.totalMembers}', icon: Icons.person_outline, color: AppColors.neutral),
            if (o.activeAccounts != null)
              StatCard(title: s.activeAccounts, value: '${o.activeAccounts}', icon: Icons.account_balance_wallet_outlined),
          ];
          return RefreshIndicator(
            onRefresh: () => ref.refresh(societyProvider.future),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
              Text(s.asOf(formatDateTime(o.asOf, s.locale)), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.lock_outline, size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(s.societyPrivacy, style: Theme.of(context).textTheme.bodySmall)),
              ]),
            ]),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static IconData _icon(String type) => switch (type) {
        'PAYMENT_VERIFIED' => Icons.verified_outlined,
        'PAYMENT_REJECTED' => Icons.cancel_outlined,
        'PAYMENT_SUBMITTED' => Icons.hourglass_top,
        'PAYMENT_OVERDUE' => Icons.warning_amber,
        'DUE_GENERATED' => Icons.event_note_outlined,
        'DPS_UPDATED' => Icons.trending_up,
        'PAYMENT_TO_VERIFY' => Icons.fact_check_outlined,
        'APPLICATION_SUBMITTED' => Icons.person_add_alt,
        'WELCOME' => Icons.celebration_outlined,
        'WAIVER_REQUESTED' || 'LATE_FEE_WAIVED' || 'WAIVER_REJECTED' => Icons.money_off_outlined,
        'SOCIETY_TX_PENDING' || 'SOCIETY_TX_APPROVED' || 'SOCIETY_TX_REJECTED' => Icons.account_balance_outlined,
        _ => Icons.campaign_outlined,
      };

  /// Staff notifications lead to the screen where the work is done.
  static String? _target(AppNotification n) {
    final route = PushService.routeFor(n.type, n.route);
    return route == '/notifications' ? null : route;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.notifications)),
      body: AsyncView<List<AppNotification>>(
        value: ref.watch(notificationsProvider),
        onRetry: () => ref.invalidate(notificationsProvider),
        builder: (items) => RefreshIndicator(
          onRefresh: () => ref.refresh(notificationsProvider.future),
          child: items.isEmpty
              ? ListView(children: [EmptyView(icon: Icons.notifications_none, message: s.noNotifications)])
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final n = items[i];
                    final target = _target(n);
                    return ListTile(
                      leading: CircleAvatar(child: Icon(_icon(n.type))),
                      title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.w700)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const SizedBox(height: 2),
                        Text(n.body),
                        const SizedBox(height: 4),
                        Text(formatDateTime(n.createdAt, s.locale), style: Theme.of(context).textTheme.labelSmall),
                      ]),
                      isThreeLine: true,
                      trailing: n.read
                          ? (target == null ? null : const Icon(Icons.chevron_right))
                          : const Icon(Icons.circle, size: 10, color: AppColors.brand),
                      onTap: n.read && target == null
                          ? null
                          : () async {
                              if (!n.read) {
                                await ref.read(repositoryProvider).markNotificationRead(n.id);
                                ref.invalidate(notificationsProvider);
                              }
                              if (target != null && context.mounted) {
                                target.startsWith('/admin') ? context.go(target) : context.push(target);
                              }
                            },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// More tab (profile, links, language, logout)
// ---------------------------------------------------------------------------

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider).valueOrNull;
    final org = ref.watch(settingsProvider).valueOrNull?.org;
    final unread = ref.watch(unreadCountProvider);
    final isBn = ref.watch(localeProvider).languageCode == 'bn';
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.more),
        actions: const [ThemeToggle()],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (me != null)
          Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/profile'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Row(children: [
                    MemberAvatar(name: me.name, photoUrl: me.photoUrl, radius: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(me.name,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text(me.memberNumber),
                      ]),
                    ),
                    const Icon(Icons.chevron_right),
                  ]),
                  const Divider(height: 24),
                  InfoRow(s.phone, me.phone),
                  InfoRow(s.memberSince, formatDate(me.joinedAt, s.locale)),
                  InfoRow(s.nominee, me.nominee?.name ?? s.noNominee),
                ]),
              ),
            ),
          ),
        if (me != null && can(me.roles, Permission.viewAdmin)) ...[
          const SizedBox(height: 12),
          Card(
            color: AppColors.info.withValues(alpha: 0.08),
            child: ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined, color: AppColors.info),
              title: Text(s.adminPanel, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([for (final r in me.roles.where((r) => r != UserRole.member)) s.role(r)].join(', ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/admin'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            _Link(Icons.person_outline, s.profile, () => context.push('/profile')),
            _Link(Icons.lock_outline, s.changePassword, () => context.push('/change-password')),
            _Link(Icons.history, s.contributionHistory, () => context.push('/contributions')),
            _Link(Icons.trending_up, s.dps, () => context.push('/dps')),
            _Link(Icons.groups_outlined, s.societyOverview, () => context.push('/society')),
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(s.notifications),
              trailing: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chevron_right)),
              onTap: () => context.push('/notifications'),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      themeMode == ThemeMode.dark
                          ? Icons.nightlight_round
                          : (themeMode == ThemeMode.light
                              ? Icons.wb_sunny_rounded
                              : Icons.brightness_auto_outlined),
                      color: Theme.of(context).colorScheme.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      s.theme,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _ThemeOptionCard(
                      label: s.lightMode,
                      icon: Icons.wb_sunny_rounded,
                      activeColor: const Color(0xFFF59E0B),
                      selected: themeMode == ThemeMode.light,
                      onTap: () => ref.read(themeModeProvider.notifier).set(ThemeMode.light),
                    ),
                    const SizedBox(width: 8),
                    _ThemeOptionCard(
                      label: s.darkMode,
                      icon: Icons.nightlight_round,
                      activeColor: const Color(0xFF818CF8),
                      selected: themeMode == ThemeMode.dark,
                      onTap: () => ref.read(themeModeProvider.notifier).set(ThemeMode.dark),
                    ),
                    const SizedBox(width: 8),
                    _ThemeOptionCard(
                      label: s.systemTheme,
                      icon: Icons.brightness_auto_outlined,
                      activeColor: Theme.of(context).colorScheme.primary,
                      selected: themeMode == ThemeMode.system,
                      onTap: () => ref.read(themeModeProvider.notifier).set(ThemeMode.system),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.translate),
              title: Text(s.language),
              trailing: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'bn', label: Text('বাংলা')),
                  ButtonSegment(value: 'en', label: Text('EN')),
                ],
                selected: {isBn ? 'bn' : 'en'},
                showSelectedIcon: false,
                onSelectionChanged: (v) => ref.read(localeProvider.notifier).set(Locale(v.first)),
              ),
            ),
            if (AppConfig.useMock) const DevDateTile(),
            ListTile(
              leading: const Icon(Icons.logout, color: AppColors.danger),
              title: Text(s.logout, style: const TextStyle(color: AppColors.danger)),
              onTap: () async {
                if (await confirmDialog(context, s.logoutConfirm)) {
                  await ref.read(authProvider.notifier).logout();
                }
              },
            ),
          ]),
        ),
        if (org != null) ...[
          SectionHeader(s.contactSociety),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                InfoRow('', org.displayName(s.bn), emphasize: true),
                if (org.registrationNumber != null) InfoRow(s.registrationNo, org.registrationNumber!),
                if (org.phone != null) InfoRow(s.phone, org.phone!, trailing: CopyButton(org.phone!)),
                if (org.address != null) InfoRow(s.address, org.address!),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Link extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const _Link(this.icon, this.title, this.onTap);

  @override
  Widget build(BuildContext context) =>
      ListTile(leading: Icon(icon), title: Text(title), trailing: const Icon(Icons.chevron_right), onTap: onTap);
}

class _ThemeOptionCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color activeColor;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeOptionCard({
    required this.label,
    required this.icon,
    required this.activeColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: selected
                  ? activeColor.withValues(alpha: 0.12)
                  : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
              border: Border.all(
                color: selected ? activeColor : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                width: selected ? 1.8 : 1.0,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? activeColor : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? activeColor : theme.colorScheme.onSurface,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
