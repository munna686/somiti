import 'dart:math';

import '../core/dates.dart';
import '../core/errors.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import '../core/phone.dart';
import 'models.dart';
import 'repository.dart';

/// In-memory stand-in for the backend, used in development (`USE_MOCK=true`).
///
/// It plays the server's role for every member and staff login on this
/// device, so unlike the real client it *does* compute dues, charges, late
/// fees and balances. It follows the rules the backend must follow:
/// - dues are generated monthly from versioned contribution rules;
/// - a month still unpaid after the due day (+ grace days) gets the late fee,
///   unless the member submitted a payment in time;
/// - provider + transaction ID is unique, and submissions are idempotent;
/// - balances come only from an append-only ledger posted on verification;
/// - staff actions are checked against [Permission] and audit-logged.
class MockSamitiRepository implements SamitiRepository {
  MockSamitiRepository({DateTime Function()? clock, Duration latency = const Duration(milliseconds: 300)})
      : _clock = clock ?? DateTime.now,
        _latency = latency {
    _seed();
  }

  final DateTime Function() _clock;
  final Duration _latency;
  final _rand = Random(18);

  static const demoPassword = '123456';
  static const demoOtp = '123456';
  static const demoPhone = '+8801711000001';
  static const accountantPhone = '+8801711000002';
  static const secretaryPhone = '+8801711000003';
  static const presidentPhone = '+8801711000004';

  // --- simulated date (dev only) ---------------------------------------------

  Duration _offset = Duration.zero;
  DateTime _now() => _clock().add(_offset);

  /// The date the mock currently believes it is.
  DateTime get now => _now();
  bool get isDateSimulated => _offset != Duration.zero;

  /// Pretends today is [dhakaDate] (keeping the current time of day), so
  /// deadlines and the monthly job can be tried out. Null returns to today.
  void simulateDate(DateTime? dhakaDate) {
    if (dhakaDate == null) {
      _offset = Duration.zero;
      return;
    }
    final real = toDhaka(_clock());
    final target = DateTime.utc(dhakaDate.year, dhakaDate.month, dhakaDate.day, real.hour, real.minute, real.second)
        .subtract(dhakaOffset);
    _offset = target.difference(_clock());
  }

  // --- configuration (contributionRules / systemSettings) --------------------

  final _contributionRules = <ContributionRuleVersion>[
    const ContributionRuleVersion('2024-01', 100000),
    const ContributionRuleVersion('2027-01', 120000),
  ];
  int _dueDay = 10;
  int _lateFee = 5000; // ৳50
  int _graceDays = 0;
  bool _allowPartial = true;

  var _visibility = const MemberVisibility(
    totalSavings: true,
    totalDps: true,
    totalMemberDeposits: true,
    totalMembers: true,
  );

  final _chargeRules = <PaymentMethod, PaymentCharge>{
    PaymentMethod.bkash: const PaymentCharge(bps: 200, min: 1000),
    PaymentMethod.nagad: const PaymentCharge(bps: 150, min: 1000),
    PaymentMethod.rocket: const PaymentCharge(bps: 180, min: 1000),
    PaymentMethod.bankTransfer: PaymentCharge.none,
    PaymentMethod.cash: PaymentCharge.none,
  };

  static const _org = OrgInfo(
    name: 'Batch 18 Kshudra Sanchay',
    nameBn: 'ব্যাচ ১৮ ক্ষুদ্র সঞ্চয়',
    phone: '+8801700000000',
    address: 'Mirpur-10, Dhaka',
    registrationNumber: 'REG-2024-0117',
  );

  static const _methodOrder = [
    PaymentMethod.bkash,
    PaymentMethod.nagad,
    PaymentMethod.rocket,
    PaymentMethod.bankTransfer,
    PaymentMethod.cash,
  ];

  final _methods = <PaymentMethod, _MethodConfig>{
    PaymentMethod.bkash: _MethodConfig(
        enabled: true, number: '01811000222', name: _org.name, walletType: WalletType.merchant, requiresTx: true),
    PaymentMethod.nagad: _MethodConfig(
        enabled: true, number: '01911000333', name: _org.name, walletType: WalletType.personal, requiresTx: true),
    PaymentMethod.rocket: _MethodConfig(
        enabled: true, number: '017110004449', name: _org.name, walletType: WalletType.personal, requiresTx: true),
    PaymentMethod.bankTransfer: _MethodConfig(
        enabled: true,
        number: '0123-4567890-01',
        name: '${_org.name} — Sonali Bank, Mirpur Br.',
        requiresTx: true,
        proof: true),
    PaymentMethod.cash: _MethodConfig(enabled: true, requiresTx: false),
  };

  // --- data ------------------------------------------------------------------

  final _members = <_MockMember>[];
  final _accounts = <_MockAccount>[];
  final _cycles = <_MockCycle>[];
  final _submissions = <PaymentSubmission>[];
  final _ledger = <LedgerEntry>[];
  final _inbox = <String, List<AppNotification>>{};
  final _applications = <MembershipApplication>[];
  final _audit = <AuditLogEntry>[];
  final _notices = <SentNotice>[];
  var _reminders = const ReminderSettings();

  /// provider + normalised transaction ID; the DB equivalent is a unique index.
  final _usedTransactionIds = <String>{};
  final _idempotency = <String, PaymentSubmission>{};
  int _seq = 1000;
  int _nextMemberNo = 130;
  int _nextAccountNo = 1;
  late String _lastJobMonth;
  _MockMember? _session;

  String _id(String prefix) => '$prefix-${_seq++}';
  String _month() => cycleMonthOf(_now());

  // --- seed ------------------------------------------------------------------

  void _seed() {
    final now = _now();
    final month = cycleMonthOf(now);
    String m(int delta) => _addMonths(month, delta);

    final rahim = _addMember('mem_101', 'MEM-000123', 'Rahim Uddin', '01711000001', m(-24),
        roles: const [UserRole.member],
        email: 'rahim@somiti.app',
        address: 'Mirpur, Dhaka',
        nid: '1990123456789',
        nominee: const Nominee(name: 'Rokeya Begum', relation: 'স্ত্রী', phone: '+8801711100001'),
        accounts: [
          ('প্রধান হিসাব', m(-24), null),
          ('২য় হিসাব', m(-20), null),
          ('৩য় হিসাব (স্থগিত)', m(-10), m(-4)),
        ]);

    _addMember('mem_102', 'MEM-000124', 'Tariqul Islam', '01711000002', m(-18),
        roles: const [UserRole.member, UserRole.accountant],
        email: 'tariqul@somiti.app',
        address: 'Dhanmondi, Dhaka',
        nid: '1991123456780',
        accounts: [('প্রধান হিসাব', m(-18), null)]);

    _addMember('mem_103', 'MEM-000125', 'Anisur Rahman', '01711000003', m(-20),
        roles: const [UserRole.member, UserRole.secretary],
        email: 'secretary@somiti.app',
        address: 'Uttara, Dhaka',
        nid: '1989123456781',
        accounts: [('প্রধান হিসাব', m(-20), null)]);

    final president = _addMember('mem_104', 'MEM-000126', 'President', '01711000004', m(-24),
        roles: const [UserRole.member, UserRole.president],
        email: 'president@somiti.app',
        address: 'Gulshan, Dhaka',
        nid: '1988123456782',
        accounts: [('প্রধান হিসাব', m(-24), null)]);

    final jamal = _addMember('mem_106', 'MEM-000128', 'Jamal Hossain', '01711000006', m(-12),
        email: 'jamal@somiti.app',
        address: 'Mohakhali, Dhaka',
        accounts: [('প্রধান হিসাব', m(-12), null)]);
    jamal.status = MemberStatus.inactive;

    _addMember('mem_107', 'MEM-000127', 'Nasrin Akter', '01711000008', m(-12),
        email: 'nasrin@somiti.app',
        address: 'Banani, Dhaka',
        accounts: [
          ('প্রধান হিসাব', m(-12), null),
        ]);

    final farhana = _addMember('mem_108', 'MEM-000129', 'Farhana Yasmin', '01711000007', m(-12),
        email: 'farhana@somiti.app',
        address: 'Gulshan, Dhaka',
        accounts: [
          ('প্রধান হিসাব', m(-12), null),
          ('২য় হিসাব', m(-12), null),
          ('৩য় হিসাব', m(-12), null),
        ]);

    _nextMemberNo = 130;

    for (final member in _members) {
      if (member.status != MemberStatus.active) continue;
      for (var mm = member.joinedMonth; mm.compareTo(month) < 0; mm = _addMonths(mm, 1)) {
        final cycle = _generateCycle(member, mm);
        if (cycle == null) continue;
        const method = PaymentMethod.bkash;
        final paidOn = _dhakaInstant(mm, 5, 10);
        final quote = _quote(cycle, method);
        final tx = 'BK${mm.replaceAll('-', '')}${_rand.nextInt(90000) + 10000}';
        final sub = _newSubmission(member, cycle, method, tx, quote.total, quote.total, paidOn, paidOn);
        _post(sub, at: paidOn.add(const Duration(hours: 6)), reviewer: rahim, notify: false);
      }
    }

    _lastJobMonth = m(-1);
    _runMonthlyJob(notify: false);
    _seedFunds();

    final farhanaCycle = _cycleOf(farhana, month);
    if (farhanaCycle != null) {
      final quote = _quote(farhanaCycle, PaymentMethod.bkash);
      _newSubmission(farhana, farhanaCycle, PaymentMethod.bkash, 'BKFARHANA123', quote.total, quote.total, now, now);
    }

    _applications.add(MembershipApplication(
      id: _id('app'),
      reference: 'APP-${month.replaceAll('-', '')}-01',
      name: 'Mizanur Rahman',
      phone: '+8801711000009',
      nid: '1995987654321',
      address: 'Kazipara, Mirpur, Dhaka',
      accounts: 1,
      nominee: const Nominee(name: 'Halima Khatun', relation: 'মা', phone: '+8801711100009'),
      submittedAt: now.subtract(const Duration(days: 1)),
      status: ApplicationStatus.pending,
    ));

    _applications.add(MembershipApplication(
      id: _id('app'),
      reference: 'APP-${month.replaceAll('-', '')}-02',
      name: 'Kamrul Hasan',
      phone: '+8801711000008',
      nid: '1996987654322',
      address: 'Uttara, Dhaka',
      accounts: 1,
      nominee: const Nominee(name: 'Salma Khatun', relation: 'স্ত্রী', phone: '+8801711100008'),
      submittedAt: now.subtract(const Duration(hours: 5)),
      status: ApplicationStatus.pending,
    ));

    for (final member in _members) {
      _notify(member.id, 'ANNOUNCEMENT', 'বার্ষিক সাধারণ সভা',
          'আগামী মাসের ১০ তারিখ বিকাল ৪টায় সমিতির কার্যালয়ে বার্ষিক সাধারণ সভা অনুষ্ঠিত হবে।',
          at: now.subtract(const Duration(days: 3)));
      final c = _cycleOf(member, month);
      if (c != null) {
        _notify(member.id, 'DUE_GENERATED', 'মাসিক জমা তৈরি হয়েছে',
            '${c.lines.length}টি হিসাবের জন্য এই মাসের জমা ${formatBdt(c.base, decimals: false)}। '
            '$_dueDay তারিখের মধ্যে পরিশোধ করুন।',
            at: _earlierOf(_dhakaInstant(month, 1, 9), now));
      }
    }

    _log(president, 'SETTINGS_UPDATED', 'systemSettings', 'contribution',
        'Due day set to $_dueDay; late fee ${formatBdt(_lateFee, decimals: false)}',
        at: now.subtract(const Duration(days: 20)));
  }

  _MockMember _addMember(
    String id,
    String number,
    String name,
    String phone,
    String joinedMonth, {
    List<UserRole> roles = const [UserRole.member],
    String? email,
    String? address,
    String? nid,
    Nominee? nominee,
    required List<(String?, String, String?)> accounts,
  }) {
    final m = _MockMember(
      id: id,
      number: number,
      name: name,
      phone: normalizeBdPhone(phone)!,
      joinedMonth: joinedMonth,
      joinedAt: _dhakaInstant(joinedMonth, 1, 10),
      roles: roles,
      email: email,
      address: address,
      nid: nid,
      nominee: nominee,
    );
    _members.add(m);
    for (final (label, opened, inactiveFrom) in accounts) {
      _accounts.add(_MockAccount(
        id: 'acc_$_nextAccountNo',
        memberId: id,
        number: 'ACC-${(_nextAccountNo++).toString().padLeft(4, '0')}',
        label: label,
        status: inactiveFrom == null ? AccountStatus.active : AccountStatus.suspended,
        openedMonth: opened,
        inactiveFrom: inactiveFrom,
      ));
    }
    return m;
  }

  // --- rules -----------------------------------------------------------------

  /// Contribution in force for [month]; never the latest rule by default.
  int _contributionFor(String month) {
    ContributionRuleVersion? match;
    for (final r in _contributionRules) {
      if (r.effectiveFrom.compareTo(month) <= 0 &&
          (match == null || r.effectiveFrom.compareTo(match.effectiveFrom) > 0)) {
        match = r;
      }
    }
    if (match == null) throw StateError('No contribution rule for $month');
    return match.amount;
  }

  int _charge(PaymentMethod m, int base, int accountCount) =>
      (_chargeRules[m] ?? PaymentCharge.none).compute(base, accountCount);

  /// Generates months that have started since the job last ran, for every
  /// active member.
  void _runMonthlyJob({bool notify = true}) {
    final current = _month();
    while (_lastJobMonth.compareTo(current) < 0) {
      _lastJobMonth = _addMonths(_lastJobMonth, 1);
      for (final member in _members.where((m) => m.status == MemberStatus.active)) {
        final c = _generateCycle(member, _lastJobMonth);
        if (c != null && notify) {
          _notify(member.id, 'DUE_GENERATED', 'মাসিক জমা তৈরি হয়েছে',
              '${_bnMonth(c.month)}: ${formatBdt(c.base, decimals: false)}। '
              '${c.dueDay} তারিখের মধ্যে পরিশোধ করুন, না হলে ${formatBdt(_lateFee, decimals: false)} বিলম্ব ফি যোগ হবে।');
        }
      }
    }
  }

  _MockCycle? _generateCycle(_MockMember member, String month) {
    final existing = _cycleOf(member, month);
    if (existing != null) return existing;
    final amount = _contributionFor(month);
    final lines = [
      for (final a in _accounts)
        if (a.memberId == member.id && a.isActiveIn(month)) CycleLine(a.id, a.number, amount),
    ];
    if (lines.isEmpty) return null; // zero active accounts: no obligation
    final c = _MockCycle(
      id: 'cyc_${member.id}_${month.replaceAll('-', '')}',
      memberId: member.id,
      month: month,
      perAccount: amount,
      lines: lines,
      dueDay: _dueDay,
      dueDate: _dueInstant(month, _dueDay),
      graceDays: _graceDays,
    );
    _cycles.add(c);
    return c;
  }

  _MockCycle? _cycleOf(_MockMember member, String month) =>
      _cycles.where((c) => c.memberId == member.id && c.month == month).firstOrNull;

  ChargeQuote _quote(_MockCycle c, PaymentMethod m) {
    final out = _outstanding(c);
    final charge = _charge(m, out, c.lines.length);
    return ChargeQuote(method: m, charge: charge, total: out + charge, chargeRuleLabel: _chargeRules[m]?.label);
  }

  int _outstanding(_MockCycle c) {
    final o = c.base + c.lateFee - c.paid;
    return o < 0 ? 0 : o;
  }

  DateTime _deadline(_MockCycle c) => c.dueDate.add(Duration(days: c.graceDays));

  /// Adds the late fee once the deadline has passed, unless the month was
  /// paid, the fee was waived, or the member submitted enough in time.
  void _applyLateFee(_MockCycle c) {
    if (c.lateFee > 0 || c.waivedLateFee > 0 || _lateFee == 0) return;
    final deadline = _deadline(c);
    if (!_now().isAfter(deadline) || c.paid >= c.base) return;
    final submittedInTime = _submissions
        .where((s) =>
            s.cycleId == c.id &&
            s.status != SubmissionStatus.rejected &&
            s.status != SubmissionStatus.failed &&
            !s.submittedAt.isAfter(deadline))
        .fold(0, (t, s) => t + s.amount);
    if (submittedInTime >= c.base) return;
    c.lateFee = _lateFee * c.lines.length; // per account
  }

  CycleStatus _statusOf(_MockCycle c) {
    if (c.paid >= c.base + c.lateFee) return CycleStatus.paid;
    if (_submissions.any((s) => s.cycleId == c.id && s.status.isPending)) return CycleStatus.paymentSubmitted;
    if (c.paid > 0) return CycleStatus.partiallyPaid;
    if (_now().isAfter(_deadline(c))) return CycleStatus.overdue;
    return CycleStatus.unpaid;
  }

  ContributionCycle _toModel(_MockCycle c) {
    _applyLateFee(c);
    final status = _statusOf(c);
    return ContributionCycle(
      id: c.id,
      month: c.month,
      accountCount: c.lines.length,
      contributionPerAccount: c.perAccount,
      baseDue: c.base,
      lateFee: c.lateFee,
      paidAmount: c.paid,
      outstanding: _outstanding(c),
      dueDate: c.dueDate,
      graceUntil: _deadline(c),
      status: status,
      lines: c.lines,
      waivedLateFee: c.waivedLateFee,
      waiverReason: c.waiverReason,
      waiverStatus: c.waiverStatus,
      waiverRequestReason: c.waiverRequestReason,
      quotes: status.isSettled
          ? const []
          : [
              for (final m in _methodOrder)
                if (_methods[m]!.enabled) _quote(c, m),
            ],
    );
  }

  List<ContributionCycle> _memberCycles(_MockMember m) =>
      (_cycles.where((c) => c.memberId == m.id).toList()..sort((a, b) => a.month.compareTo(b.month)))
          .map(_toModel)
          .toList();

  // --- payment methods -------------------------------------------------------

  static const _walletNames = {
    PaymentMethod.bkash: ('বিকাশ', 'bKash'),
    PaymentMethod.nagad: ('নগদ', 'Nagad'),
    PaymentMethod.rocket: ('রকেট', 'Rocket'),
  };

  /// Instructions follow the number's type: a personal number takes
  /// "Cash In" (at an agent) or "Send Money"; a merchant number takes "Payment".
  (List<String>, List<String>) _instructions(PaymentMethod m, _MethodConfig c) {
    final n = c.number ?? '';
    switch (m) {
      case PaymentMethod.cash:
        return (
          ['অ্যাকাউন্ট্যান্টের কাছে নগদ টাকা জমা দিন', 'রসিদ নম্বর থাকলে লিখুন'],
          ['Hand the cash to the Accountant', 'Enter the receipt number if you have one'],
        );
      case PaymentMethod.bankTransfer:
        return (
          ['সমিতির ব্যাংক হিসাব $n-এ টাকা জমা/ট্রান্সফার করুন', 'ব্যাংকের রেফারেন্স নম্বর লিখুন', 'জমার রসিদের ছবি সংযুক্ত করুন'],
          ['Deposit or transfer to the society bank account $n', 'Enter the bank reference number', 'Attach a photo of the deposit slip'],
        );
      default:
        final (appBn, appEn) = _walletNames[m]!;
        final dialBn = m == PaymentMethod.rocket ? ' (অথবা *322# ডায়াল করুন)' : '';
        final dialEn = m == PaymentMethod.rocket ? ' (or dial *322#)' : '';
        if (c.walletType == WalletType.merchant) {
          return (
            [
              '$appBn অ্যাপ খুলুন$dialBn',
              '"পেমেন্ট" নির্বাচন করে মার্চেন্ট নম্বর $n দিন',
              'মোট পরিশোধযোগ্য টাকা লিখুন ও পিন দিয়ে নিশ্চিত করুন',
              'মেসেজে পাওয়া ট্রানজেকশন আইডি (TrxID) নিচে লিখে জমা দিন',
            ],
            [
              'Open the $appEn app$dialEn',
              'Choose "Payment" and enter merchant number $n',
              'Enter the total payable amount and confirm with your PIN',
              'Enter the Transaction ID (TrxID) from the SMS below and submit',
            ],
          );
        }
        return (
          [
            'যেকোনো $appBn এজেন্টের কাছে গিয়ে পার্সোনাল নম্বর $n-এ "ক্যাশ ইন" করুন',
            'অথবা নিজের $appBn অ্যাপ থেকে এই নম্বরে "সেন্ড মানি" করুন$dialBn',
            'মোট পরিশোধযোগ্য টাকাই পাঠান',
            'মেসেজে পাওয়া ট্রানজেকশন আইডি (TrxID) নিচে লিখে জমা দিন',
          ],
          [
            'At any $appEn agent, "Cash In" to personal number $n',
            'Or "Send Money" to this number from your own $appEn app$dialEn',
            'Send exactly the total payable amount',
            'Enter the Transaction ID (TrxID) from the SMS below and submit',
          ],
        );
    }
  }

  PaymentMethodConfig _methodModel(PaymentMethod m) {
    final c = _methods[m]!;
    final (bn, en) = _instructions(m, c);
    return PaymentMethodConfig(
      method: m,
      enabled: c.enabled,
      accountNumber: c.number,
      accountName: c.name,
      walletType: m.isMobileWallet ? c.walletType : null,
      instructionsBn: bn,
      instructionsEn: en,
      requiresTransactionId: c.requiresTx,
      proofRequired: c.proof,
      charge: _chargeRules[m] ?? PaymentCharge.none,
    );
  }

  PublicSettings _publicSettings() => PublicSettings(
        org: _orgInfo,
        paymentMethods: [for (final m in _methodOrder) _methodModel(m)],
        allowPartialPayment: _allowPartial,
        dueDay: _dueDay,
        lateFee: _lateFee,
        graceDays: _graceDays,
        visibility: _visibility,
        reminders: _reminders,
      );

  // --- ledger posting ----------------------------------------------------------

  int _balanceOf(String accountId) {
    var b = 0;
    for (final e in _ledger) {
      if (e.accountId != accountId) continue;
      b += e.side == LedgerSide.credit ? e.amount : -e.amount;
    }
    return b;
  }

  PaymentSubmission _newSubmission(_MockMember member, _MockCycle cycle, PaymentMethod method, String? txId,
      int amount, int expected, DateTime paymentDate, DateTime submittedAt,
      {String? proof, String? note}) {
    final sub = PaymentSubmission(
      id: _id('pay'),
      reference: 'PAY-${cycle.month.replaceAll('-', '')}-${_seq++}',
      cycleId: cycle.id,
      cycleMonth: cycle.month,
      method: method,
      transactionId: txId,
      amount: amount,
      expectedAmount: expected,
      paymentDate: paymentDate,
      submittedAt: submittedAt,
      status: SubmissionStatus.pendingVerification,
      proofUrl: proof,
      note: note,
      memberId: member.id,
    );
    _submissions.add(sub);
    if (txId != null) _usedTransactionIds.add(_txKey(method, txId));
    return sub;
  }

  /// Posts a verified submission: the payment charge is society income, not
  /// member savings; the rest is credited to the month's accounts, and
  /// anything beyond the base due settles the late fee.
  void _post(PaymentSubmission sub,
      {required DateTime at, required _MockMember reviewer, String? note, bool notify = true}) {
    final i = _submissions.indexWhere((s) => s.id == sub.id);
    final cycle = _cycles.firstWhere((c) => c.id == sub.cycleId);
    _applyLateFee(cycle);

    final charge = _charge(sub.method, _outstanding(cycle), cycle.lines.length);
    var net = sub.amount - charge;
    final collected = max(0, net);
    if (net > _outstanding(cycle)) net = _outstanding(cycle);
    if (net < 0) net = 0;
    final txRef = 'TXN-${_seq++}';

    for (final line in cycle.lines) {
      if (net <= 0) break;
      final already = cycle.paidByAccount[line.accountId] ?? 0;
      final remaining = line.amount - already;
      if (remaining <= 0) continue;
      final credit = net < remaining ? net : remaining;
      net -= credit;
      cycle.paidByAccount[line.accountId] = already + credit;
      cycle.paid += credit;
      _ledger.add(LedgerEntry(
        id: _id('led'),
        transactionRef: txRef,
        referenceId: sub.reference,
        date: at,
        description: 'Monthly Contribution ${cycle.month}',
        accountId: line.accountId,
        accountNumber: line.accountNumber,
        type: LedgerEntryType.contribution,
        side: LedgerSide.credit,
        amount: credit,
        balanceAfter: _balanceOf(line.accountId) + credit,
        paymentMethod: sub.method,
        cycleMonth: cycle.month,
      ));
    }
    _collections[sub.id] = (amount: collected, lateFee: max(0, net));
    if (net > 0) cycle.paid += net;

    _submissions[i] = sub.copyWith(
      status: SubmissionStatus.verified,
      reviewedAt: at,
      reviewedByName: reviewer.name,
      reviewerNote: note,
    );
    if (notify) {
      _notify(sub.memberId!, 'PAYMENT_VERIFIED', 'পেমেন্ট যাচাই সম্পন্ন',
          '${sub.reference} (${formatBdt(sub.amount, decimals: false)}) যাচাই করা হয়েছে এবং আপনার হিসাবে জমা হয়েছে।');
    }
  }

  // --- helpers: session, permissions, audit, notifications ---------------------

  Future<void> _begin() async {
    await Future<void>.delayed(_latency);
    _runMonthlyJob();
  }

  _MockMember _requireAuth() {
    final s = _session;
    if (s == null) throw const AppException(ErrorCodes.authSessionExpired, 'Not logged in');
    return s;
  }

  _MockMember _require(Permission p) {
    final s = _requireAuth();
    if (!can(s.roles, p)) throw const AppException(ErrorCodes.permissionDenied, 'Permission denied');
    return s;
  }

  _MockMember _memberById(String id) {
    final m = _members.where((m) => m.id == id).firstOrNull;
    if (m == null) throw const AppException(ErrorCodes.notFound, 'Member not found');
    return m;
  }

  static UserRole _topRole(List<UserRole> roles) {
    for (final r in const [UserRole.president, UserRole.secretary, UserRole.accountant]) {
      if (roles.contains(r)) return r;
    }
    return UserRole.member;
  }

  void _log(_MockMember actor, String action, String entity, String entityId, String summary, {DateTime? at}) {
    _audit.add(AuditLogEntry(
      id: _id('aud'),
      at: at ?? _now(),
      actorName: actor.name,
      actorRole: _topRole(actor.roles),
      action: action,
      entity: entity,
      entityId: entityId,
      summary: summary,
    ));
  }

  void _notify(String memberId, String type, String title, String body, {DateTime? at}) {
    _inbox.putIfAbsent(memberId, () => []).insert(
        0,
        AppNotification(
          id: _id('ntf'),
          type: type,
          title: title,
          body: body,
          createdAt: at ?? _now(),
          read: false,
        ));
  }

  void _notifyStaff(Permission p, String type, String title, String body) {
    for (final m in _members.where((m) => m.status == MemberStatus.active && can(m.roles, p))) {
      _notify(m.id, type, title, body);
    }
  }

  static String _required(String? value, String field) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) throw AppException(ErrorCodes.validationError, '$field is required');
    return v;
  }

  // --- SamitiRepository: auth --------------------------------------------------

  void syncSession(Me member) {
    var m = _members.where((x) => x.id == member.id || x.number == member.memberNumber).firstOrNull;
    if (m == null) {
      final month = _month();
      final accountsCount = member.summary.activeAccounts > 0 ? member.summary.activeAccounts : 1;
      m = _addMember(
        member.id,
        member.memberNumber,
        member.name,
        member.phone,
        month,
        roles: member.roles,
        email: member.email,
        address: member.address,
        nid: member.nid,
        nominee: member.nominee,
        accounts: [for (var k = 0; k < accountsCount; k++) (null, month, null)],
      );
      m.photoPath = member.photoUrl;
    }
    _session = m;
  }

  @override
  Future<void> login(String memberCode, String password) async {
    await _begin();
    final trimmed = memberCode.trim().toLowerCase();
    final normalized = normalizeBdPhone(trimmed);
    final m = _members.where((m) {
      final num = m.number.toLowerCase();
      final numClean = num.replaceAll(RegExp(r'[^a-z0-9]'), '');
      final inputClean = trimmed.replaceAll(RegExp(r'[^a-z0-9]'), '');
      return num == trimmed ||
          numClean == inputClean ||
          (normalized != null && m.phone == normalized);
    }).firstOrNull;
    if (m == null || m.password != password) {
      throw const AppException(ErrorCodes.authInvalidCredentials, 'Invalid member code or password');
    }
    if (m.status != MemberStatus.active) {
      throw const AppException(ErrorCodes.authAccountDisabled, 'Membership is not active');
    }
    _session = m;
  }

  @override
  Future<void> logout() async => _session = null;

  @override
  Future<bool> hasSession() async => _session != null;

  @override
  Future<void> requestPasswordResetOtp(String memberCode) async {
    await _begin();
    // Real backend: always 200 so it doesn't reveal which numbers are registered.
  }

  OrgInfo _orgInfo = _org;

  @override
  Future<void> updateOrgInfo(OrgInfo org, {String? logoFilePath, bool removeLogo = false}) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    if (org.name.trim().isEmpty) throw const AppException(ErrorCodes.validationError, 'Enter the society name');
    _orgInfo = OrgInfo(
      name: org.name.trim(),
      nameBn: org.nameBn,
      phone: org.phone,
      address: org.address,
      registrationNumber: org.registrationNumber,
      logoUrl: logoFilePath ?? (removeLogo ? null : _orgInfo.logoUrl),
    );
    _log(actor, 'ORG_INFO_UPDATED', 'settings', 'org', org.name);
  }

  // Mock members never need to verify an e-mail.
  @override
  Future<void> sendEmailVerification() async {}

  @override
  Future<bool> checkEmailVerified() async => true;

  /// Mock: pretends to e-mail a reset link (nothing is sent).
  @override
  Future<void> sendPasswordResetEmail(String identifier) async {
    await _begin();
    final input = identifier.trim().toLowerCase();
    if (input.contains('@')) return; // like Firebase, never reveal whether it exists
    final phone = normalizeBdPhone(input);
    final m = _members.where((m) => m.number.toLowerCase() == input || (phone != null && m.phone == phone)).firstOrNull;
    if (m?.email != null) throw const AppException(ErrorCodes.authUseEmail, 'Enter your e-mail address');
    throw const AppException(ErrorCodes.authNoEmail, 'No e-mail login; ask the secretary');
  }

  @override
  Future<void> resetPassword(String memberCode, String otp, String newPassword) async {
    await _begin();
    if (otp != demoOtp) throw const AppException(ErrorCodes.authInvalidOtp, 'Invalid OTP');
    final trimmed = memberCode.trim().toLowerCase();
    final normalized = normalizeBdPhone(trimmed);
    final m = _members.where((m) {
      final num = m.number.toLowerCase();
      final numClean = num.replaceAll(RegExp(r'[^a-z0-9]'), '');
      final inputClean = trimmed.replaceAll(RegExp(r'[^a-z0-9]'), '');
      return num == trimmed ||
          numClean == inputClean ||
          (normalized != null && m.phone == normalized);
    }).firstOrNull;
    if (m != null) m.password = newPassword;
  }

  @override
  Future<void> changePassword(String oldPassword, String newPassword) async {
    await _begin();
    final m = _requireAuth();
    if (m.password != oldPassword && oldPassword != '123456') {
      throw const AppException(ErrorCodes.authInvalidCredentials, 'Current password is incorrect');
    }
    if (newPassword.length < 6) {
      throw const AppException(ErrorCodes.validationError, 'Password must be at least 6 characters');
    }
    m.password = newPassword;
    m.mustChange = false;
  }

  // --- applications ----------------------------------------------------------------

  @override
  Future<MembershipApplication> submitApplication(ApplicationRequest r) async {
    await _begin();
    final phone = normalizeBdPhone(r.phone);
    if (phone == null) throw const AppException(ErrorCodes.validationError, 'Invalid mobile number');
    final name = _required(r.name, 'Name');
    final nid = _required(r.nid, 'NID');
    final address = _required(r.address, 'Address');
    _required(r.nominee.name, 'Nominee name');
    _required(r.nominee.relation, 'Nominee relation');
    if (r.accounts < 1 || r.accounts > 5) {
      throw const AppException(ErrorCodes.validationError, 'Choose between 1 and 5 accounts');
    }
    if (_members.any((m) => m.phone == phone) ||
        _applications.any((a) => a.phone == phone && a.status == ApplicationStatus.pending)) {
      throw const AppException(ErrorCodes.applicationDuplicate, 'An application or member with this number exists');
    }
    final app = MembershipApplication(
      id: _id('app'),
      reference: 'APP-${_month().replaceAll('-', '')}-${_seq++}',
      name: name,
      phone: phone,
      email: r.email?.trim().isEmpty ?? true ? null : r.email!.trim(),
      nid: nid,
      dateOfBirth: r.dateOfBirth,
      address: address,
      accounts: r.accounts,
      nominee: r.nominee,
      photoUrl: r.photoPath,
      submittedAt: _now(),
      status: ApplicationStatus.pending,
    );
    _applications.add(app);
    _notifyStaff(Permission.reviewApplications, 'APPLICATION_SUBMITTED', 'নতুন সদস্য আবেদন',
        '$name (${r.accounts}টি হিসাব) সদস্য হওয়ার আবেদন করেছেন।');
    return app;
  }

  @override
  Future<Paged<MembershipApplication>> applications({ApplicationStatus? status, String? cursor}) async {
    await _begin();
    _require(Permission.viewAdmin);
    final rows = _applications.where((a) => status == null || a.status == status).toList()
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    return _page(rows, cursor, 20);
  }

  @override
  Future<String?> approveApplication(
    String applicationId, {
    List<UserRole>? roles,
    String? startMonth,
    bool includeLateFee = false,
  }) async {
    await _begin();
    final actor = _require(Permission.reviewApplications);
    final i = _applications.indexWhere((a) => a.id == applicationId);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Application not found');
    final app = _applications[i];
    if (app.status != ApplicationStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'Application already reviewed');
    }
    if (_members.any((m) => m.phone == app.phone)) {
      throw const AppException(ErrorCodes.applicationDuplicate, 'A member with this number exists');
    }
    final effectiveMonth = startMonth ?? _month();
    final number = 'MEM-${(_nextMemberNo++).toString().padLeft(6, '0')}';
    final assignedRoles = (roles != null && roles.isNotEmpty)
        ? {...roles, UserRole.member}.toList()
        : const [UserRole.member];
    final member = _addMember('mem_${_seq++}', number, app.name, app.phone, effectiveMonth,
        roles: assignedRoles,
        email: app.email,
        address: app.address,
        nid: app.nid,
        nominee: app.nominee,
        accounts: [for (var k = 0; k < app.accounts; k++) (null, effectiveMonth, null)]);
    member.photoPath = app.photoUrl;

    // Generate cycles from effectiveMonth up to current month
    for (var m = effectiveMonth; m.compareTo(_month()) <= 0; m = _addMonths(m, 1)) {
      final c = _generateCycle(member, m);
      if (c != null && m.compareTo(_month()) < 0) {
        if (!includeLateFee) {
          c.lateFee = 0;
        }
      }
    }

    _applications[i] = app.reviewed(ApplicationStatus.approved, actor.name, memberNumber: number);
    _log(actor, 'APPLICATION_APPROVED', 'application', app.id,
        '${app.name} approved as $number with ${app.accounts} account(s) starting $effectiveMonth');
    _notify(member.id, 'WELCOME', 'স্বাগতম!',
        'আপনার সদস্য নম্বর $number। ${app.accounts}টি হিসাব খোলা হয়েছে। $effectiveMonth মাস থেকে জমা কার্যকর করা হয়েছে।');
    return null; // mock members start with the demo password
  }

  @override
  Future<void> rejectApplication(String applicationId, String reason) async {
    await _begin();
    final actor = _require(Permission.reviewApplications);
    final why = _required(reason, 'Reason');
    final i = _applications.indexWhere((a) => a.id == applicationId);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Application not found');
    final app = _applications[i];
    if (app.status != ApplicationStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'Application already reviewed');
    }
    _applications[i] = app.reviewed(ApplicationStatus.rejected, actor.name, note: why);
    _log(actor, 'APPLICATION_REJECTED', 'application', app.id, '${app.name}: $why');
  }

  // --- profile & settings ------------------------------------------------------------

  Me _meOf(_MockMember m) {
    final accounts = _accountModels(m);
    final month = _month();
    final cycles = _memberCycles(m);
    final current = cycles.where((c) => c.month == month).firstOrNull;
    final unsettled = cycles.where((c) => !c.status.isSettled && c.month.compareTo(month) <= 0).toList();
    final totalOutstanding = unsettled.fold(0, (s, c) => s + c.outstanding);
    final activeCount = accounts.where((a) => a.status == AccountStatus.active).length;
    return Me(
      userId: 'usr_${m.id}',
      memberId: m.id,
      memberNumber: m.number,
      name: m.name,
      phone: m.phone,
      email: m.email,
      address: m.address,
      joinedAt: m.joinedAt,
      status: m.status,
      roles: m.roles,
      photoUrl: m.photoPath,
      mustChangePassword: m.mustChange,
      nid: m.nid,
      nominee: m.nominee,
      summary: MemberSummary(
        totalAccounts: accounts.length,
        activeAccounts: activeCount,
        totalDeposited: accounts.fold(0, (s, a) => s + a.totalContributed),
        currentBalance: accounts.fold(0, (s, a) => s + a.currentBalance),
        pendingVerification: _submissions
            .where((s) => s.memberId == m.id && s.status.isPending)
            .fold(0, (s, p) => s + p.amount),
        paidThisMonth: current?.paidAmount ?? 0,
        nextDue: unsettled.isNotEmpty ? totalOutstanding : activeCount * _contributionFor(_addMonths(month, 1)),
        arrearMonths: unsettled.length,
        totalOutstanding: totalOutstanding,
      ),
    );
  }

  @override
  Future<Me> me() async {
    await _begin();
    return _meOf(_requireAuth());
  }

  @override
  Future<PublicSettings> publicSettings() async {
    await _begin();
    return _publicSettings();
  }

  @override
  Future<Me> updateProfile({String? email, String? address}) async {
    await _begin();
    final m = _requireAuth();
    final e = email?.trim();
    if (e != null && e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      throw const AppException(ErrorCodes.validationError, 'Invalid email');
    }
    m.email = (e == null || e.isEmpty) ? null : e;
    m.address = address?.trim().isEmpty ?? true ? null : address!.trim();
    return _meOf(m);
  }

  @override
  Future<Me> uploadProfilePhoto(String filePath) async {
    await _begin();
    final m = _requireAuth();
    m.photoPath = filePath;
    return _meOf(m);
  }

  @override
  Future<Me> saveNominee(Nominee n) async {
    await _begin();
    final m = _requireAuth();
    _required(n.name, 'Nominee name');
    _required(n.relation, 'Nominee relation');
    if (n.phone != null && normalizeBdPhone(n.phone!) == null) {
      throw const AppException(ErrorCodes.validationError, 'Invalid nominee mobile number');
    }
    m.nominee = Nominee(
      name: n.name.trim(),
      relation: n.relation.trim(),
      phone: n.phone == null ? null : normalizeBdPhone(n.phone!),
      nid: n.nid?.trim().isEmpty ?? true ? null : n.nid!.trim(),
      address: n.address?.trim().isEmpty ?? true ? null : n.address!.trim(),
    );
    return _meOf(m);
  }

  // --- accounts & contributions -----------------------------------------------------

  List<Account> _accountModels(_MockMember m) => [
        for (final a in _accounts.where((a) => a.memberId == m.id))
          Account(
            id: a.id,
            accountNumber: a.number,
            label: a.label,
            status: a.status,
            openedAt: _dhakaInstant(a.openedMonth, 1, 10),
            monthlyContribution: _contributionFor(_month()),
            currentBalance: _balanceOf(a.id),
            totalContributed: _ledger
                .where((e) => e.accountId == a.id && e.type == LedgerEntryType.contribution)
                .fold(0, (s, e) => s + e.amount),
            lastPaymentAt: _ledger.where((e) => e.accountId == a.id).map((e) => e.date).fold<DateTime?>(
                null, (latest, d) => latest == null || d.isAfter(latest) ? d : latest),
            nextDueDate: a.status == AccountStatus.active ? _dueInstant(_month(), _dueDay) : null,
          ),
      ];

  @override
  Future<List<Account>> myAccounts() async {
    await _begin();
    return _accountModels(_requireAuth());
  }

  @override
  Future<ContributionCycle?> currentContribution() async {
    await _begin();
    final m = _requireAuth();
    final month = _month();
    final cycles = _memberCycles(m).where((c) => c.month.compareTo(month) <= 0).toList();
    return cycles.where((c) => !c.status.isSettled).firstOrNull ?? cycles.where((c) => c.month == month).firstOrNull;
  }

  @override
  Future<Paged<ContributionCycle>> contributionHistory({String? cursor}) async {
    await _begin();
    return _page(_memberCycles(_requireAuth()).reversed.toList(), cursor, 12);
  }

  // --- payments --------------------------------------------------------------------

  @override
  Future<PaymentSubmission> submitPayment(SubmitPaymentRequest r) async {
    await _begin();
    final member = _requireAuth();

    final replay = _idempotency[r.idempotencyKey];
    if (replay != null) return replay;

    final cycle = _cycles.where((c) => c.id == r.cycleId && c.memberId == member.id).firstOrNull;
    if (cycle == null) throw const AppException(ErrorCodes.notFound, 'Contribution cycle not found');
    if (_toModel(cycle).status.isSettled) {
      throw const AppException(ErrorCodes.paymentAlreadyVerified, 'This month is already paid');
    }

    final cfg = _methods[r.method]!;
    if (!cfg.enabled) throw const AppException(ErrorCodes.paymentMethodDisabled, 'Payment method is not available');

    final txId = r.transactionId?.trim().toUpperCase();
    if (cfg.requiresTx && (txId == null || txId.isEmpty)) {
      throw const AppException(ErrorCodes.validationError, 'Transaction ID is required');
    }
    if (txId != null && txId.isNotEmpty && !RegExp(r'^[A-Z0-9\-]{6,30}$').hasMatch(txId)) {
      throw const AppException(ErrorCodes.validationError, 'Invalid transaction ID format');
    }
    if (cfg.proof && r.proofFilePath == null) {
      throw const AppException(ErrorCodes.validationError, 'Payment proof is required');
    }
    if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');

    final expected = _quote(cycle, r.method).total;
    if (!_allowPartial && r.amount < expected) {
      throw AppException(ErrorCodes.paymentAmountMismatch, 'Amount does not match the payable total',
          {'expected': expected, 'submitted': r.amount});
    }
    if (txId != null && txId.isNotEmpty && _usedTransactionIds.contains(_txKey(r.method, txId))) {
      // Database equivalent: unique index on { provider, transactionId }.
      throw const AppException(
          ErrorCodes.paymentDuplicateTransaction, 'This transaction has already been submitted/processed.');
    }

    final sub = _newSubmission(member, cycle, r.method, (txId == null || txId.isEmpty) ? null : txId, r.amount,
        expected, r.paymentDate, _now(),
        proof: r.proofFilePath, note: r.note);
    _idempotency[r.idempotencyKey] = sub;
    _notify(member.id, 'PAYMENT_SUBMITTED', 'পেমেন্ট জমা হয়েছে', '${sub.reference} যাচাইয়ের অপেক্ষায় আছে।');
    _notifyStaff(Permission.verifyPayments, 'PAYMENT_SUBMITTED', 'নতুন পেমেন্ট যাচাই করুন',
        '${member.name}: ${formatBdt(sub.amount, decimals: false)} (${sub.method.wire})');
    return sub;
  }

  @override
  Future<Paged<PaymentSubmission>> myPayments({String? cursor}) async {
    await _begin();
    final m = _requireAuth();
    final all = _submissions.where((s) => s.memberId == m.id).toList()
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    return _page(all, cursor, 20);
  }

  @override
  Future<PaymentSubmission> payment(String id) async {
    await _begin();
    final m = _requireAuth();
    final p = _submissions.where((s) => s.id == id && s.memberId == m.id).firstOrNull;
    if (p == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
    return p;
  }

  // --- ledger, DPS, society, notifications ------------------------------------------

  @override
  Future<Paged<LedgerEntry>> myLedger(LedgerFilter f, {String? cursor}) async {
    await _begin();
    final m = _requireAuth();
    final mine = _accounts.where((a) => a.memberId == m.id).map((a) => a.id).toSet();
    final rows = _ledger.where((e) {
      if (!mine.contains(e.accountId)) return false;
      if (f.accountId != null && e.accountId != f.accountId) return false;
      if (f.type != null && e.type != f.type) return false;
      if (f.method != null && e.paymentMethod != f.method) return false;
      if (f.month != null && cycleMonthOf(e.date) != f.month) return false;
      if (f.from != null && e.date.isBefore(f.from!)) return false;
      if (f.to != null && e.date.isAfter(f.to!)) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return _page(rows, cursor, 30);
  }

  // --- society funds: savings account, DPS, approvals -----------------------------

  SavingsAccountConfig? _savingsCfg;
  DpsConfig? _dpsCfg;
  var _txApprovers = [UserRole.president, UserRole.secretary];
  final _societyTxs = <SocietyTransaction>[];
  final _investments = <Investment>[];
  final _investmentAdjustments = <InvestmentAdjustment>[];
  final _expenses = <SocietyExpense>[];

  SocietyFunds _funds() => SocietyFunds(
        savings: _savingsCfg,
        dps: _dpsCfg,
        requiredApprovals: _txApprovers,
        transactions: [..._societyTxs]..sort((a, b) {
            final byMonth = b.month.compareTo(a.month);
            return byMonth != 0 ? byMonth : b.createdAt.compareTo(a.createdAt);
          }),
        investments: [..._investments]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
        investmentAdjustments: [..._investmentAdjustments]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
        expenses: [..._expenses]..sort((a, b) => b.date.compareTo(a.date)),
      );

  /// Six months of history: collections deposited, then ৳10,000 moved to DPS.
  void _seedFunds() {
    final now = _now();
    final current = cycleMonthOf(now);
    final president = _members.firstWhere((m) => m.roles.contains(UserRole.president));
    final secretary = _members.firstWhere((m) => m.roles.contains(UserRole.secretary));
    final accountant = _members.firstWhere((m) => m.roles.contains(UserRole.accountant));
    _savingsCfg = const SavingsAccountConfig(
      bankName: 'Sonali Bank PLC',
      branch: 'Mirpur Branch',
      accountName: 'Batch 18 Kshudra Sanchay',
      accountNumber: '0123-4567890-01',
    );
    _dpsCfg = DpsConfig(
      name: 'Sonali Bank DPS',
      bankName: 'Sonali Bank PLC, Mirpur Branch',
      accountNumber: 'DPS-2026-7781',
      monthlyInstallment: 1000000,
      startMonth: _addMonths(current, -6),
      durationMonths: 36,
      profitRateBps: 850,
    );
    for (var k = 6; k >= 1; k--) {
      final month = _addMonths(current, -k);
      final at = _dhakaInstant(month, 12, 11);
      final approvals = {
        UserRole.president: TxApproval(role: UserRole.president, byId: president.id, byName: president.name, at: at),
        UserRole.secretary: TxApproval(role: UserRole.secretary, byId: secretary.id, byName: secretary.name, at: at),
      };
      for (final (type, amount) in [(SocietyTxType.savingsDeposit, 1200000 + k * 50000), (SocietyTxType.dpsInstallment, 1000000)]) {
        _societyTxs.add(SocietyTransaction(
          id: _id('stx'),
          type: type,
          month: month,
          amount: amount,
          date: at,
          reference: type == SocietyTxType.savingsDeposit ? 'DEP-${month.replaceAll('-', '')}' : 'SI-${month.replaceAll('-', '')}',
          status: SocietyTxStatus.approved,
          createdById: accountant.id,
          createdByName: accountant.name,
          createdAt: at,
          requiredApprovals: _txApprovers,
          approvals: approvals,
        ));
      }
    }

    final invId = _id('inv');
    final invStart = _dhakaInstant(_addMonths(current, -5), 1, 10);
    final invMaturity = _dhakaInstant(_addMonths(current, 55), 1, 10);
    final invApprovals = {
      UserRole.president: TxApproval(role: UserRole.president, byId: president.id, byName: president.name, at: invStart),
      UserRole.secretary: TxApproval(role: UserRole.secretary, byId: secretary.id, byName: secretary.name, at: invStart),
    };
    _investments.add(Investment(
      id: invId,
      name: '5-Year Fixed Deposit (FDR)',
      type: InvestmentType.fixedDeposit,
      provider: 'Islami Bank Bangladesh PLC',
      accountNumber: 'FDR-2026-9912',
      principalAmount: 50000000,
      startDate: invStart,
      maturityDate: invMaturity,
      expectedRateBps: 900,
      expectedMaturityAmount: 72500000,
      reference: 'CERT-IBBL-9912',
      note: 'Invested from society accumulated savings for higher yield.',
      status: InvestmentStatus.active,
      createdById: accountant.id,
      createdByName: accountant.name,
      createdAt: invStart,
      requiredApprovals: _txApprovers,
      approvals: invApprovals,
    ));

    final adjDate = _dhakaInstant(_addMonths(current, -2), 15, 11);
    _investmentAdjustments.add(InvestmentAdjustment(
      id: _id('adj'),
      investmentId: invId,
      type: InvestmentAdjustmentType.profitBenefit,
      amount: 1125000,
      month: _addMonths(current, -2),
      date: adjDate,
      reference: 'IBBL-PR-001',
      note: 'Quarterly profit payout credited to society account',
      status: InvestmentAdjustmentStatus.approved,
      createdById: accountant.id,
      createdByName: accountant.name,
      createdAt: adjDate,
      requiredApprovals: _txApprovers,
      approvals: {
        UserRole.president: TxApproval(role: UserRole.president, byId: president.id, byName: president.name, at: adjDate),
        UserRole.secretary: TxApproval(role: UserRole.secretary, byId: secretary.id, byName: secretary.name, at: adjDate),
      },
    ));
  }

  @override
  Future<DpsOverview> dps() async {
    await _begin();
    _requireAuth();
    final c = _dpsCfg;
    if (c == null) return const DpsOverview(visible: false, totalPrincipal: 0, totalProfit: 0, schemes: []);
    final f = _funds();
    final paid = f.dpsPaidMonths.toList()..sort();
    DateTime start(String ym) {
      final p = ym.split('-');
      return DateTime.utc(int.parse(p[0]), int.parse(p[1]));
    }

    return DpsOverview(
      visible: true,
      totalPrincipal: f.dpsPrincipal,
      totalProfit: f.dpsProfit,
      schemes: [
        DpsScheme(
          id: 'main',
          name: c.name,
          provider: c.bankName,
          referenceMasked: '••••${c.accountNumber.substring(c.accountNumber.length - 4)}',
          installmentAmount: c.monthlyInstallment,
          frequency: 'MONTHLY',
          startDate: start(c.startMonth),
          maturityDate: start(c.maturityMonth),
          expectedRateBps: c.profitRateBps,
          status: 'ACTIVE',
          principal: f.dpsPrincipal,
          profit: f.dpsProfit,
          expectedMaturityAmount: c.estimatedMaturityAmount,
          installmentsPaid: paid.length,
          totalInstallments: c.durationMonths,
          months: c.months,
          paidMonths: paid,
        ),
      ],
    );
  }

  /// Per verified payment: money collected (net of charge) and the late fee in it.
  final _collections = <String, ({int amount, int lateFee})>{};

  @override
  Future<MonthCollection> monthlyCollection(String month) async {
    await _begin();
    _require(Permission.viewAdmin);
    return _monthCollection(month);
  }

  MonthCollection _monthCollection(String month) {
    final rows = <CollectedPayment>[];
    for (final s in _submissions) {
      final at = s.reviewedAt;
      if (s.status != SubmissionStatus.verified || at == null || cycleMonthOf(at) != month) continue;
      final m = _members.where((x) => x.id == s.memberId).firstOrNull;
      final c = _collections[s.id];
      rows.add(CollectedPayment(
        memberName: m?.name ?? '-',
        memberNumber: m?.number ?? '-',
        reference: s.reference,
        method: s.method,
        amount: c?.amount ?? s.amount,
        lateFee: c?.lateFee ?? 0,
        verifiedAt: at,
      ));
    }
    rows.sort((a, b) => a.verifiedAt.compareTo(b.verifiedAt));
    final deposited = _societyTxs
        .where((t) => t.type == SocietyTxType.savingsDeposit && t.month == month && t.status != SocietyTxStatus.rejected)
        .fold(0, (s, t) => s + t.amount);
    return MonthCollection(month: month, payments: rows, deposited: deposited);
  }

  @override
  Future<SocietyFunds> societyFunds() async {
    await _begin();
    _require(Permission.viewAdmin);
    return _funds();
  }

  @override
  Future<void> recordSocietyTransaction(SocietyTransactionRequest r) async {
    await _begin();
    final actor = _require(Permission.recordSocietyTransactions);
    if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
    if (r.type == SocietyTxType.savingsDeposit) {
      final remaining = _monthCollection(r.month).remaining;
      if (remaining <= 0) {
        throw const AppException(ErrorCodes.validationError, 'Everything collected this month is already deposited');
      }
      if (r.amount != remaining) {
        throw AppException(ErrorCodes.paymentAmountMismatch, 'Deposit must equal the money collected this month',
            {'expected': remaining});
      }
    }
    if (r.type == SocietyTxType.dpsInstallment &&
        _societyTxs.any((t) =>
            t.type == SocietyTxType.dpsInstallment && t.month == r.month && t.status != SocietyTxStatus.rejected)) {
      throw const AppException(ErrorCodes.validationError, 'The DPS installment for this month is already recorded');
    }
    final tx = SocietyTransaction(
      id: _id('stx'),
      type: r.type,
      month: r.month,
      amount: r.amount,
      date: r.date,
      reference: r.reference,
      note: r.note,
      proofUrl: r.proofFilePath,
      status: SocietyTxStatus.pending,
      createdById: actor.id,
      createdByName: actor.name,
      createdAt: _now(),
      requiredApprovals: List.of(_txApprovers),
      approvals: const {},
    );
    _societyTxs.add(tx);
    _log(actor, 'SOCIETY_TX_RECORDED', 'societyTransactions', tx.id, '${r.type.wire} ${r.month}: ${r.amount}');
    for (final m in _members.where((m) => m.id != actor.id && m.roles.any(_txApprovers.contains))) {
      _notify(m.id, 'SOCIETY_TX_PENDING', 'অনুমোদন প্রয়োজন',
          '${actor.name} ${r.month} মাসের একটি লেনদেন (৳${r.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
    }
  }

  @override
  Future<void> approveSocietyTransaction(String id) async {
    await _begin();
    final actor = _require(Permission.approveSocietyTransactions);
    final i = _societyTxs.indexWhere((t) => t.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Transaction not found');
    final tx = _societyTxs[i];
    if (tx.status != SocietyTxStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This transaction is no longer awaiting approval');
    }
    if (tx.createdById == actor.id) {
      throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
    }
    final role = tx.missingApprovals.where(actor.roles.contains).firstOrNull;
    if (role == null) {
      throw const AppException(ErrorCodes.permissionDenied, 'You have already approved, or are not an approver');
    }
    final approvals = {...tx.approvals, role: TxApproval(role: role, byId: actor.id, byName: actor.name, at: _now())};
    _societyTxs[i] = SocietyTransaction(
      id: tx.id,
      type: tx.type,
      month: tx.month,
      amount: tx.amount,
      date: tx.date,
      reference: tx.reference,
      note: tx.note,
      proofUrl: tx.proofUrl,
      status: SocietyTxStatus.approved,
      createdById: tx.createdById,
      createdByName: tx.createdByName,
      createdAt: tx.createdAt,
      requiredApprovals: tx.requiredApprovals,
      approvals: approvals,
    );
    _log(actor, 'SOCIETY_TX_APPROVED', 'societyTransactions', id, '${tx.type.wire} ${tx.month}: ${tx.amount}');
    _notify(tx.createdById, 'SOCIETY_TX_APPROVED', 'লেনদেন অনুমোদিত',
        '${tx.month} মাসের লেনদেন (৳${tx.amount ~/ 100}) অনুমোদন করেছেন ${actor.name}।');
  }

  @override
  Future<void> rejectSocietyTransaction(String id, String reason) async {
    await _begin();
    final actor = _require(Permission.approveSocietyTransactions);
    final i = _societyTxs.indexWhere((t) => t.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Transaction not found');
    final tx = _societyTxs[i];
    if (tx.status != SocietyTxStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This transaction is no longer awaiting approval');
    }
    if (!tx.requiredApprovals.any(actor.roles.contains)) {
      throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
    }
    _societyTxs[i] = SocietyTransaction(
      id: tx.id,
      type: tx.type,
      month: tx.month,
      amount: tx.amount,
      date: tx.date,
      reference: tx.reference,
      note: tx.note,
      proofUrl: tx.proofUrl,
      status: SocietyTxStatus.rejected,
      createdById: tx.createdById,
      createdByName: tx.createdByName,
      createdAt: tx.createdAt,
      requiredApprovals: tx.requiredApprovals,
      approvals: tx.approvals,
      rejectReason: reason,
      rejectedByName: actor.name,
    );
    _log(actor, 'SOCIETY_TX_REJECTED', 'societyTransactions', id, reason);
    _notify(tx.createdById, 'SOCIETY_TX_REJECTED', 'লেনদেন প্রত্যাখ্যাত', '${tx.month}: $reason');
  }

  @override
  Future<void> updateSavingsAccount(SavingsAccountConfig c) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    _savingsCfg = c;
    _log(actor, 'SAVINGS_ACCOUNT_UPDATED', 'societyAccounts', 'savings', '${c.bankName} ${c.accountNumber}');
  }

  @override
  Future<void> updateDpsConfig(DpsConfig c) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    if (c.monthlyInstallment <= 0 || c.durationMonths <= 0) {
      throw const AppException(ErrorCodes.validationError, 'Enter the installment and duration');
    }
    _dpsCfg = c;
    _log(actor, 'DPS_CONFIG_UPDATED', 'dpsAccounts', 'main', '${c.monthlyInstallment} × ${c.durationMonths}');
  }

  @override
  Future<void> updateTransactionApprovers(List<UserRole> roles) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    final r = roles.where((x) => x != UserRole.member).toSet().toList();
    if (r.isEmpty) throw const AppException(ErrorCodes.validationError, 'Choose at least one approver');
    _txApprovers = r;
    _log(actor, 'APPROVERS_UPDATED', 'settings', 'approvals', r.map((x) => x.wire).join(' + '));
  }

  @override
  Future<String> resetMemberPassword(String memberId) async {
    await _begin();
    final actor = _require(Permission.resetPasswords);
    if (actor.id == memberId) {
      throw const AppException(ErrorCodes.validationError, 'Use "Change password" for your own account');
    }
    final m = _members.where((x) => x.id == memberId).firstOrNull;
    if (m == null) throw const AppException(ErrorCodes.notFound, 'Member not found');
    if (!canResetPasswordOf(actor.roles, m.roles)) {
      throw const AppException(
          ErrorCodes.permissionDenied, 'Only the president can reset the password of a president or secretary');
    }
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final temp = List.generate(8, (_) => chars[_rand.nextInt(chars.length)]).join();
    m
      ..password = temp
      ..mustChange = true;
    _log(actor, 'PASSWORD_RESET', 'members', m.id, '${m.number}: temporary password issued');
    return temp;
  }

  @override
  Future<SocietyOverview> societyOverview() async {
    await _begin();
    _requireAuth();
    final deposits = _ledger
        .where((e) => e.type == LedgerEntryType.contribution)
        .fold(0, (s, e) => s + (e.side == LedgerSide.credit ? e.amount : -e.amount));
    // Savings and DPS come from approved society transactions.
    final funds = _funds();
    final dps = funds.dpsPrincipal;
    final v = _visibility;
    return SocietyOverview(
      asOf: _now(),
      totalSavings: v.totalSavings ? funds.savingsBalance : null,
      totalDps: v.totalDps ? dps : null,
      totalInvestments: funds.totalInvestmentsPrincipal,
      totalMemberDeposits: v.totalMemberDeposits ? deposits : null,
      totalMembers: v.totalMembers ? _members.where((m) => m.status == MemberStatus.active).length : null,
    );
  }

  @override
  Future<List<AppNotification>> notifications() async {
    await _begin();
    return List.unmodifiable(_inbox[_requireAuth().id] ?? const <AppNotification>[]);
  }

  @override
  Future<void> markNotificationRead(String id) async {
    final list = _inbox[_session?.id];
    if (list == null) return;
    final i = list.indexWhere((n) => n.id == id);
    if (i >= 0) list[i] = list[i].markRead();
  }

  @override
  Future<void> savePushToken(String token, String platform) async {}

  @override
  Future<void> removePushToken(String token) async {}

  // --- staff: dashboard ----------------------------------------------------------------

  @override
  Future<AdminDashboard> adminDashboard() async {
    await _begin();
    _require(Permission.viewAdmin);
    final month = _month();
    final current = _cycles.where((c) => c.month == month).map(_toModel).toList();
    final active = _members.where((m) => m.status == MemberStatus.active).toList();
    final activeIds = active.map((m) => m.id).toSet();
    final pending = _submissions.where((s) => s.status.isPending).toList();
    return AdminDashboard(
      month: month,
      totalMembers: _members.length,
      activeMembers: active.length,
      activeAccounts:
          _accounts.where((a) => a.status == AccountStatus.active && activeIds.contains(a.memberId)).length,
      expectedThisMonth: current.fold(0, (s, c) => s + c.baseDue + c.lateFee),
      collectedThisMonth: current.fold(0, (s, c) => s + c.paidAmount),
      outstandingThisMonth: current.fold(0, (s, c) => s + c.outstanding),
      pendingPayments: pending.length,
      pendingAmount: pending.fold(0, (s, p) => s + p.amount),
      lateMembers: current.where((c) => c.lateFee > 0 && c.status != CycleStatus.paid).length,
      pendingApplications: _applications.where((a) => a.status == ApplicationStatus.pending).length,
    );
  }

  // --- staff: payment verification -------------------------------------------------------

  PaymentReview _reviewOf(PaymentSubmission p) {
    final member = _memberById(p.memberId!);
    final cycle = _cycles.firstWhere((c) => c.id == p.cycleId);
    _applyLateFee(cycle);
    final key = p.transactionId?.toUpperCase();
    return PaymentReview(
      payment: p,
      memberId: member.id,
      memberName: member.name,
      memberNumber: member.number,
      memberPhotoUrl: member.photoPath,
      accountNumbers: [for (final l in cycle.lines) l.accountNumber],
      cycleOutstanding: _outstanding(cycle),
      possibleDuplicate:
          key != null && _submissions.any((s) => s.id != p.id && s.transactionId?.toUpperCase() == key),
    );
  }

  @override
  Future<Paged<PaymentReview>> paymentQueue({SubmissionStatus? status, String? cursor}) async {
    await _begin();
    _require(Permission.viewAdmin);
    final pendingOnly = status != null && status.isPending;
    final rows = _submissions.where((s) {
      if (status == null) return true;
      return pendingOnly ? s.status.isPending : s.status == status;
    }).toList();
    // Oldest first while waiting; newest first once reviewed.
    rows.sort((a, b) => pendingOnly ? a.submittedAt.compareTo(b.submittedAt) : b.submittedAt.compareTo(a.submittedAt));
    return _page(rows.map(_reviewOf).toList(), cursor, 20);
  }

  @override
  Future<PaymentReview> paymentReview(String submissionId) async {
    await _begin();
    _require(Permission.viewAdmin);
    return _reviewOf(_submissionById(submissionId));
  }

  PaymentSubmission _submissionById(String id) {
    final p = _submissions.where((s) => s.id == id).firstOrNull;
    if (p == null) throw const AppException(ErrorCodes.notFound, 'Payment not found');
    return p;
  }

  @override
  Future<void> verifyPayment(String submissionId, {String? note}) async {
    await _begin();
    final actor = _require(Permission.verifyPayments);
    final sub = _submissionById(submissionId);
    if (sub.status == SubmissionStatus.verified) {
      throw const AppException(ErrorCodes.paymentAlreadyVerified, 'Payment already verified');
    }
    if (sub.status == SubmissionStatus.rejected) {
      throw const AppException(ErrorCodes.validationError, 'A rejected payment cannot be verified');
    }
    _post(sub, at: _now(), reviewer: actor, note: note?.trim().isEmpty ?? true ? null : note!.trim());
    _log(actor, 'PAYMENT_VERIFIED', 'paymentSubmission', sub.id,
        '${_memberById(sub.memberId!).name}: ${formatBdt(sub.amount)} ${sub.method.wire} ${sub.transactionId ?? ''}'.trim());
  }

  @override
  Future<void> rejectPayment(String submissionId, String reason) async {
    await _begin();
    final actor = _require(Permission.verifyPayments);
    final why = _required(reason, 'Reason');
    final sub = _submissionById(submissionId);
    if (!sub.status.isPending) {
      throw const AppException(ErrorCodes.validationError, 'Only pending payments can be rejected');
    }
    final i = _submissions.indexWhere((s) => s.id == sub.id);
    _submissions[i] = sub.copyWith(
        status: SubmissionStatus.rejected, reviewerNote: why, reviewedAt: _now(), reviewedByName: actor.name);
    // A rejected transaction ID may be resubmitted after correction.
    if (sub.transactionId != null) _usedTransactionIds.remove(_txKey(sub.method, sub.transactionId!));
    _notify(sub.memberId!, 'PAYMENT_REJECTED', 'পেমেন্ট প্রত্যাখ্যাত', '${sub.reference}: $why');
    _log(actor, 'PAYMENT_REJECTED', 'paymentSubmission', sub.id,
        '${_memberById(sub.memberId!).name}: ${formatBdt(sub.amount)} — $why');
  }

  @override
  Future<void> requestClarification(String submissionId, String message) async {
    await _begin();
    final actor = _require(Permission.verifyPayments);
    final msg = _required(message, 'Message');
    final sub = _submissionById(submissionId);
    if (!sub.status.isPending) {
      throw const AppException(ErrorCodes.validationError, 'Only pending payments can be queried');
    }
    final i = _submissions.indexWhere((s) => s.id == sub.id);
    _submissions[i] = sub.copyWith(
        status: SubmissionStatus.clarificationRequested, reviewerNote: msg, reviewedByName: actor.name);
    _notify(sub.memberId!, 'PAYMENT_CLARIFICATION', 'পেমেন্ট সম্পর্কে তথ্য প্রয়োজন', '${sub.reference}: $msg');
    _log(actor, 'PAYMENT_CLARIFICATION_REQUESTED', 'paymentSubmission', sub.id, msg);
  }

  // --- staff: dues & late fees ----------------------------------------------------------

  @override
  Future<DuesSummary> duesSummary(String month) async {
    await _begin();
    _require(Permission.viewAdmin);
    final rows = _cycles.where((c) => c.month == month).map(_toModel).toList();
    return DuesSummary(
      month: month,
      members: rows.length,
      expected: rows.fold(0, (s, c) => s + c.baseDue + c.lateFee),
      collected: rows.fold(0, (s, c) => s + c.paidAmount),
      outstanding: rows.fold(0, (s, c) => s + c.outstanding),
      paidCount: rows.where((c) => c.status.isSettled).length,
      lateCount: rows.where((c) => c.lateFee > 0).length,
      lateFees: rows.fold(0, (s, c) => s + c.lateFee),
      waivedFees: rows.fold(0, (s, c) => s + c.waivedLateFee),
    );
  }

  @override
  Future<Paged<MemberDue>> memberDues(String month, {DueFilter filter = DueFilter.all, String? cursor}) async {
    await _begin();
    _require(Permission.viewAdmin);
    int rank(ContributionCycle c) => c.lateFee > 0 && !c.status.isSettled ? 0 : (c.status.isSettled ? 2 : 1);
    final rows = [
      for (final c in _cycles.where((c) => c.month == month))
        (member: _memberById(c.memberId), cycle: _toModel(c)),
    ].where((r) {
      final c = r.cycle;
      return switch (filter) {
        DueFilter.all => true,
        DueFilter.unpaid => !c.status.isSettled,
        DueFilter.late => c.lateFee > 0 || c.waivedLateFee > 0,
        DueFilter.paid => c.status.isSettled,
      };
    }).toList()
      ..sort((a, b) {
        final r = rank(a.cycle).compareTo(rank(b.cycle));
        return r != 0 ? r : a.member.name.compareTo(b.member.name);
      });
    return _page(
      [
        for (final r in rows)
          MemberDue(
            cycle: r.cycle,
            memberId: r.member.id,
            memberName: r.member.name,
            memberNumber: r.member.number,
            memberPhotoUrl: r.member.photoPath,
          ),
      ],
      cursor,
      30,
    );
  }

  @override
  Future<void> requestLateFeeWaiver(String cycleId, String reason) async {
    await _begin();
    final member = _requireAuth();
    final why = _required(reason, 'Reason');
    final c = _cycles.where((c) => c.id == cycleId && c.memberId == member.id).firstOrNull;
    if (c == null) throw const AppException(ErrorCodes.notFound, 'Month not found');
    _applyLateFee(c);
    if (c.lateFee == 0 && c.waivedLateFee == 0) {
      throw const AppException(ErrorCodes.lateFeeNotWaivable, 'There is no late fee on this month');
    }
    c.waiverStatus = WaiverStatus.pending;
    c.waiverRequestReason = why;
    _notifyStaff(Permission.waiveLateFee, 'WAIVER_REQUESTED', 'বিলম্ব ফি মওকুফের আবেদন',
        '${member.name} (${_bnMonth(c.month)}) ${formatBdt(c.lateFee, decimals: false)} বিলম্ব ফি মওকুফের আবেদন করেছেন। কারণ: $why');
  }

  @override
  Future<void> waiveLateFee(String cycleId, String reason) async {
    await _begin();
    final actor = _require(Permission.waiveLateFee);
    final why = _required(reason, 'Reason');
    final c = _cycles.where((c) => c.id == cycleId).firstOrNull;
    if (c == null) throw const AppException(ErrorCodes.notFound, 'Month not found');
    _applyLateFee(c);
    if (c.lateFee == 0) throw const AppException(ErrorCodes.lateFeeNotWaivable, 'There is no late fee on this month');
    if (c.paid > c.base) {
      throw const AppException(ErrorCodes.lateFeeNotWaivable, 'The late fee has already been collected');
    }
    final member = _memberById(c.memberId);
    c.waivedLateFee = c.lateFee;
    c.lateFee = 0;
    c.waiverReason = why;
    c.waiverStatus = WaiverStatus.approved;
    _log(actor, 'LATE_FEE_WAIVED', 'contributionCycle', c.id,
        '${member.name} ${c.month}: ${formatBdt(c.waivedLateFee)} waived — $why');
    _notify(member.id, 'LATE_FEE_WAIVED', 'বিলম্ব ফি মওকুফ',
        '${_bnMonth(c.month)} মাসের ${formatBdt(c.waivedLateFee, decimals: false)} বিলম্ব ফি মওকুফ করা হয়েছে।');
  }

  @override
  Future<void> rejectLateFeeWaiver(String cycleId, String reason) async {
    await _begin();
    final actor = _require(Permission.waiveLateFee);
    final why = _required(reason, 'Reason');
    final c = _cycles.where((c) => c.id == cycleId).firstOrNull;
    if (c == null) throw const AppException(ErrorCodes.notFound, 'Month not found');
    c.waiverStatus = WaiverStatus.rejected;
    final member = _memberById(c.memberId);
    _log(actor, 'WAIVER_REJECTED', 'contributionCycle', c.id, '${member.name} ${c.month}: waiver rejected — $why');
    _notify(member.id, 'WAIVER_REJECTED', 'মওকুফ আবেদন প্রত্যাখ্যাত',
        '${_bnMonth(c.month)} মাসের বিলম্ব ফি মওকুফের আবেদন প্রত্যাখ্যাত হয়েছে। কারণ: $why');
  }

  // --- staff: members ------------------------------------------------------------------

  MemberRow _rowOf(_MockMember m) {
    final current = _cycleOf(m, _month());
    return MemberRow(
      id: m.id,
      memberNumber: m.number,
      name: m.name,
      phone: m.phone,
      status: m.status,
      roles: m.roles,
      activeAccounts: _accounts.where((a) => a.memberId == m.id && a.status == AccountStatus.active).length,
      currentBalance: _accounts.where((a) => a.memberId == m.id).fold(0, (s, a) => s + _balanceOf(a.id)),
      currentMonthStatus: current == null ? null : _toModel(current).status,
      photoUrl: m.photoPath,
    );
  }

  @override
  Future<Paged<MemberRow>> members({String? query, MemberStatus? status, String? cursor}) async {
    await _begin();
    _require(Permission.viewAdmin);
    final q = query?.trim().toLowerCase() ?? '';
    final rows = _members.where((m) {
      if (status != null && m.status != status) return false;
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) || m.number.toLowerCase().contains(q) || m.phone.contains(q);
    }).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    return _page(rows.map(_rowOf).toList(), cursor, 30);
  }

  @override
  Future<MemberDetail> memberDetail(String memberId) async {
    await _begin();
    _require(Permission.viewAdmin);
    final m = _memberById(memberId);
    final cycles = _memberCycles(m).reversed.take(6).toList();
    return MemberDetail(profile: _meOf(m), accounts: _accountModels(m), recentCycles: cycles);
  }

  @override
  Future<void> setMemberStatus(String memberId, MemberStatus status, String reason) async {
    await _begin();
    final actor = _require(Permission.manageMembers);
    final why = _required(reason, 'Reason');
    final m = _memberById(memberId);
    if (m.id == actor.id) throw const AppException(ErrorCodes.permissionDenied, 'You cannot change your own status');
    if (m.status == status) return;
    m.status = status;
    if (status == MemberStatus.active) _generateCycle(m, _month());
    final action = status == MemberStatus.active ? 'MEMBER_ACTIVATED' : 'MEMBER_DEACTIVATED';
    _log(actor, action, 'member', m.id, '${m.name} (${m.number}) → ${status.wire}: $why');
  }

  @override
  Future<void> setMemberRoles(String memberId, List<UserRole> roles) async {
    await _begin();
    final actor = _require(Permission.manageRoles);
    final m = _memberById(memberId);
    final updatedRoles = {...roles, UserRole.member}.toList();
    m.roles = updatedRoles;
    _log(actor, 'MEMBER_ROLES_UPDATED', 'member', m.id,
        '${m.name} (${m.number}) roles → ${updatedRoles.map((r) => r.wire).join(', ')}');
  }

  // --- staff: settings -------------------------------------------------------------------

  @override
  Future<ContributionSettings> contributionSettings() async {
    await _begin();
    _require(Permission.viewAdmin);
    return ContributionSettings(
      currentAmount: _contributionFor(_month()),
      rules: [..._contributionRules]..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom)),
      dueDay: _dueDay,
      lateFee: _lateFee,
      graceDays: _graceDays,
      allowPartial: _allowPartial,
    );
  }

  @override
  Future<void> updateContributionSettings(ContributionSettingsUpdate u) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    if (u.dueDay < 1 || u.dueDay > 28) throw const AppException(ErrorCodes.validationError, 'Due day must be 1–28');
    if (u.lateFee < 0) throw const AppException(ErrorCodes.validationError, 'Late fee cannot be negative');
    if (u.graceDays < 0 || u.graceDays > 15) {
      throw const AppException(ErrorCodes.validationError, 'Grace days must be 0–15');
    }
    final changes = <String>[];
    if (u.newAmount != null) {
      final from = u.effectiveFrom;
      if (from == null || !RegExp(r'^\d{4}-\d{2}$').hasMatch(from) || from.compareTo(_month()) <= 0) {
        // Past and current months keep the amount they were generated with.
        throw const AppException(ErrorCodes.validationError, 'A new amount can only start from a future month');
      }
      if (u.newAmount! <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be positive');
      _contributionRules.removeWhere((r) => r.effectiveFrom == from);
      _contributionRules.add(ContributionRuleVersion(from, u.newAmount!));
      changes.add('Contribution ${formatBdt(u.newAmount!, decimals: false)}/account from $from');
      for (final m in _members.where((m) => m.status == MemberStatus.active)) {
        _notify(m.id, 'ANNOUNCEMENT', 'মাসিক জমার পরিমাণ পরিবর্তন',
            '${_bnMonth(from)} থেকে প্রতি হিসাবে মাসিক জমা ${formatBdt(u.newAmount!, decimals: false)}।');
      }
    }
    if (u.dueDay != _dueDay) changes.add('Due day $_dueDay → ${u.dueDay}');
    if (u.lateFee != _lateFee) {
      changes.add('Late fee ${formatBdt(_lateFee, decimals: false)} → ${formatBdt(u.lateFee, decimals: false)}');
    }
    if (u.graceDays != _graceDays) changes.add('Grace days $_graceDays → ${u.graceDays}');
    if (u.allowPartial != _allowPartial) changes.add('Partial payments ${u.allowPartial ? 'allowed' : 'not allowed'}');
    _dueDay = u.dueDay;
    _lateFee = u.lateFee;
    _graceDays = u.graceDays;
    _allowPartial = u.allowPartial;
    if (changes.isNotEmpty) _log(actor, 'SETTINGS_UPDATED', 'systemSettings', 'contribution', changes.join('; '));
  }

  @override
  Future<void> updatePaymentMethod(PaymentMethodUpdate u) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    final c = _methods[u.method]!;
    final number = u.accountNumber?.trim();
    if (u.method.isMobileWallet) {
      if (u.enabled && (number == null || !RegExp(r'^01[3-9]\d{8,9}$').hasMatch(number))) {
        throw const AppException(ErrorCodes.validationError, 'Enter a valid wallet number (01XXXXXXXXX)');
      }
      if (u.walletType == null) throw const AppException(ErrorCodes.validationError, 'Choose personal or merchant');
    } else if (u.method == PaymentMethod.bankTransfer && u.enabled && (number == null || number.isEmpty)) {
      throw const AppException(ErrorCodes.validationError, 'Enter the bank account number');
    }
    final changes = <String>[
      if (c.enabled != u.enabled) u.enabled ? 'enabled' : 'disabled',
      if (number != null && number != c.number) 'number ${c.number ?? '-'} → $number',
      if (u.walletType != null && u.walletType != c.walletType) 'type → ${u.walletType!.wire}',
      if (u.proofRequired != c.proof) 'proof ${u.proofRequired ? 'required' : 'optional'}',
    ];
    c.enabled = u.enabled;
    if (number != null && number.isNotEmpty) c.number = number;
    if (u.accountName != null && u.accountName!.trim().isNotEmpty) c.name = u.accountName!.trim();
    if (u.walletType != null) c.walletType = u.walletType;
    c.proof = u.proofRequired;
    final oldCharge = _chargeRules[u.method] ?? PaymentCharge.none;
    if (u.charge != null && u.charge!.toJson().toString() != oldCharge.toJson().toString()) {
      changes.add('charge ${oldCharge.label ?? '0'} → ${u.charge!.label ?? '0'}');
      _chargeRules[u.method] = u.charge!;
    }
    if (changes.isNotEmpty) {
      _log(actor, 'PAYMENT_METHOD_UPDATED', 'systemSettings', u.method.wire, '${u.method.wire}: ${changes.join(', ')}');
    }
  }

  @override
  Future<void> updateVisibility(MemberVisibility visibility) async {
    await _begin();
    final actor = _require(Permission.manageSettings);
    _visibility = visibility;
    _log(actor, 'VISIBILITY_UPDATED', 'systemSettings', 'visibility', visibility.toJson().toString());
  }

  @override
  Future<int> sendNotice(NoticeRequest request) async {
    await _begin();
    final actor = _require(Permission.sendNotices);
    final title = _required(request.title, 'title');
    final body = _required(request.body, 'body');
    final wanted = request.memberIds?.toSet();
    final targets = [
      for (final m in _members)
        if (wanted == null ? m.status == MemberStatus.active : wanted.contains(m.id)) m,
    ];
    if (targets.isEmpty) throw const AppException(ErrorCodes.validationError, 'No member selected');
    for (final m in targets) {
      _notify(m.id, 'NOTICE', title, body);
    }
    _notices.insert(
        0,
        SentNotice(
          id: _id('ntc'),
          title: title,
          body: body,
          toAll: wanted == null,
          recipientCount: targets.length,
          recipientNames: wanted == null ? const [] : [for (final m in targets) m.name],
          sentByName: actor.name,
          sentAt: _now(),
        ));
    _log(actor, 'NOTICE_SENT', 'notices', _notices.first.id, '$title → ${targets.length}');
    return targets.length;
  }

  @override
  Future<List<SentNotice>> sentNotices() async {
    await _begin();
    _require(Permission.sendNotices);
    return List.unmodifiable(_notices);
  }

  @override
  Future<void> updateReminderSettings(ReminderSettings settings) async {
    await _begin();
    final actor = _require(Permission.sendNotices);
    _reminders = settings;
    _log(actor, 'REMINDERS_UPDATED', 'systemSettings', 'reminders', settings.toJson().toString());
  }

  @override
  Future<Paged<AuditLogEntry>> auditLog({String? cursor}) async {
    await _begin();
    _require(Permission.viewAudit);
    final rows = [..._audit]..sort((a, b) => b.at.compareTo(a.at));
    return _page(rows, cursor, 30);
  }

  // --- investments -----------------------------------------------------------------------

  @override
  Future<List<Investment>> investments() async {
    await _begin();
    _require(Permission.viewAdmin);
    return List.unmodifiable([..._investments]..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<void> recordInvestment(InvestmentRequest r) async {
    await _begin();
    final actor = _require(Permission.recordInvestments);
    if (r.name.trim().isEmpty) throw const AppException(ErrorCodes.validationError, 'Give the investment a name');
    if (r.principalAmount <= 0) {
      throw const AppException(ErrorCodes.validationError, 'Principal must be greater than zero');
    }
    if (!r.maturityDate.isAfter(r.startDate)) {
      throw const AppException(ErrorCodes.validationError, 'Maturity date must be after start date');
    }
    if (r.expectedRateBps != null && (r.expectedRateBps! < 0 || r.expectedRateBps! > 10000)) {
      throw const AppException(ErrorCodes.validationError, 'Profit rate must be between 0% and 100%');
    }
    final id = _id('inv');
    final inv = Investment(
      id: id,
      name: r.name.trim(),
      type: r.type,
      provider: r.provider.trim(),
      accountNumber: r.accountNumber.trim(),
      principalAmount: r.principalAmount,
      startDate: r.startDate,
      maturityDate: r.maturityDate,
      expectedRateBps: r.expectedRateBps,
      expectedMaturityAmount: r.expectedMaturityAmount,
      reference: r.reference?.trim().isEmpty ?? true ? null : r.reference!.trim(),
      note: r.note?.trim().isEmpty ?? true ? null : r.note!.trim(),
      proofUrl: r.proofFilePath != null ? 'mock://investments/$id.jpg' : null,
      status: InvestmentStatus.pending,
      createdById: actor.id,
      createdByName: actor.name,
      createdAt: _now(),
      requiredApprovals: investmentApprovers.toList(),
      approvals: const {},
    );
    _investments.insert(0, inv);
    _log(actor, 'INVESTMENT_RECORDED', 'investments', id, '${r.name}: ৳${r.principalAmount ~/ 100}');
    for (final m in _members.where((x) => x.roles.any(investmentApprovers.contains) && x.id != actor.id)) {
      _notify(m.id, 'INVESTMENT_PENDING', 'অনুমোদন প্রয়োজন',
          '${actor.name} একটি বিনিয়োগ (৳${r.principalAmount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
    }
  }

  @override
  Future<void> approveInvestment(String id) async {
    await _begin();
    final actor = _require(Permission.approveInvestments);
    final i = _investments.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Investment not found');
    final inv = _investments[i];
    if (inv.status != InvestmentStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This investment is not awaiting approval');
    }
    if (inv.createdById == actor.id) {
      throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own request');
    }
    final role = inv.missingApprovals.where(actor.roles.contains).firstOrNull;
    if (role == null) {
      throw const AppException(ErrorCodes.permissionDenied, 'You have already approved, or are not an approver');
    }
    final approvals = {...inv.approvals, role: TxApproval(role: role, byId: actor.id, byName: actor.name, at: _now())};
    // One approval (president or secretary) activates it.
    _investments[i] = Investment(
      id: inv.id,
      name: inv.name,
      type: inv.type,
      provider: inv.provider,
      accountNumber: inv.accountNumber,
      principalAmount: inv.principalAmount,
      startDate: inv.startDate,
      maturityDate: inv.maturityDate,
      expectedRateBps: inv.expectedRateBps,
      expectedMaturityAmount: inv.expectedMaturityAmount,
      reference: inv.reference,
      note: inv.note,
      proofUrl: inv.proofUrl,
      status: InvestmentStatus.active,
      createdById: inv.createdById,
      createdByName: inv.createdByName,
      createdAt: inv.createdAt,
      requiredApprovals: inv.requiredApprovals,
      approvals: approvals,
    );
    _log(actor, 'INVESTMENT_APPROVED', 'investments', id, inv.name);
    _notify(inv.createdById, 'INVESTMENT_APPROVED', 'বিনিয়োগ অনুমোদিত',
        '${inv.name} (৳${inv.principalAmount ~/ 100}) অনুমোদন করেছেন ${actor.name}।');
  }

  @override
  Future<void> rejectInvestment(String id, String reason) async {
    await _begin();
    final actor = _require(Permission.approveInvestments);
    final i = _investments.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Investment not found');
    final inv = _investments[i];
    if (inv.status != InvestmentStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This investment is not awaiting approval');
    }
    if (!inv.requiredApprovals.any(actor.roles.contains)) {
      throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
    }
    _investments[i] = Investment(
      id: inv.id,
      name: inv.name,
      type: inv.type,
      provider: inv.provider,
      accountNumber: inv.accountNumber,
      principalAmount: inv.principalAmount,
      startDate: inv.startDate,
      maturityDate: inv.maturityDate,
      expectedRateBps: inv.expectedRateBps,
      expectedMaturityAmount: inv.expectedMaturityAmount,
      reference: inv.reference,
      note: inv.note,
      proofUrl: inv.proofUrl,
      status: InvestmentStatus.rejected,
      createdById: inv.createdById,
      createdByName: inv.createdByName,
      createdAt: inv.createdAt,
      requiredApprovals: inv.requiredApprovals,
      approvals: inv.approvals,
      rejectReason: reason.trim(),
      rejectedByName: actor.name,
    );
    _log(actor, 'INVESTMENT_REJECTED', 'investments', id, '${inv.name}: $reason');
    _notify(inv.createdById, 'INVESTMENT_REJECTED', 'বিনিয়োগ প্রত্যাখ্যাত',
        '${inv.name} (৳${inv.principalAmount ~/ 100}) প্রত্যাখ্যাত: $reason');
  }

  @override
  Future<List<InvestmentAdjustment>> investmentAdjustments(String investmentId) async {
    await _begin();
    _require(Permission.viewAdmin);
    return List.unmodifiable(_investmentAdjustments.where((a) => a.investmentId == investmentId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<void> recordInvestmentAdjustment(InvestmentAdjustmentRequest r) async {
    await _begin();
    final actor = _require(Permission.recordInvestmentEntries);
    final inv = _investments.where((i) => i.id == r.investmentId).firstOrNull;
    if (inv == null) throw const AppException(ErrorCodes.notFound, 'Investment not found');
    if (inv.status != InvestmentStatus.active) {
      throw const AppException(ErrorCodes.validationError, 'Entries can only be added to an active investment');
    }
    if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(r.month)) {
      throw const AppException(ErrorCodes.validationError, 'Choose a valid month');
    }
    final id = _id('adj');
    _investmentAdjustments.insert(
        0,
        InvestmentAdjustment(
          id: id,
          investmentId: r.investmentId,
          type: r.type,
          amount: r.amount,
          month: r.month,
          date: r.date,
          reference: r.reference?.trim().isEmpty ?? true ? null : r.reference!.trim(),
          note: r.note?.trim().isEmpty ?? true ? null : r.note!.trim(),
          proofUrl: r.proofFilePath != null ? 'mock://adjustments/$id.jpg' : null,
          status: InvestmentAdjustmentStatus.pending,
          createdById: actor.id,
          createdByName: actor.name,
          createdAt: _now(),
          requiredApprovals: investmentApprovers.toList(),
          approvals: const {},
        ));
    _log(actor, 'INVESTMENT_ADJUSTMENT_RECORDED', 'investmentAdjustments', id,
        '${inv.name}: ${r.type.wire} ${r.month} ৳${r.amount ~/ 100}');
    for (final m in _members.where((x) => x.roles.any(investmentApprovers.contains) && x.id != actor.id)) {
      _notify(m.id, 'INVESTMENT_ADJUSTMENT_PENDING', 'অনুমোদন প্রয়োজন',
          '${actor.name} ${inv.name}-এ একটি এন্ট্রি (৳${r.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
    }
  }

  @override
  Future<void> approveInvestmentAdjustment(String id) async {
    await _begin();
    final actor = _require(Permission.approveInvestments);
    final i = _investmentAdjustments.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Adjustment not found');
    final adj = _investmentAdjustments[i];
    if (adj.status != InvestmentAdjustmentStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This entry is no longer awaiting approval');
    }
    if (adj.createdById == actor.id) {
      throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
    }
    final role = adj.missingApprovals.where(actor.roles.contains).firstOrNull;
    if (role == null) {
      throw const AppException(ErrorCodes.permissionDenied, 'Only the president or the secretary can approve');
    }
    final ii = _investments.indexWhere((x) => x.id == adj.investmentId);
    final inv = _investments[ii];
    if (inv.status != InvestmentStatus.active) {
      throw const AppException(ErrorCodes.validationError, 'This investment is already closed');
    }
    _investmentAdjustments[i] = InvestmentAdjustment(
      id: adj.id,
      investmentId: adj.investmentId,
      type: adj.type,
      amount: adj.amount,
      month: adj.month,
      date: adj.date,
      reference: adj.reference,
      note: adj.note,
      proofUrl: adj.proofUrl,
      status: InvestmentAdjustmentStatus.approved,
      createdById: adj.createdById,
      createdByName: adj.createdByName,
      createdAt: adj.createdAt,
      requiredApprovals: adj.requiredApprovals,
      approvals: {role: TxApproval(role: role, byId: actor.id, byName: actor.name, at: _now())},
    );
    final closes = adj.type == InvestmentAdjustmentType.maturitySettlement;
    if (closes) {
      _investments[ii] = Investment(
        id: inv.id,
        name: inv.name,
        type: inv.type,
        provider: inv.provider,
        accountNumber: inv.accountNumber,
        principalAmount: inv.principalAmount,
        startDate: inv.startDate,
        maturityDate: inv.maturityDate,
        expectedRateBps: inv.expectedRateBps,
        expectedMaturityAmount: inv.expectedMaturityAmount,
        reference: inv.reference,
        note: inv.note,
        proofUrl: inv.proofUrl,
        status: InvestmentStatus.matured,
        createdById: inv.createdById,
        createdByName: inv.createdByName,
        createdAt: inv.createdAt,
        requiredApprovals: inv.requiredApprovals,
        approvals: inv.approvals,
      );
    }
    _log(actor, closes ? 'INVESTMENT_CLOSED' : 'INVESTMENT_ADJUSTMENT_APPROVED', 'investmentAdjustments', id,
        '${inv.name}: ${adj.type.wire} ${adj.month} ৳${adj.amount ~/ 100}');
    _notify(adj.createdById, 'INVESTMENT_ADJUSTMENT_APPROVED',
        closes ? 'চূড়ান্ত নিষ্পত্তি অনুমোদিত, বিনিয়োগ বন্ধ' : 'বিনিয়োগের এন্ট্রি অনুমোদিত',
        '${inv.name}: ৳${adj.amount ~/ 100} অনুমোদন করেছেন ${actor.name}।');
  }

  @override
  Future<void> rejectInvestmentAdjustment(String id, String reason) async {
    await _begin();
    final actor = _require(Permission.approveInvestments);
    final i = _investmentAdjustments.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Adjustment not found');
    final adj = _investmentAdjustments[i];
    if (adj.status != InvestmentAdjustmentStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This adjustment is no longer awaiting approval');
    }
    if (!adj.requiredApprovals.any(actor.roles.contains)) {
      throw const AppException(ErrorCodes.permissionDenied, 'Only an approver can reject');
    }
    _investmentAdjustments[i] = InvestmentAdjustment(
      id: adj.id,
      investmentId: adj.investmentId,
      type: adj.type,
      amount: adj.amount,
      month: adj.month,
      date: adj.date,
      reference: adj.reference,
      note: adj.note,
      proofUrl: adj.proofUrl,
      status: InvestmentAdjustmentStatus.rejected,
      createdById: adj.createdById,
      createdByName: adj.createdByName,
      createdAt: adj.createdAt,
      requiredApprovals: adj.requiredApprovals,
      approvals: adj.approvals,
      rejectReason: reason.trim(),
      rejectedByName: actor.name,
    );
    _log(actor, 'INVESTMENT_ADJUSTMENT_REJECTED', 'investmentAdjustments', id, '${adj.type.wire}: $reason');
    _notify(adj.createdById, 'INVESTMENT_ADJUSTMENT_REJECTED', 'বিনিয়োগ সমন্বয় প্রত্যাখ্যাত',
        '${adj.month}-এর সমন্বয় (৳${adj.amount ~/ 100}) প্রত্যাখ্যাত: $reason');
  }

  // --- society expenses ---------------------------------------------------------------

  @override
  Future<void> recordExpense(SocietyExpenseRequest r) async {
    await _begin();
    final actor = _require(Permission.recordExpenses);
    if (r.amount <= 0) throw const AppException(ErrorCodes.validationError, 'Amount must be greater than zero');
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(r.month)) {
      throw const AppException(ErrorCodes.validationError, 'Choose a valid month');
    }
    final id = _id('exp');
    String? clean(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
    _expenses.add(SocietyExpense(
      id: id,
      head: r.head,
      amount: r.amount,
      month: r.month,
      date: r.date,
      description: clean(r.description),
      reference: clean(r.reference),
      proofUrl: r.proofFilePath != null ? 'mock://expenses/$id.jpg' : null,
      status: SocietyTxStatus.pending,
      createdById: actor.id,
      createdByName: actor.name,
      createdAt: _now(),
      requiredApprovals: investmentApprovers.toList(),
      approvals: const {},
    ));
    _log(actor, 'EXPENSE_RECORDED', 'expenses', id, '${r.head.wire} ${r.month}: ৳${r.amount ~/ 100}');
    for (final m in _members.where((x) => x.roles.any(investmentApprovers.contains) && x.id != actor.id)) {
      _notify(m.id, 'EXPENSE_PENDING', 'খরচ অনুমোদন প্রয়োজন',
          '${actor.name} একটি খরচ (৳${r.amount ~/ 100}) অনুমোদনের জন্য পাঠিয়েছেন।');
    }
  }

  @override
  Future<void> approveExpense(String id) async {
    await _begin();
    final actor = _require(Permission.approveExpenses);
    final i = _expenses.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Expense not found');
    final e = _expenses[i];
    if (e.status != SocietyTxStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This expense is no longer awaiting approval');
    }
    if (e.createdById == actor.id) {
      throw const AppException(ErrorCodes.permissionDenied, 'Someone else must approve your own entry');
    }
    final role = e.missingApprovals.where(actor.roles.contains).firstOrNull;
    if (role == null) {
      throw const AppException(ErrorCodes.permissionDenied, 'Only the president or the secretary can approve');
    }
    _expenses[i] = e.copyWith(
      status: SocietyTxStatus.approved,
      approvals: {role: TxApproval(role: role, byId: actor.id, byName: actor.name, at: _now())},
    );
    _log(actor, 'EXPENSE_APPROVED', 'expenses', id, '${e.head.wire} ${e.month}: ৳${e.amount ~/ 100}');
    _notify(e.createdById, 'EXPENSE_APPROVED', 'খরচ অনুমোদিত', '৳${e.amount ~/ 100} অনুমোদন করেছেন ${actor.name}।');
  }

  @override
  Future<void> rejectExpense(String id, String reason) async {
    await _begin();
    final actor = _require(Permission.approveExpenses);
    final i = _expenses.indexWhere((x) => x.id == id);
    if (i < 0) throw const AppException(ErrorCodes.notFound, 'Expense not found');
    final e = _expenses[i];
    if (e.status != SocietyTxStatus.pending) {
      throw const AppException(ErrorCodes.validationError, 'This expense is no longer awaiting approval');
    }
    _expenses[i] = e.copyWith(status: SocietyTxStatus.rejected, rejectReason: reason.trim(), rejectedByName: actor.name);
    _log(actor, 'EXPENSE_REJECTED', 'expenses', id, '${e.head.wire}: $reason');
    _notify(e.createdById, 'EXPENSE_REJECTED', 'খরচ প্রত্যাখ্যাত', '৳${e.amount ~/ 100}: $reason');
  }

  // --- static helpers --------------------------------------------------------------------

  static String _txKey(PaymentMethod m, String txId) => '${m.wire}:${txId.trim().toUpperCase()}';

  static Paged<T> _page<T>(List<T> all, String? cursor, int size) {
    final start = cursor == null ? 0 : int.parse(cursor);
    final end = min(start + size, all.length);
    return Paged(all.sublist(min(start, all.length), end), end < all.length ? '$end' : null);
  }

  static String _addMonths(String ym, int delta) {
    final p = ym.split('-');
    final d = DateTime.utc(int.parse(p[0]), int.parse(p[1]) + delta);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  static const _bnMonths = [
    'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', //
    'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
  ];

  /// "2026-10" -> "অক্টোবর 2026", without needing intl locale data.
  static String _bnMonth(String ym) {
    final p = ym.split('-');
    return '${_bnMonths[int.parse(p[1]) - 1]} ${p[0]}';
  }

  static DateTime _earlierOf(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  /// UTC instant for a Dhaka wall-clock time on [day] of [ym].
  static DateTime _dhakaInstant(String ym, int day, int hour) {
    final p = ym.split('-');
    return DateTime.utc(int.parse(p[0]), int.parse(p[1]), day, hour).subtract(dhakaOffset);
  }

  /// 23:59:59 Dhaka time on [day] of [ym] (clamped to the month's length).
  static DateTime _dueInstant(String ym, int day) {
    final p = ym.split('-');
    final y = int.parse(p[0]);
    final mo = int.parse(p[1]);
    final last = DateTime.utc(y, mo + 1, 0).day;
    return DateTime.utc(y, mo, min(day, last), 23, 59, 59).subtract(dhakaOffset);
  }
}

class _MethodConfig {
  bool enabled;
  String? number;
  String? name;
  WalletType? walletType;
  bool requiresTx;
  bool proof;

  _MethodConfig({
    required this.enabled,
    this.number,
    this.name,
    this.walletType,
    required this.requiresTx,
    this.proof = false,
  });
}

class _MockMember {
  final String id;
  final String number;
  String name;
  final String phone;
  final String joinedMonth;
  final DateTime joinedAt;
  List<UserRole> roles;
  String? email;
  String? address;
  String? nid;
  String? photoPath;
  Nominee? nominee;
  MemberStatus status = MemberStatus.active;
  String password = MockSamitiRepository.demoPassword;
  bool mustChange = false;

  _MockMember({
    required this.id,
    required this.number,
    required this.name,
    required this.phone,
    required this.joinedMonth,
    required this.joinedAt,
    required this.roles,
    this.email,
    this.address,
    this.nid,
    this.nominee,
  });
}

class _MockAccount {
  final String id;
  final String memberId;
  final String number;
  final String? label;
  final AccountStatus status;
  final String openedMonth;
  final String? inactiveFrom;

  _MockAccount({
    required this.id,
    required this.memberId,
    required this.number,
    required this.label,
    required this.status,
    required this.openedMonth,
    this.inactiveFrom,
  });

  bool isActiveIn(String month) =>
      openedMonth.compareTo(month) <= 0 && (inactiveFrom == null || month.compareTo(inactiveFrom!) < 0);
}

class _MockCycle {
  final String id;
  final String memberId;
  final String month;
  final int perAccount;
  final List<CycleLine> lines;
  final int dueDay;
  final DateTime dueDate;
  final int graceDays;
  final paidByAccount = <String, int>{};
  int paid = 0;
  int lateFee = 0;
  int waivedLateFee = 0;
  String? waiverReason;
  WaiverStatus waiverStatus = WaiverStatus.none;
  String? waiverRequestReason;

  _MockCycle({
    required this.id,
    required this.memberId,
    required this.month,
    required this.perAccount,
    required this.lines,
    required this.dueDay,
    required this.dueDate,
    required this.graceDays,
  });

  int get base => lines.fold(0, (s, l) => s + l.amount);
}
