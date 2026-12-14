import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/core/l10n.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';
import 'package:somiti_mobile/services/push_service.dart';
import 'package:somiti_mobile/services/reminders.dart';

/// Admin notices and the phone's contribution reminders.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('bn');
    await initializeDateFormatting('en');
  });

  group('notices', () {
    late MockSamitiRepository repo;
    final now = DateTime.utc(2026, 10, 5, 6);

    setUp(() async {
      repo = MockSamitiRepository(clock: () => now, latency: Duration.zero);
      await repo.login(MockSamitiRepository.secretaryPhone, MockSamitiRepository.demoPassword);
    });

    test('a notice to everyone reaches every active member', () async {
      final n = await repo.sendNotice(const NoticeRequest(title: 'সভা', body: 'শুক্রবার সাধারণ সভা'));
      expect(n, greaterThan(1));
      final sent = await repo.sentNotices();
      expect(sent.first.toAll, isTrue);
      expect(sent.first.recipientCount, n);

      await repo.logout();
      await repo.login(MockSamitiRepository.demoPhone, MockSamitiRepository.demoPassword);
      final inbox = await repo.notifications();
      expect(inbox.first.type, 'NOTICE');
      expect(inbox.first.body, 'শুক্রবার সাধারণ সভা');
    });

    test('a notice to one member reaches only that member', () async {
      final me = await repo.me();
      final n = await repo.sendNotice(NoticeRequest(title: 'ব্যক্তিগত', body: 'দেখা করুন', memberIds: [me.id]));
      expect(n, 1);
      expect((await repo.notifications()).first.title, 'ব্যক্তিগত');

      await repo.logout();
      await repo.login(MockSamitiRepository.demoPhone, MockSamitiRepository.demoPassword);
      expect((await repo.notifications()).where((x) => x.title == 'ব্যক্তিগত'), isEmpty);
    });

    test('members and the accountant cannot send notices', () async {
      for (final phone in [MockSamitiRepository.demoPhone, MockSamitiRepository.accountantPhone]) {
        await repo.logout();
        await repo.login(phone, MockSamitiRepository.demoPassword);
        await expectLater(
          () => repo.sendNotice(const NoticeRequest(title: 'x', body: 'y')),
          throwsA(isA<AppException>().having((e) => e.code, 'code', ErrorCodes.permissionDenied)),
        );
      }
    });

    test('reminder settings are saved and shown to members', () async {
      await repo.updateReminderSettings(const ReminderSettings(startDay: 5, hour: 9, lateEveryDays: 2));
      final r = (await repo.publicSettings()).reminders;
      expect((r.startDay, r.hour, r.lateEveryDays), (5, 9, 2));
    });
  });

  group('reminder plan', () {
    const s = S(true);
    const settings = PublicSettings(
      org: OrgInfo(name: 'Test'),
      paymentMethods: [],
      allowPartialPayment: false,
      dueDay: 10,
      lateFee: 5000,
      graceDays: 0,
    );

    // October is due by the 10th (23:59 Dhaka).
    ContributionCycle october({CycleStatus status = CycleStatus.unpaid, int outstanding = 200000}) => ContributionCycle(
          id: 'c',
          month: '2026-10',
          accountCount: 2,
          contributionPerAccount: 100000,
          baseDue: 200000,
          lateFee: 0,
          paidAmount: 0,
          outstanding: outstanding,
          dueDate: DateTime.utc(2026, 10, 10, 17, 59),
          graceUntil: DateTime.utc(2026, 10, 10, 17, 59),
          status: status,
          lines: const [],
          quotes: const [],
        );

    DateTime dhakaDay(Reminder r) {
      final d = r.at.add(const Duration(hours: 6));
      return DateTime.utc(d.year, d.month, d.day);
    }

    test('every day until the 10th, then late notices every 3 days', () {
      final plan = reminderPlan(cycle: october(), settings: settings, now: DateTime.utc(2026, 10, 5, 6), s: s);
      final october5to10 = plan.where((r) => r.at.isBefore(DateTime.utc(2026, 10, 11)));
      // 5 Oct 10:00 has passed (12:00 now), so 6–10 Oct.
      expect(october5to10.map((r) => dhakaDay(r).day), [6, 7, 8, 9, 10]);
      expect(october5to10.last.title, s.reminderLastDayTitle);
      expect(plan.first.body, contains('৳ 2,000'));
      expect(plan.first.body, contains('৳ 100')); // ৳50 × 2 accounts

      final late = plan.where((r) => r.title == s.reminderLateTitle).map(dhakaDay).toList();
      expect(late.take(3), [DateTime.utc(2026, 10, 11), DateTime.utc(2026, 10, 14), DateTime.utc(2026, 10, 17)]);
      // 10:00 Dhaka.
      expect(plan.first.at, DateTime.utc(2026, 10, 6, 4));
    });

    test('next month takes over from the 1st', () {
      final plan = reminderPlan(cycle: october(), settings: settings, now: DateTime.utc(2026, 10, 5, 6), s: s);
      final nov = plan.where((r) => dhakaDay(r).month == 11 && dhakaDay(r).day <= 10).toList();
      expect(nov.map((r) => dhakaDay(r).day), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(nov.every((r) => r.title != s.reminderLateTitle), isTrue);
      // One reminder a day at most.
      expect(plan.map(dhakaDay).toSet().length, plan.length);
    });

    test('nothing for a month already submitted or paid', () {
      for (final st in [CycleStatus.paymentSubmitted, CycleStatus.underReview, CycleStatus.paid]) {
        final plan = reminderPlan(cycle: october(status: st), settings: settings, now: DateTime.utc(2026, 10, 5, 6), s: s);
        expect(plan.where((r) => dhakaDay(r).month == 10), isEmpty, reason: st.name);
        expect(plan, isNotEmpty, reason: 'November is still planned');
      }
    });

    test('switched off or no month: no reminders', () {
      const off = PublicSettings(
          org: OrgInfo(name: 'T'),
          paymentMethods: [],
          allowPartialPayment: false,
          reminders: ReminderSettings(enabled: false));
      expect(reminderPlan(cycle: october(), settings: off, now: DateTime.utc(2026, 10, 5), s: s), isEmpty);
      expect(reminderPlan(cycle: null, settings: settings, now: DateTime.utc(2026, 10, 5), s: s), isEmpty);
    });

    test('a notification opens the screen where the work is done', () {
      expect(PushService.routeFor('PAYMENT_TO_VERIFY', null), '/admin/payments');
      expect(PushService.routeFor('PAYMENT_TO_VERIFY', '/admin/payments/p1'), '/admin/payments/p1');
      expect(PushService.routeFor('NOTICE', null), '/notifications');
    });
  });
}
