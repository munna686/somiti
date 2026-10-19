// Read-only: for every active member, checks that logging in with the member
// code reaches a real Firebase Auth login linked to that member.
//   node check-code-login.js
const { db, auth, authEmailFor, banner } = require('./common');

const mask = (e) => (e ? e.replace(/^(.).*?(@.*)$/, '$1***$2') : '-');

(async () => {
  banner('Check member-code login');
  const members = await db.collection('members').get();
  let ok = 0;
  let bad = 0;
  for (const m of members.docs.sort((a, b) => String(a.data().memberNumber).localeCompare(b.data().memberNumber))) {
    const d = m.data();
    if (d.status && d.status !== 'ACTIVE') continue;
    const code = d.memberNumber;
    const lookup = (await db.collection('loginLookup').doc(code).get()).data();
    const loginEmail = lookup?.email || authEmailFor(code);
    let problem = null;
    let user = null;
    if (!lookup?.email && lookup?.usesEmail) problem = 'code lookup says "use e-mail" but has no address';
    try {
      user = await auth.getUserByEmail(loginEmail);
    } catch {
      problem = problem || 'no Firebase login for this address';
    }
    if (user && !problem) {
      const link = (await db.collection('users').doc(user.uid).get()).data();
      if (!link || link.memberId !== m.id) problem = 'login is not linked to this member';
      if (user.disabled) problem = 'login is disabled';
    }
    const kind = loginEmail.endsWith('@members.somiti.app') ? 'code only' : 'e-mail + code';
    console.log(`${problem ? 'FAIL' : 'OK  '} ${code}  ${kind.padEnd(13)} ${mask(loginEmail)}${problem ? '  ← ' + problem : ''}`);
    problem ? bad++ : ok++;
  }
  console.log(`\n${ok} OK, ${bad} problem(s)`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
