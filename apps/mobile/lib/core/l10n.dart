import 'package:flutter/widgets.dart';

import '../data/models.dart';
import 'errors.dart';

/// App strings. Bangla is primary, English secondary.
class S {
  final bool bn;
  const S(this.bn);

  static S of(BuildContext context) => S(Localizations.localeOf(context).languageCode == 'bn');

  String get locale => bn ? 'bn' : 'en';
  String t(String bangla, String english) => bn ? bangla : english;

  // General
  String get appName => t('সঞ্চয় সমিতি', 'Sanchay Samiti');
  String get retry => t('আবার চেষ্টা করুন', 'Try again');
  String get cancel => t('বাতিল', 'Cancel');
  String get confirm => t('নিশ্চিত করুন', 'Confirm');
  String get ok => t('ঠিক আছে', 'OK');
  String get loadMore => t('আরও দেখুন', 'Load more');
  String get nothingHere => t('কিছু পাওয়া যায়নি', 'Nothing here yet');
  String get copied => t('কপি হয়েছে', 'Copied');
  String get language => t('ভাষা', 'Language');
  String get all => t('সব', 'All');
  String get clearFilters => t('ফিল্টার মুছুন', 'Clear filters');
  String asOf(String date) => t('$date পর্যন্ত', 'As of $date');

  // Auth
  String get login => t('লগইন', 'Log in');
  String get logout => t('লগআউট', 'Log out');
  String get logoutConfirm => t('আপনি কি লগআউট করতে চান?', 'Do you want to log out?');
  String get phone => t('মোবাইল নম্বর', 'Mobile number');
  String get memberCode => t('সদস্য কোড', 'Member code');
  String get memberCodeRequired => t('সদস্য কোড দিন', 'Enter your member code');
  String get password => t('পাসওয়ার্ড', 'Password');
  String get invalidPhone => t('সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)', 'Enter a valid mobile number (01XXXXXXXXX)');
  String get passwordRequired => t('পাসওয়ার্ড দিন', 'Enter your password');
  String get passwordTooShort => t('কমপক্ষে ৬ অক্ষর দিন', 'Use at least 6 characters');
  String get passwordsDontMatch => t('পাসওয়ার্ড মেলেনি', 'Passwords do not match');
  String get forgotPassword => t('পাসওয়ার্ড ভুলে গেছেন?', 'Forgot password?');
  String get sendOtp => t('ওটিপি পাঠান', 'Send OTP');
  String get otp => t('ওটিপি কোড', 'OTP code');
  String get otpSent => t('আপনার মোবাইলে ওটিপি পাঠানো হয়েছে', 'An OTP has been sent to your phone');
  String get otpRequired => t('ওটিপি দিন', 'Enter the OTP');
  String get newPassword => t('নতুন পাসওয়ার্ড', 'New password');
  String get confirmPassword => t('পাসওয়ার্ড নিশ্চিত করুন', 'Confirm password');
  String get resetPassword => t('পাসওয়ার্ড রিসেট', 'Reset password');
  String get passwordResetDone => t('পাসওয়ার্ড পরিবর্তন হয়েছে। এখন লগইন করুন।', 'Password changed. Please log in.');
  String get changePassword => t('পাসওয়ার্ড পরিবর্তন', 'Change password');
  String get currentPassword => t('বর্তমান পাসওয়ার্ড', 'Current password');
  String get currentPasswordRequired => t('বর্তমান পাসওয়ার্ড দিন', 'Enter current password');
  String get passwordCannotBeDefault => t('নতুন পাসওয়ার্ড 123456 হতে পারবে না', 'New password cannot be 123456');
  String get forcePasswordChangeTitle => t('পাসওয়ার্ড পরিবর্তন আবশ্যক', 'Password Change Required');
  String get forcePasswordChangeHint => t(
      'নিরাপত্তার স্বার্থে আপনাকে দেওয়া অস্থায়ী পাসওয়ার্ড বদলে নিজের একটি নতুন গোপন পাসওয়ার্ড সেট করুন।',
      'For security, replace the temporary password you were given with your own new secret password.');
  String get passwordChangedSuccess => t('পাসওয়ার্ড সফলভাবে পরিবর্তন করা হয়েছে', 'Password changed successfully');
  String get theme => t('থিম', 'Theme');
  String get lightMode => t('লাইট', 'Light');
  String get darkMode => t('ডার্ক', 'Dark');
  String get systemTheme => t('সিস্টেম', 'System');
  String get demoHint => t(
      'ডেমো লগইন আইডি (পাসওয়ার্ড: 123456):\nএডমিন / সভাপতি: MEM-000126 (মোবাইল: 01711000004)\nসেক্রেটারি / সম্পাদক: MEM-000125 (মোবাইল: 01711000003)\nঅ্যাকাউন্ট্যান্ট / হিসাবরক্ষক: MEM-000124 (মোবাইল: 01711000002)\nসাধারণ সদস্য: MEM-000123 (মোবাইল: 01711000001)',
      'Demo Logins (Password: 123456):\nAdmin / President: MEM-000126 (Mobile: 01711000004)\nSecretary: MEM-000125 (Mobile: 01711000003)\nAccountant: MEM-000124 (Mobile: 01711000002)\nMember: MEM-000123 (Mobile: 01711000001)');

  // Navigation
  String get home => t('হোম', 'Home');
  String get accounts => t('হিসাব', 'Accounts');
  String get payments => t('পেমেন্ট', 'Payments');
  String get ledger => t('হিসাবের খাতা', 'Ledger');
  String get more => t('আরও', 'More');

  // Home
  String greeting(String name) => t('আসসালামু আলাইকুম, $name', 'Assalamu Alaikum, $name');
  String get thisMonthDue => t('এই মাসের জমা', "This month's due");
  String get paid => t('পরিশোধিত', 'Paid');
  String get totalDeposited => t('মোট জমা', 'Total deposited');
  String get totalAccounts => t('মোট হিসাব', 'Total accounts');
  String get currentBalance => t('বর্তমান ব্যালেন্স', 'Current balance');
  String get pendingVerification => t('যাচাইয়ের অপেক্ষায়', 'Pending verification');
  String get nextDue => t('পরবর্তী বকেয়া', 'Next due');
  String get myAccounts => t('আমার হিসাব', 'My accounts');
  String get societyOverview => t('সমিতির সারসংক্ষেপ', 'Society overview');
  String get payNow => t('পরিশোধ করুন', 'Pay now');
  String get monthSettled => t('এই মাসের জমা পরিশোধিত', "This month's contribution is paid");
  String get noDueThisMonth => t('এই মাসে কোনো বকেয়া নেই', 'No due this month');
  String get viewAll => t('সব দেখুন', 'View all');

  // Accounts
  String get accountNumber => t('হিসাব নম্বর', 'Account number');
  String get monthly => t('মাসিক জমা', 'Monthly');
  String get balance => t('ব্যালেন্স', 'Balance');
  String get totalContributed => t('মোট জমাকৃত', 'Total contributed');
  String get openedOn => t('খোলার তারিখ', 'Opened on');
  String get lastPayment => t('সর্বশেষ জমা', 'Last payment');
  String get nextDueDate => t('পরবর্তী জমার তারিখ', 'Next due date');
  String get status => t('অবস্থা', 'Status');
  String get viewLedger => t('খাতা দেখুন', 'View ledger');
  String get accountDetails => t('হিসাবের বিবরণ', 'Account details');

  // Monthly payment
  String get monthlyPayment => t('মাসিক পেমেন্ট', 'Monthly payment');
  String get activeAccounts => t('সক্রিয় হিসাব', 'Active accounts');
  String get perAccount => t('প্রতি হিসাবে মাসিক জমা', 'Monthly contribution/account');
  String get subtotal => t('উপমোট', 'Subtotal');
  String get lateFee => t('বিলম্ব ফি', 'Late fee');
  String get alreadyPaid => t('ইতিমধ্যে পরিশোধিত', 'Already paid');
  String get outstanding => t('বাকি', 'Outstanding');
  String get paymentCharge => t('পেমেন্ট চার্জ', 'Payment charge');
  String get totalPayable => t('মোট পরিশোধযোগ্য', 'Total payable');
  String get chooseMethod => t('পেমেন্ট মাধ্যম নির্বাচন করুন', 'Choose a payment method');
  String payWith(String method) => t('$method দিয়ে পরিশোধ', 'Pay with $method');
  String get dueDate => t('শেষ তারিখ', 'Due date');
  String get graceUntil => t('অতিরিক্ত সময়', 'Grace period until');
  String get submissionPendingBanner =>
      t('আপনার একটি পেমেন্ট যাচাইয়ের অপেক্ষায় আছে।', 'You have a payment waiting for verification.');
  String get noActiveAccounts =>
      t('আপনার কোনো সক্রিয় হিসাব নেই, তাই এই মাসে কোনো জমা তৈরি হয়নি।',
          'You have no active accounts, so no contribution was generated this month.');
  String get contributionHistory => t('মাসিক জমার ইতিহাস', 'Contribution history');
  String accountsCount(int n) => t('$nটি হিসাব', '$n account${n == 1 ? '' : 's'}');

  // Submit payment
  String get submitTransaction => t('লেনদেন জমা দিন', 'Submit transaction');
  String get sendTo => t('যে নম্বরে পাঠাবেন', 'Send to');
  String get amountToSend => t('যত টাকা পাঠাবেন', 'Amount to send');
  String get howToPay => t('কীভাবে পরিশোধ করবেন', 'How to pay');
  String get paymentMethod => t('পেমেন্ট মাধ্যম', 'Payment method');
  String get transactionId => t('ট্রানজেকশন আইডি', 'Transaction ID');
  String get transactionIdHint => t('যেমন: 9A7B6C5D4E', 'e.g. 9A7B6C5D4E');
  String get receiptNumber => t('রসিদ নম্বর (ঐচ্ছিক)', 'Receipt number (optional)');
  String get transactionIdRequired => t('ট্রানজেকশন আইডি দিন', 'Enter the transaction ID');
  String get transactionIdInvalid =>
      t('৬–৩০ অক্ষরের ইংরেজি অক্ষর/সংখ্যা দিন', 'Use 6–30 letters or digits');
  String get amount => t('টাকার পরিমাণ', 'Amount');
  String get amountInvalid => t('সঠিক টাকার পরিমাণ দিন', 'Enter a valid amount');
  String get amountMustMatch => t('পরিমাণ মোট পরিশোধযোগ্যের সমান হতে হবে', 'Amount must equal the total payable');
  String amountDiffers(String expected) => t(
      'প্রত্যাশিত পরিমাণ $expected। ভিন্ন পরিমাণ হলে অ্যাকাউন্ট্যান্ট যাচাই করবেন।',
      'Expected $expected. A different amount will be reviewed by the accountant.');
  String get paymentDate => t('পেমেন্টের তারিখ', 'Payment date');
  String get screenshot => t('স্ক্রিনশট / প্রমাণ', 'Screenshot / proof');
  String get screenshotOptional => t('স্ক্রিনশট যুক্ত করুন (ঐচ্ছিক)', 'Attach screenshot (optional)');
  String get screenshotRequired => t('প্রমাণের ছবি যুক্ত করা আবশ্যক', 'A proof image is required');
  String get screenshotTooLarge => t('ছবি ৫ MB এর বেশি হতে পারবে না', 'Image must be 5 MB or smaller');
  String get screenshotBadType => t('শুধু JPG, PNG বা WEBP ছবি', 'Only JPG, PNG or WEBP images');
  String get chooseImage => t('ছবি নির্বাচন', 'Choose image');
  String get removeImage => t('ছবি সরান', 'Remove image');
  String get note => t('মন্তব্য (ঐচ্ছিক)', 'Note (optional)');
  String get submit => t('জমা দিন', 'Submit');
  String confirmSubmit(String amount, String method) =>
      t('$method এর মাধ্যমে $amount পেমেন্ট জমা দেবেন?', 'Submit $amount payment via $method?');
  String get submitNotice => t(
      'জমা দেওয়ার পর অ্যাকাউন্ট্যান্ট যাচাই করলে তবেই আপনার হিসাবে টাকা যোগ হবে।',
      'Your account is credited only after the accountant verifies the payment.');
  String get submittedTitle => t('পেমেন্ট জমা হয়েছে', 'Payment submitted');
  String get submittedBody =>
      t('যাচাই সম্পন্ন হলে আপনাকে জানানো হবে।', 'You will be notified once it is verified.');
  String get methodUnavailable => t('এই মাধ্যমটি এখন বন্ধ আছে', 'This method is currently unavailable');

  // Payment history / detail
  String get paymentHistory => t('পেমেন্ট ইতিহাস', 'Payment history');
  String get paymentDetails => t('পেমেন্টের বিবরণ', 'Payment details');
  String get reference => t('রেফারেন্স', 'Reference');
  String get forMonth => t('মাস', 'Month');
  String get submittedAmount => t('জমাকৃত পরিমাণ', 'Submitted amount');
  String get expectedAmount => t('প্রত্যাশিত পরিমাণ', 'Expected amount');
  String get submittedAt => t('জমার সময়', 'Submitted at');
  String get reviewedAt => t('যাচাইয়ের সময়', 'Reviewed at');
  String get reviewerNote => t('যাচাইকারীর মন্তব্য', 'Reviewer note');
  String get noPayments => t('এখনও কোনো পেমেন্ট নেই', 'No payments yet');
  String get devVerify => t('(ডেভ) যাচাই করুন', '(Dev) Verify as accountant');
  String get devReject => t('(ডেভ) প্রত্যাখ্যান', '(Dev) Reject as accountant');
  String get devNote => t('শুধুমাত্র মক মোডে — আসল অ্যাপে অ্যাকাউন্ট্যান্ট অ্যাডমিন প্যানেল থেকে করবেন।',
      'Mock mode only — in production the accountant does this from the admin panel.');

  // Ledger
  String get account => t('হিসাব', 'Account');
  String get type => t('ধরন', 'Type');
  String get month => t('মাস', 'Month');
  String get credit => t('জমা', 'Credit');
  String get debit => t('খরচ', 'Debit');
  String get noLedger => t('কোনো লেনদেন নেই', 'No transactions');
  String get download => t('ডাউনলোড', 'Download');
  String get pdfStatement => t('PDF স্টেটমেন্ট', 'PDF statement');
  String get csvStatement => t('CSV/Excel স্টেটমেন্ট', 'CSV/Excel statement');
  String get preparingStatement => t('স্টেটমেন্ট তৈরি হচ্ছে…', 'Preparing statement…');

  // DPS / society
  String get dps => t('ডিপিএস', 'DPS');
  String get dpsPrincipal => t('মোট ডিপিএস মূলধন', 'Total DPS principal');
  String get dpsProfit => t('মুনাফা/সুদ', 'Profit/interest');
  String get dpsCurrentValue => t('বর্তমান মূল্য', 'Current value');
  String get installment => t('কিস্তি', 'Installment');
  String get frequency => t('মেয়াদ অন্তর', 'Frequency');
  String get startDate => t('শুরুর তারিখ', 'Start date');
  String get maturityDate => t('মেয়াদপূর্তির তারিখ', 'Maturity date');
  String get expectedRate => t('প্রত্যাশিত হার', 'Expected rate');
  String get expectedMaturity => t('মেয়াদপূর্তিতে প্রত্যাশিত', 'Expected at maturity');
  String installmentsProgress(int a, int b) => t('$a / $bটি কিস্তি', '$a of $b installments');
  String get dpsHidden => t('সমিতি ডিপিএস তথ্য সদস্যদের জন্য উন্মুক্ত করেনি।', 'DPS details are not shared with members.');
  String get totalSocietySavings => t('সর্বমোট সঞ্চয়', 'Total society savings');
  String get totalDps => t('মোট ডিপিএস', 'Total DPS');
  String get totalMemberDeposits => t('সদস্যদের মোট জমা', 'Total member deposits');
  String get totalMembers => t('মোট সদস্য', 'Total members');
  String get societyPrivacy => t(
      'শুধু সমিতি কর্তৃক প্রকাশিত সামগ্রিক তথ্য দেখানো হয়। অন্য সদস্যের ব্যক্তিগত তথ্য কখনো দেখানো হয় না।',
      "Only aggregate figures published by the society are shown. Other members' data is never shown.");
  String get societyHidden => t('সমিতি কোনো সামগ্রিক তথ্য প্রকাশ করেনি।', 'The society has not published any figures.');

  // More / profile / notifications
  String get notifications => t('নোটিফিকেশন', 'Notifications');
  String get noNotifications => t('কোনো নোটিফিকেশন নেই', 'No notifications');
  String get profile => t('প্রোফাইল', 'Profile');
  String get memberNumber => t('সদস্য নম্বর', 'Member number');
  String get email => t('ইমেইল', 'Email');
  String get address => t('ঠিকানা', 'Address');
  String get memberSince => t('সদস্য হওয়ার তারিখ', 'Member since');
  String get registrationNo => t('নিবন্ধন নম্বর', 'Registration no.');
  String get contactSociety => t('সমিতির যোগাযোগ', 'Society contact');

  // Phone reminders (scheduled on the device)
  String get reminderTitle => t('মাসিক জমার কথা মনে আছে?', 'Monthly contribution reminder');
  String get reminderLastDayTitle => t('আজ জমার শেষ দিন', 'Today is the last day to pay');
  String reminderBody(String what, String deadline, int daysLeft, String? fee) {
    final left = daysLeft == 0 ? t('আজই শেষ দিন', 'today is the last day') : t('আর $daysLeft দিন বাকি', '$daysLeft days left');
    final after = fee == null ? '' : t(' এরপর $fee বিলম্ব ফি যোগ হবে।', ' After that a $fee late fee is added.');
    return t('$what — $deadline-এর মধ্যে জমা দিন, $left।$after', '$what — pay by $deadline, $left.$after');
  }

  String get reminderLateTitle => t('বিলম্ব ফি যোগ হয়েছে', 'Late fee added');
  String reminderLateBody(String month, String fee, String? owed) => t(
        '$month-এর শেষ তারিখ পার হয়েছে, $fee বিলম্ব ফি যোগ হয়েছে।${owed == null ? '' : ' মোট বকেয়া $owed।'} দ্রুত পরিশোধ করুন। (পরিশোধ করে থাকলে এই বার্তা উপেক্ষা করুন।)',
        'The $month deadline has passed and a $fee late fee was added.${owed == null ? '' : ' Total due $owed.'} Please pay soon. (Ignore this if you have paid.)',
      );

  // Notices (admin)
  String get notices => t('নোটিশ', 'Notices');
  String get noticesSubtitle => t('সবাইকে বা নির্দিষ্ট সদস্যকে নোটিশ ও রিমাইন্ডার', 'Notices to everyone or to chosen members, and reminders');
  String get newNotice => t('নতুন নোটিশ', 'New notice');
  String get noticeTitle => t('শিরোনাম', 'Title');
  String get noticeBody => t('নোটিশের বিষয়', 'Message');
  String get noticeToAll => t('সব সক্রিয় সদস্য', 'All active members');
  String get noticeToSelected => t('নির্দিষ্ট সদস্য', 'Chosen members');
  String get chooseMembers => t('সদস্য বাছাই করুন', 'Choose members');
  String chosenMembers(int n) => t('$n জন বাছাই করা হয়েছে', '$n chosen');
  String get sendNotice => t('নোটিশ পাঠান', 'Send notice');
  String sendNoticeConfirm(String to) =>
      t('$to-কে নোটিশটি পাঠাবেন? তাঁদের ফোনে নোটিফিকেশন যাবে।', 'Send this notice to $to? Their phones will be notified.');
  String noticeSent(int n) => t('$n জনকে নোটিশ পাঠানো হয়েছে', 'Notice sent to $n members');
  String get sentNotices => t('পাঠানো নোটিশ', 'Sent notices');
  String get noSentNotices => t('এখনও কোনো নোটিশ পাঠানো হয়নি', 'No notices sent yet');
  String noticeAudience(bool all, int n) => all ? t('সবাই ($n জন)', 'Everyone ($n)') : t('$n জন সদস্য', '$n members');
  String sentBy(String name) => t('পাঠিয়েছেন: $name', 'Sent by $name');
  String get done => t('ঠিক আছে', 'Done');

  String get reminderSettings => t('জমার রিমাইন্ডার', 'Contribution reminders');
  String get reminderSettingsHint => t(
      'প্রত্যেক সদস্যের ফোনে নিজে থেকেই আসে, ইন্টারনেট না থাকলেও। জমা দেওয়া বা যাচাইয়ের অপেক্ষায় থাকলে আর আসে না।',
      'Shown by each member\'s phone, even offline. They stop once the month is paid or waiting for verification.');
  String get remindersOn => t('রিমাইন্ডার চালু', 'Reminders on');
  String get reminderStartDay => t('প্রতিদিন রিমাইন্ডার শুরু (মাসের তারিখ)', 'Daily reminders start on day');
  String get reminderHour => t('কয়টায় আসবে (২৪ ঘণ্টা)', 'Time of day (24-hour)');
  String get reminderLateEvery => t('জরিমানার পর কত দিন পরপর (০ = একবার)', 'After the late fee, every N days (0 = once)');
  String reminderSummary(int start, int due, int hour) => t(
      'প্রতি মাসের $start তারিখ থেকে শেষ তারিখ ($due) পর্যন্ত প্রতিদিন $hour:00-এ',
      'Every day from the ${start}th to the deadline (${due}th) at $hour:00');

  // Deadlines, arrears, late fees
  String dueNotice(String date, String fee) =>
      t('$date-এর মধ্যে পরিশোধ করুন। এরপর $fee বিলম্ব ফি যোগ হবে।', 'Pay by $date. After that a $fee late fee is added.');
  String lateNotice(String date, String fee) =>
      t('শেষ তারিখ $date পার হয়েছে — $fee বিলম্ব ফি যোগ হয়েছে।', 'The deadline ($date) has passed — a $fee late fee was added.');
  String arrearsNotice(int n) =>
      t('আপনার $n মাসের জমা বাকি। পুরনো মাস আগে পরিশোধ করুন।', 'You have $n unpaid months. Pay the oldest first.');
  String get lateFeeWaived => t('বিলম্ব ফি (মওকুফ)', 'Late fee (waived)');
  String arrearsShort(int n, String amount) => t('$n মাস বাকি · $amount', '$n months unpaid · $amount');

  // Profile & nominee
  String get editProfile => t('প্রোফাইল সম্পাদনা', 'Edit profile');
  String get changePhoto => t('ছবি পরিবর্তন', 'Change photo');
  String get nid => t('জাতীয় পরিচয়পত্র নম্বর', 'NID number');
  String get nominee => t('নমিনি', 'Nominee');
  String get nomineeInfo => t('নমিনির তথ্য', 'Nominee information');
  String get noNominee => t('কোনো নমিনি যোগ করা হয়নি', 'No nominee added');
  String get addNominee => t('নমিনি যোগ করুন', 'Add nominee');
  String get editNominee => t('নমিনি সম্পাদনা', 'Edit nominee');
  String get relation => t('সম্পর্ক', 'Relation');
  String get fullName => t('পূর্ণ নাম', 'Full name');
  String get nameRequired => t('নাম দিন', 'Enter a name');
  String get fieldRequired => t('এই তথ্যটি দিন', 'This field is required');
  String get optional => t('ঐচ্ছিক', 'optional');
  String get dateOfBirth => t('জন্ম তারিখ', 'Date of birth');
  String get save => t('সংরক্ষণ', 'Save');
  String get saved => t('সংরক্ষিত হয়েছে', 'Saved');
  List<String> get relations => bn
      ? const ['স্ত্রী', 'স্বামী', 'বাবা', 'মা', 'ছেলে', 'মেয়ে', 'ভাই', 'বোন', 'অন্যান্য']
      : const ['Wife', 'Husband', 'Father', 'Mother', 'Son', 'Daughter', 'Brother', 'Sister', 'Other'];

  // Membership application
  String get applyForMembership => t('সদস্য হওয়ার আবেদন', 'Apply for membership');
  String get numberOfAccounts => t('কতটি হিসাব খুলতে চান', 'Number of accounts');
  String get submitApplication => t('আবেদন জমা দিন', 'Submit application');
  String applicationSubmitted(String ref) => t(
      'আপনার আবেদন ($ref) জমা হয়েছে। সেক্রেটারি অনুমোদন করলে SMS-এ জানানো হবে।',
      'Your application ($ref) was submitted. You will get an SMS once the secretary approves it.');
  String get applicationPhoto => t('আবেদনকারীর ছবি (ঐচ্ছিক)', 'Applicant photo (optional)');

  // Admin shell
  String get adminPanel => t('প্রশাসন প্যানেল', 'Admin panel');
  String get openAdminPanel => t('প্রশাসন প্যানেল খুলুন', 'Open admin panel');
  String get myAccountView => t('আমার হিসাবে ফিরুন', 'Back to my account');
  String get dashboard => t('ড্যাশবোর্ড', 'Dashboard');
  String get verify => t('যাচাই', 'Verify');
  String get members => t('সদস্য', 'Members');
  String get dues => t('বকেয়া', 'Dues');
  String get settings => t('সেটিংস', 'Settings');
  String get applications => t('সদস্য আবেদন', 'Applications');
  String get auditLog => t('অডিট লগ', 'Audit log');
  String get noAccess => t('এই অংশ দেখার অনুমতি আপনার নেই', "You don't have access to this section");
  String adminPendingBanner(int n) => t('$nটি পেমেন্ট যাচাইয়ের অপেক্ষায়', '$n payments waiting for verification');

  // Admin dashboard
  String get expected => t('প্রত্যাশিত', 'Expected');
  String get collected => t('আদায় হয়েছে', 'Collected');
  String get pendingPayments => t('যাচাই বাকি', 'Pending verification');
  String get lateMembers => t('দেরিতে পরিশোধকারী', 'Late this month');
  String get pendingApplications => t('নতুন আবেদন', 'New applications');
  String get activeMembers => t('সক্রিয় সদস্য', 'Active members');
  String membersCount(int n) => t('$n জন', '$n');

  // Payment verification
  String get pending => t('অপেক্ষমাণ', 'Pending');
  String get difference => t('পার্থক্য', 'Difference');
  String get outstandingNow => t('এই মাসে এখন বাকি', 'Still owed on this month');
  String get possibleDuplicate =>
      t('সতর্কতা: এই ট্রানজেকশন আইডি অন্য একটি পেমেন্টেও আছে', 'Warning: this transaction ID appears on another payment');
  String get approve => t('অনুমোদন', 'Approve');
  String get reject => t('প্রত্যাখ্যান', 'Reject');
  String get requestClarification => t('ব্যাখ্যা চান', 'Ask for clarification');
  String verifyConfirm(String amount, String name) =>
      t('$name-এর $amount পেমেন্ট যাচাই করবেন?', 'Verify $amount payment for $name?');
  String get verifyEffect => t(
      'যাচাই করলে সদস্যের খাতায় জমা হবে, মাসের অবস্থা আপডেট হবে এবং সদস্যকে জানানো হবে।',
      "Verifying credits the member's ledger, updates the month and notifies the member.");
  String get reason => t('কারণ', 'Reason');
  String get message => t('বার্তা', 'Message');
  String get reasonRequired => t('কারণ লিখুন', 'Enter a reason');
  String get noteForMember => t('মন্তব্য (ঐচ্ছিক)', 'Note (optional)');
  String get reviewedBy => t('যাচাইকারী', 'Reviewed by');
  String get noPendingPayments => t('যাচাইয়ের জন্য কোনো পেমেন্ট নেই', 'No payments waiting');
  String get paymentVerified => t('পেমেন্ট যাচাই করা হয়েছে', 'Payment verified');
  String get paymentRejected => t('পেমেন্ট প্রত্যাখ্যান করা হয়েছে', 'Payment rejected');
  String get clarificationSent => t('সদস্যকে বার্তা পাঠানো হয়েছে', 'Message sent to the member');

  // Dues & waivers
  String get lateFees => t('বিলম্ব ফি', 'Late fees');
  String get waivedFees => t('মওকুফকৃত', 'Waived');
  String get paidMembers => t('পরিশোধ করেছেন', 'Paid');
  String get waiveLateFee => t('বিলম্ব ফি মওকুফ', 'Waive late fee');
  String waiveConfirm(String amount, String name) =>
      t('$name-এর $amount বিলম্ব ফি মওকুফ করবেন?', 'Waive the $amount late fee for $name?');
  String get lateFeeWaivedDone => t('বিলম্ব ফি মওকুফ করা হয়েছে', 'Late fee waived');
  String get noDues => t('এই মাসে কোনো বকেয়া নেই', 'No dues for this month');
  String get late => t('দেরি', 'Late');

  // Members
  String get searchMembers => t('নাম, সদস্য নম্বর বা ফোন দিয়ে খুঁজুন', 'Search by name, member no. or phone');
  String get activate => t('সক্রিয় করুন', 'Activate');
  String get deactivate => t('নিষ্ক্রিয় করুন', 'Deactivate');
  String deactivateConfirm(String name) => t(
      '$name-কে নিষ্ক্রিয় করলে তিনি লগইন করতে পারবেন না এবং নতুন মাসিক জমা তৈরি হবে না।',
      '$name will not be able to log in and no new monthly dues will be generated.');
  String activateConfirm(String name) =>
      t('$name-কে আবার সক্রিয় করবেন? এই মাস থেকে জমা তৈরি হবে।', 'Reactivate $name? Dues start again from this month.');
  String get memberDetails => t('সদস্যের বিবরণ', 'Member details');
  String get recentMonths => t('সাম্প্রতিক মাস', 'Recent months');
  String get statusUpdated => t('অবস্থা পরিবর্তন হয়েছে', 'Status updated');

  // Applications
  String approveConfirm(String name, int n) =>
      t('$name-কে $nটি হিসাবসহ সদস্য হিসেবে অনুমোদন দেবেন?', 'Approve $name as a member with $n account(s)?');
  String applicationApproved(String number) => t('অনুমোদিত — সদস্য নম্বর $number', 'Approved — member no. $number');
  String get noApplications => t('কোনো আবেদন নেই', 'No applications');
  String get submittedOn => t('আবেদনের তারিখ', 'Submitted on');

  // Settings
  String get paymentMethods => t('পেমেন্ট মাধ্যম', 'Payment methods');
  String get contributionRules => t('মাসিক জমার নিয়ম', 'Contribution rules');
  String get chargeSection => t('পেমেন্ট চার্জ (সদস্য দেবেন)', 'Payment charge (paid by member)');
  String get chargePercent => t('শতাংশ (%)', 'Percentage (%)');
  String get chargeFixed => t('নির্দিষ্ট চার্জ (৳)', 'Fixed charge (৳)');
  String get chargePerAccount => t('প্রতি হিসাবে (৳)', 'Per account (৳)');
  String get chargeMin => t('সর্বনিম্ন (৳)', 'Minimum (৳)');
  String get chargeMax => t('সর্বোচ্চ (৳, ঐচ্ছিক)', 'Maximum (৳, optional)');
  String get chargeInvalid => t('সঠিক সংখ্যা দিন (সর্বোচ্চ ২ দশমিক)', 'Enter a valid number (up to 2 decimals)');
  String get noCharge => t('চার্জ নেই', 'No charge');
  String chargeExample(String base, String charge) =>
      t('উদাহরণ: $base বকেয়ায় চার্জ $charge', 'Example: $charge charge on a $base due');
  String get visibilityTab => t('সদস্যরা কী দেখবেন', 'Member visibility');
  String get visibilityHelp => t(
      'সদস্যদের অ্যাপে সমিতির কোন মোট হিসাব দেখানো হবে তা ঠিক করুন। অন্য সদস্যের ব্যক্তিগত তথ্য কখনো দেখানো হয় না।',
      "Choose which society totals members can see. Other members' personal data is never shown.");
  String get showTotalSavings => t('সর্বমোট সঞ্চয়', 'Total society savings');
  String get showTotalDps => t('ডিপিএস (মোট ও বিবরণ)', 'DPS (totals and details)');
  String get showTotalDeposits => t('সদস্যদের মোট জমা', 'Total member deposits');
  String get showTotalMembers => t('মোট সক্রিয় সদস্য', 'Total active members');

  // Password reset by staff
  String get resetMemberPassword => t('অস্থায়ী পাসওয়ার্ড দিন', 'Give a temporary password');

  // E-mail verification
  String get verifyEmailTitle => t('ইমেইল যাচাই করুন', 'Verify your e-mail');
  String verifyEmailBody(String email) => t(
      '$email ঠিকানায় একটি যাচাই-লিংক পাঠানো হয়েছে। মেইল খুলে লিংকে ক্লিক করুন, তারপর নিচের "যাচাই করেছি" বাটন চাপুন। Inbox-এ না পেলে Spam ফোল্ডার দেখুন।',
      'A verification link was sent to $email. Open it, click the link, then tap "I have verified" below. Check Spam if it is not in your inbox.');
  String get iHaveVerified => t('যাচাই করেছি', 'I have verified');
  String get resendVerification => t('আবার মেইল পাঠান', 'Send the e-mail again');
  String get verificationSent => t('যাচাই-মেইল পাঠানো হয়েছে', 'Verification e-mail sent');
  String get notVerifiedYet =>
      t('এখনও যাচাই হয়নি। মেইলের লিংকে ক্লিক করে আবার চেষ্টা করুন।', 'Not verified yet. Click the link in the e-mail, then try again.');

  // Members on member-code login must add a working e-mail
  String get addEmailTitle => t('আপনার সঠিক ইমেইল দিন', 'Add your e-mail');
  String get addEmailBody => t(
      'আপনার অ্যাকাউন্টে সঠিক ইমেইল নেই। নিজের ইমেইল দিন — সেখানে একটি যাচাই-লিংক যাবে। এরপর থেকে ইমেইল দিয়ে লগইন করতে পারবেন এবং পাসওয়ার্ড ভুলে গেলে নিজেই রিসেট করতে পারবেন।',
      'Your account has no working e-mail. Enter yours and we will send a verification link. You can then log in with it and reset a forgotten password yourself.');
  String get sendVerificationLink => t('যাচাই-লিংক পাঠান', 'Send verification link');
  String get invalidEmail => t('সঠিক ইমেইল ঠিকানা লিখুন', 'Enter a valid e-mail address');
  String addEmailSent(String email) => t(
      '$email ঠিকানায় যাচাই-লিংক পাঠানো হয়েছে। মেইল খুলে লিংকে ক্লিক করুন (Inbox-এ না পেলে Spam দেখুন)। তারপর নিচের বাটন চেপে এই ইমেইল ও একই পাসওয়ার্ড দিয়ে আবার লগইন করুন।',
      'A verification link was sent to $email. Click it (check Spam too), then tap below and log in again with this e-mail and the same password.');
  String get verifiedLoginAgain => t('যাচাই করেছি — আবার লগইন করুন', 'Verified — log in again');
  String get changeEmail => t('ইমেইল বদলান', 'Change e-mail');

  // Organisation info (president)
  String get orgTab => t('সমিতি', 'Society');
  String get orgName => t('সমিতির নাম (ইংরেজি)', 'Society name (English)');
  String get orgNameBn => t('সমিতির নাম (বাংলা)', 'Society name (Bangla)');
  String get orgPhone => t('যোগাযোগের ফোন', 'Contact phone');
  String get logo => t('লোগো', 'Logo');
  String get changeLogo => t('লোগো বদলান', 'Change logo');
  String get removeLogo => t('ডিফল্ট লোগো', 'Default logo');
  String get logoHint => t('বর্গাকার ছবি, সর্বোচ্চ ২০০ KB', 'Square image, up to 200 KB');

  // E-mail login & reset links
  String get loginIdentifier => t('সদস্য কোড বা ইমেইল', 'Member code or e-mail');
  String get loginIdentifierHint => t('MEM-000123 / name@gmail.com', 'MEM-000123 / name@gmail.com');
  String get emailAddress => t('আপনার ইমেইল ঠিকানা', 'Your e-mail address');
  String get emailRequired => t('ইমেইল ঠিকানা দিন', 'Enter your e-mail address');
  String get sendResetLink => t('রিসেট লিংক পাঠান', 'Send reset link');
  String get forgotPasswordHelp => t(
      'আপনার সদস্য কোড বা সমিতিতে দেওয়া ইমেইল লিখুন। আপনার ইমেইলে নতুন পাসওয়ার্ড সেট করার লিংক যাবে। ইমেইল না থাকলে সেক্রেটারির সাথে যোগাযোগ করুন।',
      'Enter your member code or the e-mail you gave the society. A link to set a new password will be e-mailed to you. No e-mail? Contact the secretary.');
  String get resetLinkSentTitle => t('ইমেইল দেখুন', 'Check your e-mail');
  String resetLinkSent(String email) => t(
      '$email ঠিকানায় অ্যাকাউন্ট থাকলে পাসওয়ার্ড রিসেটের লিংক পাঠানো হয়েছে। Inbox না পেলে Spam ফোল্ডারও দেখুন।',
      'If an account uses $email, a password-reset link has been sent. Check Spam too.');
  String get emailResetLink => t('রিসেট লিংক ইমেইল করুন', 'E-mail a reset link');
  String emailResetLinkConfirm(String name, String email) =>
      t('$name-কে ($email) পাসওয়ার্ড রিসেটের লিংক পাঠাবেন?', 'Send a password-reset link to $name ($email)?');
  String resetPasswordConfirm(String name) => t(
      '$name-এর জন্য নতুন অস্থায়ী পাসওয়ার্ড তৈরি হবে। পুরনো পাসওয়ার্ড আর কাজ করবে না। চালিয়ে যাবেন?',
      'A new temporary password will be created for $name. The old password will stop working. Continue?');
  String get newTemporaryPassword => t('নতুন অস্থায়ী পাসওয়ার্ড', 'New temporary password');
  String temporaryPasswordHint(String code) => t(
      'সদস্য কোড $code আর এই পাসওয়ার্ড দিয়ে লগইন করবেন। লগইনের পর নিজের পাসওয়ার্ড দিতে বাধ্য করা হবে। পাসওয়ার্ডটা গোপনে জানান।',
      'They log in with member code $code and this password, and must set their own password right after. Share it privately.');

  // Society funds: savings account & DPS
  String get societyFunds => t('সঞ্চয় হিসাব ও ডিপিএস', 'Savings & DPS');
  String get societyFundsSubtitle =>
      t('ব্যাংকে জমা, ডিপিএস কিস্তি ও অনুমোদন', 'Bank deposits, DPS installments and approvals');
  String get savingsAccount => t('সমিতির সঞ্চয় হিসাব', 'Society savings account');
  String get savingsBalance => t('সঞ্চয় হিসাবের ব্যালেন্স', 'Savings balance');
  String get dpsMonthly => t('মাসিক ডিপিএস কিস্তি', 'Monthly DPS installment');
  String get dpsMonths => t('ডিপিএস কিস্তির মাস', 'DPS installment months');
  String get dpsPaidLegend => t('জমা হয়েছে', 'Paid');
  String get dpsPendingLegend => t('অনুমোদনের অপেক্ষায়', 'Awaiting approval');
  String get dpsMissedLegend => t('বাকি', 'Missed');
  String get dpsUpcomingLegend => t('সামনে', 'Upcoming');
  String get dpsDuration => t('মেয়াদ', 'Duration');
  String monthsCount(int n) => t('$n মাস', '$n months');
  String get profitRate => t('মুনাফার হার (বার্ষিক %)', 'Profit rate (yearly %)');
  String get estimatedProfit => t('আনুমানিক মুনাফা', 'Estimated profit');
  String get estimatedNote => t('ব্যাংকের হিসাব আলাদা হতে পারে', 'The bank may calculate differently');
  String get pendingApprovals => t('অনুমোদনের অপেক্ষায়', 'Awaiting approval');
  String get noPendingApprovals => t('অনুমোদনের অপেক্ষায় কিছু নেই', 'Nothing awaiting approval');
  String get allTransactions => t('সব লেনদেন', 'All transactions');
  String get noSocietyTransactions => t('এখনও কোনো লেনদেন নেই', 'No transactions yet');
  String get newEntry => t('নতুন এন্ট্রি', 'New entry');
  String get entryType => t('ধরন', 'Type');
  String get forTheMonth => t('কোন মাসের', 'For month');
  String get depositDate => t('জমা/ট্রান্সফারের তারিখ', 'Deposit/transfer date');
  String get bankReference => t('ব্যাংক রেফারেন্স / স্লিপ নম্বর', 'Bank reference / slip no.');
  String get bankSlip => t('জমার স্লিপ/স্টেটমেন্টের ছবি', 'Photo of slip/statement');
  String get depositLockedNote => t('এই মাসে সদস্যদের কাছ থেকে যত টাকা উঠেছে (চার্জ বাদে), ঠিক ততই জমা দিতে হবে।',
      'Must equal what members paid this month (excluding charges).');
  String get collectionBreakdown => t('এই মাসের আদায়', "This month's collection");
  String get noCollectionThisMonth => t('এই মাসে এখনও কোনো পেমেন্ট যাচাই হয়নি।', 'No payments verified this month yet.');
  String get monthCollected => t('মোট আদায় (জরিমানাসহ)', 'Collected (incl. late fees)');
  String get alreadyDeposited => t('আগেই জমা দেওয়া', 'Already deposited');
  String get toDeposit => t('জমা দিতে হবে', 'To deposit');
  String get nothingToDeposit => t('এই মাসের সব টাকা জমা দেওয়া হয়ে গেছে।', 'Everything collected this month is deposited.');
  String get submitForApproval => t('অনুমোদনের জন্য পাঠান', 'Send for approval');
  String entrySubmitted(String who) =>
      t('পাঠানো হয়েছে। $who অনুমোদন দিলে হিসাবে যোগ হবে।', 'Sent. It counts once $who approve.');
  String get recordedBy => t('এন্ট্রি দিয়েছেন', 'Recorded by');
  String get approvals => t('অনুমোদন', 'Approvals');
  String approvedBy(String name) => t('$name অনুমোদন দিয়েছেন', 'Approved by $name');
  String waitingFor(String role) => t('$role-এর অনুমোদন বাকি', 'Waiting for $role');
  String approveTxConfirm(String what) => t('$what অনুমোদন দেবেন?', 'Approve $what?');
  String get approvedOk => t('অনুমোদন দেওয়া হয়েছে', 'Approved');
  String get rejectedOk => t('প্রত্যাখ্যান করা হয়েছে', 'Rejected');
  String get configureFirst =>
      t('আগে সেটিংস → সঞ্চয় ও ডিপিএস-এ তথ্য দিন', 'Set this up first in Settings → Savings & DPS');
  String get approversSetting => t('কে অনুমোদন দিতে পারবেন', 'Who can approve');
  String get approversHelp => t(
      'ব্যাংক জমা / ডিপিএস এন্ট্রি এখানে বাছাই করা যেকোনো একজন অনুমোদন দিলেই হিসাবে ধরা হবে। যিনি এন্ট্রি দেন, তিনি নিজে অনুমোদন দিতে পারেন না।',
      'A bank/DPS entry counts once any one role selected here approves it. Whoever records it cannot approve it.');
  String get bankName => t('ব্যাংকের নাম', 'Bank name');
  String get branch => t('শাখা', 'Branch');
  String get openingBalance => t('শুরুর ব্যালেন্স (৳)', 'Opening balance (৳)');
  String get dpsName => t('ডিপিএস-এর নাম', 'DPS name');
  String get dpsStartMonth => t('প্রথম কিস্তির মাস', 'First installment month');
  String get dpsDurationMonths => t('মেয়াদ (মাস)', 'Duration (months)');
  String get dpsAccountNumber => t('ডিপিএস হিসাব নম্বর', 'DPS account number');
  String societyTxType(SocietyTxType x) => switch (x) {
        SocietyTxType.savingsDeposit => t('সঞ্চয় হিসাবে জমা', 'Deposit to savings'),
        SocietyTxType.dpsInstallment => t('ডিপিএস কিস্তি', 'DPS installment'),
        SocietyTxType.dpsProfit => t('ডিপিএস মুনাফা', 'DPS profit'),
        SocietyTxType.bankCharge => t('ব্যাংক চার্জ/কর্তন', 'Bank charge/deduction'),
      };
  String societyTxStatus(SocietyTxStatus x) => switch (x) {
        SocietyTxStatus.pending => t('অনুমোদনের অপেক্ষায়', 'Awaiting approval'),
        SocietyTxStatus.approved => t('অনুমোদিত', 'Approved'),
        SocietyTxStatus.rejected => t('প্রত্যাখ্যাত', 'Rejected'),
      };

  // Investments & adjustments
  String get investments => t('বিনিয়োগ', 'Investments');
  String get newInvestment => t('নতুন বিনিয়োগ', 'New investment');
  String get totalInvestments => t('মোট বিনিয়োগ', 'Total investments');
  String get totalInvestmentProfits => t('বিনিয়োগ থেকে মোট মুনাফা', 'Total profit from investments');
  String get activeInvestments => t('চলমান বিনিয়োগ', 'Active investments');
  String get investmentName => t('বিনিয়োগের নাম', 'Investment name');
  String get investmentProvider => t('প্রতিষ্ঠান / ব্যাংক', 'Institution / Bank');
  String get investmentAccountNumber => t('অ্যাকাউন্ট / সার্টিফিকেট নম্বর', 'Account / Certificate no.');
  String get principalAmount => t('মূল বিনিয়োগ (টাকা)', 'Principal amount');
  String get expectedProfitRate => t('প্রত্যাশিত মুনাফার হার (%)', 'Expected profit rate (%)');
  String get expectedMaturityAmount => t('মেয়াদপূর্তিতে প্রত্যাশিত টাকা', 'Expected maturity amount');
  String get noInvestments => t('এখনও কোনো বিনিয়োগ যোগ করা হয়নি', 'No investments added yet');
  String get adjustments => t('সমন্বয় / মুনাফা', 'Adjustments / Profit');
  String get newAdjustment => t('সমন্বয় / মুনাফা যোগ', 'Add adjustment / profit');
  String get noAdjustments => t('এখনও কোনো সমন্বয় বা মুনাফা যোগ করা হয়নি', 'No adjustments or profit recorded yet');
  String get adjustmentType => t('সমন্বয়ের ধরন', 'Adjustment type');
  String get selectInvestment => t('বিনিয়োগ বাছাই করুন', 'Select investment');
  String get currentValuation => t('বর্তমান স্থিতি', 'Current valuation');
  String get profitEarned => t('অর্জিত মুনাফা', 'Profit earned');
  String get totalInvested => t('মোট লাগানো টাকা (মূল + বাড়তি খরচ)', 'Total put in (principal + extra costs)');
  String get totalReturned => t('এ পর্যন্ত ফেরত এসেছে', 'Returned so far');
  String get finalProfit => t('চূড়ান্ত লাভ', 'Final profit');
  String get finalLoss => t('চূড়ান্ত ক্ষতি', 'Final loss');
  String get investmentsSubtitle => t('গরু, FDR, সঞ্চয়পত্র ইত্যাদি · লাভ-ক্ষতি', 'Cows, FDRs, savings certificates · profit and loss');
  String get onlyAccountantRequests =>
      t('অ্যাকাউন্ট্যান্ট, সভাপতি বা সেক্রেটারি বিনিয়োগের আবেদন বা এন্ট্রি দিতে পারেন। যিনি দেন, তিনি ছাড়া সভাপতি বা সেক্রেটারির অন্য একজন অনুমোদন দেন।',
          'The accountant, president or secretary can request an investment or record an entry. The president or secretary who did not record it approves.');
  String get investmentRequestHint =>
      t('আবেদনকারী ছাড়া সভাপতি বা সেক্রেটারির একজন অনুমোদন দেন', 'Approved by the president or secretary who did not request it');
  String investmentRequested(String who) =>
      t('আবেদন পাঠানো হয়েছে। $who অনুমোদন দিলে বিনিয়োগ চালু হবে।', 'Request sent. It starts once the $who approves.');
  String investmentEntrySubmitted(String who) => t('এন্ট্রি পাঠানো হয়েছে। $who (আপনি ছাড়া অন্য কেউ) অনুমোদন দিলে হিসাবে যোগ হবে।',
      'Entry sent. It counts once the $who (someone other than you) approves.');
  String get finalSettlementWarning => t(
      'এটাই শেষ এন্ট্রি: ব্যাংক থেকে মোট যত টাকা ফেরত এসেছে (মূল + মুনাফা) লিখুন। অনুমোদন হলে বিনিয়োগটি বন্ধ হয়ে যাবে, পরে আর এন্ট্রি দেওয়া যাবে না।',
      'This is the last entry: enter the total returned (principal + profit). Once approved, the investment closes; no more entries after it.');
  String get settlementClosesOnApproval =>
      t('চূড়ান্ত নিষ্পত্তি: অনুমোদন দিলে বিনিয়োগটি বন্ধ হয়ে যাবে।', 'Final settlement: approving it closes the investment.');
  String get ownEntryNeedsOther =>
      t('এটা আপনার দেওয়া এন্ট্রি, তাই অন্য কেউ অনুমোদন দেবেন।', 'You recorded this entry, so someone else must approve it.');

  String investmentType(InvestmentType x) => switch (x) {
        InvestmentType.fixedDeposit => t('স্থায়ী আমানত (FDR)', 'Fixed Deposit (FDR)'),
        InvestmentType.savingsScheme => t('সঞ্চয় প্রকল্প', 'Savings Scheme'),
        InvestmentType.mutualFund => t('মিউচুয়াল ফান্ড / শেয়ার', 'Mutual Fund / Equities'),
        InvestmentType.livestock => t('পশু পালন (গরু, ছাগল)', 'Livestock (cows, goats)'),
        InvestmentType.other => t('অন্যান্য বিনিয়োগ', 'Other investment'),
      };

  String investmentStatus(InvestmentStatus x) => switch (x) {
        InvestmentStatus.pending => t('অনুমোদনের অপেক্ষায়', 'Awaiting approval'),
        InvestmentStatus.active => t('চলমান', 'Active'),
        InvestmentStatus.matured => t('মেয়াদোত্তীর্ণ', 'Matured'),
        InvestmentStatus.closed => t('বন্ধ', 'Closed'),
        InvestmentStatus.rejected => t('প্রত্যাখ্যাত', 'Rejected'),
        InvestmentStatus.liquidated => t('নগদায়িত', 'Liquidated'),
      };

  String investmentAdjustmentType(InvestmentAdjustmentType x) => switch (x) {
        InvestmentAdjustmentType.profitBenefit => t('মুনাফা / লভ্যাংশ লাভ (সঞ্চয়ে জমা)', 'Profit / Benefit payout (to savings)'),
        InvestmentAdjustmentType.profitReinvested => t('মুনাফা পুনঃবিনিয়োগ', 'Reinvested profit'),
        InvestmentAdjustmentType.partialWithdrawal => t('আংশিক মূলধন ফেরত (সঞ্চয়ে জমা)', 'Partial withdrawal (to savings)'),
        InvestmentAdjustmentType.feeCharge => t('ব্যাংক চার্জ / কর কর্তন', 'Fee / tax deduction'),
        InvestmentAdjustmentType.maturitySettlement => t('চূড়ান্ত নিষ্পত্তি — টাকা ফেরত, বিনিয়োগ বন্ধ', 'Final settlement — money back, closes it'),
        InvestmentAdjustmentType.extraCost => t('বাড়তি খরচ (সঞ্চয় থেকে: খাবার, চিকিৎসা ইত্যাদি)', 'Extra cost from savings (feed, vet, etc.)'),
        InvestmentAdjustmentType.otherAdjustment => t('অন্যান্য সমন্বয়', 'Other adjustment'),
      };

  String investmentAdjustmentStatus(InvestmentAdjustmentStatus x) => switch (x) {
        InvestmentAdjustmentStatus.pending => t('অনুমোদনের অপেক্ষায়', 'Awaiting approval'),
        InvestmentAdjustmentStatus.approved => t('অনুমোদিত', 'Approved'),
        InvestmentAdjustmentStatus.rejected => t('প্রত্যাখ্যাত', 'Rejected'),
      };

  // --- Society expenses -----------------------------------------------------
  String get expenses => t('সমিতির খরচ', 'Society expenses');
  String get expensesSubtitle =>
      t('আপ্যায়ন, দান, নতুন খাতা, বার্ষিক চার্জ ইত্যাদি', 'Entertainment, donations, books, annual charges, etc.');
  String get newExpense => t('নতুন খরচ', 'New expense');
  String get expenseHeadLabel => t('খরচের খাত', 'Expense head');
  String get expenseDescription => t('বিবরণ (কী কেনা / কাকে দেওয়া)', 'Description (what / to whom)');
  String get receiptOrVoucher => t('রসিদ / ভাউচার নম্বর', 'Receipt / voucher no.');
  String get receiptPhoto => t('রসিদের ছবি', 'Receipt photo');
  String get expenseDate => t('খরচের তারিখ', 'Date of expense');
  String get noExpenses => t('এখনও কোনো খরচ এন্ট্রি নেই', 'No expenses recorded yet');
  String get expensesHint => t(
      'কমিটির যে কেউ খরচ এন্ট্রি দিতে পারেন। সভাপতি বা সেক্রেটারির একজন অনুমোদন দিলে টাকাটা সঞ্চয় থেকে বাদ যায়। যিনি এন্ট্রি দেন, তিনি নিজে অনুমোদন দিতে পারেন না।',
      'Any committee member can record an expense. Once the president or the secretary approves it, it comes out of savings. Whoever records it cannot approve it.');
  String expenseSubmitted(String who) =>
      t('খরচ এন্ট্রি জমা হয়েছে। $who-এর অনুমোদনের পর হিসাবে যোগ হবে।', 'Expense submitted. It counts once the $who approves it.');
  String get approvedHistory => t('অনুমোদিত ও বাতিল এন্ট্রি', 'Approved and rejected entries');
  String expenseHead(ExpenseHead x) => switch (x) {
        ExpenseHead.entertainment => t('আপ্যায়ন', 'Entertainment'),
        ExpenseHead.refreshment => t('নাশতা / রিফ্রেশমেন্ট', 'Refreshments'),
        ExpenseHead.donation => t('দান / অনুদান', 'Donation'),
        ExpenseHead.newBook => t('নতুন খাতা / রেজিস্টার', 'New book / register'),
        ExpenseHead.stationery => t('স্টেশনারি (কলম, কাগজ, ফাইল)', 'Stationery'),
        ExpenseHead.printing => t('ছাপা / ফটোকপি', 'Printing / photocopy'),
        ExpenseHead.annualCharge => t('বার্ষিক চার্জ / নবায়ন ফি', 'Annual charge / renewal'),
        ExpenseHead.registrationFee => t('নিবন্ধন / সরকারি ফি', 'Registration / govt. fee'),
        ExpenseHead.auditFee => t('অডিট ফি', 'Audit fee'),
        ExpenseHead.meeting => t('সভা / অনুষ্ঠান', 'Meeting / event'),
        ExpenseHead.transport => t('যাতায়াত', 'Transport'),
        ExpenseHead.communication => t('মোবাইল / ইন্টারনেট / এসএমএস', 'Phone / internet / SMS'),
        ExpenseHead.gift => t('উপহার / সম্মাননা', 'Gift / award'),
        ExpenseHead.honorarium => t('সম্মানী', 'Honorarium'),
        ExpenseHead.memberWelfare => t('সদস্য কল্যাণ / সাহায্য', 'Member welfare / aid'),
        ExpenseHead.repair => t('মেরামত', 'Repair'),
        ExpenseHead.other => t('অন্যান্য', 'Other'),
      };

  // --- Menu sections and report ------------------------------------------
  String get entriesAndApprovals => t('এন্ট্রি ও অনুমোদন', 'Entries and approvals');
  String get reportsSection => t('রিপোর্ট', 'Reports');
  String get bankAndDps => t('ব্যাংক জমা ও ডিপিএস', 'Bank deposits & DPS');
  String get bankAndDpsSubtitle =>
      t('সঞ্চয় হিসাবে জমা, ডিপিএস কিস্তি, ব্যাংক চার্জ', 'Savings deposits, DPS installments, bank charges');
  String get financeReport => t('আর্থিক রিপোর্ট', 'Financial report');
  String get financeReportSubtitle =>
      t('সঞ্চয়ের হিসাব, ডিপিএস, বিনিয়োগ, খরচ — শুধু দেখার জন্য', 'Savings, DPS, investments, expenses — view only');
  String get savingsHowCalculated => t('সঞ্চয় হিসাবের ব্যালেন্স যেভাবে এল', 'How the savings balance adds up');
  String get openingBalanceLine => t('শুরুর ব্যালেন্স (সেটিংস থেকে)', 'Opening balance (from Settings)');
  String get depositsLine => t('ব্যাংকে জমা', 'Bank deposits');
  String get dpsLine => t('ডিপিএস কিস্তিতে গেছে', 'Paid into DPS');
  String get bankChargesLine => t('ব্যাংক চার্জ', 'Bank charges');
  String get investedLine => t('বিনিয়োগে গেছে', 'Invested');
  String get investmentReturnsLine => t('বিনিয়োগ থেকে ফেরত / মুনাফা', 'Returned from investments');
  String get investmentCostsLine => t('বিনিয়োগের বাড়তি খরচ', 'Investment extra costs');
  String get expensesLine => t('সমিতির খরচ', 'Society expenses');
  String get balanceNow => t('এখনকার ব্যালেন্স', 'Balance now');
  String get negativeBalanceTitle => t('ব্যালেন্স মাইনাস কেন?', 'Why is the balance negative?');
  String negativeBalanceBody(String dps) => t(
      'অ্যাপে ডিপিএসে যাওয়া টাকা ($dps) আছে, কিন্তু সেই টাকা ব্যাংকে কবে কত জমা হয়েছিল তা নেই। তাই হিসাবটা মাইনাস দেখাচ্ছে — আসলে টাকা হারায়নি। ঠিক করতে: সেটিংস → সঞ্চয় হিসাব → "শুরুর ব্যালেন্স"-এ এমন অঙ্ক দিন যাতে "এখনকার ব্যালেন্স" ব্যাংক স্টেটমেন্টের সাথে মেলে, অথবা পুরনো ব্যাংক জমাগুলো এন্ট্রি দিন।',
      'The app has the money that went into DPS ($dps) but not the bank deposits it came from, so the balance shows negative — no money is lost. To fix it: Settings → Savings account → set "Opening balance" so that "Balance now" matches the bank statement, or record the old bank deposits.');
  String get dpsReport => t('ডিপিএস', 'DPS');
  String get dpsPaidSoFar => t('এ পর্যন্ত জমা', 'Paid so far');
  String get investmentsReport => t('বিনিয়োগ', 'Investments');
  String get runningNow => t('চালু বিনিয়োগে আছে', 'In running investments');
  String get closedInvestments => t('বন্ধ বিনিয়োগ', 'Closed investments');
  String get expensesByHead => t('খাত অনুযায়ী খরচ', 'Expenses by head');
  String get totalExpenses => t('মোট খরচ', 'Total expenses');
  String get year => t('বছর', 'Year');
  String get allYears => t('সব বছর', 'All years');
  String get waitingApprovalNote =>
      t('অনুমোদনের অপেক্ষায় থাকা এন্ট্রি এই রিপোর্টে ধরা হয়নি।', 'Entries awaiting approval are not counted here.');
  String get seeReport => t('পুরো হিসাব দেখুন: আরও → আর্থিক রিপোর্ট', 'Full figures: More → Financial report');
  String get enabled => t('চালু', 'On');
  String get disabled => t('বন্ধ', 'Off');
  String get walletNumber => t('নম্বর', 'Number');
  String get accountName => t('হিসাবের নাম', 'Account name');
  String get numberType => t('নম্বরের ধরন', 'Number type');
  String get personalHint => t('সদস্যরা "ক্যাশ ইন" বা "সেন্ড মানি" করবেন', 'Members "Cash In" or "Send Money"');
  String get merchantHint => t('সদস্যরা "পেমেন্ট" করবেন', 'Members make a "Payment"');
  String get proofRequired => t('স্ক্রিনশট/রসিদ আবশ্যক', 'Screenshot/receipt required');
  String get whatMembersSee => t('সদস্যরা যা দেখবেন', 'What members see');
  String get currentAmount => t('বর্তমান মাসিক জমা (প্রতি হিসাব)', 'Current monthly contribution (per account)');
  String get dueDay => t('প্রতি মাসের শেষ তারিখ', 'Due day of month');
  String dueDayValue(int d) => t('প্রতি মাসের $d তারিখ', 'Day $d of each month');
  String get lateFeeAmount => t('বিলম্ব ফি (প্রতি হিসাবে)', 'Late fee (per account)');
  String get graceDays => t('অতিরিক্ত দিন', 'Grace days');
  String get allowPartial => t('আংশিক পরিশোধ অনুমতি', 'Allow partial payments');
  String get changeAmount => t('মাসিক জমার পরিমাণ পরিবর্তন', 'Change monthly amount');
  String get newAmount => t('নতুন পরিমাণ (টাকা)', 'New amount (Tk)');
  String get effectiveFrom => t('কার্যকর হবে', 'Effective from');
  String get amountChangeNote => t('আগের মাসগুলোর জমা পরিবর্তন হবে না — শুধু নির্বাচিত মাস থেকে নতুন পরিমাণ।',
      'Past months keep their amount; the new amount applies from the chosen month.');
  String get ruleHistory => t('পরিবর্তনের ইতিহাস', 'History');
  String get presidentOnly => t('শুধু সভাপতি পরিবর্তন করতে পারেন', 'Only the President can change these');
  String get edit => t('সম্পাদনা', 'Edit');
  String get yes => t('হ্যাঁ', 'Yes');
  String get no => t('না', 'No');

  // Developer (mock mode)
  String get devDate => t('ডেভ: আজকের তারিখ', "Dev: today's date");
  String get devDateHint =>
      t('মক মোডে তারিখ বদলে বিলম্ব ফি ও মাসিক জমা পরীক্ষা করুন', 'Change the date in mock mode to test late fees and monthly dues');
  String get resetDate => t('আসল তারিখে ফিরুন', 'Back to real date');

  // Enum labels (roles, statuses)
  String role(UserRole r) => switch (r) {
        UserRole.member => t('সদস্য', 'Member'),
        UserRole.accountant => t('অ্যাকাউন্ট্যান্ট', 'Accountant'),
        UserRole.secretary => t('সেক্রেটারি', 'Secretary'),
        UserRole.president => t('সভাপতি', 'President'),
        UserRole.admin => t('অ্যাডমিন', 'Admin'),
      };

  String memberStatus(MemberStatus st) => switch (st) {
        MemberStatus.pending => t('অপেক্ষমাণ', 'Pending'),
        MemberStatus.active => t('সক্রিয়', 'Active'),
        MemberStatus.inactive => t('নিষ্ক্রিয়', 'Inactive'),
        MemberStatus.suspended => t('স্থগিত', 'Suspended'),
      };

  String applicationStatus(ApplicationStatus st) => switch (st) {
        ApplicationStatus.pending => t('অপেক্ষমাণ', 'Pending'),
        ApplicationStatus.approved => t('অনুমোদিত', 'Approved'),
        ApplicationStatus.rejected => t('প্রত্যাখ্যাত', 'Rejected'),
      };

  String walletType(WalletType w) => switch (w) {
        WalletType.personal => t('পার্সোনাল', 'Personal'),
        WalletType.merchant => t('মার্চেন্ট', 'Merchant'),
      };

  String dueFilter(DueFilter f) => switch (f) {
        DueFilter.all => all,
        DueFilter.unpaid => t('বাকি', 'Unpaid'),
        DueFilter.late => late,
        DueFilter.paid => paid,
      };

  String auditAction(String a) => switch (a) {
        'PAYMENT_VERIFIED' => t('পেমেন্ট যাচাই', 'Payment verified'),
        'PAYMENT_REJECTED' => t('পেমেন্ট প্রত্যাখ্যান', 'Payment rejected'),
        'PAYMENT_CLARIFICATION_REQUESTED' => t('ব্যাখ্যা চাওয়া', 'Clarification requested'),
        'LATE_FEE_WAIVED' => t('বিলম্ব ফি মওকুফ', 'Late fee waived'),
        'MEMBER_ACTIVATED' => t('সদস্য সক্রিয়', 'Member activated'),
        'MEMBER_DEACTIVATED' => t('সদস্য নিষ্ক্রিয়', 'Member deactivated'),
        'APPLICATION_APPROVED' => t('আবেদন অনুমোদন', 'Application approved'),
        'APPLICATION_REJECTED' => t('আবেদন প্রত্যাখ্যান', 'Application rejected'),
        'SETTINGS_UPDATED' => t('সেটিংস পরিবর্তন', 'Settings changed'),
        'PAYMENT_METHOD_UPDATED' => t('পেমেন্ট মাধ্যম পরিবর্তন', 'Payment method changed'),
        _ => a,
      };

  // Enum labels
  String accountStatus(AccountStatus s) => switch (s) {
        AccountStatus.active => t('সক্রিয়', 'Active'),
        AccountStatus.inactive => t('নিষ্ক্রিয়', 'Inactive'),
        AccountStatus.suspended => t('স্থগিত', 'Suspended'),
        AccountStatus.closed => t('বন্ধ', 'Closed'),
      };

  String cycleStatus(CycleStatus s) => switch (s) {
        CycleStatus.unpaid => t('অপরিশোধিত', 'Unpaid'),
        CycleStatus.partiallyPaid => t('আংশিক পরিশোধিত', 'Partially paid'),
        CycleStatus.paymentSubmitted => t('পেমেন্ট জমা হয়েছে', 'Payment submitted'),
        CycleStatus.underReview => t('যাচাই চলছে', 'Under review'),
        CycleStatus.paid => t('পরিশোধিত', 'Paid'),
        CycleStatus.overdue => t('মেয়াদোত্তীর্ণ', 'Overdue'),
        CycleStatus.waived => t('মওকুফ', 'Waived'),
      };

  String submissionStatus(SubmissionStatus s) => switch (s) {
        SubmissionStatus.pendingVerification => t('যাচাইয়ের অপেক্ষায়', 'Pending'),
        SubmissionStatus.accountantReview => t('যাচাই চলছে', 'Under review'),
        SubmissionStatus.clarificationRequested => t('ব্যাখ্যা প্রয়োজন', 'Clarification needed'),
        SubmissionStatus.verified => t('যাচাইকৃত', 'Verified'),
        SubmissionStatus.rejected => t('প্রত্যাখ্যাত', 'Rejected'),
        SubmissionStatus.failed => t('ব্যর্থ', 'Failed'),
      };

  String method(PaymentMethod m) => switch (m) {
        PaymentMethod.bkash => t('বিকাশ', 'bKash'),
        PaymentMethod.nagad => t('নগদ', 'Nagad'),
        PaymentMethod.rocket => t('রকেট', 'Rocket'),
        PaymentMethod.cash => t('ক্যাশ', 'Cash'),
        PaymentMethod.bankTransfer => t('ব্যাংক ট্রান্সফার', 'Bank transfer'),
      };

  String ledgerType(LedgerEntryType type) => switch (type) {
        LedgerEntryType.contribution => t('মাসিক জমা', 'Monthly contribution'),
        LedgerEntryType.lateFee => t('বিলম্ব ফি', 'Late fee'),
        LedgerEntryType.adjustment => t('সমন্বয়', 'Adjustment'),
        LedgerEntryType.reversal => t('রিভার্সাল', 'Reversal'),
        LedgerEntryType.withdrawal => t('উত্তোলন', 'Withdrawal'),
        LedgerEntryType.refund => t('ফেরত', 'Refund'),
        LedgerEntryType.profit => t('মুনাফা', 'Profit'),
      };

  String frequencyLabel(String f) => switch (f) {
        'MONTHLY' => t('মাসিক', 'Monthly'),
        'QUARTERLY' => t('ত্রৈমাসিক', 'Quarterly'),
        'YEARLY' => t('বার্ষিক', 'Yearly'),
        _ => f,
      };

  String error(Object e) {
    if (e is! AppException) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('network') || msg.contains('socket') || msg.contains('connection')) {
        return t('ইন্টারনেট সংযোগ পাওয়া যাচ্ছে না', 'No internet connection');
      }
      if (msg.contains('permission') || msg.contains('denied')) {
        return t('অনুমতি নেই (Permission Denied)', 'Permission denied');
      }
      return t('ত্রুটি: $e', 'Error: $e');
    }
    return switch (e.code) {
      ErrorCodes.authInvalidCredentials => t('সদস্য কোড বা পাসওয়ার্ড ভুল', 'Wrong member code or password'),
      ErrorCodes.authSessionExpired => t('সেশন শেষ হয়েছে, আবার লগইন করুন', 'Session expired, please log in again'),
      ErrorCodes.authInvalidOtp => t('ওটিপি সঠিক নয়', 'Invalid OTP'),
      ErrorCodes.paymentDuplicateTransaction =>
        t('এই ট্রানজেকশন আইডি আগেই জমা/প্রক্রিয়া করা হয়েছে।', 'This transaction has already been submitted/processed.'),
      ErrorCodes.paymentAmountMismatch => t('টাকার পরিমাণ মিলছে না', 'Payment amount does not match'),
      ErrorCodes.paymentAlreadyVerified => t('এই মাসের পেমেন্ট আগেই সম্পন্ন হয়েছে', 'This payment is already complete'),
      ErrorCodes.paymentMethodDisabled => methodUnavailable,
      ErrorCodes.accountNotActive => t('হিসাবটি সক্রিয় নয়', 'Account is not active'),
      ErrorCodes.permissionDenied => t('অনুমতি নেই', 'Permission denied'),
      ErrorCodes.network => t('ইন্টারনেট সংযোগ পাওয়া যাচ্ছে না', 'No internet connection'),
      ErrorCodes.notFound => t('পাওয়া যায়নি', 'Not found'),
      ErrorCodes.authAccountDisabled =>
        t('আপনার সদস্যপদ সক্রিয় নেই। সমিতির সাথে যোগাযোগ করুন।', 'Your membership is not active. Please contact the society.'),
      ErrorCodes.applicationDuplicate =>
        t('এই নম্বরে আগেই আবেদন/সদস্যপদ আছে', 'An application or membership already exists for this number'),
      ErrorCodes.settingsNotConfigured => t(
          'সমিতির সেটিংস এখনও Firebase-এ সেট করা হয়নি (${e.message})। সভাপতিকে জানান।',
          'Society settings are not set up in Firebase yet (${e.message}). Please tell the president.'),
      ErrorCodes.authUseEmail => t('আপনার অ্যাকাউন্টে ইমেইল যুক্ত আছে। সদস্য কোডের বদলে ইমেইল ঠিকানা দিয়ে চেষ্টা করুন।',
          'Your account uses e-mail. Use your e-mail address instead of the member code.'),
      ErrorCodes.authNoEmail => t('আপনার অ্যাকাউন্টে ইমেইল নেই। নতুন পাসওয়ার্ডের জন্য সেক্রেটারির সাথে যোগাযোগ করুন।',
          'Your account has no e-mail. Ask the secretary for a new password.'),
      ErrorCodes.emailInUse => t('এই ইমেইল দিয়ে আগেই অন্য একটি লগইন আছে। অন্য ইমেইল দিন বা সেক্রেটারিকে জানান।',
          'This e-mail is already used by another login. Use another e-mail or tell the secretary.'),
      ErrorCodes.authTooManyAttempts =>
        t('অনেকবার ভুল চেষ্টা হয়েছে। কিছুক্ষণ পর আবার চেষ্টা করুন।', 'Too many attempts. Please try again later.'),
      ErrorCodes.featureUnavailable when e.message.startsWith('Password reset') => t(
          'পাসওয়ার্ড ভুলে গেলে সমিতির সেক্রেটারির সাথে যোগাযোগ করুন। তিনি নতুন অস্থায়ী পাসওয়ার্ড দেবেন।',
          'Forgot your password? Contact the society secretary for a new temporary password.'),
      ErrorCodes.featureUnavailable =>
        t('এই সুবিধাটি এখনও লাইভ সার্ভারে চালু হয়নি।', 'This feature is not available on the live server yet.'),
      _ => e.message,
    };
  }
}
