import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/l10n.dart';
import 'data/models.dart';
import 'state/providers.dart';
import 'ui/admin/admin_expenses.dart';
import 'ui/admin/admin_funds.dart';
import 'ui/admin/admin_reports.dart';
import 'ui/admin/admin_dues.dart';
import 'ui/admin/admin_members.dart';
import 'ui/admin/admin_notices.dart';
import 'ui/admin/admin_payments.dart';
import 'ui/admin/admin_records.dart';
import 'ui/admin/admin_settings.dart';
import 'ui/admin/admin_shell.dart';
import 'ui/screens/accounts_screens.dart';
import 'ui/screens/auth_screens.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/ledger_screen.dart';
import 'ui/screens/more_screens.dart';
import 'ui/screens/payment_screens.dart';
import 'ui/screens/profile_screens.dart';
import 'ui/widgets/adaptive_shell.dart';
import 'ui/widgets/app_logo.dart';

final _rootKey = GlobalKey<NavigatorState>();

const _publicRoutes = {'/login', '/forgot', '/reset', '/apply'};

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, __) => refresh.value++);
  ref.listen(meProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  GoRoute page(String path, Widget Function(GoRouterState s) build) =>
      GoRoute(path: path, parentNavigatorKey: _rootKey, builder: (_, s) => build(s));

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final path = state.matchedLocation;
      if (auth == AuthStatus.unknown) return path == '/splash' ? null : '/splash';
      final public = _publicRoutes.contains(path);
      if (auth == AuthStatus.signedOut) return public ? null : '/login';

      final me = ref.read(meProvider).valueOrNull;
      if (me != null && me.needsEmailVerification) {
        return path == '/verify-email' ? null : '/verify-email';
      }
      if (me != null && me.mustChangePassword) {
        if (path != '/change-password') return '/change-password';
        return null;
      }
      if (me != null && me.needsEmail) {
        return path == '/add-email' ? null : '/add-email';
      }

      if (public || path == '/splash') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const _Splash()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/forgot', builder: (_, __) => const ForgotPasswordScreen()),
      GoRoute(
        path: '/reset',
        builder: (_, s) => ResetPasswordScreen(phone: s.extra as String? ?? s.uri.queryParameters['phone'] ?? ''),
      ),
      GoRoute(path: '/apply', builder: (_, __) => const ApplicationScreen()),

      // Member area.
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _MemberShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/accounts',
              builder: (_, __) => const AccountsScreen(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => AccountDetailScreen(accountId: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/payments',
              builder: (_, __) => const PaymentHistoryScreen(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => PaymentDetailScreen(paymentId: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/ledger', builder: (_, s) => LedgerScreen(accountId: s.uri.queryParameters['accountId'])),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/more', builder: (_, __) => const MoreScreen()),
          ]),
        ],
      ),

      // Admin panel (staff only; also works in a browser).
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AdminShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin', builder: (_, __) => const AdminDashboardScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/admin/payments',
              builder: (_, __) => const AdminPaymentsScreen(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => AdminPaymentReviewScreen(submissionId: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin/dues', builder: (_, __) => const AdminDuesScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/admin/members',
              builder: (_, __) => const AdminMembersScreen(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => AdminMemberDetailScreen(memberId: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/admin/more',
              builder: (_, __) => const AdminMoreScreen(),
              routes: [
                GoRoute(path: 'applications', builder: (_, __) => const AdminApplicationsScreen()),
                GoRoute(path: 'settings', builder: (_, __) => const AdminSettingsScreen()),
                GoRoute(path: 'audit', builder: (_, __) => const AdminAuditScreen()),
                GoRoute(path: 'funds', builder: (_, __) => const AdminFundsScreen()),
                GoRoute(path: 'investments', builder: (_, __) => const AdminFundsScreen(section: FundsSection.investments)),
                GoRoute(path: 'expenses', builder: (_, __) => const AdminExpensesScreen()),
                GoRoute(path: 'reports', builder: (_, __) => const AdminReportsScreen()),
                GoRoute(path: 'notices', builder: (_, __) => const AdminNoticesScreen()),
              ],
            ),
          ]),
        ],
      ),

      // Full-screen member pages above the tab bar.
      GoRoute(
        path: '/pay',
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const MonthlyPaymentScreen(),
        routes: [
          GoRoute(
            path: 'submit/:method',
            parentNavigatorKey: _rootKey,
            builder: (_, s) => SubmitPaymentScreen(method: PaymentMethod.from(s.pathParameters['method'])),
          ),
        ],
      ),
      page('/profile', (_) => const ProfileScreen()),
      page('/verify-email', (_) => const VerifyEmailScreen()),
      page('/add-email', (_) => const AddEmailScreen()),
      page('/change-password', (s) => ChangePasswordScreen(
        isForced: s.extra as bool? ?? false,
      )),
      page('/profile/nominee', (_) => const NomineeScreen()),
      page('/contributions', (_) => const ContributionHistoryScreen()),
      page('/dps', (_) => const DpsScreen()),
      page('/society', (_) => const SocietyScreen()),
      page('/notifications', (_) => const NotificationsScreen()),
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: AppLogoLoadingAnimation(),
      ),
    );
  }
}

class _MemberShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const _MemberShell({required this.shell});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (context.canPop()) {
          context.pop();
        } else if (shell.currentIndex != 0) {
          shell.goBranch(0);
        } else {
          SystemNavigator.pop();
        }
      },
      child: AdaptiveShell(
        shell: shell,
        destinations: [
          ShellDestination(Icons.home_outlined, Icons.home, s.home),
          ShellDestination(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, s.accounts),
          ShellDestination(Icons.receipt_outlined, Icons.receipt, s.payments),
          ShellDestination(Icons.receipt_long_outlined, Icons.receipt_long, s.ledger),
          ShellDestination(Icons.menu, Icons.menu_open, s.more),
        ],
      ),
    );
  }
}
