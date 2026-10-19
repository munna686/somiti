import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';

/// Deadlines, late fees, staff roles and admin workflows.
void main() {
  late DateTime now;
  late MockSamitiRepository repo;

  // 5 Oct 2026, 12:00 Dhaka: October is due by the 10th.
  final oct5 = DateTime.utc(2026, 10, 5, 6);
  final oct11 = DateTime.utc(2026, 10, 11, 6);

  setUp(() async {
    now = oct5;
    repo = MockSamitiRepository(clock: () => now, latency: Duration.zero);
    await repo.login(MockSamitiRepository.demoPhone, MockSamitiRepository.demoPassword);
  });

  Future<void> signInAs(String phone) async {
    await repo.logout();
    await repo.login(phone, MockSamitiRepository.demoPassword);
  }

  var keySeq = 0;
  Future<PaymentSubmission> pay(ContributionCycle c, String tx, {PaymentMethod m = PaymentMethod.bkash}) =>
      repo.submitPayment(SubmitPaymentRequest(
        cycleId: c.id,
        method: m,
        transactionId: tx,
        amount: c.quoteFor(m)!.total,
        paymentDate: now,
        idempotencyKey: 'k${keySeq++}',
      ));

  Matcher code(String c) => throwsA(isA<AppException>().having((e) => e.code, 'code', c));

  group('due by the 10th, ৳50 late fee per account after', () {
    test('no fee before the deadline, fee after it', () async {
      var c = (await repo.currentContribution())!;
      expect(c.month, '2026-10');
      expect(c.lateFee, 0);
      expect(toDhakaDay(c.dueDate), 10);

      now = oct11;
      c = (await repo.currentContribution())!;
      expect(c.status, CycleStatus.overdue);
      expect(c.lateFee, 10000); // ৳50 × 2 accounts
      expect(c.outstanding, 210000);
      expect(c.quoteFor(PaymentMethod.bkash)!.total, 210000 + 4200); // 2% of ৳2,100
      expect((await repo.publicSettings()).lateFee, 5000);
    });

    test('a payment submitted by the 10th is not penalised even if verified later', () async {
      final c = (await repo.currentContribution())!;
      final sub = await pay(c, 'ONTIME1234');
      now = oct11;
      expect((await repo.currentContribution())!.lateFee, 0);

      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.verifyPayment(sub.id);
      await signInAs(MockSamitiRepository.demoPhone);
      final after = (await repo.contributionHistory()).items.firstWhere((x) => x.month == '2026-10');
      expect(after.status, CycleStatus.paid);
      expect(after.lateFee, 0);
    });

    test('a rejected on-time submission does not protect against the fee', () async {
      final c = (await repo.currentContribution())!;
      final sub = await pay(c, 'WRONGID123');
      now = oct11;
      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.rejectPayment(sub.id, 'Not in statement');
      await signInAs(MockSamitiRepository.demoPhone);
      expect((await repo.currentContribution())!.lateFee, 10000);
    });

    test('unpaid months carry forward as arrears, oldest first', () async {
      now = DateTime.utc(2026, 11, 3, 6);
      final me = await repo.me();
      expect(me.summary.arrearMonths, 2);
      expect(me.summary.totalOutstanding, 210000 + 200000); // Oct is late, Nov is not yet
      expect((await repo.currentContribution())!.month, '2026-10');
    });
  });

  group('secretary waives late fees', () {
    Future<ContributionCycle> lateCycle() async {
      now = oct11;
      return (await repo.currentContribution())!;
    }

    test('waiver removes the fee, notifies the member and is audited', () async {
      final c = await lateCycle();
      await signInAs(MockSamitiRepository.secretaryPhone);
      await repo.waiveLateFee(c.id, 'Hospitalised');

      final due = (await repo.memberDues('2026-10')).items.firstWhere((d) => d.cycle.id == c.id);
      expect(due.cycle.lateFee, 0);
      expect(due.cycle.waivedLateFee, 10000);
      expect(due.cycle.outstanding, 200000);
      expect((await repo.auditLog()).items.first.action, 'LATE_FEE_WAIVED');

      await signInAs(MockSamitiRepository.demoPhone);
      expect((await repo.notifications()).first.type, 'LATE_FEE_WAIVED');
    });

    test('accountant and member cannot waive; nothing to waive is refused', () async {
      final c = await lateCycle();
      await expectLater(() => repo.waiveLateFee(c.id, 'please'), code(ErrorCodes.permissionDenied));
      await signInAs(MockSamitiRepository.accountantPhone);
      await expectLater(() => repo.waiveLateFee(c.id, 'x'), code(ErrorCodes.permissionDenied));

      now = oct5;
      await signInAs(MockSamitiRepository.secretaryPhone);
      final early = (await repo.memberDues('2026-10')).items.firstWhere((d) => d.memberNumber == 'MEM-000127');
      await expectLater(() => repo.waiveLateFee(early.cycle.id, 'x'), code(ErrorCodes.lateFeeNotWaivable));
    });
  });

  group('accountant verifies payments', () {
    test('queue shows pending submissions; verifying posts to the member ledger', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final queue = await repo.paymentQueue(status: SubmissionStatus.pendingVerification);
      final farhana = queue.items.firstWhere((r) => r.memberName == 'Farhana Yasmin');
      expect(farhana.accountNumbers.length, 3);

      await repo.verifyPayment(farhana.payment.id);
      expect((await repo.paymentQueue(status: SubmissionStatus.pendingVerification)).items, isEmpty);

      await signInAs('01711000007');
      final c = (await repo.contributionHistory()).items.firstWhere((x) => x.month == '2026-10');
      expect(c.status, CycleStatus.paid);
      expect((await repo.myLedger(const LedgerFilter(month: '2026-10'))).items.length, 3);
    });

    test('members cannot verify; the secretary (same powers as the president) can', () async {
      final c = (await repo.currentContribution())!;
      final sub = await pay(c, 'SELF123456');
      await expectLater(() => repo.verifyPayment(sub.id), code(ErrorCodes.permissionDenied));
      await signInAs(MockSamitiRepository.secretaryPhone);
      await repo.verifyPayment(sub.id);
    });

    test('a member cannot pay into another member\'s month', () async {
      await signInAs(MockSamitiRepository.secretaryPhone);
      final other = (await repo.memberDues('2026-10')).items.firstWhere((d) => d.memberNumber == 'MEM-000127');
      await signInAs(MockSamitiRepository.demoPhone);
      await expectLater(
        () => repo.submitPayment(SubmitPaymentRequest(
          cycleId: other.cycle.id,
          method: PaymentMethod.cash,
          amount: 200000,
          paymentDate: now,
          idempotencyKey: 'x',
        )),
        code(ErrorCodes.notFound),
      );
    });
  });

  group('members and applications', () {
    test('an inactive member cannot log in until reactivated', () async {
      await expectLater(() => repo.login('01711000006', MockSamitiRepository.demoPassword), code(ErrorCodes.authAccountDisabled));

      await signInAs(MockSamitiRepository.secretaryPhone);
      final jamal = (await repo.members(query: 'Jamal')).items.single;
      expect(jamal.status, MemberStatus.inactive);
      await repo.setMemberStatus(jamal.id, MemberStatus.active, 'Returned');

      await signInAs('01711000006');
      expect((await repo.currentContribution())!.month, '2026-10');
    });

    test('an approved application becomes a member with accounts and a due', () async {
      await repo.logout();
      final app = await repo.submitApplication(const ApplicationRequest(
        name: 'Rupa Das',
        phone: '01711000010',
        nid: '1998000011112',
        address: 'Mirpur-1, Dhaka',
        accounts: 2,
        nominee: Nominee(name: 'Sumon Das', relation: 'ভাই'),
      ));
      expect(app.status, ApplicationStatus.pending);
      await expectLater(
        () => repo.submitApplication(const ApplicationRequest(
          name: 'Rupa Das',
          phone: '01711000010',
          nid: '1998000011112',
          address: 'x',
          accounts: 1,
          nominee: Nominee(name: 'a', relation: 'b'),
        )),
        code(ErrorCodes.applicationDuplicate),
      );

      await repo.login(MockSamitiRepository.secretaryPhone, MockSamitiRepository.demoPassword);
      await repo.approveApplication(app.id);
      await signInAs('01711000010');
      final me = await repo.me();
      expect(me.name, 'Rupa Das');
      expect(me.summary.activeAccounts, 2);
      expect(me.nominee!.name, 'Sumon Das');
      expect((await repo.currentContribution())!.baseDue, 200000);
    });

    test('members can save a nominee and profile photo', () async {
      final me = await repo.saveNominee(const Nominee(name: 'Rokeya', relation: 'স্ত্রী', phone: '01711100001'));
      expect(me.nominee!.phone, '+8801711100001');
      expect((await repo.uploadProfilePhoto('/tmp/me.jpg')).photoUrl, '/tmp/me.jpg');
    });
  });

  group('president controls settings', () {
    test('turning a method off removes it; personal vs merchant changes the steps', () async {
      await signInAs(MockSamitiRepository.presidentPhone);
      final bkash = (await repo.publicSettings()).method(PaymentMethod.bkash)!;
      expect(bkash.walletType, WalletType.merchant);
      expect(bkash.instructionsEn.join(' '), contains('"Payment"'));

      await repo.updatePaymentMethod(const PaymentMethodUpdate(
        method: PaymentMethod.bkash,
        enabled: true,
        accountNumber: '01811999888',
        walletType: WalletType.personal,
        proofRequired: false,
      ));
      final personal = (await repo.publicSettings()).method(PaymentMethod.bkash)!;
      expect(personal.instructionsEn.join(' '), contains('"Cash In"'));
      expect(personal.instructionsEn.join(' '), contains('01811999888'));

      await repo.updatePaymentMethod(const PaymentMethodUpdate(
          method: PaymentMethod.nagad, enabled: false, walletType: WalletType.personal, proofRequired: false));
      final c = (await repo.currentContribution())!;
      expect(c.quoteFor(PaymentMethod.nagad), isNull);
      expect((await repo.auditLog()).items.first.action, 'PAYMENT_METHOD_UPDATED');
    });

    test('the accountant cannot change settings (president and secretary can)', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      await expectLater(
        () => repo.updateContributionSettings(
            const ContributionSettingsUpdate(dueDay: 15, lateFee: 5000, graceDays: 0, allowPartial: true)),
        code(ErrorCodes.permissionDenied),
      );
    });

    test('a new amount applies only from a future month', () async {
      await signInAs(MockSamitiRepository.presidentPhone);
      await expectLater(
        () => repo.updateContributionSettings(const ContributionSettingsUpdate(
            newAmount: 150000, effectiveFrom: '2026-10', dueDay: 10, lateFee: 5000, graceDays: 0, allowPartial: true)),
        code(ErrorCodes.validationError),
      );
      await repo.updateContributionSettings(const ContributionSettingsUpdate(
          newAmount: 150000, effectiveFrom: '2026-11', dueDay: 10, lateFee: 5000, graceDays: 0, allowPartial: true));

      now = DateTime.utc(2026, 11, 3, 6);
      final nov = (await repo.contributionHistory()).items.firstWhere((c) => c.month == '2026-11');
      final oct = (await repo.contributionHistory()).items.firstWhere((c) => c.month == '2026-10');
      expect(nov.contributionPerAccount, 150000);
      expect(oct.contributionPerAccount, 100000);
    });

    test('changing the due day or late fee affects only new months', () async {
      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.updateContributionSettings(
          const ContributionSettingsUpdate(dueDay: 15, lateFee: 10000, graceDays: 2, allowPartial: true));

      now = DateTime.utc(2026, 11, 16, 6); // Oct: due 10th; Nov: due 15th + 2 days
      final history = (await repo.contributionHistory()).items;
      final oct = history.firstWhere((c) => c.month == '2026-10');
      final nov = history.firstWhere((c) => c.month == '2026-11');
      expect(toDhakaDay(oct.dueDate), 10);
      expect(oct.lateFee, 10000); // applied now, at the current fee
      expect(toDhakaDay(nov.dueDate), 15);
      expect(nov.lateFee, 0); // still within 15th + 2 grace days
    });
  });

  test('the monthly job generates the next month when the date moves', () async {
    repo.simulateDate(DateTime(2026, 11, 2));
    final history = await repo.contributionHistory();
    expect(history.items.first.month, '2026-11');
    expect((await repo.notifications()).any((n) => n.type == 'DUE_GENERATED'), isTrue);
  });
}

int toDhakaDay(DateTime utc) => utc.toUtc().add(const Duration(hours: 6)).day;
