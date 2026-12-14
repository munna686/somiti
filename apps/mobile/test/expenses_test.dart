import 'package:flutter_test/flutter_test.dart';
import 'package:somiti_mobile/core/errors.dart';
import 'package:somiti_mobile/data/mock_repository.dart';
import 'package:somiti_mobile/data/models.dart';

/// Society expenses: the accountant, president or secretary records one; the
/// president or the secretary approves it (never the person who recorded it),
/// and only then does it come out of the savings balance.
void main() {
  late MockSamitiRepository repo;
  final now = DateTime.utc(2026, 12, 14, 6);

  setUp(() {
    repo = MockSamitiRepository(clock: () => now, latency: Duration.zero);
  });

  Future<void> signInAs(String phone) async {
    await repo.logout();
    await repo.login(phone, MockSamitiRepository.demoPassword);
  }

  Matcher code(String c) => throwsA(isA<AppException>().having((e) => e.code, 'code', c));

  SocietyExpenseRequest expense(ExpenseHead head, int amount) =>
      SocietyExpenseRequest(head: head, amount: amount, month: '2026-12', date: now, description: 'test');

  test('accountant records, secretary approves, savings goes down', () async {
    await signInAs(MockSamitiRepository.accountantPhone);
    final before = (await repo.societyFunds()).savingsBalance;
    await repo.recordExpense(expense(ExpenseHead.entertainment, 150000));

    var f = await repo.societyFunds();
    expect(f.pendingExpenses, hasLength(1));
    expect(f.savingsBalance, before, reason: 'pending expenses do not count');

    // The accountant cannot approve.
    await expectLater(repo.approveExpense(f.pendingExpenses.single.id), code(ErrorCodes.permissionDenied));

    await signInAs(MockSamitiRepository.secretaryPhone);
    await repo.approveExpense(f.pendingExpenses.single.id);
    f = await repo.societyFunds();
    expect(f.pendingExpenses, isEmpty);
    expect(f.savingsBalance, before - 150000);
    expect(f.savingsBreakdown.expenses, 150000);
  });

  test('president records; cannot approve own; secretary can', () async {
    await signInAs(MockSamitiRepository.presidentPhone);
    await repo.recordExpense(expense(ExpenseHead.donation, 500000));
    final id = (await repo.societyFunds()).pendingExpenses.single.id;
    await expectLater(repo.approveExpense(id), code(ErrorCodes.permissionDenied));

    await signInAs(MockSamitiRepository.secretaryPhone);
    await repo.approveExpense(id);
    expect((await repo.societyFunds()).approvedExpenses.single.head, ExpenseHead.donation);
  });

  test('a plain member cannot record an expense', () async {
    await signInAs(MockSamitiRepository.demoPhone);
    await expectLater(repo.recordExpense(expense(ExpenseHead.newBook, 10000)), code(ErrorCodes.permissionDenied));
  });

  test('rejected expense does not touch savings', () async {
    await signInAs(MockSamitiRepository.accountantPhone);
    final before = (await repo.societyFunds()).savingsBalance;
    await repo.recordExpense(expense(ExpenseHead.annualCharge, 200000));
    final id = (await repo.societyFunds()).pendingExpenses.single.id;

    await signInAs(MockSamitiRepository.presidentPhone);
    await repo.rejectExpense(id, 'duplicate');
    final f = await repo.societyFunds();
    expect(f.expenses.single.status, SocietyTxStatus.rejected);
    expect(f.savingsBalance, before);
    // Cannot approve after rejection.
    await signInAs(MockSamitiRepository.secretaryPhone);
    await expectLater(repo.approveExpense(id), code(ErrorCodes.validationError));
  });

  test('savings breakdown adds up to the balance', () async {
    await signInAs(MockSamitiRepository.accountantPhone);
    final b = (await repo.societyFunds()).savingsBreakdown;
    expect(
      b.balance,
      b.opening + b.deposits - b.dpsInstallments - b.bankCharges - b.investedOut + b.investmentReturns -
          b.investmentExtraCosts - b.expenses,
    );
  });
}
