import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/l10n.dart';
import 'core/theme.dart';
import 'router.dart';
import 'services/push_service.dart';
import 'state/providers.dart';

class SomitiApp extends ConsumerStatefulWidget {
  const SomitiApp({super.key});

  @override
  ConsumerState<SomitiApp> createState() => _SomitiAppState();
}

class _SomitiAppState extends ConsumerState<SomitiApp> {
  final _push = PushService.instance;

  /// Registration can fail (offline, rules not yet published); every return
  /// to the app tries again, and reloads the inbox.
  late final _lifecycle = AppLifecycleListener(onResume: () {
    if (ref.read(authProvider) != AuthStatus.signedIn) return;
    _push.register(ref.read(repositoryProvider));
    ref.invalidate(notificationsProvider);
  });

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _push.received.addListener(_onPush);
    _push.pendingRoute.addListener(_openPendingRoute);
    // Replan the phone's contribution reminders whenever the member's month,
    // the settings or the language change.
    ref.listenManual(currentCycleProvider, (_, __) => _planReminders());
    ref.listenManual(settingsProvider, (_, __) => _planReminders());
    ref.listenManual(localeProvider, (_, __) => _planReminders());
    ref.listenManual(authProvider, (_, next) {
      if (next == AuthStatus.signedIn) _openPendingRoute();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _push.received.removeListener(_onPush);
    _push.pendingRoute.removeListener(_openPendingRoute);
    super.dispose();
  }

  void _onPush() {
    ref.invalidate(notificationsProvider);
    // A verified or rejected payment changes the member's month.
    ref.invalidate(currentCycleProvider);
    ref.invalidate(meProvider);
  }

  void _openPendingRoute() {
    final route = _push.pendingRoute.value;
    if (route == null || ref.read(authProvider) != AuthStatus.signedIn) return;
    _push.pendingRoute.value = null;
    final router = ref.read(routerProvider);
    // Admin pages live in their own shell; member pages open on top.
    route.startsWith('/admin') ? router.go(route) : router.push(route);
  }

  void _planReminders() {
    if (ref.read(authProvider) != AuthStatus.signedIn) return;
    final cycle = ref.read(currentCycleProvider);
    final settings = ref.read(settingsProvider).valueOrNull;
    if (!cycle.hasValue || settings == null) return;
    _push.scheduleReminders(
      cycle: cycle.value,
      settings: settings,
      s: S(ref.read(localeProvider).languageCode == 'bn'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (c) {
        final bn = Localizations.localeOf(c).languageCode == 'bn';
        return ref.watch(settingsProvider).valueOrNull?.org.displayName(bn) ?? (bn ? 'সঞ্চয় সমিতি' : 'Sanchay Samiti');
      },
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      locale: ref.watch(localeProvider),
      supportedLocales: const [Locale('bn'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
    );
  }
}
