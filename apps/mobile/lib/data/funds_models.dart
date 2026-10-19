part of 'models.dart';

// ---------------------------------------------------------------------------
// Society funds: savings account, DPS, and transactions that need approval
// ---------------------------------------------------------------------------

/// Month arithmetic on "YYYY-MM" strings.
String addMonthsTo(String ym, int delta) {
  final p = ym.split('-');
  final d = DateTime.utc(int.parse(p[0]), int.parse(p[1]) + delta);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

enum SocietyTxType {
  /// Member collections deposited into the society savings account (+ savings).
  savingsDeposit('SAVINGS_DEPOSIT'),

  /// Monthly transfer from the savings account to the DPS (− savings, + DPS).
  dpsInstallment('DPS_INSTALLMENT'),

  /// Profit credited by the bank to the DPS (+ DPS profit).
  dpsProfit('DPS_PROFIT'),

  /// Bank charges / excise duty taken from the savings account (− savings).
  bankCharge('BANK_CHARGE');

  const SocietyTxType(this.wire);
  final String wire;
  static SocietyTxType from(Object? w) => _enumFromWire(values, w, savingsDeposit);

  /// Effect on the savings account balance (+1, −1 or 0).
  int get savingsSign => switch (this) {
        savingsDeposit => 1,
        dpsInstallment || bankCharge => -1,
        dpsProfit => 0,
      };
}

enum SocietyTxStatus {
  pending('PENDING_APPROVAL'),
  approved('APPROVED'),
  rejected('REJECTED');

  const SocietyTxStatus(this.wire);
  final String wire;
  static SocietyTxStatus from(Object? w) => _enumFromWire(values, w, pending);
}

class TxApproval {
  final UserRole role;
  final String byId;
  final String byName;
  final DateTime at;
  const TxApproval({required this.role, required this.byId, required this.byName, required this.at});

  factory TxApproval.fromJson(UserRole role, Map<String, dynamic> j) => TxApproval(
        role: role,
        byId: j['byId'] as String? ?? '',
        byName: j['byName'] as String? ?? '-',
        at: _date(j['at']),
      );

  Map<String, dynamic> toJson() => {'byId': byId, 'byName': byName, 'at': at.toUtc().toIso8601String()};
}

class SocietyTransaction {
  final String id;
  final SocietyTxType type;
  final String month; // YYYY-MM the money belongs to
  final int amount;
  final DateTime date; // date of the bank deposit/transfer
  final String? reference; // bank slip / transaction number
  final String? note;
  final String? proofUrl;
  final SocietyTxStatus status;
  final String createdById;
  final String createdByName;
  final DateTime createdAt;
  final List<UserRole> requiredApprovals;
  final Map<UserRole, TxApproval> approvals;
  final String? rejectReason;
  final String? rejectedByName;

  const SocietyTransaction({
    required this.id,
    required this.type,
    required this.month,
    required this.amount,
    required this.date,
    this.reference,
    this.note,
    this.proofUrl,
    required this.status,
    required this.createdById,
    required this.createdByName,
    required this.createdAt,
    required this.requiredApprovals,
    required this.approvals,
    this.rejectReason,
    this.rejectedByName,
  });

  List<UserRole> get missingApprovals => requiredApprovals.where((r) => !approvals.containsKey(r)).toList();

  factory SocietyTransaction.fromJson(Map<String, dynamic> j) {
    final raw = (j['approvals'] as Map? ?? const {}).cast<String, dynamic>();
    return SocietyTransaction(
      id: j['id'] as String,
      type: SocietyTxType.from(j['type']),
      month: j['month'] as String,
      amount: _money(j['amount']),
      date: _date(j['date']),
      reference: j['reference'] as String?,
      note: j['note'] as String?,
      proofUrl: j['proofUrl'] as String?,
      status: SocietyTxStatus.from(j['status']),
      createdById: j['createdById'] as String? ?? '',
      createdByName: j['createdByName'] as String? ?? '-',
      createdAt: _date(j['createdAt']),
      requiredApprovals: (j['requiredApprovals'] as List? ?? const []).map(UserRole.from).toList(),
      approvals: {
        for (final e in raw.entries)
          UserRole.from(e.key): TxApproval.fromJson(UserRole.from(e.key), (e.value as Map).cast<String, dynamic>()),
      },
      rejectReason: j['rejectReason'] as String?,
      rejectedByName: j['rejectedByName'] as String?,
    );
  }
}

class SocietyTransactionRequest {
  final SocietyTxType type;
  final String month;
  final int amount;
  final DateTime date;
  final String? reference;
  final String? note;
  final String? proofFilePath;

  const SocietyTransactionRequest({
    required this.type,
    required this.month,
    required this.amount,
    required this.date,
    this.reference,
    this.note,
    this.proofFilePath,
  });
}

/// The society's bank savings account (where monthly collections go).
class SavingsAccountConfig {
  final String bankName;
  final String? branch;
  final String accountName;
  final String accountNumber;

  /// Balance before the first transaction recorded in the app.
  final int openingBalance;

  const SavingsAccountConfig({
    required this.bankName,
    this.branch,
    required this.accountName,
    required this.accountNumber,
    this.openingBalance = 0,
  });

  factory SavingsAccountConfig.fromJson(Map<String, dynamic> j) => SavingsAccountConfig(
        bankName: j['bankName'] as String? ?? '',
        branch: j['branch'] as String?,
        accountName: j['accountName'] as String? ?? '',
        accountNumber: j['accountNumber'] as String? ?? '',
        openingBalance: _money(j['openingBalance']),
      );

  Map<String, dynamic> toJson() => {
        'bankName': bankName,
        'branch': branch,
        'accountName': accountName,
        'accountNumber': accountNumber,
        'openingBalance': openingBalance,
      };
}

/// The society DPS: a fixed amount moved from savings every month.
class DpsConfig {
  final String name;
  final String bankName;
  final String accountNumber;
  final int monthlyInstallment;
  final String startMonth; // YYYY-MM of the first installment
  final int durationMonths;
  final int profitRateBps; // yearly, 850 = 8.5%

  const DpsConfig({
    required this.name,
    required this.bankName,
    required this.accountNumber,
    required this.monthlyInstallment,
    required this.startMonth,
    required this.durationMonths,
    required this.profitRateBps,
  });

  String get lastMonth => addMonthsTo(startMonth, durationMonths - 1);
  String get maturityMonth => addMonthsTo(startMonth, durationMonths);
  List<String> get months => [for (var i = 0; i < durationMonths; i++) addMonthsTo(startMonth, i)];
  int get totalPrincipal => monthlyInstallment * durationMonths;

  /// Estimated profit at maturity: simple interest on each installment for
  /// the months it stays in the DPS — P × r/12 × n(n+1)/2. Banks may compute
  /// differently, so the app labels it as an estimate.
  int get estimatedProfit =>
      (monthlyInstallment * profitRateBps * durationMonths * (durationMonths + 1)) ~/ (2 * 12 * 10000);

  int get estimatedMaturityAmount => totalPrincipal + estimatedProfit;

  factory DpsConfig.fromJson(Map<String, dynamic> j) => DpsConfig(
        name: j['name'] as String? ?? 'DPS',
        bankName: j['bankName'] as String? ?? '',
        accountNumber: j['accountNumber'] as String? ?? '',
        monthlyInstallment: _money(j['monthlyInstallment']),
        startMonth: j['startMonth'] as String? ?? '',
        durationMonths: (j['durationMonths'] as num?)?.toInt() ?? 0,
        profitRateBps: (j['profitRateBps'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'bankName': bankName,
        'accountNumber': accountNumber,
        'monthlyInstallment': monthlyInstallment,
        'startMonth': startMonth,
        'durationMonths': durationMonths,
        'profitRateBps': profitRateBps,
      };
}

/// Everything the admin "Savings & DPS" screen shows. Balances are derived
/// from approved transactions only.
class SocietyFunds {
  final SavingsAccountConfig? savings;
  final DpsConfig? dps;
  final List<UserRole> requiredApprovals;
  final List<SocietyTransaction> transactions; // newest first

  const SocietyFunds({
    this.savings,
    this.dps,
    required this.requiredApprovals,
    required this.transactions,
  });

  Iterable<SocietyTransaction> get _approved => transactions.where((t) => t.status == SocietyTxStatus.approved);

  int get savingsBalance =>
      (savings?.openingBalance ?? 0) + _approved.fold(0, (s, t) => s + t.type.savingsSign * t.amount);

  int get dpsPrincipal =>
      _approved.where((t) => t.type == SocietyTxType.dpsInstallment).fold(0, (s, t) => s + t.amount);

  int get dpsProfit => _approved.where((t) => t.type == SocietyTxType.dpsProfit).fold(0, (s, t) => s + t.amount);

  Set<String> get dpsPaidMonths =>
      _approved.where((t) => t.type == SocietyTxType.dpsInstallment).map((t) => t.month).toSet();

  Set<String> get dpsPendingMonths => transactions
      .where((t) => t.type == SocietyTxType.dpsInstallment && t.status == SocietyTxStatus.pending)
      .map((t) => t.month)
      .toSet();

  List<SocietyTransaction> get pending => transactions.where((t) => t.status == SocietyTxStatus.pending).toList();
}

/// One verified member payment counted in a month's collection.
class CollectedPayment {
  final String memberName;
  final String memberNumber;
  final String reference;
  final PaymentMethod method;

  /// What the member paid minus the cash-out/payment charge: contribution
  /// plus any late fee.
  final int amount;
  final int lateFee;
  final DateTime verifiedAt;

  const CollectedPayment({
    required this.memberName,
    required this.memberNumber,
    required this.reference,
    required this.method,
    required this.amount,
    required this.lateFee,
    required this.verifiedAt,
  });
}

/// Money collected from members in a month (payments verified that month,
/// Asia/Dhaka) and how much of it has gone to the savings account. The
/// accountant's savings deposit must be exactly [remaining].
class MonthCollection {
  final String month;
  final List<CollectedPayment> payments;

  /// Savings deposits already recorded for this month (pending or approved).
  final int deposited;

  const MonthCollection({required this.month, required this.payments, required this.deposited});

  int get collected => payments.fold(0, (t, p) => t + p.amount);
  int get lateFees => payments.fold(0, (t, p) => t + p.lateFee);
  int get remaining => collected - deposited;
}
