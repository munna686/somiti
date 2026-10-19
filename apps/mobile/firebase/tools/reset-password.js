// Gives a member a new temporary password (SMS/OTP reset needs a paid SMS
// service, so the secretary or president resets passwords with this script).
//
//   node reset-password.js MEM-001023 --apply
//
// The member logs in with the printed password and must change it at once.
const { APPLY, positional, db, auth, authEmailFor, temporaryPassword, banner } = require('./common');

async function main() {
  const number = String(positional[0] || '').trim().toUpperCase();
  if (!number) {
    console.error('Usage: node reset-password.js <MEMBER-CODE> --apply');
    process.exit(1);
  }
  banner(`Reset password for ${number}`);

  // After an in-app reset the member's login address is in loginLookup/{code}.
  const lookup = await db.collection('loginLookup').doc(number).get();
  const email = (lookup.exists && lookup.data().email) || authEmailFor(number);
  const user = await auth.getUserByEmail(email).catch(() => null);
  if (!user) {
    console.error(`No login exists for ${number}. Run migrate.js first, or check the member code.`);
    process.exit(1);
  }
  const link = await db.collection('users').doc(user.uid).get();
  const memberId = link.exists && link.data().memberId;
  const member = memberId ? await db.collection('members').doc(memberId).get() : null;
  console.log(`Member: ${member && member.exists ? member.data().name : '(member document not found)'}`);

  if (!APPLY) {
    console.log('\nDry run only. Add --apply to set a new temporary password.');
    return;
  }
  const password = temporaryPassword();
  await auth.updateUser(user.uid, { password });
  await auth.revokeRefreshTokens(user.uid); // signs the member out everywhere
  if (member && member.exists) await member.ref.update({ mustChangePassword: true });
  console.log(`\nNew temporary password for ${number}: ${password}`);
  console.log('Give it to the member privately. They must change it after logging in.');
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
