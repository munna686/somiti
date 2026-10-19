import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';

/// Core money rules the mock backend shares with the real API.
void main() {
  // 5 Sep 2026, 10:00 Asia/Dhaka — before the due day (10th).
  final sep5 = DateTime.utc(2026, 9, 5, 4);

  Future<MockSamitiRepository> backend(DateTime now) async {
    final repo = MockSamitiRepository(clock: () => now, latency: Duration.zero);
    await repo.login('01711000001', MockSamitiRepository.demoPassword);
    return repo;
  }

  Future<void> signInAs(MockSamitiRepository repo, String phone) async {
    await repo.logout();
    await repo.login(phone, MockSamitiRepository.demoPassword);
  }

  /// Verifies as the accountant, then returns to the member's session.
  Future<void> verify(MockSamitiRepository repo, String id) async {
    await signInAs(repo, MockSamitiRepository.accountantPhone);
    await repo.verifyPayment(id);
    await signInAs(repo, MockSamitiRepository.demoPhone);
  }

  var keySeq = 0;
  SubmitPaymentRequest request(ContributionCycle c, PaymentMethod m, String? tx, int amount, {String? key}) =>
      SubmitPaymentRequest(
        cycleId: c.id,
        method: m,
        transactionId: tx,
        amount: amount,
        paymentDate: sep5,
        idempotencyKey: key ?? 'key-${keySeq++}',
      );

  Matcher code(String c) => throwsA(isA<AppException>().having((e) => e.code, 'code', c));

  test('rejects wrong credentials', () async {
    final repo = MockSamitiRepository(clock: () => sep5, latency: Duration.zero);
    await expectLater(() => repo.login('01711000001', 'wrong'), code(ErrorCodes.authInvalidCredentials));
  });

  test('monthly due = active accounts × configured contribution (suspended excluded)', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    expect(c.month, '2026-09');
    expect(c.accountCount, 2);
    expect(c.contributionPerAccount, 100000);
    expect(c.baseDue, 200000);
    expect(c.lateFee, 0);
    expect(c.status, CycleStatus.unpaid);
  });

  test('provider-specific charges: bKash 2% of ৳2,000 = ৳40', () async {
    final c = (await (await backend(sep5)).currentContribution())!;
    expect(c.quoteFor(PaymentMethod.bkash)!.charge, 4000);
    expect(c.quoteFor(PaymentMethod.bkash)!.total, 204000);
    expect(c.quoteFor(PaymentMethod.nagad)!.charge, 3000);
    expect(c.quoteFor(PaymentMethod.cash)!.charge, 0);
  });

  test('historical months keep their original contribution after a rule change', () async {
    final repo = await backend(DateTime.utc(2027, 2, 5, 4));
    final current = (await repo.currentContribution())!;
    expect(current.month, '2027-02');
    expect(current.contributionPerAccount, 120000);

    final history = await repo.contributionHistory();
    final dec2026 = history.items.firstWhere((c) => c.month == '2026-12');
    expect(dec2026.contributionPerAccount, 100000);
    expect(dec2026.status, CycleStatus.paid);
  });

  test('balances are derived from ledger entries', () async {
    final repo = await backend(sep5);
    final accounts = {for (final a in await repo.myAccounts()) a.accountNumber: a};
    expect(accounts['ACC-0001']!.currentBalance, 24 * 100000);
    expect(accounts['ACC-0002']!.currentBalance, 20 * 100000);
    expect(accounts['ACC-0003']!.currentBalance, 6 * 100000);
    expect((await repo.me()).summary.currentBalance, 50 * 100000);
  });

  test('submission stays pending and does not touch the ledger until verified', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    final before = (await repo.me()).summary.currentBalance;

    final sub = await repo.submitPayment(request(c, PaymentMethod.bkash, 'ABC123XYZ', 204000));
    expect(sub.status, SubmissionStatus.pendingVerification);
    expect((await repo.currentContribution())!.status, CycleStatus.paymentSubmitted);
    expect((await repo.me()).summary.currentBalance, before);

    await verify(repo, sub.id);
    expect((await repo.me()).summary.currentBalance, before + 200000); // the charge is not member savings
    expect((await repo.currentContribution())!.status, CycleStatus.paid);
    expect((await repo.payment(sub.id)).status, SubmissionStatus.verified);

    final ledger = await repo.myLedger(const LedgerFilter(month: '2026-09'));
    expect(ledger.items.length, 2);
    expect(ledger.items.every((e) => e.amount == 100000 && e.side == LedgerSide.credit), isTrue);
  });

  test('verifying twice is refused', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    final sub = await repo.submitPayment(request(c, PaymentMethod.bkash, 'TWICE12345', 204000));
    await signInAs(repo, MockSamitiRepository.accountantPhone);
    await repo.verifyPayment(sub.id);
    await expectLater(() => repo.verifyPayment(sub.id), code(ErrorCodes.paymentAlreadyVerified));
  });

  test('duplicate provider + transaction ID is rejected, case-insensitively', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    await repo.submitPayment(request(c, PaymentMethod.bkash, 'TX123456', 204000));
    await expectLater(() => repo.submitPayment(request(c, PaymentMethod.bkash, 'tx123456', 204000)),
        code(ErrorCodes.paymentDuplicateTransaction));
    // Same ID on a different provider is a different transaction.
    await repo.submitPayment(request(c, PaymentMethod.nagad, 'TX123456', 203000));
  });

  test('idempotency key replays the original submission', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    final a = await repo.submitPayment(request(c, PaymentMethod.bkash, 'IDEMP12345', 204000, key: 'k1'));
    final b = await repo.submitPayment(request(c, PaymentMethod.bkash, 'IDEMP12345', 204000, key: 'k1'));
    expect(b.id, a.id);
    expect((await repo.myPayments()).items.where((p) => p.transactionId == 'IDEMP12345').length, 1);
  });

  test('partial payment leaves the month partially paid', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    final sub = await repo.submitPayment(request(c, PaymentMethod.cash, null, 100000));
    await verify(repo, sub.id);
    final after = (await repo.currentContribution())!;
    expect(after.status, CycleStatus.partiallyPaid);
    expect(after.paidAmount, 100000);
    expect(after.outstanding, 100000);
  });

  test('rejection keeps balances unchanged and frees the transaction ID', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    final before = (await repo.me()).summary.currentBalance;
    final sub = await repo.submitPayment(request(c, PaymentMethod.rocket, 'ROCKET9999', 203600));
    await signInAs(repo, MockSamitiRepository.accountantPhone);
    await repo.rejectPayment(sub.id, 'Not found');
    await signInAs(repo, MockSamitiRepository.demoPhone);
    expect((await repo.payment(sub.id)).status, SubmissionStatus.rejected);
    expect((await repo.me()).summary.currentBalance, before);
    await repo.submitPayment(request(c, PaymentMethod.rocket, 'ROCKET9999', 203600));
  });

  test('transaction ID is required for mobile wallets', () async {
    final repo = await backend(sep5);
    final c = (await repo.currentContribution())!;
    await expectLater(() => repo.submitPayment(request(c, PaymentMethod.bkash, '  ', 204000)), code(ErrorCodes.validationError));
  });
}
