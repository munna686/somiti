// Marks every login's e-mail as NOT verified, so members who sign in with
// their own e-mail are asked to verify it the next time they open the app
// (members on member-code login use an internal address and are not asked).
//
//   node require-email-verification.js            # dry run
//   node require-email-verification.js --apply
const { APPLY, auth, banner } = require('./common');

async function main() {
  banner('Require e-mail verification');
  const users = [];
  let pageToken;
  do {
    const page = await auth.listUsers(1000, pageToken);
    users.push(...page.users);
    pageToken = page.pageToken;
  } while (pageToken);

  const verified = users.filter((u) => u.emailVerified);
  const own = users.filter((u) => u.email && !u.email.endsWith('@members.somiti.app'));
  console.log(`Logins: ${users.length} | own e-mail (will be asked): ${own.length} | currently verified: ${verified.length}`);
  if (!APPLY) return console.log('\nDry run only. Add --apply to mark all as not verified.');

  for (const u of verified) await auth.updateUser(u.uid, { emailVerified: false });
  console.log(`\nMarked ${verified.length} login(s) as not verified.`);
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
