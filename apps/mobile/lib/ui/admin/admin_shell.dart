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
import '../../state/providers.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/common.dart';
import '../widgets/images.dart';
import 'admin_common.dart';

class AdminShell extends ConsumerWidget {
  final StatefulNavigationShell shell;
  const AdminShell({super.key, required this.shell});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final me = ref.watch(meProvider);
    final pending = ref.watch(adminDashboardProvider).valueOrNull?.pendingPayments ?? 0;

    final profile = me.valueOrNull;
    if (me.isLoading && profile == null) return const Scaffold(body: LoadingView());
    if (profile == null || !can(profile.roles, Permission.viewAdmin)) {
      return Scaffold(
        appBar: AppBar(),
        body: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          EmptyView(icon: Icons.lock_outline, message: s.noAccess),
          TextButton(onPressed: () => context.go('/home'), child: Text(s.myAccountView)),
        ]),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (context.canPop()) {
          context.pop();
        } else if (shell.currentIndex != 0) {
          shell.goBranch(0);
        } else {
          context.go('/home');
        }
      },
      child: AdaptiveShell(
        shell: shell,
        railHeader: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(children: [
            MemberAvatar(name: profile.name, photoUrl: profile.photoUrl),
            const SizedBox(height: 4),
            Text(s.role(_topRole(profile.roles)), style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
        railFooter: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: IconButton(
            tooltip: s.myAccountView,
            icon: const Icon(Icons.person_outline),
            onPressed: () => context.go('/home'),
          ),
        ),
        destinations: [
          ShellDestination(Icons.space_dashboard_outlined, Icons.space_dashboard, s.dashboard),
          ShellDestination(Icons.fact_check_outlined, Icons.fact_check, s.verify, badge: pending),
          ShellDestination(Icons.event_note_outlined, Icons.event_note, s.dues),
          ShellDestination(Icons.groups_outlined, Icons.groups, s.members),
          ShellDestination(Icons.menu, Icons.menu_open, s.more),
        ],
      ),
    );
  }
}

UserRole _topRole(List<UserRole> roles) {
  for (final r in const [UserRole.admin, UserRole.president, UserRole.secretary, UserRole.accountant]) {
    if (roles.contains(r)) return r;
  }
  return UserRole.member;
}

// ---------------------------------------------------------------------------
// Dashboard
// ---------------------------------------------------------------------------

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final org = ref.watch(settingsProvider).valueOrNull?.org;
    return Scaffold(
      appBar: AppBar(
        title: Text(org?.displayName(s.bn) ?? s.adminPanel),
        leading: IconButton(
          tooltip: s.myAccountView,
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/home'),
        ),
        actions: [
          const ThemeToggle(),
          IconButton(
            tooltip: s.myAccountView,
            icon: const Icon(Icons.person_outline),
            onPressed: () => context.go('/home'),
          ),
        ],
      ),
      body: AsyncView<AdminDashboard>(
        value: ref.watch(adminDashboardProvider),
        onRetry: () => ref.invalidate(adminDashboardProvider),
        builder: (d) {
          final progress = d.expectedThisMonth == 0 ? 0.0 : d.collectedThisMonth / d.expectedThisMonth;
          return RefreshIndicator(
            onRefresh: () async => refreshAdminData(ref),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Text('${s.adminPanel} · ${formatCycleMonth(d.month, s.locale)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text(s.collected)),
                      Text('${formatBdt(d.collectedThisMonth, decimals: false)} / ${formatBdt(d.expectedThisMonth, decimals: false)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                        value: progress.clamp(0, 1).toDouble(), minHeight: 10, borderRadius: BorderRadius.circular(5)),
                    const SizedBox(height: 6),
                    Text('${s.outstanding}: ${formatBdt(d.outstandingThisMonth, decimals: false)}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              ResponsiveGrid(children: [
                Tappable(
                  onTap: () => context.go('/admin/payments'),
                  child: StatCard(
                    title: s.pendingPayments,
                    value: '${d.pendingPayments} · ${formatBdt(d.pendingAmount, decimals: false)}',
                    icon: Icons.hourglass_top,
                    color: AppColors.warning,
                  ),
                ),
                Tappable(
                  onTap: () => context.go('/admin/dues'),
                  child: StatCard(
                      title: s.lateMembers, value: s.membersCount(d.lateMembers), icon: Icons.alarm, color: AppColors.danger),
                ),
                Tappable(
                  onTap: () => context.go('/admin/more/applications'),
                  child: StatCard(
                      title: s.pendingApplications,
                      value: '${d.pendingApplications}',
                      icon: Icons.person_add_alt,
                      color: AppColors.info),
                ),
                Tappable(
                  onTap: () => context.go('/admin/members'),
                  child: StatCard(
                      title: s.activeMembers, value: '${d.activeMembers} / ${d.totalMembers}', icon: Icons.groups_outlined),
                ),
                StatCard(
                    title: s.activeAccounts,
                    value: '${d.activeAccounts}',
                    icon: Icons.account_balance_wallet_outlined,
                    color: AppColors.neutral),
                StatCard(
                    title: s.expected,
                    value: formatBdt(d.expectedThisMonth, decimals: false),
                    icon: Icons.request_quote_outlined,
                    color: AppColors.success),
              ]),
            ]),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// More
// ---------------------------------------------------------------------------

class AdminMoreScreen extends ConsumerWidget {
  const AdminMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final apps = ref.watch(adminDashboardProvider).valueOrNull?.pendingApplications ?? 0;
    // Entries this user still has to approve.
    final myRoles = ref.watch(meProvider).valueOrNull?.roles ?? const <UserRole>[];
    final funds = ref.watch(societyFundsProvider).valueOrNull;
    final toSign = funds?.pending.where((t) => t.canBeApprovedBy(ref.watch(meProvider).valueOrNull?.id ?? '', myRoles)).length ?? 0;
    // Investment requests and entries this user can approve.
    final myId = ref.watch(meProvider).valueOrNull?.id ?? '';
    final toSignInvestments = funds == null
        ? 0
        : funds.pendingInvestments.where((i) => i.canBeApprovedBy(myId, myRoles)).length +
            funds.pendingAdjustments.where((a) => a.canBeApprovedBy(myId, myRoles)).length;
    final toSignExpenses = funds?.pendingExpenses.where((e) => e.canBeApprovedBy(myId, myRoles)).length ?? 0;
    Widget badge(int n) => Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.chevron_right));
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(text,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.more)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        heading(s.entriesAndApprovals),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: Text(s.applications),
              trailing: badge(apps),
              onTap: () => context.go('/admin/more/applications'),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_outlined),
              title: Text(s.bankAndDps),
              subtitle: Text(s.bankAndDpsSubtitle),
              trailing: badge(toSign),
              onTap: () => context.go('/admin/more/funds'),
            ),
            ListTile(
              leading: const Icon(Icons.business_center_outlined),
              title: Text(s.investments),
              subtitle: Text(s.investmentsSubtitle),
              trailing: badge(toSignInvestments),
              onTap: () => context.go('/admin/more/investments'),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(s.expenses),
              subtitle: Text(s.expensesSubtitle),
              trailing: badge(toSignExpenses),
              onTap: () => context.go('/admin/more/expenses'),
            ),
            if (useCan(ref, Permission.sendNotices))
              ListTile(
                leading: const Icon(Icons.campaign_outlined),
                title: Text(s.notices),
                subtitle: Text(s.noticesSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/admin/more/notices'),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        heading(s.reportsSection),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.assessment_outlined, color: AppColors.brand),
              title: Text(s.financeReport),
              subtitle: Text(s.financeReportSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/admin/more/reports'),
            ),
            if (useCan(ref, Permission.viewAudit))
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(s.auditLog),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/admin/more/audit'),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.tune),
              title: Text(s.settings),
              subtitle: Text('${s.paymentMethods} · ${s.contributionRules}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/admin/more/settings'),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(s.myAccountView),
              onTap: () => context.go('/home'),
            ),
            if (AppConfig.useMock) const DevDateTile(),
            ListTile(
              leading: const Icon(Icons.logout, color: AppColors.danger),
              title: Text(s.logout, style: const TextStyle(color: AppColors.danger)),
              onTap: () async {
                if (await confirmDialog(context, s.logoutConfirm)) await ref.read(authProvider.notifier).logout();
              },
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Mock mode only: move the backend's date to try deadlines and new months.
class DevDateTile extends ConsumerWidget {
  const DevDateTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final now = ref.watch(nowProvider);
    final simulated = ref.watch(simulatedDateProvider) != null;
    return ListTile(
      leading: Icon(Icons.edit_calendar_outlined, color: simulated ? AppColors.warning : null),
      title: Text(s.devDate),
      subtitle: Text('${formatDate(now, s.locale)}\n${s.devDateHint}'),
      isThreeLine: true,
      trailing: simulated
          ? IconButton(tooltip: s.resetDate, icon: const Icon(Icons.restore), onPressed: () => setSimulatedDate(ref, null))
          : null,
      onTap: () async {
        final d = toDhaka(now);
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime(d.year, d.month, d.day),
          firstDate: DateTime(d.year - 1),
          lastDate: DateTime(d.year + 2),
        );
        if (picked != null) setSimulatedDate(ref, picked);
      },
    );
  }
}
