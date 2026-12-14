import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/core/permissions.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';

/// Staff password resets, and savings/DPS entries that need two approvals.
void main() {
  late MockSamitiRepository repo;
  final oct5 = DateTime.utc(2026, 10, 5, 6); // 5 Oct 2026, 12:00 Dhaka (before the 10th)
  var now = oct5;

  setUp(() async {
    now = oct5;
    repo = MockSamitiRepository(clock: () => now, latency: Duration.zero);
  });

  Future<void> signInAs(String phone, [String password = MockSamitiRepository.demoPassword]) async {
    await repo.logout();
    await repo.login(phone, password);
  }

  Matcher code(String c) => throwsA(isA<AppException>().having((e) => e.code, 'code', c));

  Future<String> memberIdOf(String phone) async {
    await signInAs(phone);
    return (await repo.me()).memberId;
  }

  group('password reset', () {
    test('secretary resets a member; the member must change it at next login', () async {
      final memberId = await memberIdOf(MockSamitiRepository.demoPhone);
      await signInAs(MockSamitiRepository.secretaryPhone);
      final temp = await repo.resetMemberPassword(memberId);
      expect(temp.length, 8);

      await repo.logout();
      await expectLater(() => repo.login(MockSamitiRepository.demoPhone, MockSamitiRepository.demoPassword),
          code(ErrorCodes.authInvalidCredentials));
      await repo.login(MockSamitiRepository.demoPhone, temp);
      expect((await repo.me()).mustChangePassword, isTrue);

      await repo.changePassword(temp, 'mynewpass1');
      expect((await repo.me()).mustChangePassword, isFalse);
    });

    test('president and secretary can reset each other', () async {
      final presidentId = await memberIdOf(MockSamitiRepository.presidentPhone);
      final secretaryId = await memberIdOf(MockSamitiRepository.secretaryPhone);

      await signInAs(MockSamitiRepository.secretaryPhone);
      final temp = await repo.resetMemberPassword(presidentId);
      expect(temp, hasLength(8));

      // The president now logs in with the temporary password.
      await signInAs(MockSamitiRepository.presidentPhone, temp);
      expect(await repo.resetMemberPassword(secretaryId), hasLength(8));
    });

    test('members and accountants cannot reset passwords', () async {
      final secretaryId = await memberIdOf(MockSamitiRepository.secretaryPhone);
      await signInAs(MockSamitiRepository.accountantPhone);
      await expectLater(() => repo.resetMemberPassword(secretaryId), code(ErrorCodes.permissionDenied));
    });

    test('permission matrix', () {
      expect(canResetPasswordOf([UserRole.secretary], [UserRole.member]), isTrue);
      expect(canResetPasswordOf([UserRole.secretary], [UserRole.accountant]), isTrue);
      expect(canResetPasswordOf([UserRole.secretary], [UserRole.president]), isTrue);
      expect(canResetPasswordOf([UserRole.president], [UserRole.admin]), isFalse);
      expect(canResetPasswordOf([UserRole.admin], [UserRole.admin]), isTrue);
      expect(can([UserRole.president], Permission.manageRoles), isFalse);
      expect(can([UserRole.admin], Permission.manageRoles), isTrue);
      expect(can([UserRole.accountant], Permission.verifyPayments), isTrue);
      expect(can([UserRole.accountant], Permission.manageSettings), isFalse);
      expect(canResetPasswordOf([UserRole.president], [UserRole.secretary]), isTrue);
      expect(canResetPasswordOf([UserRole.accountant], [UserRole.member]), isFalse);
    });
  });

  group('savings & DPS approvals', () {
    SocietyTransactionRequest entry(SocietyTxType type, String month, int amount) =>
        SocietyTransactionRequest(type: type, month: month, amount: amount, date: now, reference: 'SLIP-1');

    /// [phone] pays this month's due (cash: no charge, or bKash) and the
    /// accountant verifies it. Returns what the member paid.
    var key = 0;
    Future<int> payAndVerify(String phone, {PaymentMethod method = PaymentMethod.cash}) async {
      await signInAs(phone);
      final c = (await repo.currentContribution())!;
      final total = c.quoteFor(method)!.total;
      final sub = await repo.submitPayment(SubmitPaymentRequest(
        cycleId: c.id,
        method: method,
        transactionId: method == PaymentMethod.cash ? null : 'TX${key + 100000}',
        amount: total,
        paymentDate: now,
        idempotencyKey: 'k${key++}',
      ));
      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.verifyPayment(sub.id);
      return total;
    }

    test('the savings deposit must equal what members paid that month (late fee in, charge out)', () async {
      // Nasrin (1 account) pays ৳1,000 in cash before the 10th.
      await payAndVerify('01711000008');
      // Rahim (2 accounts) pays after the 10th by bKash:
      // ৳2,000 + ৳100 late fee (৳50 × 2 accounts) + bKash charge.
      now = DateTime.utc(2026, 10, 12, 6);
      final paidByRahim = await payAndVerify(MockSamitiRepository.demoPhone, method: PaymentMethod.bkash);
      expect(paidByRahim, 210000 + 4200);

      final c = await repo.monthlyCollection('2026-10');
      expect(c.collected, 310000); // ৳3,100 — the bKash charge is not counted
      expect(c.lateFees, 10000);
      expect(c.remaining, 310000);

      // Any other amount is refused.
      await expectLater(() => repo.recordSocietyTransaction(entry(SocietyTxType.savingsDeposit, '2026-10', 300000)),
          code(ErrorCodes.paymentAmountMismatch));
      await repo.recordSocietyTransaction(entry(SocietyTxType.savingsDeposit, '2026-10', 310000));
      expect((await repo.monthlyCollection('2026-10')).remaining, 0);
      // Nothing is left to deposit for the month.
      await expectLater(() => repo.recordSocietyTransaction(entry(SocietyTxType.savingsDeposit, '2026-10', 100000)),
          code(ErrorCodes.validationError));
    });

    test('a deposit counts once the president or the secretary approves it', () async {
      final paid = await payAndVerify('01711000008'); // leaves the accountant signed in
      final before = await repo.societyFunds();
      await repo.recordSocietyTransaction(entry(SocietyTxType.savingsDeposit, '2026-10', paid));

      var f = await repo.societyFunds();
      expect(f.pending, hasLength(1));
      expect(f.savingsBalance, before.savingsBalance);
      final id = f.pending.single.id;

      // The accountant who recorded it is not an approver.
      await expectLater(() => repo.approveSocietyTransaction(id), code(ErrorCodes.permissionDenied));

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveSocietyTransaction(id);
      f = await repo.societyFunds();
      expect(f.pending, isEmpty);
      expect(f.savingsBalance, before.savingsBalance + paid);
      // A second approval is refused.
      await signInAs(MockSamitiRepository.secretaryPhone);
      await expectLater(() => repo.approveSocietyTransaction(id), code(ErrorCodes.validationError));
    });

    test('whoever records an entry cannot approve it; the other approver does', () async {
      await signInAs(MockSamitiRepository.secretaryPhone);
      final before = await repo.societyFunds();
      final month = before.dps!.months.firstWhere((m) => !before.dpsPaidMonths.contains(m));
      await repo.recordSocietyTransaction(entry(SocietyTxType.dpsInstallment, month, before.dps!.monthlyInstallment));
      final id = (await repo.societyFunds()).pending.single.id;
      await expectLater(() => repo.approveSocietyTransaction(id), code(ErrorCodes.permissionDenied));

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveSocietyTransaction(id);
      expect((await repo.societyFunds()).dpsPaidMonths, contains(month));
    });

    test('an approved DPS installment marks the month paid and moves money out of savings', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final before = await repo.societyFunds();
      final month = before.dps!.months.firstWhere((m) => !before.dpsPaidMonths.contains(m));
      await repo.recordSocietyTransaction(entry(SocietyTxType.dpsInstallment, month, before.dps!.monthlyInstallment));
      expect((await repo.societyFunds()).dpsPendingMonths, contains(month));

      // The same month cannot be recorded twice.
      await expectLater(() => repo.recordSocietyTransaction(entry(SocietyTxType.dpsInstallment, month, 1000000)),
          code(ErrorCodes.validationError));

      final id = (await repo.societyFunds()).pending.single.id;
      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveSocietyTransaction(id);

      final f = await repo.societyFunds();
      expect(f.dpsPaidMonths, contains(month));
      expect(f.dpsPrincipal, before.dpsPrincipal + before.dps!.monthlyInstallment);
      expect(f.savingsBalance, before.savingsBalance - before.dps!.monthlyInstallment);

      // Members see the paid month on their DPS screen.
      await signInAs(MockSamitiRepository.demoPhone);
      expect((await repo.dps()).schemes.single.paidMonths, contains(month));
    });

    test('a rejected entry never counts and its month can be recorded again', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final before = await repo.societyFunds();
      final month = before.dps!.months.firstWhere((m) => !before.dpsPaidMonths.contains(m));
      await repo.recordSocietyTransaction(entry(SocietyTxType.dpsInstallment, month, 1000000));
      final id = (await repo.societyFunds()).pending.single.id;

      await signInAs(MockSamitiRepository.secretaryPhone);
      await repo.rejectSocietyTransaction(id, 'Wrong amount');
      final f = await repo.societyFunds();
      expect(f.pending, isEmpty);
      expect(f.dpsPaidMonths, isNot(contains(month)));
      expect(f.savingsBalance, before.savingsBalance);

      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.recordSocietyTransaction(entry(SocietyTxType.dpsInstallment, month, 1000000));
    });

    test('approvers are a setting the president or secretary controls', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      await expectLater(() => repo.updateTransactionApprovers([UserRole.secretary]), code(ErrorCodes.permissionDenied));

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.updateTransactionApprovers([UserRole.president]);
      final paid = await payAndVerify('01711000008');
      await repo.recordSocietyTransaction(entry(SocietyTxType.savingsDeposit, '2026-10', paid));
      final id = (await repo.societyFunds()).pending.single.id;
      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveSocietyTransaction(id);
      expect((await repo.societyFunds()).pending, isEmpty);
    });

    test('DPS estimate: ৳10,000 × 36 months at 8.5%', () {
      const c = DpsConfig(
        name: 'DPS',
        bankName: 'Bank',
        accountNumber: '1',
        monthlyInstallment: 1000000,
        startMonth: '2026-04',
        durationMonths: 36,
        profitRateBps: 850,
      );
      expect(c.lastMonth, '2029-03');
      expect(c.totalPrincipal, 36000000); // ৳3,60,000
      expect(c.estimatedProfit, 4717500); // ৳47,175 = 10,000 × 8.5%/12 × 36×37/2
      expect(c.months.length, 36);
    });
  });
}
