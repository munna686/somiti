import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:somiti_mobile/app.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/state/providers.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('bn');
    await initializeDateFormatting('en');
  });

  // 5 Oct 2026, 12:00 Dhaka — before the due day, so no late fee yet.
  final oct5 = DateTime.utc(2026, 10, 5, 6);

  Future<void> start(WidgetTester tester, {DateTime? clock}) async {
    FlutterSecureStorage.setMockInitialValues({'app.locale': 'en'});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final repo = MockSamitiRepository(clock: () => clock ?? oct5, latency: Duration.zero);
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SomitiApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> login(WidgetTester tester, String memberCode) async {
    await tester.enterText(find.byType(TextFormField).at(0), memberCode);
    await tester.enterText(find.byType(TextFormField).at(1), '123456');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
  }

  testWidgets('member: login leads to home with the monthly due and the deadline', (tester) async {
    await start(tester);
    expect(find.text('Log in'), findsWidgets);
    await login(tester, 'MEM-000123');

    expect(find.textContaining('Assalamu Alaikum'), findsOneWidget);
    expect(find.text('৳ 2,000.00'), findsOneWidget);
    expect(find.textContaining('late fee is added'), findsOneWidget);

    await tester.tap(find.text('Pay now'));
    await tester.pumpAndSettle();
    expect(find.text('Monthly payment'), findsOneWidget);
    expect(find.text('৳ 2,040.00'), findsOneWidget); // bKash total with 2% charge
  });

  for (final (label, size) in [('phone', const Size(1080, 2400)), ('desktop', const Size(3600, 2250))]) {
    testWidgets('president: every admin page renders ($label)', (tester) async {
      await start(tester);
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await login(tester, 'MEM-000126');
      await tester.tap(find.text('Open admin panel'));
      await tester.pumpAndSettle();
      expect(find.text('Pending verification'), findsWidgets);

      Future<void> nav(String destination) async {
        await tester.tap(find.text(destination).last);
        await tester.pumpAndSettle();
      }

      await nav('Dues');
      expect(find.text('Rahim Uddin'), findsOneWidget);
      await nav('Members');
      await tester.tap(find.text('Nasrin Akter'));
      await tester.pumpAndSettle();
      expect(find.text('Member details'), findsOneWidget);

      await nav('More');
      await tester.ensureVisible(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      // Settings opens on the society tab.
      expect(find.text('Society name (English)'), findsOneWidget);
      await tester.tap(find.text('Payment methods'));
      await tester.pumpAndSettle();
      expect(find.text('bKash'), findsOneWidget);
      await tester.ensureVisible(find.text('Contribution rules'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contribution rules'));
      await tester.pumpAndSettle();
      expect(find.text('Day 10 of each month'), findsOneWidget);

      await nav('More');
      await tester.ensureVisible(find.text('Applications'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Applications'));
      await tester.pumpAndSettle();
      expect(find.text('Mizanur Rahman'), findsOneWidget);

      await nav('More');
      await tester.ensureVisible(find.text('Audit log'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audit log'));
      await tester.pumpAndSettle();
      expect(find.text('Settings changed'), findsWidgets);

      for (final page in ['Financial report', 'Society expenses', 'Investments', 'Bank deposits & DPS']) {
        await nav('More');
        await tester.ensureVisible(find.text(page));
        await tester.pumpAndSettle();
        await tester.tap(find.text(page));
        await tester.pumpAndSettle();
        expect(find.text(page), findsWidgets);
        if (page == 'Investments') {
          // The president can request a new investment or record an entry
          // against the running one: the button offers both.
          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text('New investment').last);
          await tester.pumpAndSettle();
          expect(find.text('Send for approval'), findsOneWidget);
          Navigator.of(tester.element(find.text('Send for approval'))).pop();
          await tester.pumpAndSettle();
        }
      }
      expect(find.text('How the savings balance adds up'), findsNothing);
    });
  }

  testWidgets('accountant: verifies a pending payment from the admin panel', (tester) async {
    await start(tester);
    await login(tester, 'MEM-000124');

    await tester.tap(find.text('Open admin panel'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Verify'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Farhana Yasmin'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Verify'), 200);
    await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('No payments waiting'), findsOneWidget);
  });

  testWidgets('admin back button returns to member home', (tester) async {
    await start(tester);
    await login(tester, 'MEM-000126');

    await tester.tap(find.text('Open admin panel'));
    await tester.pumpAndSettle();
    expect(find.text('Pending verification'), findsWidgets);

    // Tap top-left back button on Admin dashboard
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.textContaining('Assalamu Alaikum'), findsOneWidget);
  });

  testWidgets('secretary approves application and new member can login with assigned member code', (tester) async {
    await start(tester);
    await login(tester, 'MEM-000125'); // Secretary login

    await tester.tap(find.text('Open admin panel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Applications'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mizanur Rahman'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    // Confirm dialog showing generated member code
    expect(find.textContaining('MEM-000130'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Log out secretary
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    // Log in as new approved member with code MEM-000130
    await login(tester, 'MEM-000130');
    expect(find.textContaining('Mizanur'), findsOneWidget);
  });

  testWidgets('member applies for late fee waiver and secretary approves it', (tester) async {
    await start(tester, clock: DateTime.utc(2026, 10, 15, 6));
    // Login as Nasrin Akter (MEM-000127) who has late fee
    await login(tester, 'MEM-000127');

    await tester.tap(find.text('Pay now'));
    await tester.pumpAndSettle();

    // Member applies for late fee waiver
    final applyBtn = find.byIcon(Icons.money_off).first;
    await tester.ensureVisible(applyBtn);
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).last, 'Sickness');
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();

    // Verify pending status on breakdown card
    expect(find.byIcon(Icons.hourglass_top), findsOneWidget);

    // Logout
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    // Login as Secretary MEM-000125
    await login(tester, 'MEM-000125');
    await tester.tap(find.text('Open admin panel'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(NavigationDestination, 'Dues'));
    await tester.pumpAndSettle();

    // Tap on Nasrin Akter due tile
    await tester.tap(find.text('Nasrin Akter'));
    await tester.pumpAndSettle();

    // Expect waiver request reason
    expect(find.text('Sickness'), findsOneWidget);

    // Approve waiver
    final approveBtn = find.byIcon(Icons.money_off).last;
    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nasrin'), findsAtLeast(1));
  });
}
