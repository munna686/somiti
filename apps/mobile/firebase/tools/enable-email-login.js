// Switches members who gave their own e-mail to e-mail login, so they can
// reset a forgotten password from "Forgot password?" (Firebase sends the mail).
//
//   node enable-email-login.js            # dry run: who would switch, nothing written
//   node enable-email-login.js --apply    # switch them
//
// For each member with a valid e-mail that no other member uses:
//   - their Firebase Auth login address becomes that e-mail (password unchanged);
//   - members/{id}.emailLogin = true;
//   - loginLookup/{code} = { memberNumber, email } so the member code still
//     works (both e-mail and member code log in).
// Members without an e-mail, or sharing one, keep logging in with the member code.
// E-mail addresses are never printed.
const { APPLY, db, auth, banner } = require('./common');

// Placeholder domains that are not real inboxes (reset mails would be lost).
const PLACEHOLDER_DOMAINS = ['somiti.app', 'members.somiti.app', 'example.com', 'example.org', 'test.com'];
const valid = (e) =>
  /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e) && !PLACEHOLDER_DOMAINS.some((d) => e.endsWith(`@${d}`));

async function main() {
  banner('Enable e-mail login');
  const snap = await db.collection('members').get();

  const members = [];
  const seen = new Set();
  for (const d of snap.docs) {
    const m = d.data();
    const number = String(m.memberNumber || '').toUpperCase();
    if (!number || seen.has(number) || (m.id && m.id !== d.id)) continue;
    seen.add(number);
    members.push({ ref: d.ref, id: d.id, number, email: String(m.email || '').trim().toLowerCase(), authUid: m.authUid, emailLogin: m.emailLogin === true });
  }
  const count = new Map();
  for (const m of members) if (valid(m.email)) count.set(m.email, (count.get(m.email) || 0) + 1);

  const switching = [], already = [], noEmail = [], shared = [], problems = [];
  for (const m of members) {
    if (m.emailLogin) already.push(m.number);
    else if (!valid(m.email)) noEmail.push(m.number);
    else if (count.get(m.email) > 1) shared.push(m.number);
    else if (!m.authUid) problems.push(`${m.number}: no login yet (run migrate.js first)`);
    else switching.push(m);
  }

  // The address must not already belong to some other Firebase login.
  for (const m of [...switching]) {
    const other = await auth.getUserByEmail(m.email).catch(() => null);
    if (other && other.uid !== m.authUid) {
      problems.push(`${m.number}: their e-mail already belongs to another login — skipped`);
      switching.splice(switching.indexOf(m), 1);
    }
  }

  console.log(`Switch to e-mail login : ${switching.length}  ${switching.map((m) => m.number).join(', ')}`);
  console.log(`Already e-mail login   : ${already.length}`);
  console.log(`No e-mail (keep code)  : ${noEmail.length}  ${noEmail.join(', ')}`);
  console.log(`Shared e-mail (keep)   : ${shared.length}  ${shared.join(', ')}`);
  if (problems.length) console.log(`\nNeeds attention:\n - ${problems.join('\n - ')}`);

  if (!APPLY) {
    console.log('\nDry run only. Run with --apply to switch them.');
    return;
  }
  let done = 0;
  for (const m of switching) {
    try {
      await auth.updateUser(m.authUid, { email: m.email });
      await db.batch()
        .update(m.ref, { emailLogin: true })
        .set(db.collection('loginLookup').doc(m.number), { memberNumber: m.number, email: m.email })
        .commit();
      done++;
    } catch (e) {
      console.log(`${m.number}: failed — ${e.message}`);
    }
  }
  console.log(`\nSwitched ${done} of ${switching.length}. They now log in with their e-mail and the same password.`);

  // Members already on e-mail login: make their member code lead to it too.
  let codes = 0;
  for (const m of members.filter((x) => x.emailLogin && x.authUid)) {
    const u = await auth.getUser(m.authUid).catch(() => null);
    if (!u || !u.email) continue;
    await db.collection('loginLookup').doc(m.number).set({ memberNumber: m.number, email: u.email.toLowerCase() });
    codes++;
  }
  console.log(`Member-code login enabled for ${codes} existing e-mail user(s).`);
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
