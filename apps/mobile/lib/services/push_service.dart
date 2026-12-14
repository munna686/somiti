import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'reminders.dart';

/// Phone notifications, Android only (the web admin panel uses the inbox).
///
/// * Push: the phone's FCM token is saved in `pushTokens/{token}`; the push
///   sender (apps/push) delivers committee notices, approvals, payment
///   results and new applications even when the app is closed.
/// * Reminders: contribution reminders are scheduled on the phone itself
///   (see [reminderPlan]), so they need no server and work offline.
class PushService {
  PushService._();
  static final instance = PushService._();

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const _defaultChannel = AndroidNotificationChannel(
    'somiti_default',
    'নোটিশ ও আপডেট',
    description: 'কমিটির নোটিশ, পেমেন্ট যাচাই, অনুমোদন',
    importance: Importance.high,
  );
  static const _reminderChannel = AndroidNotificationChannel(
    'somiti_reminders',
    'জমার রিমাইন্ডার',
    description: 'মাসিক জমা ও বিলম্ব ফি রিমাইন্ডার',
    importance: Importance.high,
  );

  /// Scheduled reminders use ids from here up (shown pushes use lower ids).
  static const _reminderIdBase = 70000;
  static const _maxReminders = 60;

  final _local = FlutterLocalNotificationsPlugin();
  Future<void>? _init;

  /// Set by [init] (called from `main`) once the plugins are ready; until
  /// then, e.g. in widget tests or on the web, every method does nothing.
  bool _enabled = false;
  String? _token;
  StreamSubscription<String>? _tokenRefresh;
  int _shownId = 0;

  /// Screen to open after a notification was tapped; the app consumes it.
  final pendingRoute = ValueNotifier<String?>(null);

  /// Ticks when a push arrives while the app is open, so the inbox reloads.
  final received = ValueNotifier<int>(0);

  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    if (!supported || Firebase.apps.isEmpty) return;
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Dhaka'));
      await _local.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
        onDidReceiveNotificationResponse: (r) => _open(r.payload),
      );
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_defaultChannel);
      await android?.createNotificationChannel(_reminderChannel);

      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _open(launch!.notificationResponse?.payload);

      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(routeFor(m.data['type'], m.data['route'])));
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _open(routeFor(initial.data['type'], initial.data['route']));
      _enabled = true;
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
  }

  void _open(String? route) {
    if (route != null && route.startsWith('/')) pendingRoute.value = route;
  }

  /// Where a notification leads: its own route, else by type.
  static String routeFor(String? type, String? route) {
    if (route != null && route.startsWith('/')) return route;
    return switch (type) {
      'PAYMENT_TO_VERIFY' => '/admin/payments',
      'APPLICATION_SUBMITTED' => '/admin/more/applications',
      'WAIVER_REQUESTED' => '/admin/dues',
      'SOCIETY_TX_PENDING' => '/admin/more/funds',
      'REMINDER' => '/pay',
      _ => '/notifications',
    };
  }

  /// Android does not show a push while the app is in front, so show it here.
  Future<void> _onForegroundMessage(RemoteMessage m) async {
    received.value++;
    final n = m.notification;
    if (n == null) return;
    await _local.show(
      id: _shownId++ % 10000,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _defaultChannel.id,
          _defaultChannel.name,
          channelDescription: _defaultChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(n.body ?? ''),
        ),
      ),
      payload: routeFor(m.data['type'], m.data['route']),
    );
  }

  /// Saves this phone's push token for the signed-in member. Asks for the
  /// notification permission the first time (Android 13+).
  Future<void> register(SamitiRepository repo) async {
    if (!_enabled) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final perm = await messaging.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await messaging.getToken();
      if (token == null) return;
      _token = token;
      await repo.savePushToken(token, 'android');
      await _tokenRefresh?.cancel();
      _tokenRefresh = messaging.onTokenRefresh.listen((t) async {
        final old = _token;
        _token = t;
        try {
          await repo.savePushToken(t, 'android');
          if (old != null && old != t) await repo.removePushToken(old);
        } catch (e) {
          debugPrint('Push token refresh not saved: $e');
        }
      });
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  /// Before logout: this phone stops receiving the member's pushes and reminders.
  Future<void> unregister(SamitiRepository repo) async {
    if (!_enabled) return;
    await _tokenRefresh?.cancel();
    _tokenRefresh = null;
    await cancelReminders();
    final token = _token;
    _token = null;
    try {
      if (token != null) await repo.removePushToken(token);
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push token not removed: $e');
    }
  }

  /// Replaces the scheduled contribution reminders.
  Future<void> scheduleReminders({
    required ContributionCycle? cycle,
    required PublicSettings settings,
    required S s,
  }) async {
    if (!_enabled) return;
    try {
      await cancelReminders();
      final plan = reminderPlan(cycle: cycle, settings: settings, now: DateTime.now(), s: s);
      for (var i = 0; i < plan.length && i < _maxReminders; i++) {
        final r = plan[i];
        await _local.zonedSchedule(
          id: _reminderIdBase + i,
          scheduledDate: tz.TZDateTime.from(r.at, tz.local),
          title: r.title,
          body: r.body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _reminderChannel.id,
              _reminderChannel.name,
              channelDescription: _reminderChannel.description,
              importance: Importance.high,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(r.body),
            ),
          ),
          // Inexact is fine for a daily reminder and needs no extra permission.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: '/pay',
        );
      }
    } catch (e) {
      debugPrint('Reminders not scheduled: $e');
    }
  }

  Future<void> cancelReminders() async {
    if (!_enabled) return;
    try {
      for (final p in await _local.pendingNotificationRequests()) {
        if (p.id >= _reminderIdBase) await _local.cancel(id: p.id);
      }
    } catch (e) {
      debugPrint('Reminders not cancelled: $e');
    }
  }
}
