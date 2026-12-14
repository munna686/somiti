import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../data/api_repository.dart';
import '../data/firebase_repository.dart';
import '../data/mock_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/token_storage.dart';
import '../services/push_service.dart';

final tokenStorageProvider = Provider<TokenStorage>((_) => TokenStorage());

final repositoryProvider = Provider<SamitiRepository>((ref) {
  if (AppConfig.useFirebase) return FirebaseSamitiRepository();
  if (AppConfig.useMock) return MockSamitiRepository();
  return ApiSamitiRepository(
    baseUrl: AppConfig.apiBaseUrl,
    tokens: ref.watch(tokenStorageProvider),
    onSessionExpired: () => ref.read(authProvider.notifier).sessionExpired(),
  );
});

// --- auth -------------------------------------------------------------------

enum AuthStatus { unknown, signedOut, signedIn }

class AuthController extends Notifier<AuthStatus> {
  @override
  AuthStatus build() {
    _restore();
    return AuthStatus.unknown;
  }

  Future<void> _restore() async {
    final repo = ref.read(repositoryProvider);
    final has = await repo.hasSession();
    state = has ? AuthStatus.signedIn : AuthStatus.signedOut;
    if (has) unawaited(PushService.instance.register(repo));
  }

  Future<void> login(String memberCode, String password) async {
    final repo = ref.read(repositoryProvider);
    await repo.login(memberCode, password);
    state = AuthStatus.signedIn;
    ref.invalidate(meProvider);
    ref.invalidate(accountsProvider);
    ref.invalidate(currentCycleProvider);
    ref.invalidate(notificationsProvider);
    unawaited(PushService.instance.register(repo));
  }

  Future<void> logout() async {
    // While still signed in: this phone must stop getting the member's pushes.
    await PushService.instance.unregister(ref.read(repositoryProvider));
    await ref.read(repositoryProvider).logout();
    state = AuthStatus.signedOut;
    ref.invalidate(meProvider);
    ref.invalidate(accountsProvider);
    ref.invalidate(currentCycleProvider);
    ref.invalidate(notificationsProvider);
  }

  void sessionExpired() {
    state = AuthStatus.signedOut;
    ref.invalidate(meProvider);
  }
}

final authProvider = NotifierProvider<AuthController, AuthStatus>(AuthController.new);

// --- locale -----------------------------------------------------------------

class LocaleController extends Notifier<Locale> {
  @override
  Locale build() {
    _restore();
    return const Locale('bn');
  }

  Future<void> _restore() async {
    final saved = await ref.read(tokenStorageProvider).readLocale();
    if (saved != null && saved != state.languageCode) state = Locale(saved);
  }

  Future<void> set(Locale locale) async {
    state = locale;
    await ref.read(tokenStorageProvider).writeLocale(locale.languageCode);
  }
}

final localeProvider = NotifierProvider<LocaleController, Locale>(LocaleController.new);

// --- theme mode -------------------------------------------------------------

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _restore();
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    final saved = await ref.read(tokenStorageProvider).readThemeMode();
    if (saved != null) {
      if (saved == 'dark') {
        state = ThemeMode.dark;
      } else if (saved == 'light') {
        state = ThemeMode.light;
      } else {
        state = ThemeMode.system;
      }
    }
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    final val = mode == ThemeMode.dark
        ? 'dark'
        : (mode == ThemeMode.light ? 'light' : 'system');
    await ref.read(tokenStorageProvider).writeThemeMode(val);
  }

  Future<void> toggle() async {
    if (state == ThemeMode.dark) {
      await set(ThemeMode.light);
    } else {
      await set(ThemeMode.dark);
    }
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

// --- member data --------------------------------------------------------------
// Each provider watches [authProvider] so it is rebuilt for a new session.

FutureProvider<T> _sessionData<T>(Future<T> Function(SamitiRepository repo) load) =>
    FutureProvider<T>((ref) => load(ref.watch(repositoryProvider)));

final meProvider = _sessionData((r) => r.me());
final settingsProvider = _sessionData((r) => r.publicSettings());
final accountsProvider = _sessionData((r) => r.myAccounts());
final currentCycleProvider = _sessionData((r) => r.currentContribution());
final dpsProvider = _sessionData((r) => r.dps());
final societyProvider = _sessionData((r) => r.societyOverview());
final notificationsProvider = _sessionData((r) => r.notifications());

final unreadCountProvider = Provider<int>((ref) {
  final list = ref.watch(notificationsProvider).valueOrNull ?? const <AppNotification>[];
  return list.where((n) => !n.read).length;
});

/// Bumped whenever money-related data changes so paged screens reload.
final financialRevisionProvider = StateProvider<int>((_) => 0);

/// Bumped after any staff action (verify, waive, status change, settings...).
final adminRevisionProvider = StateProvider<int>((_) => 0);

/// Refreshes everything that depends on payments or the ledger.
void refreshFinancialData(WidgetRef ref) {
  ref.invalidate(meProvider);
  ref.invalidate(accountsProvider);
  ref.invalidate(currentCycleProvider);
  ref.invalidate(notificationsProvider);
  ref.read(financialRevisionProvider.notifier).state++;
}

/// After a staff action: member-side and admin-side data both change.
void refreshAdminData(WidgetRef ref) {
  refreshFinancialData(ref);
  ref.invalidate(settingsProvider);
  ref.invalidate(societyProvider);
  ref.read(adminRevisionProvider.notifier).state++;
}

// --- staff data ---------------------------------------------------------------

FutureProvider<T> _adminData<T>(Future<T> Function(SamitiRepository repo) load) => FutureProvider<T>((ref) {
      ref.watch(authProvider);
      ref.watch(adminRevisionProvider);
      ref.watch(financialRevisionProvider);
      return load(ref.watch(repositoryProvider));
    });

final adminDashboardProvider = _adminData((r) => r.adminDashboard());
final sentNoticesProvider = _adminData((r) => r.sentNotices());
final contributionSettingsProvider = _adminData((r) => r.contributionSettings());
final societyFundsProvider = _adminData((r) => r.societyFunds());
final investmentsProvider = _adminData((r) => r.investments());

final investmentAdjustmentsProvider =
    FutureProvider.autoDispose.family<List<InvestmentAdjustment>, String>((ref, investmentId) {
  ref.watch(adminRevisionProvider);
  ref.watch(financialRevisionProvider);
  return ref.watch(repositoryProvider).investmentAdjustments(investmentId);
});

/// Money collected from members in a month and what is left to deposit.
final monthCollectionProvider = FutureProvider.autoDispose.family<MonthCollection, String>((ref, month) {
  ref.watch(adminRevisionProvider);
  ref.watch(financialRevisionProvider);
  return ref.watch(repositoryProvider).monthlyCollection(month);
});

final paymentReviewProvider = FutureProvider.autoDispose.family<PaymentReview, String>((ref, id) {
  ref.watch(adminRevisionProvider);
  return ref.watch(repositoryProvider).paymentReview(id);
});

final memberDetailProvider = FutureProvider.autoDispose.family<MemberDetail, String>((ref, id) {
  ref.watch(adminRevisionProvider);
  return ref.watch(repositoryProvider).memberDetail(id);
});

final duesSummaryProvider = FutureProvider.autoDispose.family<DuesSummary, String>((ref, month) {
  ref.watch(adminRevisionProvider);
  ref.watch(financialRevisionProvider);
  return ref.watch(repositoryProvider).duesSummary(month);
});

// --- dev: simulated date (mock backend only) ---------------------------------------

final simulatedDateProvider = StateProvider<DateTime?>((_) => null);

/// "Now" as the backend sees it (the mock's simulated date in dev).
final nowProvider = Provider<DateTime>((ref) {
  ref.watch(simulatedDateProvider);
  final repo = ref.watch(repositoryProvider);
  return repo is MockSamitiRepository ? repo.now : DateTime.now();
});

/// Moves the mock backend's clock and reloads everything.
void setSimulatedDate(WidgetRef ref, DateTime? dhakaDate) {
  final repo = ref.read(repositoryProvider);
  if (repo is! MockSamitiRepository) return;
  repo.simulateDate(dhakaDate);
  ref.read(simulatedDateProvider.notifier).state = dhakaDate;
  ref.invalidate(dpsProvider);
  refreshAdminData(ref);
}
