import '../data/models.dart';

/// What a staff role may do. Firestore security rules enforce the same
/// matrix; the app uses it to decide which screens and buttons to show.
///
/// The president and the secretary have the same powers. The accountant
/// confirms payments. Only the admin decides who holds which role.
enum Permission {
  viewAdmin,
  verifyPayments,
  waiveLateFee,
  manageMembers,
  reviewApplications,
  manageSettings,
  manageRoles,
  viewAudit,
  resetPasswords,
  recordSocietyTransactions,
  approveSocietyTransactions,
  sendNotices,

  /// Ask for an investment: the accountant only.
  recordInvestments,

  /// Record what an approved investment returns (profit, withdrawal, final
  /// settlement): the accountant, the president or the secretary. Each entry
  /// then needs an approval from someone else.
  recordInvestmentEntries,

  /// Approve or reject an investment request or entry: the president or the
  /// secretary; one approval is enough.
  approveInvestments,

  /// Record a society expense (refreshment, donation, new book…): the
  /// accountant, the president or the secretary.
  recordExpenses,

  /// Approve or reject an expense: the president or the secretary, never the
  /// person who recorded it; one approval is enough.
  approveExpenses,
}

const _leaders = {UserRole.president, UserRole.secretary, UserRole.admin};
const _staff = {UserRole.accountant, UserRole.president, UserRole.secretary, UserRole.admin};

const _matrix = <Permission, Set<UserRole>>{
  Permission.viewAdmin: _staff,
  Permission.verifyPayments: _staff,
  Permission.waiveLateFee: _leaders,
  Permission.manageMembers: _leaders,
  Permission.reviewApplications: _leaders,
  Permission.manageSettings: _leaders,
  Permission.manageRoles: {UserRole.admin},
  Permission.viewAudit: _staff,
  Permission.resetPasswords: _leaders,
  Permission.recordSocietyTransactions: _staff,
  // Who must actually approve a given transaction is a setting
  // (settings/system.approvals.societyTransactions); this only gates the UI.
  Permission.approveSocietyTransactions: _staff,
  Permission.sendNotices: _leaders,
  Permission.recordInvestments: {UserRole.accountant, ...investmentApprovers},
  Permission.recordInvestmentEntries: {UserRole.accountant, ...investmentApprovers},
  Permission.approveInvestments: investmentApprovers,
  Permission.recordExpenses: {UserRole.accountant, ...investmentApprovers},
  Permission.approveExpenses: investmentApprovers,
};

/// Either one of these approves an investment; one approval is enough.
const investmentApprovers = {UserRole.president, UserRole.secretary};

/// Leaders reset anyone's password except the admin's, which only the admin can.
bool canResetPasswordOf(Iterable<UserRole> actor, Iterable<UserRole> target) {
  if (!can(actor, Permission.resetPasswords)) return false;
  return !target.contains(UserRole.admin) || actor.contains(UserRole.admin);
}

bool can(Iterable<UserRole> roles, Permission p) => roles.any(_matrix[p]!.contains);
