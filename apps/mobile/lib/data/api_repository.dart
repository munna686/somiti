import 'package:dio/dio.dart';

import '../core/errors.dart';
import 'models.dart';
import 'repository.dart';
import 'token_storage.dart';

/// REST client for the Samiti backend (see requirment.md §25 and §49).
///
/// Responses use the envelope `{ success, data, message }` or
/// `{ success: false, error: { code, message, details } }`.
class ApiSamitiRepository implements SamitiRepository {
  final Dio _dio;
  final Dio _refreshDio;
  final TokenStorage _tokens;
  final void Function() onSessionExpired;

  ApiSamitiRepository({
    required String baseUrl,
    required TokenStorage tokens,
    required this.onSessionExpired,
  })  : _tokens = tokens,
        _dio = Dio(_options(baseUrl)),
        _refreshDio = Dio(_options(baseUrl)) {
    _dio.interceptors.add(QueuedInterceptorsWrapper(
      onRequest: (options, handler) async {
        final t = await _tokens.read();
        if (t != null && options.extra['skipAuth'] != true) {
          options.headers['Authorization'] = 'Bearer ${t.accessToken}';
        }
        handler.next(options);
      },
      onError: (err, handler) async {
        final isAuthCall = err.requestOptions.extra['skipAuth'] == true;
        final retried = err.requestOptions.extra['retried'] == true;
        if (err.response?.statusCode != 401 || isAuthCall || retried) {
          return handler.next(err);
        }
        final refreshed = await _tryRefresh();
        if (!refreshed) {
          await _tokens.clear();
          onSessionExpired();
          return handler.next(err);
        }
        try {
          final t = await _tokens.read();
          final opts = err.requestOptions
            ..extra['retried'] = true
            ..headers['Authorization'] = 'Bearer ${t!.accessToken}';
          handler.resolve(await _dio.fetch(opts));
        } on DioException catch (e) {
          handler.next(e);
        }
      },
    ));
  }

  static BaseOptions _options(String baseUrl) => BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'Accept': 'application/json'},
      );

  Future<bool> _tryRefresh() async {
    final t = await _tokens.read();
    if (t == null) return false;
    try {
      final res = await _refreshDio.post('/auth/refresh', data: {'refreshToken': t.refreshToken});
      final data = _unwrap(res.data) as Map<String, dynamic>;
      await _tokens.write(AuthTokens.fromJson(data));
      return true;
    } catch (_) {
      return false;
    }
  }

  // --- envelope handling ----------------------------------------------------

  static Object? _unwrap(Object? body) {
    if (body is Map<String, dynamic>) {
      if (body['success'] == true) return body['data'];
      final e = body['error'];
      if (e is Map<String, dynamic>) {
        throw AppException(
          e['code'] as String? ?? ErrorCodes.unknown,
          e['message'] as String? ?? 'Request failed',
          e['details'] as Map<String, dynamic>?,
        );
      }
    }
    throw const AppException(ErrorCodes.unknown, 'Unexpected server response');
  }

  Future<T> _call<T>(Future<Response<dynamic>> Function() send, T Function(Object? data) parse) async {
    try {
      final res = await send();
      return parse(_unwrap(res.data));
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map<String, dynamic>) _unwrap(body); // throws AppException
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw const AppException(ErrorCodes.network, 'Network unavailable');
      }
      if (e.response?.statusCode == 401) {
        throw const AppException(ErrorCodes.authSessionExpired, 'Session expired');
      }
      throw AppException(ErrorCodes.unknown, e.message ?? 'Request failed');
    }
  }

  Map<String, dynamic> _map(Object? d) => d as Map<String, dynamic>;
  List<Map<String, dynamic>> _items(Object? d) => (d as List).cast<Map<String, dynamic>>();
  static final _noAuth = Options(extra: {'skipAuth': true});

  // --- auth -----------------------------------------------------------------

  @override
  Future<void> login(String memberCode, String password) async {
    final tokens = await _call(
      () => _dio.post('/auth/login', data: {'memberCode': memberCode, 'password': password}, options: _noAuth),
      (d) => AuthTokens.fromJson(_map(d)),
    );
    await _tokens.write(tokens);
  }

  @override
  Future<void> logout() async {
    final t = await _tokens.read();
    try {
      if (t != null) {
        await _dio.post('/auth/logout', data: {'refreshToken': t.refreshToken});
      }
    } catch (_) {
      // Local sign-out must succeed even if the server is unreachable.
    } finally {
      await _tokens.clear();
    }
  }

  @override
  Future<bool> hasSession() async => (await _tokens.read()) != null;

  @override
  Future<void> requestPasswordResetOtp(String memberCode) => _call(
        () => _dio.post('/auth/password/otp', data: {'memberCode': memberCode}, options: _noAuth),
        (_) {},
      );

  @override
  Future<void> resetPassword(String memberCode, String otp, String newPassword) => _call(
        () => _dio.post('/auth/password/reset',
            data: {'memberCode': memberCode, 'otp': otp, 'newPassword': newPassword}, options: _noAuth),
        (_) {},
      );

  @override
  Future<void> changePassword(String oldPassword, String newPassword) => _call(
        () => _dio.post('/auth/password/change',
            data: {'oldPassword': oldPassword, 'newPassword': newPassword}),
        (_) {},
      );

  // --- profile --------------------------------------------------------------

  @override
  Future<Me> me() => _call(() => _dio.get('/me'), (d) => Me.fromJson(_map(d)));

  @override
  Future<PublicSettings> publicSettings() =>
      _call(() => _dio.get('/settings/public'), (d) => PublicSettings.fromJson(_map(d)));

  // --- accounts & contributions --------------------------------------------

  @override
  Future<List<Account>> myAccounts() async {
    final profile = await me();
    return _call(
      () => _dio.get('/members/${profile.memberId}/accounts'),
      (d) => _items(d).map(Account.fromJson).toList(),
    );
  }

  @override
  Future<ContributionCycle?> currentContribution() => _call(
        () => _dio.get('/contributions/current'),
        (d) => d == null ? null : ContributionCycle.fromJson(_map(d)),
      );

  @override
  Future<Paged<ContributionCycle>> contributionHistory({String? cursor}) => _call(
        () => _dio.get('/contributions/history', queryParameters: {if (cursor != null) 'cursor': cursor}),
        (d) => Paged.fromJson(_map(d), ContributionCycle.fromJson),
      );

  // --- payments -------------------------------------------------------------

  @override
  Future<PaymentSubmission> submitPayment(SubmitPaymentRequest r) async {
    final form = FormData.fromMap({
      'cycleId': r.cycleId,
      'method': r.method.wire,
      if (r.transactionId != null) 'transactionId': r.transactionId,
      'amount': r.amount,
      'paymentDate': r.paymentDate.toUtc().toIso8601String(),
      if (r.note != null && r.note!.isNotEmpty) 'note': r.note,
      if (r.proofFilePath != null) 'proof': await MultipartFile.fromFile(r.proofFilePath!),
    });
    return _call(
      () => _dio.post('/payments/submit',
          data: form, options: Options(headers: {'Idempotency-Key': r.idempotencyKey})),
      (d) => PaymentSubmission.fromJson(_map(d)),
    );
  }

  @override
  Future<Paged<PaymentSubmission>> myPayments({String? cursor}) => _call(
        () => _dio.get('/payments/my', queryParameters: {if (cursor != null) 'cursor': cursor}),
        (d) => Paged.fromJson(_map(d), PaymentSubmission.fromJson),
      );

  @override
  Future<PaymentSubmission> payment(String id) =>
      _call(() => _dio.get('/payments/$id'), (d) => PaymentSubmission.fromJson(_map(d)));

  // --- ledger ---------------------------------------------------------------

  @override
  Future<Paged<LedgerEntry>> myLedger(LedgerFilter filter, {String? cursor}) => _call(
        () => _dio.get('/ledger/my', queryParameters: {
          ...filter.toQuery(),
          if (cursor != null) 'cursor': cursor,
        }),
        (d) => Paged.fromJson(_map(d), LedgerEntry.fromJson),
      );

  // --- DPS & society --------------------------------------------------------

  @override
  Future<DpsOverview> dps() => _call(() => _dio.get('/dps'), (d) => DpsOverview.fromJson(_map(d)));

  @override
  Future<SocietyOverview> societyOverview() =>
      _call(() => _dio.get('/society/overview'), (d) => SocietyOverview.fromJson(_map(d)));

  // --- notifications --------------------------------------------------------

  @override
  Future<List<AppNotification>> notifications() => _call(
        () => _dio.get('/notifications'),
        (d) => _items(_map(d)['items']).map(AppNotification.fromJson).toList(),
      );

  @override
  Future<void> markNotificationRead(String id) =>
      _call(() => _dio.post('/notifications/$id/read'), (_) {});

  @override
  Future<void> savePushToken(String token, String platform) =>
      _call(() => _dio.post('/push-tokens', data: {'token': token, 'platform': platform}), (_) {});

  @override
  Future<void> removePushToken(String token) =>
      _call(() => _dio.delete('/push-tokens/${Uri.encodeComponent(token)}'), (_) {});

  // --- profile & applications -------------------------------------------------

  @override
  Future<Me> updateProfile({String? email, String? address}) => _call(
        () => _dio.patch('/me', data: {'email': email, 'address': address}),
        (d) => Me.fromJson(_map(d)),
      );

  @override
  Future<Me> uploadProfilePhoto(String filePath) async {
    final form = FormData.fromMap({'photo': await MultipartFile.fromFile(filePath)});
    return _call(() => _dio.post('/me/photo', data: form), (d) => Me.fromJson(_map(d)));
  }

  @override
  Future<Me> saveNominee(Nominee nominee) =>
      _call(() => _dio.put('/me/nominee', data: nominee.toJson()), (d) => Me.fromJson(_map(d)));

  @override
  Future<MembershipApplication> submitApplication(ApplicationRequest r) async {
    final form = FormData.fromMap({
      'name': r.name,
      'phone': r.phone,
      if (r.email != null) 'email': r.email,
      'nid': r.nid,
      if (r.dateOfBirth != null) 'dateOfBirth': r.dateOfBirth!.toUtc().toIso8601String(),
      'address': r.address,
      'accounts': r.accounts,
      'nominee[name]': r.nominee.name,
      'nominee[relation]': r.nominee.relation,
      if (r.nominee.phone != null) 'nominee[phone]': r.nominee.phone,
      if (r.nominee.nid != null) 'nominee[nid]': r.nominee.nid,
      if (r.photoPath != null) 'photo': await MultipartFile.fromFile(r.photoPath!),
    });
    return _call(
      () => _dio.post('/applications', data: form, options: _noAuth),
      (d) => MembershipApplication.fromJson(_map(d)),
    );
  }

  // --- staff ------------------------------------------------------------------

  Map<String, dynamic> _q(Map<String, Object?> params) =>
      {for (final e in params.entries) if (e.value != null) e.key: e.value};

  @override
  Future<AdminDashboard> adminDashboard() =>
      _call(() => _dio.get('/admin/dashboard'), (d) => AdminDashboard.fromJson(_map(d)));

  @override
  Future<Paged<PaymentReview>> paymentQueue({SubmissionStatus? status, String? cursor}) => _call(
        () => _dio.get('/payments', queryParameters: _q({'status': status?.wire, 'cursor': cursor})),
        (d) => Paged.fromJson(_map(d), PaymentReview.fromJson),
      );

  @override
  Future<PaymentReview> paymentReview(String submissionId) =>
      _call(() => _dio.get('/payments/$submissionId/review'), (d) => PaymentReview.fromJson(_map(d)));

  @override
  Future<void> verifyPayment(String submissionId, {String? note}) => _call(
        () => _dio.post('/payments/$submissionId/verify',
            data: {'note': note}, options: Options(headers: {'Idempotency-Key': 'verify-$submissionId'})),
        (_) {},
      );

  @override
  Future<void> rejectPayment(String submissionId, String reason) =>
      _call(() => _dio.post('/payments/$submissionId/reject', data: {'reason': reason}), (_) {});

  @override
  Future<void> requestClarification(String submissionId, String message) =>
      _call(() => _dio.post('/payments/$submissionId/clarify', data: {'message': message}), (_) {});

  @override
  Future<DuesSummary> duesSummary(String month) => _call(
        () => _dio.get('/contributions/dues/summary', queryParameters: {'month': month}),
        (d) => DuesSummary.fromJson(_map(d)),
      );

  @override
  Future<Paged<MemberDue>> memberDues(String month, {DueFilter filter = DueFilter.all, String? cursor}) => _call(
        () => _dio.get('/contributions/dues',
            queryParameters: _q({'month': month, 'filter': filter.wire, 'cursor': cursor})),
        (d) => Paged.fromJson(_map(d), MemberDue.fromJson),
      );

  @override
  Future<void> requestLateFeeWaiver(String cycleId, String reason) =>
      _call(() => _dio.post('/contributions/$cycleId/request-waiver', data: {'reason': reason}), (_) {});

  @override
  Future<void> waiveLateFee(String cycleId, String reason) =>
      _call(() => _dio.post('/contributions/$cycleId/waive-late-fee', data: {'reason': reason}), (_) {});

  @override
  Future<void> rejectLateFeeWaiver(String cycleId, String reason) =>
      _call(() => _dio.post('/contributions/$cycleId/reject-waiver', data: {'reason': reason}), (_) {});

  @override
  Future<Paged<MemberRow>> members({String? query, MemberStatus? status, String? cursor}) => _call(
        () => _dio.get('/members', queryParameters: _q({'q': query, 'status': status?.wire, 'cursor': cursor})),
        (d) => Paged.fromJson(_map(d), MemberRow.fromJson),
      );

  @override
  Future<MemberDetail> memberDetail(String memberId) =>
      _call(() => _dio.get('/members/$memberId'), (d) => MemberDetail.fromJson(_map(d)));

  @override
  Future<void> setMemberStatus(String memberId, MemberStatus status, String reason) => _call(
        () => _dio.patch('/members/$memberId/status', data: {'status': status.wire, 'reason': reason}),
        (_) {},
      );

  @override
  Future<void> setMemberRoles(String memberId, List<UserRole> roles) => _call(
        () => _dio.put('/members/$memberId/roles', data: {'roles': roles.map((r) => r.wire).toList()}),
        (_) {},
      );

  @override
  Future<Paged<MembershipApplication>> applications({ApplicationStatus? status, String? cursor}) => _call(
        () => _dio.get('/admin/applications', queryParameters: _q({'status': status?.wire, 'cursor': cursor})),
        (d) => Paged.fromJson(_map(d), MembershipApplication.fromJson),
      );

  @override
  Future<String?> approveApplication(
    String applicationId, {
    List<UserRole>? roles,
    String? startMonth,
    bool includeLateFee = false,
  }) =>
      _call(() => _dio.post('/admin/applications/$applicationId/approve', data: {
        if (roles != null) 'roles': roles.map((r) => r.wire).toList(),
        if (startMonth != null) 'startMonth': startMonth,
        'includeLateFee': includeLateFee,
      }), (d) => d is Map ? d['temporaryPassword'] as String? : null);

  @override
  Future<void> rejectApplication(String applicationId, String reason) =>
      _call(() => _dio.post('/admin/applications/$applicationId/reject', data: {'reason': reason}), (_) {});

  @override
  Future<ContributionSettings> contributionSettings() =>
      _call(() => _dio.get('/settings/contribution'), (d) => ContributionSettings.fromJson(_map(d)));

  @override
  Future<void> updateContributionSettings(ContributionSettingsUpdate update) =>
      _call(() => _dio.patch('/settings/contribution', data: update.toJson()), (_) {});

  @override
  Future<void> updatePaymentMethod(PaymentMethodUpdate update) =>
      _call(() => _dio.patch('/settings/payment-methods/${update.method.wire}', data: update.toJson()), (_) {});

  @override
  Future<void> updateVisibility(MemberVisibility visibility) =>
      _call(() => _dio.patch('/settings/visibility', data: visibility.toJson()), (_) {});

  @override
  Future<int> sendNotice(NoticeRequest request) => _call(
        () => _dio.post('/admin/notices', data: {
          'title': request.title,
          'body': request.body,
          if (request.memberIds != null) 'memberIds': request.memberIds,
        }),
        (d) => (_map(d)['recipientCount'] as num?)?.toInt() ?? 0,
      );

  @override
  Future<List<SentNotice>> sentNotices() => _call(
        () => _dio.get('/admin/notices'),
        (d) => _items(_map(d)['items']).map(SentNotice.fromJson).toList(),
      );

  @override
  Future<void> updateReminderSettings(ReminderSettings settings) =>
      _call(() => _dio.patch('/settings/reminders', data: settings.toJson()), (_) {});

  @override
  Future<Paged<AuditLogEntry>> auditLog({String? cursor}) => _call(
        () => _dio.get('/audit-logs', queryParameters: _q({'cursor': cursor})),
        (d) => Paged.fromJson(_map(d), AuditLogEntry.fromJson),
      );

  @override
  Future<void> sendEmailVerification() => _call(() => _dio.post('/auth/email/verify'), (_) {});

  @override
  Future<bool> checkEmailVerified() => _call(() => _dio.get('/auth/email/verified'), (d) => d == true);

  @override
  Future<void> updateOrgInfo(OrgInfo org, {String? logoFilePath, bool removeLogo = false}) async {
    final form = FormData.fromMap({
      ...org.toJson()..remove('logoUrl'),
      'removeLogo': removeLogo,
      if (logoFilePath != null) 'logo': await MultipartFile.fromFile(logoFilePath),
    });
    return _call(() => _dio.put('/settings/org', data: form), (_) {});
  }

  @override
  Future<void> sendPasswordResetEmail(String identifier) =>
      _call(() => _dio.post('/auth/password/forgot', data: {'identifier': identifier}), (_) {});

  @override
  Future<String> resetMemberPassword(String memberId) => _call(
        () => _dio.post('/admin/members/$memberId/reset-password'),
        (d) => _map(d)['temporaryPassword'] as String,
      );

  @override
  Future<SocietyFunds> societyFunds() => _call(() => _dio.get('/society/funds'), (d) {
        final j = _map(d);
        return SocietyFunds(
          savings: j['savings'] == null ? null : SavingsAccountConfig.fromJson(_map(j['savings'])),
          dps: j['dps'] == null ? null : DpsConfig.fromJson(_map(j['dps'])),
          requiredApprovals: (j['requiredApprovals'] as List).map(UserRole.from).toList(),
          transactions: (j['transactions'] as List)
              .map((t) => SocietyTransaction.fromJson((t as Map).cast<String, dynamic>()))
              .toList(),
          investments: (j['investments'] as List? ?? const [])
              .map((t) => Investment.fromJson((t as Map).cast<String, dynamic>()))
              .toList(),
          investmentAdjustments: (j['investmentAdjustments'] as List? ?? const [])
              .map((t) => InvestmentAdjustment.fromJson((t as Map).cast<String, dynamic>()))
              .toList(),
          expenses: (j['expenses'] as List? ?? const [])
              .map((t) => SocietyExpense.fromJson((t as Map).cast<String, dynamic>()))
              .toList(),
        );
      });

  @override
  Future<MonthCollection> monthlyCollection(String month) => _call(() => _dio.get('/society/collections/$month'), (d) {
        final j = _map(d);
        return MonthCollection(
          month: month,
          deposited: (j['deposited'] as num).toInt(),
          payments: [
            for (final p in (j['payments'] as List).cast<Map<String, dynamic>>())
              CollectedPayment(
                memberName: p['memberName'] as String,
                memberNumber: p['memberNumber'] as String,
                reference: p['reference'] as String,
                method: PaymentMethod.from(p['method']),
                amount: (p['amount'] as num).toInt(),
                lateFee: (p['lateFee'] as num?)?.toInt() ?? 0,
                verifiedAt: DateTime.parse(p['verifiedAt'] as String),
              ),
          ],
        );
      });

  @override
  Future<void> recordSocietyTransaction(SocietyTransactionRequest r) async {
    final form = FormData.fromMap({
      'type': r.type.wire,
      'month': r.month,
      'amount': r.amount,
      'date': r.date.toUtc().toIso8601String(),
      if (r.reference != null) 'reference': r.reference,
      if (r.note != null) 'note': r.note,
      if (r.proofFilePath != null) 'proof': await MultipartFile.fromFile(r.proofFilePath!),
    });
    return _call(() => _dio.post('/society/transactions', data: form), (_) {});
  }

  @override
  Future<void> approveSocietyTransaction(String id) =>
      _call(() => _dio.post('/society/transactions/$id/approve'), (_) {});

  @override
  Future<void> rejectSocietyTransaction(String id, String reason) =>
      _call(() => _dio.post('/society/transactions/$id/reject', data: {'reason': reason}), (_) {});

  @override
  Future<void> updateSavingsAccount(SavingsAccountConfig config) =>
      _call(() => _dio.put('/society/accounts/savings', data: config.toJson()), (_) {});

  @override
  Future<void> updateDpsConfig(DpsConfig config) => _call(() => _dio.put('/dps/main', data: config.toJson()), (_) {});

  @override
  Future<void> updateTransactionApprovers(List<UserRole> roles) => _call(
      () => _dio.patch('/settings/approvals', data: {'societyTransactions': roles.map((r) => r.wire).toList()}),
      (_) {});

  // --- Investments ---

  @override
  Future<List<Investment>> investments() => _call(() => _dio.get('/society/investments'), (d) {
        final list = (d as List).cast<Map<String, dynamic>>();
        return list.map(Investment.fromJson).toList();
      });

  @override
  Future<void> recordInvestment(InvestmentRequest r) async {
    final form = FormData.fromMap({
      'name': r.name,
      'type': r.type.wire,
      'provider': r.provider,
      'accountNumber': r.accountNumber,
      'principalAmount': r.principalAmount,
      'startDate': r.startDate.toUtc().toIso8601String(),
      'maturityDate': r.maturityDate.toUtc().toIso8601String(),
      if (r.expectedRateBps != null) 'expectedRateBps': r.expectedRateBps,
      if (r.expectedMaturityAmount != null) 'expectedMaturityAmount': r.expectedMaturityAmount,
      if (r.reference != null) 'reference': r.reference,
      if (r.note != null) 'note': r.note,
      if (r.proofFilePath != null) 'proof': await MultipartFile.fromFile(r.proofFilePath!),
    });
    return _call(() => _dio.post('/society/investments', data: form), (_) {});
  }

  @override
  Future<void> approveInvestment(String id) =>
      _call(() => _dio.post('/society/investments/$id/approve'), (_) {});

  @override
  Future<void> rejectInvestment(String id, String reason) =>
      _call(() => _dio.post('/society/investments/$id/reject', data: {'reason': reason}), (_) {});

  @override
  Future<List<InvestmentAdjustment>> investmentAdjustments(String investmentId) =>
      _call(() => _dio.get('/society/investments/$investmentId/adjustments'), (d) {
        final list = (d as List).cast<Map<String, dynamic>>();
        return list.map(InvestmentAdjustment.fromJson).toList();
      });

  @override
  Future<void> recordInvestmentAdjustment(InvestmentAdjustmentRequest r) async {
    final form = FormData.fromMap({
      'investmentId': r.investmentId,
      'type': r.type.wire,
      'amount': r.amount,
      'month': r.month,
      'date': r.date.toUtc().toIso8601String(),
      if (r.reference != null) 'reference': r.reference,
      if (r.note != null) 'note': r.note,
      if (r.proofFilePath != null) 'proof': await MultipartFile.fromFile(r.proofFilePath!),
    });
    return _call(() => _dio.post('/society/investments/${r.investmentId}/adjustments', data: form), (_) {});
  }

  @override
  Future<void> approveInvestmentAdjustment(String id) =>
      _call(() => _dio.post('/society/investment-adjustments/$id/approve'), (_) {});

  @override
  Future<void> rejectInvestmentAdjustment(String id, String reason) =>
      _call(() => _dio.post('/society/investment-adjustments/$id/reject', data: {'reason': reason}), (_) {});

  @override
  Future<void> recordExpense(SocietyExpenseRequest r) async {
    final form = FormData.fromMap({
      'head': r.head.wire,
      'amount': r.amount,
      'month': r.month,
      'date': r.date.toUtc().toIso8601String(),
      if (r.description != null) 'description': r.description,
      if (r.reference != null) 'reference': r.reference,
      if (r.proofFilePath != null) 'proof': await MultipartFile.fromFile(r.proofFilePath!),
    });
    return _call(() => _dio.post('/society/expenses', data: form), (_) {});
  }

  @override
  Future<void> approveExpense(String id) => _call(() => _dio.post('/society/expenses/$id/approve'), (_) {});

  @override
  Future<void> rejectExpense(String id, String reason) =>
      _call(() => _dio.post('/society/expenses/$id/reject', data: {'reason': reason}), (_) {});
}
