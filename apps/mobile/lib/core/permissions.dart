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
};

/// Leaders reset anyone's password except the admin's, which only the admin can.
bool canResetPasswordOf(Iterable<UserRole> actor, Iterable<UserRole> target) {
  if (!can(actor, Permission.resetPasswords)) return false;
  return !target.contains(UserRole.admin) || actor.contains(UserRole.admin);
}

bool can(Iterable<UserRole> roles, Permission p) => roles.any(_matrix[p]!.contains);
