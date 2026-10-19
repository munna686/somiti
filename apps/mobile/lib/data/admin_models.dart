part of 'models.dart';

// ---------------------------------------------------------------------------
// Roles, members, profile
// ---------------------------------------------------------------------------

enum UserRole {
  member('MEMBER'),
  accountant('ACCOUNTANT'),
  secretary('SECRETARY'),
  president('PRESIDENT'),

  /// Decides who is president, secretary or accountant; can do everything.
  admin('ADMIN');

  const UserRole(this.wire);
  final String wire;
  static UserRole from(Object? w) => _enumFromWire(values, w, member);
}

enum MemberStatus {
  pending('PENDING'),
  active('ACTIVE'),
  inactive('INACTIVE'),
  suspended('SUSPENDED');

  const MemberStatus(this.wire);
  final String wire;
  static MemberStatus from(Object? w) => _enumFromWire(values, w, inactive);
}

enum WalletType {
  personal('PERSONAL'),
  merchant('MERCHANT');

  const WalletType(this.wire);
  final String wire;
  static WalletType from(Object? w) => _enumFromWire(values, w, personal);
}

class Nominee {
  final String name;
  final String relation;
  final String? phone;
  final String? nid;
  final String? address;

  const Nominee({required this.name, required this.relation, this.phone, this.nid, this.address});

  Map<String, dynamic> toJson() => {
        'name': name,
        'relation': relation,
        if (phone != null) 'phone': phone,
        if (nid != null) 'nid': nid,
        if (address != null) 'address': address,
      };

  factory Nominee.fromJson(Map<String, dynamic> j) => Nominee(
        name: j['name'] as String? ?? '',
        relation: j['relation'] as String? ?? '',
        phone: j['phone'] as String?,
        nid: j['nid'] as String?,
        address: j['address'] as String?,
      );
}

/// One row of the admin members list.
class MemberRow {
  final String id;
  final String memberNumber;
  final String name;
  final String phone;
  final MemberStatus status;
  final List<UserRole> roles;
  final int activeAccounts;
  final int currentBalance;
  final CycleStatus? currentMonthStatus;
  final String? photoUrl;

  const MemberRow({
    required this.id,
    required this.memberNumber,
    required this.name,
    required this.phone,
    required this.status,
    required this.roles,
    required this.activeAccounts,
    required this.currentBalance,
    this.currentMonthStatus,
    this.photoUrl,
  });

  factory MemberRow.fromJson(Map<String, dynamic> j) {
    final summary = j['summary'] is Map ? (j['summary'] as Map).cast<String, dynamic>() : null;
    return MemberRow(
      id: j['id'] as String? ?? '',
      memberNumber: j['memberNumber'] as String? ?? '',
      name: j['name'] as String? ?? '',
      phone: j['phone'] as String? ?? '',
      status: MemberStatus.from(j['status']),
      roles: (j['roles'] as List? ?? const ['MEMBER']).map(UserRole.from).toList(),
      activeAccounts: (j['activeAccounts'] as num?)?.toInt() ??
          (summary?['activeAccounts'] as num?)?.toInt() ??
          1,
      currentBalance: _money(j['currentBalance'] ?? summary?['currentBalance']),
      currentMonthStatus: j['currentMonthStatus'] == null
          ? null
          : CycleStatus.from(j['currentMonthStatus']),
      photoUrl: j['photoUrl'] as String?,
    );
  }
}

class MemberDetail {
  final Me profile;
  final List<Account> accounts;
  final List<ContributionCycle> recentCycles;

  const MemberDetail({required this.profile, required this.accounts, required this.recentCycles});

  factory MemberDetail.fromJson(Map<String, dynamic> j) => MemberDetail(
        profile: j['profile'] is Map
            ? Me.fromJson((j['profile'] as Map).cast<String, dynamic>())
            : Me.fromJson(j),
        accounts: _list(j['accounts']).map(Account.fromJson).toList(),
        recentCycles: _list(j['recentCycles']).map(ContributionCycle.fromJson).toList(),
      );
}

// ---------------------------------------------------------------------------
// Admin: payments, dues, dashboard
// ---------------------------------------------------------------------------

/// A submission as the accountant sees it in the verification queue.
class PaymentReview {
  final PaymentSubmission payment;
  final String memberId;
  final String memberName;
  final String memberNumber;
  final String? memberPhotoUrl;
  final List<String> accountNumbers;

  /// What is still owed on that month right now (server-computed).
  final int cycleOutstanding;

  /// The same transaction ID appears on another submission.
  final bool possibleDuplicate;

  const PaymentReview({
    required this.payment,
    required this.memberId,
    required this.memberName,
    required this.memberNumber,
    this.memberPhotoUrl,
    required this.accountNumbers,
    required this.cycleOutstanding,
    required this.possibleDuplicate,
  });

  factory PaymentReview.fromJson(Map<String, dynamic> j) => PaymentReview(
        payment: j['payment'] is Map
            ? PaymentSubmission.fromJson((j['payment'] as Map).cast<String, dynamic>())
            : PaymentSubmission.fromJson(j),
        memberId: j['memberId'] as String? ?? '',
        memberName: j['memberName'] as String? ?? '',
        memberNumber: j['memberNumber'] as String? ?? '',
        memberPhotoUrl: j['memberPhotoUrl'] as String?,
        accountNumbers: (j['accountNumbers'] as List? ?? const []).cast<String>(),
        cycleOutstanding: _money(j['cycleOutstanding']),
        possibleDuplicate: j['possibleDuplicate'] as bool? ?? false,
      );
}

/// One member's obligation for a month, for the dues / late fee screen.
class MemberDue {
  final ContributionCycle cycle;
  final String memberId;
  final String memberName;
  final String memberNumber;
  final String? memberPhotoUrl;

  const MemberDue({
    required this.cycle,
    required this.memberId,
    required this.memberName,
    required this.memberNumber,
    this.memberPhotoUrl,
  });

  factory MemberDue.fromJson(Map<String, dynamic> j) => MemberDue(
        cycle: j['cycle'] is Map
            ? ContributionCycle.fromJson((j['cycle'] as Map).cast<String, dynamic>())
            : ContributionCycle.fromJson(j),
        memberId: j['memberId'] as String? ?? '',
        memberName: j['memberName'] as String? ?? '',
        memberNumber: j['memberNumber'] as String? ?? '',
        memberPhotoUrl: j['memberPhotoUrl'] as String?,
      );
}

enum DueFilter {
  all('ALL'),
  unpaid('UNPAID'),
  late('LATE'),
  paid('PAID');

  const DueFilter(this.wire);
  final String wire;
}

class DuesSummary {
  final String month;
  final int members;
  final int expected;
  final int collected;
  final int outstanding;
  final int paidCount;
  final int lateCount;
  final int lateFees;
  final int waivedFees;

  const DuesSummary({
    required this.month,
    required this.members,
    required this.expected,
    required this.collected,
    required this.outstanding,
    required this.paidCount,
    required this.lateCount,
    required this.lateFees,
    required this.waivedFees,
  });

  factory DuesSummary.fromJson(Map<String, dynamic> j) => DuesSummary(
        month: j['month'] as String,
        members: j['members'] as int,
        expected: _money(j['expected']),
        collected: _money(j['collected']),
        outstanding: _money(j['outstanding']),
        paidCount: j['paidCount'] as int,
        lateCount: j['lateCount'] as int,
        lateFees: _money(j['lateFees']),
        waivedFees: _money(j['waivedFees']),
      );
}

class AdminDashboard {
  final String month;
  final int totalMembers;
  final int activeMembers;
  final int activeAccounts;
  final int expectedThisMonth;
  final int collectedThisMonth;
  final int outstandingThisMonth;
  final int pendingPayments;
  final int pendingAmount;
  final int lateMembers;
  final int pendingApplications;

  const AdminDashboard({
    required this.month,
    required this.totalMembers,
    required this.activeMembers,
    required this.activeAccounts,
    required this.expectedThisMonth,
    required this.collectedThisMonth,
    required this.outstandingThisMonth,
    required this.pendingPayments,
    required this.pendingAmount,
    required this.lateMembers,
    required this.pendingApplications,
  });

  factory AdminDashboard.fromJson(Map<String, dynamic> j) => AdminDashboard(
        month: j['month'] as String? ?? '',
        totalMembers: (j['totalMembers'] as num?)?.toInt() ?? 0,
        activeMembers: (j['activeMembers'] as num?)?.toInt() ?? 0,
        activeAccounts: (j['activeAccounts'] as num?)?.toInt() ?? 0,
        expectedThisMonth: _money(j['expectedThisMonth']),
        collectedThisMonth: _money(j['collectedThisMonth']),
        outstandingThisMonth: _money(j['outstandingThisMonth']),
        pendingPayments: (j['pendingPayments'] as num?)?.toInt() ?? 0,
        pendingAmount: _money(j['pendingAmount']),
        lateMembers: (j['lateMembers'] as num?)?.toInt() ?? 0,
        pendingApplications: (j['pendingApplications'] as num?)?.toInt() ?? 0,
      );
}

// ---------------------------------------------------------------------------
// Admin: settings
// ---------------------------------------------------------------------------

class ContributionRuleVersion {
  final String effectiveFrom; // YYYY-MM
  final int amount;
  const ContributionRuleVersion(this.effectiveFrom, this.amount);

  factory ContributionRuleVersion.fromJson(Map<String, dynamic> j) =>
      ContributionRuleVersion(j['effectiveFrom'] as String, _money(j['amount']));
}

class ContributionSettings {
  final int currentAmount;
  final List<ContributionRuleVersion> rules;
  final int dueDay;
  final int lateFee;
  final int graceDays;
  final bool allowPartial;

  const ContributionSettings({
    required this.currentAmount,
    required this.rules,
    required this.dueDay,
    required this.lateFee,
    required this.graceDays,
    required this.allowPartial,
  });

  factory ContributionSettings.fromJson(Map<String, dynamic> j) => ContributionSettings(
        currentAmount: _money(j['currentAmount']),
        rules: _list(j['rules']).map(ContributionRuleVersion.fromJson).toList(),
        dueDay: j['dueDay'] as int,
        lateFee: _money(j['lateFee']),
        graceDays: j['graceDays'] as int,
        allowPartial: j['allowPartial'] as bool,
      );
}

class PaymentMethodUpdate {
  final PaymentMethod method;
  final bool enabled;
  final String? accountNumber;
  final String? accountName;
  final WalletType? walletType;
  final bool proofRequired;

  /// New charge rule; null keeps the current one.
  final PaymentCharge? charge;

  const PaymentMethodUpdate({
    required this.method,
    required this.enabled,
    this.accountNumber,
    this.accountName,
    this.walletType,
    required this.proofRequired,
    this.charge,
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'accountNumber': accountNumber,
        'accountName': accountName,
        'walletType': walletType?.wire,
        'proofRequired': proofRequired,
        if (charge != null) 'charge': charge!.toJson(),
      };
}

class ContributionSettingsUpdate {
  /// A new per-account amount, applied from [effectiveFrom] (a future month).
  final int? newAmount;
  final String? effectiveFrom;
  final int dueDay;
  final int lateFee;
  final int graceDays;
  final bool allowPartial;

  const ContributionSettingsUpdate({
    this.newAmount,
    this.effectiveFrom,
    required this.dueDay,
    required this.lateFee,
    required this.graceDays,
    required this.allowPartial,
  });

  Map<String, dynamic> toJson() => {
        if (newAmount != null) 'newAmount': newAmount,
        if (effectiveFrom != null) 'effectiveFrom': effectiveFrom,
        'dueDay': dueDay,
        'lateFee': lateFee,
        'graceDays': graceDays,
        'allowPartial': allowPartial,
      };
}

// ---------------------------------------------------------------------------
// Membership applications & audit
// ---------------------------------------------------------------------------

enum ApplicationStatus {
  pending('PENDING'),
  approved('APPROVED'),
  rejected('REJECTED');

  const ApplicationStatus(this.wire);
  final String wire;
  static ApplicationStatus from(Object? w) => _enumFromWire(values, w, pending);
}

class ApplicationRequest {
  final String name;
  final String phone;
  final String? email;
  final String nid;
  final DateTime? dateOfBirth;
  final String address;
  final int accounts;
  final Nominee nominee;
  final String? photoPath;

  const ApplicationRequest({
    required this.name,
    required this.phone,
    this.email,
    required this.nid,
    this.dateOfBirth,
    required this.address,
    required this.accounts,
    required this.nominee,
    this.photoPath,
  });
}

class MembershipApplication {
  final String id;
  final String reference;
  final String name;
  final String phone;
  final String? email;
  final String nid;
  final DateTime? dateOfBirth;
  final String address;
  final int accounts;
  final Nominee nominee;
  final String? photoUrl;
  final DateTime submittedAt;
  final ApplicationStatus status;
  final String? reviewNote;
  final String? reviewedByName;
  final String? memberNumber;

  const MembershipApplication({
    required this.id,
    required this.reference,
    required this.name,
    required this.phone,
    this.email,
    required this.nid,
    this.dateOfBirth,
    required this.address,
    required this.accounts,
    required this.nominee,
    this.photoUrl,
    required this.submittedAt,
    required this.status,
    this.reviewNote,
    this.reviewedByName,
    this.memberNumber,
  });

  MembershipApplication reviewed(ApplicationStatus status, String by, {String? note, String? memberNumber}) =>
      MembershipApplication(
        id: id,
        reference: reference,
        name: name,
        phone: phone,
        email: email,
        nid: nid,
        dateOfBirth: dateOfBirth,
        address: address,
        accounts: accounts,
        nominee: nominee,
        photoUrl: photoUrl,
        submittedAt: submittedAt,
        status: status,
        reviewNote: note,
        reviewedByName: by,
        memberNumber: memberNumber,
      );

  factory MembershipApplication.fromJson(Map<String, dynamic> j) => MembershipApplication(
        id: j['id'] as String? ?? '',
        reference: j['reference'] as String? ??
            'APP-${j['id']?.toString().substring(0, (j['id']?.toString().length ?? 0) >= 4 ? 4 : (j['id']?.toString().length ?? 0)).toUpperCase() ?? '0001'}',
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        email: j['email'] as String?,
        nid: j['nid'] as String? ?? '',
        dateOfBirth: _dateOrNull(j['dateOfBirth']),
        address: j['address'] as String? ?? '',
        accounts: (j['accounts'] as num?)?.toInt() ?? 1,
        nominee: j['nominee'] == null
            ? const Nominee(name: 'N/A', relation: 'N/A')
            : Nominee.fromJson((j['nominee'] as Map).cast<String, dynamic>()),
        photoUrl: j['photoUrl'] as String?,
        submittedAt: _date(j['submittedAt']),
        status: ApplicationStatus.from(j['status']),
        reviewNote: j['reviewNote'] as String?,
        reviewedByName: j['reviewedByName'] as String?,
        memberNumber: j['memberNumber'] as String?,
      );
}

class AuditLogEntry {
  final String id;
  final DateTime at;
  final String actorName;
  final UserRole actorRole;
  final String action; // PAYMENT_VERIFIED, LATE_FEE_WAIVED, ...
  final String entity;
  final String entityId;
  final String summary;

  const AuditLogEntry({
    required this.id,
    required this.at,
    required this.actorName,
    required this.actorRole,
    required this.action,
    required this.entity,
    required this.entityId,
    required this.summary,
  });

  factory AuditLogEntry.fromJson(Map<String, dynamic> j) => AuditLogEntry(
        id: j['id'] as String,
        at: _date(j['at']),
        actorName: j['actorName'] as String,
        actorRole: UserRole.from(j['actorRole']),
        action: j['action'] as String,
        entity: j['entity'] as String,
        entityId: j['entityId'] as String,
        summary: j['summary'] as String,
      );
}
