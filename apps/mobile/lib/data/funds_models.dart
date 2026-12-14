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

  /// One approval from any listed role is enough (older entries that were
  /// approved before this rule already hold theirs).
  List<UserRole> get missingApprovals => approvals.isEmpty ? requiredApprovals : const [];

  /// Any listed approver except the person who recorded it.
  bool canBeApprovedBy(String memberId, Iterable<UserRole> roles) =>
      status == SocietyTxStatus.pending && memberId != createdById && missingApprovals.any(roles.contains);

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
  final List<Investment> investments;
  final List<InvestmentAdjustment> investmentAdjustments;
  final List<SocietyExpense> expenses; // newest first

  const SocietyFunds({
    this.savings,
    this.dps,
    required this.requiredApprovals,
    required this.transactions,
    this.investments = const [],
    this.investmentAdjustments = const [],
    this.expenses = const [],
  });

  List<SocietyExpense> get pendingExpenses => expenses.where((e) => e.status == SocietyTxStatus.pending).toList();
  Iterable<SocietyExpense> get approvedExpenses => expenses.where((e) => e.isApproved);

  int _txSum(SocietyTxType type) => _approved.where((t) => t.type == type).fold(0, (s, t) => s + t.amount);
  int _adjSum(bool Function(InvestmentAdjustmentType) test) =>
      _approvedAdjustments.where((a) => test(a.type)).fold(0, (s, a) => s + a.amount);

  /// Every line of the savings balance, as the report shows it.
  SavingsBreakdown get savingsBreakdown => SavingsBreakdown(
        opening: savings?.openingBalance ?? 0,
        deposits: _txSum(SocietyTxType.savingsDeposit),
        dpsInstallments: _txSum(SocietyTxType.dpsInstallment),
        bankCharges: _txSum(SocietyTxType.bankCharge),
        investedOut: _approvedInvestments.fold<int>(0, (s, i) => s + i.principalAmount),
        investmentReturns: _adjSum((t) => t.savingsSign > 0),
        investmentExtraCosts: _adjSum((t) => t.savingsSign < 0),
        expenses: approvedExpenses.fold(0, (s, e) => s + e.amount),
      );

  Iterable<SocietyTransaction> get _approved => transactions.where((t) => t.status == SocietyTxStatus.approved);

  Iterable<Investment> get _approvedInvestments =>
      investments.where((i) => i.isApproved || i.status == InvestmentStatus.matured || i.status == InvestmentStatus.liquidated);

  Iterable<InvestmentAdjustment> get _approvedAdjustments =>
      investmentAdjustments.where((a) => a.isApproved);

  int get savingsBalance => savingsBreakdown.balance;

  int get dpsPrincipal =>
      _approved.where((t) => t.type == SocietyTxType.dpsInstallment).fold(0, (s, t) => s + t.amount);

  int get dpsProfit => _approved.where((t) => t.type == SocietyTxType.dpsProfit).fold(0, (s, t) => s + t.amount);

  int get totalInvestmentsPrincipal =>
      _approvedInvestments.where((i) => i.status == InvestmentStatus.active).fold(0, (s, i) => s + i.principalAmount);

  int get totalInvestmentProfits => _approvedAdjustments
      .where((a) => a.type == InvestmentAdjustmentType.profitBenefit || a.type == InvestmentAdjustmentType.profitReinvested)
      .fold(0, (s, a) => s + a.amount);

  Set<String> get dpsPaidMonths =>
      _approved.where((t) => t.type == SocietyTxType.dpsInstallment).map((t) => t.month).toSet();

  Set<String> get dpsPendingMonths => transactions
      .where((t) => t.type == SocietyTxType.dpsInstallment && t.status == SocietyTxStatus.pending)
      .map((t) => t.month)
      .toSet();

  List<SocietyTransaction> get pending => transactions.where((t) => t.status == SocietyTxStatus.pending).toList();

  List<Investment> get pendingInvestments =>
      investments.where((i) => i.isPendingApproval).toList();

  List<InvestmentAdjustment> get pendingAdjustments =>
      investmentAdjustments.where((a) => a.status == InvestmentAdjustmentStatus.pending).toList();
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

// ---------------------------------------------------------------------------
// Investments from total savings, with multiple adjustments per investment
// ---------------------------------------------------------------------------

enum InvestmentType {
  fixedDeposit('FIXED_DEPOSIT'),
  savingsScheme('SAVINGS_SCHEME'),
  mutualFund('MUTUAL_FUND'),

  /// Livestock bought with society money (e.g. cows), sold later at a
  /// profit or a loss.
  livestock('LIVESTOCK'),
  other('OTHER');

  const InvestmentType(this.wire);
  final String wire;
  static InvestmentType from(Object? w) => _enumFromWire(values, w, other);
}

enum InvestmentStatus {
  pending('PENDING_APPROVAL'),
  active('ACTIVE'),
  matured('MATURED'),
  closed('CLOSED'),
  rejected('REJECTED'),
  liquidated('LIQUIDATED');

  const InvestmentStatus(this.wire);
  final String wire;
  static InvestmentStatus from(Object? w) => _enumFromWire(values, w, pending);
}

enum InvestmentAdjustmentType {
  /// Profit / benefit credited to society bank savings (+ savings).
  profitBenefit('PROFIT_BENEFIT'),

  /// Partial withdrawal taken out of the investment (− investment value, + savings).
  partialWithdrawal('PARTIAL_WITHDRAWAL'),

  /// Fee or charge deducted by the bank (− investment value).
  feeCharge('FEE_CHARGE'),

  /// Profit reinvested/compounded into the investment (+ investment value).
  profitReinvested('PROFIT_REINVESTED'),

  /// Final settlement upon maturity or sale (+ savings, − investment value).
  maturitySettlement('MATURITY_SETTLEMENT'),

  /// More society money put in after the start, e.g. feed and vet costs for
  /// livestock (− savings, + money invested).
  extraCost('EXTRA_COST'),

  /// Any other manual adjustment.
  otherAdjustment('OTHER_ADJUSTMENT');

  const InvestmentAdjustmentType(this.wire);
  final String wire;
  static InvestmentAdjustmentType from(Object? w) => _enumFromWire(values, w, otherAdjustment);

  /// Effect on liquid society bank savings (+1, −1 or 0).
  int get savingsSign => switch (this) {
        profitBenefit || partialWithdrawal || maturitySettlement => 1,
        extraCost => -1,
        feeCharge || profitReinvested || otherAdjustment => 0,
      };

  /// Effect on the investment's remaining asset value (+1, −1 or 0).
  int get valueSign => switch (this) {
        profitReinvested || extraCost => 1,
        partialWithdrawal || feeCharge || maturitySettlement => -1,
        profitBenefit || otherAdjustment => 0,
      };
}

enum InvestmentAdjustmentStatus {
  pending('PENDING_APPROVAL'),
  approved('APPROVED'),
  rejected('REJECTED');

  const InvestmentAdjustmentStatus(this.wire);
  final String wire;
  static InvestmentAdjustmentStatus from(Object? w) => _enumFromWire(values, w, pending);
}

class Investment {
  final String id;
  final String name;
  final InvestmentType type;
  final String provider;
  final String accountNumber;
  final int principalAmount; // paisa, moved from society savings
  final DateTime startDate;
  final DateTime maturityDate;
  final int? expectedRateBps; // yearly, 850 = 8.50%
  final int? expectedMaturityAmount;
  final String? reference;
  final String? note;
  final String? proofUrl;
  final InvestmentStatus status;
  final String createdById;
  final String createdByName;
  final DateTime createdAt;
  final List<UserRole> requiredApprovals;
  final Map<UserRole, TxApproval> approvals;
  final String? rejectReason;
  final String? rejectedByName;

  const Investment({
    required this.id,
    required this.name,
    required this.type,
    required this.provider,
    required this.accountNumber,
    required this.principalAmount,
    required this.startDate,
    required this.maturityDate,
    this.expectedRateBps,
    this.expectedMaturityAmount,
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

  /// One approval from any of [requiredApprovals] is enough: until then
  /// every one of them may approve, after that nobody.
  List<UserRole> get missingApprovals => approvals.isEmpty ? requiredApprovals : const [];

  /// One approval from the president or the secretary, never the requester.
  bool canBeApprovedBy(String memberId, Iterable<UserRole> roles) =>
      status == InvestmentStatus.pending && memberId != createdById && missingApprovals.any(roles.contains);

  bool get isPendingApproval => status == InvestmentStatus.pending;
  bool get isApproved => status == InvestmentStatus.active;

  /// Current asset valuation after applying approved adjustments.
  int currentValue(Iterable<InvestmentAdjustment> adjustments) {
    final relevant = adjustments.where((a) => a.investmentId == id && a.isApproved);
    final netAdj = relevant.fold(0, (sum, a) => sum + (a.type.valueSign * a.amount));
    final val = principalAmount + netAdj;
    return val < 0 ? 0 : val;
  }

  Iterable<InvestmentAdjustment> _approvedOf(Iterable<InvestmentAdjustment> all) =>
      all.where((a) => a.investmentId == id && a.isApproved);

  /// Society money put in: the principal plus approved extra costs.
  int totalInvested(Iterable<InvestmentAdjustment> adjustments) =>
      principalAmount +
      _approvedOf(adjustments)
          .where((a) => a.type == InvestmentAdjustmentType.extraCost)
          .fold(0, (sum, a) => sum + a.amount);

  /// Money that came back to society savings so far.
  int totalReturned(Iterable<InvestmentAdjustment> adjustments) =>
      _approvedOf(adjustments).where((a) => a.type.savingsSign > 0).fold(0, (sum, a) => sum + a.amount);

  /// Final profit (positive) or loss (negative) once the investment is closed:
  /// everything returned minus everything put in. Null while it still runs.
  int? result(Iterable<InvestmentAdjustment> adjustments) => status == InvestmentStatus.matured ||
          status == InvestmentStatus.closed ||
          status == InvestmentStatus.liquidated
      ? totalReturned(adjustments) - totalInvested(adjustments)
      : null;

  /// Total profit earned from this investment across approved adjustments.
  int totalProfit(Iterable<InvestmentAdjustment> adjustments) {
    return adjustments
        .where((a) =>
            a.investmentId == id &&
            a.isApproved &&
            (a.type == InvestmentAdjustmentType.profitBenefit || a.type == InvestmentAdjustmentType.profitReinvested))
        .fold(0, (sum, a) => sum + a.amount);
  }

  factory Investment.fromJson(Map<String, dynamic> j) {
    final raw = (j['approvals'] as Map? ?? const {}).cast<String, dynamic>();
    return Investment(
      id: j['id'] as String,
      name: j['name'] as String,
      type: InvestmentType.from(j['type']),
      provider: j['provider'] as String? ?? '',
      accountNumber: j['accountNumber'] as String? ?? '',
      principalAmount: _money(j['principalAmount']),
      startDate: _date(j['startDate']),
      maturityDate: _date(j['maturityDate']),
      expectedRateBps: j['expectedRateBps'] as int?,
      expectedMaturityAmount: j['expectedMaturityAmount'] == null
          ? null
          : _money(j['expectedMaturityAmount']),
      reference: j['reference'] as String?,
      note: j['note'] as String?,
      proofUrl: j['proofUrl'] as String?,
      status: InvestmentStatus.from(j['status']),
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.wire,
        'provider': provider,
        'accountNumber': accountNumber,
        'principalAmount': principalAmount,
        'startDate': startDate.toUtc().toIso8601String(),
        'maturityDate': maturityDate.toUtc().toIso8601String(),
        if (expectedRateBps != null) 'expectedRateBps': expectedRateBps,
        if (expectedMaturityAmount != null) 'expectedMaturityAmount': expectedMaturityAmount,
        if (reference != null) 'reference': reference,
        if (note != null) 'note': note,
        if (proofUrl != null) 'proofUrl': proofUrl,
        'status': status.wire,
        'createdById': createdById,
        'createdByName': createdByName,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'requiredApprovals': requiredApprovals.map((r) => r.wire).toList(),
        'approvals': {
          for (final e in approvals.entries) e.key.wire: e.value.toJson(),
        },
        if (rejectReason != null) 'rejectReason': rejectReason,
        if (rejectedByName != null) 'rejectedByName': rejectedByName,
      };
}

/// One adjustment (profit, withdrawal, fee, other) against an investment.
class InvestmentAdjustment {
  final String id;
  final String investmentId;
  final InvestmentAdjustmentType type;
  final int amount; // paisa, magnitude; direction given by [type.valueSign]
  final String month; // YYYY-MM the money belongs to
  final DateTime date;
  final String? reference;
  final String? note;
  final String? proofUrl;
  final InvestmentAdjustmentStatus status;
  final String createdById;
  final String createdByName;
  final DateTime createdAt;
  final List<UserRole> requiredApprovals;
  final Map<UserRole, TxApproval> approvals;
  final String? rejectReason;
  final String? rejectedByName;

  const InvestmentAdjustment({
    required this.id,
    required this.investmentId,
    required this.type,
    required this.amount,
    required this.month,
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

  /// One approval from any of [requiredApprovals] is enough.
  List<UserRole> get missingApprovals => approvals.isEmpty ? requiredApprovals : const [];

  /// Whether [memberId] holding [roles] may approve: an approver role, and
  /// not the person who recorded it.
  bool canBeApprovedBy(String memberId, Iterable<UserRole> roles) =>
      status == InvestmentAdjustmentStatus.pending && memberId != createdById && missingApprovals.any(roles.contains);

  bool get isApproved => status == InvestmentAdjustmentStatus.approved;

  int get signedAmount => type.valueSign * amount;

  factory InvestmentAdjustment.fromJson(Map<String, dynamic> j) {
    final raw = (j['approvals'] as Map? ?? const {}).cast<String, dynamic>();
    return InvestmentAdjustment(
      id: j['id'] as String,
      investmentId: j['investmentId'] as String,
      type: InvestmentAdjustmentType.from(j['type']),
      amount: _money(j['amount']),
      month: j['month'] as String,
      date: _date(j['date']),
      reference: j['reference'] as String?,
      note: j['note'] as String?,
      proofUrl: j['proofUrl'] as String?,
      status: InvestmentAdjustmentStatus.from(j['status']),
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'investmentId': investmentId,
        'type': type.wire,
        'amount': amount,
        'month': month,
        'date': date.toUtc().toIso8601String(),
        if (reference != null) 'reference': reference,
        if (note != null) 'note': note,
        if (proofUrl != null) 'proofUrl': proofUrl,
        'status': status.wire,
        'createdById': createdById,
        'createdByName': createdByName,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'requiredApprovals': requiredApprovals.map((r) => r.wire).toList(),
        'approvals': {
          for (final e in approvals.entries) e.key.wire: e.value.toJson(),
        },
        if (rejectReason != null) 'rejectReason': rejectReason,
        if (rejectedByName != null) 'rejectedByName': rejectedByName,
      };
}

/// Request to record a new investment (accountant → awaiting approval).
class InvestmentRequest {
  final String name;
  final InvestmentType type;
  final String provider;
  final String accountNumber;
  final int principalAmount;
  final DateTime startDate;
  final DateTime maturityDate;
  final int? expectedRateBps;
  final int? expectedMaturityAmount;
  final String? reference;
  final String? note;
  final String? proofFilePath;

  const InvestmentRequest({
    required this.name,
    required this.type,
    required this.provider,
    required this.accountNumber,
    required this.principalAmount,
    required this.startDate,
    required this.maturityDate,
    this.expectedRateBps,
    this.expectedMaturityAmount,
    this.reference,
    this.note,
    this.proofFilePath,
  });
}

/// Request to record a new adjustment against an investment.
class InvestmentAdjustmentRequest {
  final String investmentId;
  final InvestmentAdjustmentType type;
  final int amount;
  final String month;
  final DateTime date;
  final String? reference;
  final String? note;
  final String? proofFilePath;

  const InvestmentAdjustmentRequest({
    required this.investmentId,
    required this.type,
    required this.amount,
    required this.month,
    required this.date,
    this.reference,
    this.note,
    this.proofFilePath,
  });
}

// ---------------------------------------------------------------------------
// Society expenses: money spent from society savings on running the society.
// Recorded by the accountant, president or secretary; each needs one approval
// (president or secretary) from someone other than the person who recorded it.
// ---------------------------------------------------------------------------

enum ExpenseHead {
  entertainment('ENTERTAINMENT'), // আপ্যায়ন
  refreshment('REFRESHMENT'), // নাশতা
  donation('DONATION'), // দান / অনুদান
  newBook('NEW_BOOK'), // নতুন খাতা / রেজিস্টার
  stationery('STATIONERY'), // কলম, কাগজ, ফাইল
  printing('PRINTING'), // ছাপা, ফটোকপি
  annualCharge('ANNUAL_CHARGE'), // বার্ষিক চার্জ / নবায়ন ফি
  registrationFee('REGISTRATION_FEE'), // নিবন্ধন / সরকারি ফি
  auditFee('AUDIT_FEE'),
  meeting('MEETING'), // সভা / অনুষ্ঠান
  transport('TRANSPORT'), // যাতায়াত
  communication('COMMUNICATION'), // মোবাইল, ইন্টারনেট, এসএমএস
  gift('GIFT'), // উপহার / সম্মাননা
  honorarium('HONORARIUM'), // সম্মানী
  memberWelfare('MEMBER_WELFARE'), // সদস্য কল্যাণ / সাহায্য
  repair('REPAIR'), // মেরামত
  other('OTHER');

  const ExpenseHead(this.wire);
  final String wire;
  static ExpenseHead from(Object? w) => _enumFromWire(values, w, other);
}

class SocietyExpense {
  final String id;
  final ExpenseHead head;
  final int amount; // paisa
  final String month; // YYYY-MM
  final DateTime date;
  final String? description;
  final String? reference;
  final String? proofUrl;
  final SocietyTxStatus status;
  final String createdById;
  final String createdByName;
  final DateTime createdAt;
  final List<UserRole> requiredApprovals;
  final Map<UserRole, TxApproval> approvals;
  final String? rejectReason;
  final String? rejectedByName;

  const SocietyExpense({
    required this.id,
    required this.head,
    required this.amount,
    required this.month,
    required this.date,
    this.description,
    this.reference,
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

  bool get isApproved => status == SocietyTxStatus.approved;

  /// One approval from any of [requiredApprovals] is enough.
  List<UserRole> get missingApprovals => approvals.isEmpty ? requiredApprovals : const [];

  /// An approver role, and not the person who recorded it.
  bool canBeApprovedBy(String memberId, Iterable<UserRole> roles) =>
      status == SocietyTxStatus.pending && memberId != createdById && missingApprovals.any(roles.contains);

  factory SocietyExpense.fromJson(Map<String, dynamic> j) {
    final raw = (j['approvals'] as Map? ?? const {}).cast<String, dynamic>();
    return SocietyExpense(
      id: j['id'] as String,
      head: ExpenseHead.from(j['head']),
      amount: _money(j['amount']),
      month: j['month'] as String,
      date: _date(j['date']),
      description: j['description'] as String?,
      reference: j['reference'] as String?,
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

  SocietyExpense copyWith({
    SocietyTxStatus? status,
    Map<UserRole, TxApproval>? approvals,
    String? rejectReason,
    String? rejectedByName,
  }) =>
      SocietyExpense(
        id: id,
        head: head,
        amount: amount,
        month: month,
        date: date,
        description: description,
        reference: reference,
        proofUrl: proofUrl,
        status: status ?? this.status,
        createdById: createdById,
        createdByName: createdByName,
        createdAt: createdAt,
        requiredApprovals: requiredApprovals,
        approvals: approvals ?? this.approvals,
        rejectReason: rejectReason ?? this.rejectReason,
        rejectedByName: rejectedByName ?? this.rejectedByName,
      );
}

class SocietyExpenseRequest {
  final ExpenseHead head;
  final int amount;
  final String month;
  final DateTime date;
  final String? description;
  final String? reference;
  final String? proofFilePath;

  const SocietyExpenseRequest({
    required this.head,
    required this.amount,
    required this.month,
    required this.date,
    this.description,
    this.reference,
    this.proofFilePath,
  });
}

/// Every line that makes up the savings balance, for the report.
class SavingsBreakdown {
  final int opening;
  final int deposits;
  final int dpsInstallments;
  final int bankCharges;
  final int investedOut;
  final int investmentReturns;
  final int investmentExtraCosts;
  final int expenses;

  const SavingsBreakdown({
    required this.opening,
    required this.deposits,
    required this.dpsInstallments,
    required this.bankCharges,
    required this.investedOut,
    required this.investmentReturns,
    required this.investmentExtraCosts,
    required this.expenses,
  });

  int get balance =>
      opening + deposits - dpsInstallments - bankCharges - investedOut + investmentReturns - investmentExtraCosts - expenses;
}
