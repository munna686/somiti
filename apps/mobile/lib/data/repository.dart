import 'models.dart';

/// Everything the app can ask of the backend.
///
/// Implementations must never compute financial amounts on the device: dues,
/// charges, late fees, balances and totals all come from the server. The only
/// exception is [MockSamitiRepository], which stands in for the server itself.
///
/// Staff methods are enforced by role on the server; the app hides what a role
/// cannot do but never relies on that alone.
abstract class SamitiRepository {
  // Auth
  Future<void> login(String memberCode, String password);
  Future<void> logout();
  Future<bool> hasSession();
  Future<void> requestPasswordResetOtp(String memberCode);
  Future<void> resetPassword(String memberCode, String otp, String newPassword);
  Future<void> changePassword(String oldPassword, String newPassword);

  /// E-mails a password-reset link. [identifier] is the e-mail address (or
  /// member code / phone, which only explains what to do). Staff may call it
  /// with a member's e-mail from the admin panel.
  Future<void> sendPasswordResetEmail(String identifier);

  /// E-mails a verification link to the signed-in member's login address.
  Future<void> sendEmailVerification();

  /// Re-reads the login and reports whether the e-mail is verified now.
  Future<bool> checkEmailVerified();

  // Membership application (no login needed)
  Future<MembershipApplication> submitApplication(ApplicationRequest request);

  // Profile & settings
  Future<Me> me();
  Future<PublicSettings> publicSettings();
  Future<Me> updateProfile({String? email, String? address});
  Future<Me> uploadProfilePhoto(String filePath);
  Future<Me> saveNominee(Nominee nominee);

  // Accounts & contributions
  Future<List<Account>> myAccounts();

  /// The month the member should pay next: the oldest unsettled month, or the
  /// current month when everything older is paid.
  Future<ContributionCycle?> currentContribution();
  Future<Paged<ContributionCycle>> contributionHistory({String? cursor});

  // Payments
  Future<PaymentSubmission> submitPayment(SubmitPaymentRequest request);
  Future<Paged<PaymentSubmission>> myPayments({String? cursor});
  Future<PaymentSubmission> payment(String id);

  // Ledger
  Future<Paged<LedgerEntry>> myLedger(LedgerFilter filter, {String? cursor});

  // DPS & society
  Future<DpsOverview> dps();
  Future<SocietyOverview> societyOverview();

  // Notifications
  Future<List<AppNotification>> notifications();
  Future<void> markNotificationRead(String id);

  /// Registers this phone for push notifications of the signed-in member
  /// (no-op where push is not available).
  Future<void> savePushToken(String token, String platform);
  Future<void> removePushToken(String token);

  // --- Staff --------------------------------------------------------------

  Future<AdminDashboard> adminDashboard();

  // Payment verification (accountant, president)
  Future<Paged<PaymentReview>> paymentQueue({SubmissionStatus? status, String? cursor});
  Future<PaymentReview> paymentReview(String submissionId);
  Future<void> verifyPayment(String submissionId, {String? note});
  Future<void> rejectPayment(String submissionId, String reason);
  Future<void> requestClarification(String submissionId, String message);

  // Dues & late fees (secretary, president waive)
  Future<DuesSummary> duesSummary(String month);
  Future<Paged<MemberDue>> memberDues(String month, {DueFilter filter = DueFilter.all, String? cursor});
  Future<void> requestLateFeeWaiver(String cycleId, String reason);
  Future<void> waiveLateFee(String cycleId, String reason);
  Future<void> rejectLateFeeWaiver(String cycleId, String reason);

  // Members (secretary, president manage)
  Future<Paged<MemberRow>> members({String? query, MemberStatus? status, String? cursor});
  Future<MemberDetail> memberDetail(String memberId);
  Future<void> setMemberStatus(String memberId, MemberStatus status, String reason);
  Future<void> setMemberRoles(String memberId, List<UserRole> roles);

  // Applications (secretary, president)
  Future<Paged<MembershipApplication>> applications({ApplicationStatus? status, String? cursor});
  /// Returns the new member's temporary password when the backend
  /// generates one (null when the default demo password applies).
  Future<String?> approveApplication(
    String applicationId, {
    List<UserRole>? roles,
    String? startMonth,
    bool includeLateFee = false,
  });
  Future<void> rejectApplication(String applicationId, String reason);

  // Settings (president)
  Future<ContributionSettings> contributionSettings();
  Future<void> updateContributionSettings(ContributionSettingsUpdate update);
  Future<void> updatePaymentMethod(PaymentMethodUpdate update);
  Future<void> updateVisibility(MemberVisibility visibility);

  /// Organisation name, address, phone, registration no. and logo (president).
  /// [logoFilePath] replaces the logo; [removeLogo] goes back to the default.
  Future<void> updateOrgInfo(OrgInfo org, {String? logoFilePath, bool removeLogo = false});

  Future<Paged<AuditLogEntry>> auditLog({String? cursor});

  // Notices (secretary, president). Returns how many members received it.
  Future<int> sendNotice(NoticeRequest request);
  Future<List<SentNotice>> sentNotices();

  /// Daily contribution reminders on members' phones (secretary, president).
  Future<void> updateReminderSettings(ReminderSettings settings);

  // Password reset by the secretary / president. Returns the new temporary
  // password; the member must change it at the next login.
  Future<String> resetMemberPassword(String memberId);

  // Society savings account & DPS (staff)
  Future<SocietyFunds> societyFunds();

  /// Accountant records money moved into/out of the savings account or DPS.
  /// It counts only after every role in the approval setting has approved.
  /// Money collected from members in [month] and what is left to deposit.
  Future<MonthCollection> monthlyCollection(String month);

  Future<void> recordSocietyTransaction(SocietyTransactionRequest request);
  Future<void> approveSocietyTransaction(String id);
  Future<void> rejectSocietyTransaction(String id, String reason);

  // Savings / DPS settings (president)
  Future<void> updateSavingsAccount(SavingsAccountConfig config);
  Future<void> updateDpsConfig(DpsConfig config);
  Future<void> updateTransactionApprovers(List<UserRole> roles);

  // --- Investments from total savings (president / accountant record,
  //     president / secretary / accountant approve per settings) -----------

  Future<List<Investment>> investments();
  Future<void> recordInvestment(InvestmentRequest request);
  Future<void> approveInvestment(String id);
  Future<void> rejectInvestment(String id, String reason);

  Future<List<InvestmentAdjustment>> investmentAdjustments(String investmentId);
  Future<void> recordInvestmentAdjustment(InvestmentAdjustmentRequest request);
  Future<void> approveInvestmentAdjustment(String id);
  Future<void> rejectInvestmentAdjustment(String id, String reason);

  // --- Society expenses (accountant / president / secretary record; the
  //     president or secretary, not the recorder, approves) ---------------

  Future<void> recordExpense(SocietyExpenseRequest request);
  Future<void> approveExpense(String id);
  Future<void> rejectExpense(String id, String reason);
}
