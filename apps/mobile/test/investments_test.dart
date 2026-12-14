import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';

/// Investment flow: the accountant asks, the president OR the secretary
/// approves (one approval is enough). Entries (profit, withdrawal, final
/// settlement) come from the accountant, president or secretary and each
/// needs one approval from someone else; an approved settlement closes it.
void main() {
  late MockSamitiRepository repo;
  final oct5 = DateTime.utc(2026, 10, 5, 6);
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

  InvestmentRequest request({int principal = 50000000}) => InvestmentRequest(
        name: '5-Year Fixed Deposit',
        type: InvestmentType.fixedDeposit,
        provider: 'Rupali Bank',
        accountNumber: 'FDR-8801',
        principalAmount: principal,
        startDate: now,
        maturityDate: now.add(const Duration(days: 365 * 5)),
        expectedRateBps: 950,
        reference: 'FDR-SLIP-01',
      );

  InvestmentAdjustmentRequest entry(String id, InvestmentAdjustmentType type, int amount) =>
      InvestmentAdjustmentRequest(investmentId: id, type: type, amount: amount, month: '2026-10', date: now);

  /// Accountant requests, [approverPhone] approves; returns the investment id.
  Future<String> approvedInvestment({int principal = 50000000, String? approverPhone}) async {
    await signInAs(MockSamitiRepository.accountantPhone);
    await repo.recordInvestment(request(principal: principal));
    final id = (await repo.societyFunds()).pendingInvestments.single.id;
    await signInAs(approverPhone ?? MockSamitiRepository.secretaryPhone);
    await repo.approveInvestment(id);
    await signInAs(MockSamitiRepository.accountantPhone);
    return id;
  }

  group('Request and approval', () {
    test('the accountant requests; savings are untouched until approval', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final before = (await repo.societyFunds()).savingsBalance;

      await repo.recordInvestment(request(principal: 20000000));

      final funds = await repo.societyFunds();
      expect(funds.savingsBalance, before);
      final inv = funds.pendingInvestments.single;
      expect(inv.status, InvestmentStatus.pending);
      expect(inv.missingApprovals, containsAll([UserRole.president, UserRole.secretary]));
    });

    test('a plain member cannot request an investment', () async {
      await signInAs(MockSamitiRepository.demoPhone);
      await expectLater(() => repo.recordInvestment(request()), code(ErrorCodes.permissionDenied));
    });

    for (final (who, phone, otherPhone) in [
      ('president', MockSamitiRepository.presidentPhone, MockSamitiRepository.secretaryPhone),
      ('secretary', MockSamitiRepository.secretaryPhone, MockSamitiRepository.presidentPhone),
    ]) {
      test('the $who requests; cannot approve it; the other one does', () async {
        await signInAs(phone);
        await repo.recordInvestment(request());
        final funds = await repo.societyFunds();
        final inv = funds.pendingInvestments.single;
        final me = (await repo.me());
        expect(inv.canBeApprovedBy(me.id, me.roles), isFalse);
        await expectLater(() => repo.approveInvestment(inv.id), code(ErrorCodes.permissionDenied));

        await signInAs(otherPhone);
        await repo.approveInvestment(inv.id);
        expect((await repo.societyFunds()).investments.firstWhere((i) => i.id == inv.id).status,
            InvestmentStatus.active);
      });
    }

    for (final (who, phone) in [
      ('secretary', MockSamitiRepository.secretaryPhone),
      ('president', MockSamitiRepository.presidentPhone),
    ]) {
      test('one approval from the $who activates it and takes the principal from savings', () async {
        await signInAs(MockSamitiRepository.accountantPhone);
        final before = (await repo.societyFunds()).savingsBalance;

        final id = await approvedInvestment(principal: 30000000, approverPhone: phone);

        final funds = await repo.societyFunds();
        expect(funds.pendingInvestments, isEmpty);
        expect(funds.investments.firstWhere((i) => i.id == id).status, InvestmentStatus.active);
        expect(funds.savingsBalance, before - 30000000);
      });
    }

    test('the accountant cannot approve, and an approved investment cannot be approved again', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.recordInvestment(request());
      final id = (await repo.societyFunds()).pendingInvestments.single.id;
      await expectLater(() => repo.approveInvestment(id), code(ErrorCodes.permissionDenied));

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveInvestment(id);
      await signInAs(MockSamitiRepository.secretaryPhone);
      await expectLater(() => repo.approveInvestment(id), code(ErrorCodes.validationError));
    });

    test('a rejected request never touches savings', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final before = (await repo.societyFunds()).savingsBalance;
      await repo.recordInvestment(request(principal: 40000000));
      final id = (await repo.societyFunds()).pendingInvestments.single.id;

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.rejectInvestment(id, 'Better rate elsewhere');

      final funds = await repo.societyFunds();
      expect(funds.savingsBalance, before);
      final inv = funds.investments.firstWhere((i) => i.id == id);
      expect(inv.status, InvestmentStatus.rejected);
      expect(inv.rejectReason, contains('Better rate'));
    });
  });

  group('Entries after approval', () {
    /// Records an entry as [byPhone] and returns its id (still pending).
    Future<String> record(String byPhone, String invId, InvestmentAdjustmentType type, int amount) async {
      await signInAs(byPhone);
      await repo.recordInvestmentAdjustment(entry(invId, type, amount));
      return (await repo.societyFunds()).pendingAdjustments.first.id;
    }

    test('accountant, president and secretary can all record entries', () async {
      final id = await approvedInvestment();
      for (final phone in [
        MockSamitiRepository.accountantPhone,
        MockSamitiRepository.presidentPhone,
        MockSamitiRepository.secretaryPhone,
      ]) {
        await record(phone, id, InvestmentAdjustmentType.profitBenefit, 100);
      }
      expect((await repo.societyFunds()).pendingAdjustments, hasLength(3));

      await signInAs(MockSamitiRepository.demoPhone);
      await expectLater(
        () => repo.recordInvestmentAdjustment(entry(id, InvestmentAdjustmentType.profitBenefit, 100)),
        code(ErrorCodes.permissionDenied),
      );
    });

    test('an entry counts only after someone else approves it', () async {
      final id = await approvedInvestment();
      final base = (await repo.societyFunds()).savingsBalance;

      final adj = await record(MockSamitiRepository.accountantPhone, id, InvestmentAdjustmentType.profitBenefit, 1500000);
      expect((await repo.societyFunds()).savingsBalance, base, reason: 'pending entry does not count');
      await expectLater(() => repo.approveInvestmentAdjustment(adj), code(ErrorCodes.permissionDenied),
          reason: 'the accountant is not an approver');

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveInvestmentAdjustment(adj);
      final funds = await repo.societyFunds();
      expect(funds.savingsBalance, base + 1500000);
      expect(funds.pendingAdjustments, isEmpty);
    });

    test('the person who records an entry cannot approve it', () async {
      final id = await approvedInvestment();
      final adj = await record(MockSamitiRepository.presidentPhone, id, InvestmentAdjustmentType.profitBenefit, 100);
      await expectLater(() => repo.approveInvestmentAdjustment(adj), code(ErrorCodes.permissionDenied));

      await signInAs(MockSamitiRepository.secretaryPhone);
      await repo.approveInvestmentAdjustment(adj);
      expect((await repo.societyFunds()).pendingAdjustments, isEmpty);
    });

    test('many entries over time', () async {
      final id = await approvedInvestment();
      final base = (await repo.societyFunds()).savingsBalance;
      for (final (type, amount) in [
        (InvestmentAdjustmentType.profitBenefit, 1500000),
        (InvestmentAdjustmentType.profitBenefit, 1500000),
        (InvestmentAdjustmentType.partialWithdrawal, 10000000),
      ]) {
        final adj = await record(MockSamitiRepository.accountantPhone, id, type, amount);
        await signInAs(MockSamitiRepository.secretaryPhone);
        await repo.approveInvestmentAdjustment(adj);
      }
      final funds = await repo.societyFunds();
      expect(funds.savingsBalance, base + 3000000 + 10000000);
      final inv = funds.investments.firstWhere((i) => i.id == id);
      expect(inv.status, InvestmentStatus.active);
      expect(inv.currentValue(funds.investmentAdjustments), 50000000 - 10000000);
      expect(inv.totalProfit(funds.investmentAdjustments), 3000000);
    });

    test('an approved final settlement closes the investment', () async {
      final id = await approvedInvestment();
      final base = (await repo.societyFunds()).savingsBalance;

      final adj = await record(MockSamitiRepository.accountantPhone, id, InvestmentAdjustmentType.maturitySettlement, 73750000);
      expect((await repo.societyFunds()).investments.firstWhere((i) => i.id == id).status, InvestmentStatus.active,
          reason: 'still open until approved');

      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveInvestmentAdjustment(adj);
      final funds = await repo.societyFunds();
      expect(funds.investments.firstWhere((i) => i.id == id).status, InvestmentStatus.matured);
      expect(funds.savingsBalance, base + 73750000);

      await signInAs(MockSamitiRepository.accountantPhone);
      await expectLater(
        () => repo.recordInvestmentAdjustment(entry(id, InvestmentAdjustmentType.profitBenefit, 100)),
        code(ErrorCodes.validationError),
        reason: 'a closed investment takes no more entries',
      );
    });

    test('a rejected entry changes nothing', () async {
      final id = await approvedInvestment();
      final base = (await repo.societyFunds()).savingsBalance;
      final adj = await record(MockSamitiRepository.accountantPhone, id, InvestmentAdjustmentType.feeCharge, 50000);
      await signInAs(MockSamitiRepository.secretaryPhone);
      await repo.rejectInvestmentAdjustment(adj, 'Bank waived this fee');
      final funds = await repo.societyFunds();
      expect(funds.savingsBalance, base);
      expect((await repo.investmentAdjustments(id)).single.status, InvestmentAdjustmentStatus.rejected);
    });

    test('no entries before approval', () async {
      await signInAs(MockSamitiRepository.accountantPhone);
      await repo.recordInvestment(request());
      final id = (await repo.societyFunds()).pendingInvestments.single.id;
      await expectLater(
        () => repo.recordInvestmentAdjustment(entry(id, InvestmentAdjustmentType.profitBenefit, 100)),
        code(ErrorCodes.validationError),
      );
    });
  });
group('Livestock: two cows', () {
    // Bought for ৳1,20,000; feed and vet ৳15,000 from savings; then sold.
    Future<int?> cows({required int salePrice}) async {
      await signInAs(MockSamitiRepository.accountantPhone);
      final before = (await repo.societyFunds()).savingsBalance;
      await repo.recordInvestment(InvestmentRequest(
        name: 'দুটি গরু', type: InvestmentType.livestock, provider: 'হাট', accountNumber: '',
        principalAmount: 12000000, startDate: now, maturityDate: now.add(const Duration(days: 300)),
      ));
      final id = (await repo.societyFunds()).pendingInvestments.single.id;
      await signInAs(MockSamitiRepository.presidentPhone);
      await repo.approveInvestment(id);

      Future<void> enter(InvestmentAdjustmentType type, int amount) async {
        await signInAs(MockSamitiRepository.accountantPhone);
        await repo.recordInvestmentAdjustment(entry(id, type, amount));
        final adj = (await repo.societyFunds()).pendingAdjustments.single.id;
        await signInAs(MockSamitiRepository.secretaryPhone);
        await repo.approveInvestmentAdjustment(adj);
      }

      await enter(InvestmentAdjustmentType.extraCost, 1000000); // feed
      await enter(InvestmentAdjustmentType.extraCost, 500000); // vet
      var funds = await repo.societyFunds();
      expect(funds.savingsBalance, before - 12000000 - 1500000, reason: 'costs come out of savings');
      final inv0 = funds.investments.firstWhere((i) => i.id == id);
      expect(inv0.totalInvested(funds.investmentAdjustments), 13500000);
      expect(inv0.result(funds.investmentAdjustments), isNull, reason: 'no result while the cows are kept');

      await enter(InvestmentAdjustmentType.maturitySettlement, salePrice);
      funds = await repo.societyFunds();
      expect(funds.savingsBalance, before - 13500000 + salePrice);
      final inv = funds.investments.firstWhere((i) => i.id == id);
      expect(inv.status, InvestmentStatus.matured);
      return inv.result(funds.investmentAdjustments);
    }

    test('sold for more: profit', () async {
      expect(await cows(salePrice: 16000000), 2500000); // ৳1,60,000 − ৳1,35,000
    });

    test('sold for less: loss', () async {
      expect(await cows(salePrice: 11000000), -2500000); // ৳1,10,000 − ৳1,35,000
    });
  });
}

