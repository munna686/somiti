import '../core/security.dart';

part 'admin_models.dart';
part 'funds_models.dart';

T _enumFromWire<T extends Enum>(List<T> values, Object? wire, T fallback) {
  for (final v in values) {
    if ((v as dynamic).wire == wire) return v;
  }
  return fallback;
}

int _money(Object? v) => v == null ? 0 : (v as num).toInt();
DateTime _date(Object? v) =>
    v == null ? DateTime.now() : (DateTime.tryParse(v.toString()) ?? DateTime.now());
DateTime? _dateOrNull(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
List<Map<String, dynamic>> _list(Object? v) =>
    (v as List? ?? const []).cast<Map<String, dynamic>>();

// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------

enum AccountStatus {
  active('ACTIVE'),
  inactive('INACTIVE'),
  suspended('SUSPENDED'),
  closed('CLOSED');

  const AccountStatus(this.wire);
  final String wire;
  static AccountStatus from(Object? w) => _enumFromWire(values, w, inactive);
}

enum CycleStatus {
  unpaid('UNPAID'),
  partiallyPaid('PARTIALLY_PAID'),
  paymentSubmitted('PAYMENT_SUBMITTED'),
  underReview('UNDER_REVIEW'),
  paid('PAID'),
  overdue('OVERDUE'),
  waived('WAIVED');

  const CycleStatus(this.wire);
  final String wire;
  static CycleStatus from(Object? w) => _enumFromWire(values, w, unpaid);

  bool get isSettled => this == paid || this == waived;
}

enum PaymentMethod {
  bkash('BKASH'),
  nagad('NAGAD'),
  rocket('ROCKET'),
  cash('CASH'),
  bankTransfer('BANK_TRANSFER');

  const PaymentMethod(this.wire);
  final String wire;
  static PaymentMethod from(Object? w) => _enumFromWire(values, w, cash);

  bool get isMobileWallet => this == bkash || this == nagad || this == rocket;
}

enum SubmissionStatus {
  pendingVerification('PENDING_VERIFICATION'),
  accountantReview('ACCOUNTANT_REVIEW'),
  clarificationRequested('CLARIFICATION_REQUESTED'),
  verified('VERIFIED'),
  rejected('REJECTED'),
  failed('FAILED');

  const SubmissionStatus(this.wire);
  final String wire;
  static SubmissionStatus from(Object? w) => _enumFromWire(values, w, pendingVerification);

  bool get isPending =>
      this == pendingVerification || this == accountantReview || this == clarificationRequested;
}

enum LedgerEntryType {
  contribution('CONTRIBUTION'),
  lateFee('LATE_FEE'),
  adjustment('ADJUSTMENT'),
  reversal('REVERSAL'),
  withdrawal('WITHDRAWAL'),
  refund('REFUND'),
  profit('PROFIT');

  const LedgerEntryType(this.wire);
  final String wire;
  static LedgerEntryType from(Object? w) => _enumFromWire(values, w, adjustment);
}

enum LedgerSide {
  credit('CREDIT'),
  debit('DEBIT');

  const LedgerSide(this.wire);
  final String wire;
  static LedgerSide from(Object? w) => _enumFromWire(values, w, credit);
}

// ---------------------------------------------------------------------------
// Auth / profile
// ---------------------------------------------------------------------------

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  const AuthTokens(this.accessToken, this.refreshToken);

  factory AuthTokens.fromJson(Map<String, dynamic> j) =>
      AuthTokens(j['accessToken'] as String, j['refreshToken'] as String);
}

class MemberSummary {
  final int totalAccounts;
  final int activeAccounts;
  final int totalDeposited;
  final int currentBalance;
  final int pendingVerification;
  final int paidThisMonth;
  final int nextDue;

  /// Unsettled months up to now (including the current one) and their total.
  final int arrearMonths;
  final int totalOutstanding;
  final int lateFee;

  const MemberSummary({
    required this.totalAccounts,
    required this.activeAccounts,
    required this.totalDeposited,
    required this.currentBalance,
    required this.pendingVerification,
    required this.paidThisMonth,
    required this.nextDue,
    this.arrearMonths = 0,
    this.totalOutstanding = 0,
    this.lateFee = 0,
  });

  factory MemberSummary.fromJson(Map<String, dynamic> j) => MemberSummary(
        totalAccounts: (j['totalAccounts'] as num?)?.toInt() ?? 1,
        activeAccounts: (j['activeAccounts'] as num?)?.toInt() ?? 1,
        totalDeposited: _money(j['totalDeposited']),
        currentBalance: _money(j['currentBalance']),
        pendingVerification: _money(j['pendingVerification']),
        paidThisMonth: _money(j['paidThisMonth']),
        nextDue: _money(j['nextDue']),
        arrearMonths: (j['arrearMonths'] as num?)?.toInt() ?? 0,
        totalOutstanding: _money(j['totalOutstanding']),
        lateFee: _money(j['lateFee']),
      );
}

class Me {
  final String userId;
  final String memberId;
  final String memberNumber;
  final String name;
  final String phone;
  final String? email;
  final String? address;
  final DateTime joinedAt;
  final MemberStatus status;
  final MemberSummary summary;
  final List<UserRole> roles;
  final String? photoUrl;
  final String? nid;
  final Nominee? nominee;
  final bool mustChangePassword;

  /// True when the member signs in with their own e-mail address (and can
  /// receive password-reset e-mails); false when they use the member code.
  final bool emailLogin;

  /// Signed in with an e-mail address that is not verified yet; the app asks
  /// them to verify it before anything else.
  final bool needsEmailVerification;

  /// Signed in with the member code only (no working e-mail); the app asks
  /// them to add and verify an e-mail before anything else.
  final bool needsEmail;

  const Me({
    required this.userId,
    required this.memberId,
    required this.memberNumber,
    required this.name,
    required this.phone,
    this.email,
    this.address,
    required this.joinedAt,
    required this.status,
    required this.summary,
    this.roles = const [UserRole.member],
    this.photoUrl,
    this.nid,
    this.nominee,
    this.mustChangePassword = false,
    this.emailLogin = false,
    this.needsEmailVerification = false,
    this.needsEmail = false,
  });

  String get id => memberId;
  bool hasRole(UserRole r) => roles.contains(r);
  bool get isStaff => roles.any((r) => r != UserRole.member);

  Me copyWith({
    bool? mustChangePassword,
    bool? needsEmailVerification,
    bool? needsEmail,
    MemberSummary? summary,
    String? email,
    String? address,
    String? photoUrl,
    Nominee? nominee,
  }) =>
      Me(
        userId: userId,
        memberId: memberId,
        memberNumber: memberNumber,
        name: name,
        phone: phone,
        email: email ?? this.email,
        address: address ?? this.address,
        joinedAt: joinedAt,
        status: status,
        summary: summary ?? this.summary,
        roles: roles,
        photoUrl: photoUrl ?? this.photoUrl,
        nid: nid,
        nominee: nominee ?? this.nominee,
        mustChangePassword: mustChangePassword ?? this.mustChangePassword,
        emailLogin: emailLogin,
        needsEmailVerification: needsEmailVerification ?? this.needsEmailVerification,
        needsEmail: needsEmail ?? this.needsEmail,
      );

  factory Me.fromJson(Map<String, dynamic> j) {
    final rawId = (j['memberId'] ?? j['id'] ?? j['userId'] ?? '').toString();
    final rawUserId = (j['userId'] ?? j['id'] ?? j['memberId'] ?? '').toString();
    final summaryMap = j['summary'] is Map ? (j['summary'] as Map).cast<String, dynamic>() : null;

    MemberSummary summary;
    try {
      summary = summaryMap != null
          ? MemberSummary.fromJson(summaryMap)
          : const MemberSummary(
              totalAccounts: 1,
              activeAccounts: 1,
              totalDeposited: 0,
              currentBalance: 0,
              pendingVerification: 0,
              paidThisMonth: 0,
              nextDue: 0,
            );
    } catch (_) {
      summary = const MemberSummary(
        totalAccounts: 1,
        activeAccounts: 1,
        totalDeposited: 0,
        currentBalance: 0,
        pendingVerification: 0,
        paidThisMonth: 0,
        nextDue: 0,
      );
    }

    List<UserRole> roles = const [UserRole.member];
    try {
      if (j['roles'] is List) {
        roles = (j['roles'] as List).map(UserRole.from).toList();
      }
    } catch (_) {}

    Nominee? nominee;
    try {
      if (j['nominee'] is Map) {
        nominee = Nominee.fromJson((j['nominee'] as Map).cast<String, dynamic>());
      }
    } catch (_) {}

    return Me(
      userId: rawUserId,
      memberId: rawId,
      memberNumber: (j['memberNumber'] ?? rawId).toString(),
      name: (j['name'] ?? 'Member').toString(),
      phone: (j['phone'] ?? '').toString(),
      email: j['email']?.toString(),
      address: j['address']?.toString(),
      joinedAt: j['joinedAt'] != null ? _date(j['joinedAt']) : DateTime.now(),
      status: MemberStatus.from(j['status']),
      summary: summary,
      roles: roles.isEmpty ? const [UserRole.member] : roles,
      photoUrl: j['photoUrl']?.toString(),
      nid: j['nid']?.toString(),
      nominee: nominee,
      mustChangePassword: j['mustChangePassword'] as bool? ??
          PasswordSecurity.isDefaultPassword(j['password']?.toString()),
      emailLogin: j['emailLogin'] == true,
    );
  }
}

// ---------------------------------------------------------------------------
// Accounts & contributions
// ---------------------------------------------------------------------------

class Account {
  final String id;
  final String accountNumber;
  final String? label;
  final AccountStatus status;
  final DateTime openedAt;
  final int monthlyContribution;
  final int currentBalance;
  final int totalContributed;
  final DateTime? lastPaymentAt;
  final DateTime? nextDueDate;

  const Account({
    required this.id,
    required this.accountNumber,
    this.label,
    required this.status,
    required this.openedAt,
    required this.monthlyContribution,
    required this.currentBalance,
    required this.totalContributed,
    this.lastPaymentAt,
    this.nextDueDate,
  });

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        id: j['id'] as String? ?? '',
        accountNumber: j['accountNumber'] as String? ?? '',
        label: j['label'] as String?,
        status: AccountStatus.from(j['status']),
        openedAt: _date(j['openedAt']),
        monthlyContribution: _money(j['monthlyContribution']),
        currentBalance: _money(j['currentBalance']),
        totalContributed: _money(j['totalContributed']),
        lastPaymentAt: _dateOrNull(j['lastPaymentAt']),
        nextDueDate: _dateOrNull(j['nextDueDate']),
      );
}

/// Server-computed amount to pay the outstanding due with a given method.
class ChargeQuote {
  final PaymentMethod method;
  final int charge;
  final int total;
  final String? chargeRuleLabel;

  const ChargeQuote({
    required this.method,
    required this.charge,
    required this.total,
    this.chargeRuleLabel,
  });

  factory ChargeQuote.fromJson(Map<String, dynamic> j) => ChargeQuote(
        method: PaymentMethod.from(j['method']),
        charge: _money(j['charge']),
        total: _money(j['total']),
        chargeRuleLabel: j['chargeRuleLabel'] as String?,
      );
}

class CycleLine {
  final String accountId;
  final String accountNumber;
  final int amount;
  const CycleLine(this.accountId, this.accountNumber, this.amount);

  factory CycleLine.fromJson(Map<String, dynamic> j) =>
      CycleLine(j['accountId'] as String, j['accountNumber'] as String, _money(j['amount']));
}

enum WaiverStatus {
  none,
  pending,
  approved,
  rejected;

  factory WaiverStatus.from(String? s) => switch (s?.toUpperCase()) {
        'PENDING' => WaiverStatus.pending,
        'APPROVED' => WaiverStatus.approved,
        'REJECTED' => WaiverStatus.rejected,
        _ => WaiverStatus.none,
      };

  String get wire => name.toUpperCase();
  bool get isPending => this == WaiverStatus.pending;
}

/// One member's monthly obligation (contributionCycles collection).
class ContributionCycle {
  final String id;
  final String month; // YYYY-MM
  final int accountCount;
  final int contributionPerAccount;
  final int baseDue;
  final int lateFee;
  final int paidAmount;
  final int outstanding;
  final DateTime dueDate;
  final DateTime? graceUntil;
  final CycleStatus status;
  final List<CycleLine> lines;
  final List<ChargeQuote> quotes;

  /// Late fee the secretary waived for this month, and why.
  final int waivedLateFee;
  final String? waiverReason;
  final WaiverStatus waiverStatus;
  final String? waiverRequestReason;

  const ContributionCycle({
    required this.id,
    required this.month,
    required this.accountCount,
    required this.contributionPerAccount,
    required this.baseDue,
    required this.lateFee,
    required this.paidAmount,
    required this.outstanding,
    required this.dueDate,
    this.graceUntil,
    required this.status,
    required this.lines,
    required this.quotes,
    this.waivedLateFee = 0,
    this.waiverReason,
    this.waiverStatus = WaiverStatus.none,
    this.waiverRequestReason,
  });

  ChargeQuote? quoteFor(PaymentMethod m) {
    for (final q in quotes) {
      if (q.method == m) return q;
    }
    return null;
  }

  factory ContributionCycle.fromJson(Map<String, dynamic> j) => ContributionCycle(
        id: j['id'] as String,
        month: j['month'] as String,
        accountCount: j['accountCount'] as int,
        contributionPerAccount: _money(j['contributionPerAccount']),
        baseDue: _money(j['baseDue']),
        lateFee: _money(j['lateFee']),
        paidAmount: _money(j['paidAmount']),
        outstanding: _money(j['outstanding']),
        dueDate: _date(j['dueDate']),
        graceUntil: _dateOrNull(j['graceUntil']),
        status: CycleStatus.from(j['status']),
        lines: _list(j['lines']).map(CycleLine.fromJson).toList(),
        quotes: _list(j['quotes']).map(ChargeQuote.fromJson).toList(),
        waivedLateFee: _money(j['waivedLateFee']),
        waiverReason: j['waiverReason'] as String?,
        waiverStatus: WaiverStatus.from(j['waiverStatus']),
        waiverRequestReason: j['waiverRequestReason'] as String?,
      );
}

// ---------------------------------------------------------------------------
// Payments
// ---------------------------------------------------------------------------

class PaymentMethodConfig {
  final PaymentMethod method;
  final bool enabled;
  final String? accountNumber;
  final String? accountName;
  /// Personal numbers take "Cash In"/"Send Money"; merchant numbers take
  /// "Payment". Null for bank and cash.
  final WalletType? walletType;
  final List<String> instructionsBn;
  final List<String> instructionsEn;
  final bool requiresTransactionId;
  final bool proofRequired;

  const PaymentMethodConfig({
    required this.method,
    required this.enabled,
    this.accountNumber,
    this.accountName,
    this.walletType,
    required this.instructionsBn,
    required this.instructionsEn,
    required this.requiresTransactionId,
    required this.proofRequired,
    this.charge = PaymentCharge.none,
  });

  final PaymentCharge charge;

  List<String> instructions(bool bangla) =>
      bangla && instructionsBn.isNotEmpty ? instructionsBn : instructionsEn;

  factory PaymentMethodConfig.fromJson(Map<String, dynamic> j) => PaymentMethodConfig(
        method: PaymentMethod.from(j['method']),
        enabled: j['enabled'] as bool? ?? false,
        accountNumber: j['accountNumber'] as String?,
        accountName: j['accountName'] as String?,
        walletType: j['walletType'] == null ? null : WalletType.from(j['walletType']),
        instructionsBn: (j['instructionsBn'] as List? ?? const []).cast<String>(),
        instructionsEn: (j['instructionsEn'] as List? ?? const []).cast<String>(),
        requiresTransactionId: j['requiresTransactionId'] as bool? ?? true,
        proofRequired: j['proofRequired'] as bool? ?? false,
        charge: j['charge'] is Map
            ? PaymentCharge.fromJson((j['charge'] as Map).cast<String, dynamic>())
            : PaymentCharge.none,
      );
}

/// Processing charge for one payment method, configured by the president.
///
/// charge = fixed + perAccount × accounts + base × bps / 10 000 (rounded
/// half-up), then clamped to [min] and [max]. Integer paisa only.
class PaymentCharge {
  final int fixed;
  final int bps; // 200 = 2.00%
  final int perAccount;
  final int min;
  final int? max;

  const PaymentCharge({this.fixed = 0, this.bps = 0, this.perAccount = 0, this.min = 0, this.max});

  static const none = PaymentCharge();

  bool get isFree => fixed == 0 && bps == 0 && perAccount == 0 && min == 0;

  int compute(int base, int accountCount) {
    if (base <= 0) return 0;
    var c = fixed + perAccount * accountCount + (base * bps + 5000) ~/ 10000;
    if (c < min) c = min;
    if (max != null && c > max!) c = max!;
    return c;
  }

  /// "2%", "2% (min ৳10)", "৳20" … for display next to the charge.
  String? get label {
    if (isFree) return null;
    final parts = <String>[
      if (bps > 0) bpsToPercent(bps),
      if (fixed > 0) '৳${fixed ~/ 100}',
      if (perAccount > 0) '৳${perAccount ~/ 100}/acc',
    ];
    return parts.join(' + ');
  }

  factory PaymentCharge.fromJson(Map<String, dynamic> j) => PaymentCharge(
        fixed: _money(j['fixed']),
        bps: (j['bps'] as num?)?.toInt() ?? 0,
        perAccount: _money(j['perAccount']),
        min: _money(j['min']),
        max: j['max'] == null ? null : _money(j['max']),
      );

  Map<String, dynamic> toJson() => {
        'fixed': fixed,
        'bps': bps,
        'perAccount': perAccount,
        'min': min,
        'max': max,
      };
}

/// 200 → "2%", 185 → "1.85%", 150 → "1.5%".
String bpsToPercent(int bps) {
  final frac = (bps % 100).toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? '${bps ~/ 100}%' : '${bps ~/ 100}.$frac%';
}

/// Which society-wide totals members may see (requirment.md §37).
/// Everything is hidden unless the president turns it on.
class MemberVisibility {
  final bool totalSavings;
  final bool totalDps;
  final bool totalMemberDeposits;
  final bool totalMembers;

  const MemberVisibility({
    this.totalSavings = false,
    this.totalDps = false,
    this.totalMemberDeposits = false,
    this.totalMembers = false,
  });

  factory MemberVisibility.fromJson(Map<String, dynamic> j) => MemberVisibility(
        totalSavings: j['totalSavings'] as bool? ?? false,
        totalDps: j['totalDps'] as bool? ?? false,
        totalMemberDeposits: j['totalMemberDeposits'] as bool? ?? false,
        totalMembers: j['totalMembers'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'totalSavings': totalSavings,
        'totalDps': totalDps,
        'totalMemberDeposits': totalMemberDeposits,
        'totalMembers': totalMembers,
      };
}

/// Phone reminders for the monthly contribution (`settings/system.reminders`).
/// They are scheduled on each member's phone, so they arrive even offline.
class ReminderSettings {
  final bool enabled;

  /// Daily reminders run from this day of the month until the late-fee deadline.
  final int startDay;

  /// Hour of the day (Asia/Dhaka, 0–23) the reminders appear.
  final int hour;

  /// After the deadline, a late-fee reminder every this many days (0 = once).
  final int lateEveryDays;

  const ReminderSettings({this.enabled = true, this.startDay = 1, this.hour = 10, this.lateEveryDays = 3});

  factory ReminderSettings.fromJson(Map<String, dynamic> j) => ReminderSettings(
        enabled: j['enabled'] as bool? ?? true,
        startDay: ((j['startDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
        hour: ((j['hour'] as num?)?.toInt() ?? 10).clamp(0, 23),
        lateEveryDays: ((j['lateEveryDays'] as num?)?.toInt() ?? 3).clamp(0, 30),
      );

  Map<String, dynamic> toJson() => {'enabled': enabled, 'startDay': startDay, 'hour': hour, 'lateEveryDays': lateEveryDays};
}

class OrgInfo {
  final String name;
  final String? nameBn;
  final String? phone;
  final String? address;
  final String? registrationNumber;

  /// Logo uploaded by the president (data URI or URL); the bundled logo
  /// is used when null.
  final String? logoUrl;

  const OrgInfo({required this.name, this.nameBn, this.phone, this.address, this.registrationNumber, this.logoUrl});

  String displayName(bool bangla) => bangla && (nameBn ?? '').isNotEmpty ? nameBn! : name;

  factory OrgInfo.fromJson(Map<String, dynamic> j) => OrgInfo(
        name: j['name'] as String,
        nameBn: j['nameBn'] as String?,
        phone: j['phone'] as String?,
        address: j['address'] as String?,
        registrationNumber: j['registrationNumber'] as String?,
        logoUrl: j['logoUrl'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'nameBn': nameBn,
        'phone': phone,
        'address': address,
        'registrationNumber': registrationNumber,
        'logoUrl': logoUrl,
      };
}

/// Member-visible slice of systemSettings.
class PublicSettings {
  final OrgInfo org;
  final List<PaymentMethodConfig> paymentMethods;
  final bool allowPartialPayment;

  /// Contributions are due by this day of each month (Asia/Dhaka).
  final int dueDay;

  /// Added to a month still unpaid after [dueDay] + [graceDays].
  final int lateFee;
  final int graceDays;

  final MemberVisibility visibility;
  final ReminderSettings reminders;

  const PublicSettings({
    required this.org,
    required this.paymentMethods,
    required this.allowPartialPayment,
    this.dueDay = 10,
    this.lateFee = 0,
    this.graceDays = 0,
    this.visibility = const MemberVisibility(),
    this.reminders = const ReminderSettings(),
  });

  PaymentMethodConfig? method(PaymentMethod m) {
    for (final c in paymentMethods) {
      if (c.method == m) return c;
    }
    return null;
  }

  factory PublicSettings.fromJson(Map<String, dynamic> j) => PublicSettings(
        org: OrgInfo.fromJson(j['org'] as Map<String, dynamic>),
        paymentMethods: _list(j['paymentMethods']).map(PaymentMethodConfig.fromJson).toList(),
        allowPartialPayment: j['allowPartialPayment'] as bool? ?? false,
        dueDay: j['dueDay'] as int? ?? 10,
        lateFee: _money(j['lateFee']),
        graceDays: j['graceDays'] as int? ?? 0,
        visibility: j['visibility'] is Map
            ? MemberVisibility.fromJson((j['visibility'] as Map).cast<String, dynamic>())
            : const MemberVisibility(),
        reminders: j['reminders'] is Map
            ? ReminderSettings.fromJson((j['reminders'] as Map).cast<String, dynamic>())
            : const ReminderSettings(),
      );
}

class PaymentSubmission {
  final String id;
  final String reference;
  final String cycleId;
  final String cycleMonth;
  final PaymentMethod method;
  final String? transactionId;
  final int amount;
  final int expectedAmount;
  final DateTime paymentDate;
  final DateTime submittedAt;
  final SubmissionStatus status;
  final String? proofUrl;
  final String? note;
  final String? reviewerNote;
  final DateTime? reviewedAt;
  final String? reviewedByName;
  final String? memberId;

  const PaymentSubmission({
    required this.id,
    required this.reference,
    required this.cycleId,
    required this.cycleMonth,
    required this.method,
    this.transactionId,
    required this.amount,
    required this.expectedAmount,
    required this.paymentDate,
    required this.submittedAt,
    required this.status,
    this.proofUrl,
    this.note,
    this.reviewerNote,
    this.reviewedAt,
    this.reviewedByName,
    this.memberId,
  });

  PaymentSubmission copyWith({
    SubmissionStatus? status,
    String? reviewerNote,
    DateTime? reviewedAt,
    String? reviewedByName,
  }) =>
      PaymentSubmission(
        id: id,
        reference: reference,
        cycleId: cycleId,
        cycleMonth: cycleMonth,
        method: method,
        transactionId: transactionId,
        amount: amount,
        expectedAmount: expectedAmount,
        paymentDate: paymentDate,
        submittedAt: submittedAt,
        status: status ?? this.status,
        proofUrl: proofUrl,
        note: note,
        reviewerNote: reviewerNote ?? this.reviewerNote,
        reviewedAt: reviewedAt ?? this.reviewedAt,
        reviewedByName: reviewedByName ?? this.reviewedByName,
        memberId: memberId,
      );

  factory PaymentSubmission.fromJson(Map<String, dynamic> j) => PaymentSubmission(
        id: j['id'] as String? ?? '',
        reference: j['reference'] as String? ?? '',
        cycleId: j['cycleId'] as String? ?? '',
        cycleMonth: j['cycleMonth'] as String? ?? '',
        method: PaymentMethod.from(j['method']),
        transactionId: j['transactionId'] as String?,
        amount: _money(j['amount']),
        expectedAmount: _money(j['expectedAmount']),
        paymentDate: _date(j['paymentDate']),
        submittedAt: _date(j['submittedAt']),
        status: SubmissionStatus.from(j['status']),
        proofUrl: j['proofUrl'] as String?,
        note: j['note'] as String?,
        reviewerNote: j['reviewerNote'] as String?,
        reviewedAt: _dateOrNull(j['reviewedAt']),
        reviewedByName: j['reviewedByName'] as String?,
        memberId: j['memberId'] as String?,
      );
}

class SubmitPaymentRequest {
  final String cycleId;
  final PaymentMethod method;
  final String? transactionId;
  final int amount;
  final DateTime paymentDate;
  final String? proofFilePath;
  final String? note;

  /// Sent as the `Idempotency-Key` header so retries never double-submit.
  final String idempotencyKey;

  const SubmitPaymentRequest({
    required this.cycleId,
    required this.method,
    this.transactionId,
    required this.amount,
    required this.paymentDate,
    this.proofFilePath,
    this.note,
    required this.idempotencyKey,
  });
}

// ---------------------------------------------------------------------------
// Ledger
// ---------------------------------------------------------------------------

class LedgerEntry {
  final String id;
  final String transactionRef;
  final String? referenceId;
  final DateTime date;
  final String description;
  final String accountId;
  final String accountNumber;
  final LedgerEntryType type;
  final LedgerSide side;
  final int amount;

  /// Running balance of [accountNumber] after this entry, computed server-side.
  final int balanceAfter;
  final PaymentMethod? paymentMethod;
  final String? cycleMonth;

  const LedgerEntry({
    required this.id,
    required this.transactionRef,
    this.referenceId,
    required this.date,
    required this.description,
    required this.accountId,
    required this.accountNumber,
    required this.type,
    required this.side,
    required this.amount,
    required this.balanceAfter,
    this.paymentMethod,
    this.cycleMonth,
  });

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
        id: j['id'] as String,
        transactionRef: j['transactionRef'] as String,
        referenceId: j['referenceId'] as String?,
        date: _date(j['date']),
        description: j['description'] as String,
        accountId: j['accountId'] as String,
        accountNumber: j['accountNumber'] as String,
        type: LedgerEntryType.from(j['type']),
        side: LedgerSide.from(j['side']),
        amount: _money(j['amount']),
        balanceAfter: _money(j['balanceAfter']),
        paymentMethod: j['paymentMethod'] == null ? null : PaymentMethod.from(j['paymentMethod']),
        cycleMonth: j['cycleMonth'] as String?,
      );
}

class LedgerFilter {
  final String? accountId;
  final LedgerEntryType? type;
  final PaymentMethod? method;
  final String? month; // YYYY-MM
  final DateTime? from;
  final DateTime? to;

  const LedgerFilter({this.accountId, this.type, this.method, this.month, this.from, this.to});

  bool get isEmpty =>
      accountId == null && type == null && method == null && month == null && from == null && to == null;

  Map<String, dynamic> toQuery() => {
        if (accountId != null) 'accountId': accountId,
        if (type != null) 'type': type!.wire,
        if (method != null) 'paymentMethod': method!.wire,
        if (month != null) 'month': month,
        if (from != null) 'from': from!.toUtc().toIso8601String(),
        if (to != null) 'to': to!.toUtc().toIso8601String(),
      };

  @override
  bool operator ==(Object other) =>
      other is LedgerFilter &&
      other.accountId == accountId &&
      other.type == type &&
      other.method == method &&
      other.month == month &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(accountId, type, method, month, from, to);
}

class Paged<T> {
  final List<T> items;
  final String? nextCursor;
  const Paged(this.items, this.nextCursor);

  bool get hasMore => nextCursor != null;

  static Paged<T> fromJson<T>(Map<String, dynamic> j, T Function(Map<String, dynamic>) item) =>
      Paged(_list(j['items']).map(item).toList(), j['nextCursor'] as String?);
}

// ---------------------------------------------------------------------------
// DPS & society
// ---------------------------------------------------------------------------

class DpsScheme {
  final String id;
  final String name;
  final String provider;
  final String referenceMasked;
  final int installmentAmount;
  final String frequency; // MONTHLY / QUARTERLY / ...
  final DateTime startDate;
  final DateTime maturityDate;
  final int? expectedRateBps; // 850 = 8.50%
  final String status;
  final int principal;
  final int profit;
  final int? expectedMaturityAmount;
  final int installmentsPaid;
  final int totalInstallments;

  /// Installment months (YYYY-MM) from the first to the last.
  final List<String> months;

  /// Months whose installment has been deposited and approved.
  final List<String> paidMonths;

  const DpsScheme({
    required this.id,
    required this.name,
    required this.provider,
    required this.referenceMasked,
    required this.installmentAmount,
    required this.frequency,
    required this.startDate,
    required this.maturityDate,
    this.expectedRateBps,
    required this.status,
    required this.principal,
    required this.profit,
    this.expectedMaturityAmount,
    required this.installmentsPaid,
    required this.totalInstallments,
    this.months = const [],
    this.paidMonths = const [],
  });

  int get currentValue => principal + profit;

  factory DpsScheme.fromJson(Map<String, dynamic> j) => DpsScheme(
        id: j['id'] as String,
        name: j['name'] as String,
        provider: j['provider'] as String,
        referenceMasked: j['referenceMasked'] as String,
        installmentAmount: _money(j['installmentAmount']),
        frequency: j['frequency'] as String,
        startDate: _date(j['startDate']),
        maturityDate: _date(j['maturityDate']),
        expectedRateBps: j['expectedRateBps'] as int?,
        status: j['status'] as String,
        principal: _money(j['principal']),
        profit: _money(j['profit']),
        expectedMaturityAmount: j['expectedMaturityAmount'] == null ? null : _money(j['expectedMaturityAmount']),
        installmentsPaid: j['installmentsPaid'] as int,
        totalInstallments: j['totalInstallments'] as int,
        months: (j['months'] as List? ?? const []).cast<String>(),
        paidMonths: (j['paidMonths'] as List? ?? const []).cast<String>(),
      );
}

class DpsOverview {
  /// False when the admin has hidden DPS figures from members.
  final bool visible;
  final int totalPrincipal;
  final int totalProfit;
  final List<DpsScheme> schemes;

  const DpsOverview({
    required this.visible,
    required this.totalPrincipal,
    required this.totalProfit,
    required this.schemes,
  });

  int get currentValue => totalPrincipal + totalProfit;

  factory DpsOverview.fromJson(Map<String, dynamic> j) => DpsOverview(
        visible: j['visible'] as bool? ?? false,
        totalPrincipal: _money(j['totalPrincipal']),
        totalProfit: _money(j['totalProfit']),
        schemes: _list(j['schemes']).map(DpsScheme.fromJson).toList(),
      );
}

/// Aggregate society figures. A null field means the admin has not made it
/// member-visible.
class SocietyOverview {
  final DateTime asOf;
  final int? totalSavings;
  final int? totalDps;
  final int? totalInvestments;
  final int? totalMemberDeposits;
  final int? totalMembers;
  final int? activeAccounts;

  const SocietyOverview({
    required this.asOf,
    this.totalSavings,
    this.totalDps,
    this.totalInvestments,
    this.totalMemberDeposits,
    this.totalMembers,
    this.activeAccounts,
  });

  bool get hasAnything =>
      totalSavings != null ||
      totalDps != null ||
      totalInvestments != null ||
      totalMemberDeposits != null ||
      totalMembers != null ||
      activeAccounts != null;

  factory SocietyOverview.fromJson(Map<String, dynamic> j) => SocietyOverview(
        asOf: _date(j['asOf']),
        totalSavings: j['totalSavings'] == null ? null : _money(j['totalSavings']),
        totalDps: j['totalDps'] == null ? null : _money(j['totalDps']),
        totalInvestments: j['totalInvestments'] == null ? null : _money(j['totalInvestments']),
        totalMemberDeposits: j['totalMemberDeposits'] == null ? null : _money(j['totalMemberDeposits']),
        totalMembers: j['totalMembers'] as int?,
        activeAccounts: j['activeAccounts'] as int?,
      );
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

class AppNotification {
  final String id;
  final String type; // DUE_GENERATED, PAYMENT_VERIFIED, NOTICE, ...
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;

  /// Screen to open when tapped (e.g. `/admin/payments/<id>`), if any.
  final String? route;

  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.read,
    this.route,
  });

  AppNotification markRead() =>
      AppNotification(id: id, type: type, title: title, body: body, createdAt: createdAt, read: true, route: route);

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        type: j['type'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        createdAt: _date(j['createdAt']),
        read: j['read'] as bool? ?? false,
        route: j['route'] as String?,
      );
}

/// A notice the committee sends from the admin panel.
class NoticeRequest {
  final String title;
  final String body;

  /// Recipients; null sends to every active member.
  final List<String>? memberIds;

  const NoticeRequest({required this.title, required this.body, this.memberIds});
}

/// A notice already sent (`notices/{id}`), for the admin history.
class SentNotice {
  final String id;
  final String title;
  final String body;

  /// True when it went to every active member.
  final bool toAll;
  final int recipientCount;

  /// Names of the recipients when sent to selected members.
  final List<String> recipientNames;
  final String sentByName;
  final DateTime sentAt;

  const SentNotice({
    required this.id,
    required this.title,
    required this.body,
    required this.toAll,
    required this.recipientCount,
    this.recipientNames = const [],
    required this.sentByName,
    required this.sentAt,
  });

  factory SentNotice.fromJson(Map<String, dynamic> j) => SentNotice(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        toAll: j['audience'] == 'ALL',
        recipientCount: (j['recipientCount'] as num?)?.toInt() ?? 0,
        recipientNames: [for (final n in j['recipientNames'] as List? ?? const []) n.toString()],
        sentByName: j['sentByName'] as String? ?? '',
        sentAt: _date(j['sentAt']),
      );
}
