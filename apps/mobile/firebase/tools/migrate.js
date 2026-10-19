// Moves existing members onto Firebase Authentication so the security rules
// in ../firestore.rules can be switched on.
//
//   node migrate.js            # dry run: shows what would change, writes nothing
//   node migrate.js --apply    # backs everything up to ./backups, then applies
//
// For every member it:
//   1. creates a Firebase Auth login <member-code>@members.somiti.app
//      - a legacy plain-text password (6+ chars, not 123456) is kept;
//      - otherwise a temporary password is generated, listed in
//        ./out/new-passwords-*.csv, and the member must change it at first login;
//   2. writes users/{uid} = { memberId, memberNumber, roles } (what the rules check);
//   3. removes the password field from the member document;
//   4. writes loginLookup/{phone} so members can log in with their phone number;
//   5. merges duplicate member documents (older app versions stored each
//      member twice: under its ID and under its member code) and repoints
//      accounts, payments, ledger entries and notifications to the kept one;
//   6. gives members without an account document one primary account;
//   7. sets counters/members so new member codes continue after the highest one.
// Running it again is safe: existing logins and links are reused.
const fs = require('fs');
const path = require('path');
const {
  APPLY, db, auth, FieldValue, authEmailFor, normalizeBdPhone, temporaryPassword, thisMonth, outDir, stamp, banner,
} = require('./common');

const plain = (snap) => snap.docs.map((d) => ({ _id: d.id, ...d.data() }));

async function main() {
  banner('Migrate members to Firebase Authentication');

  const [members, accounts, payments, ledger, notifications, settings, counter] = await Promise.all([
    db.collection('members').get(),
    db.collection('accounts').get(),
    db.collection('payments').get(),
    db.collection('ledger').get(),
    db.collection('notifications').get(),
    db.collection('settings').doc('system').get(),
    db.collection('counters').doc('members').get(),
  ]);
  console.log(`Found ${members.size} member docs, ${accounts.size} accounts, ${payments.size} payments, ${ledger.size} ledger entries.`);

  const runStamp = stamp();
  if (APPLY) {
    const file = path.join(outDir('backups'), `backup-${runStamp}.json`);
    fs.writeFileSync(file, JSON.stringify({
      members: plain(members), accounts: plain(accounts), payments: plain(payments),
      ledger: plain(ledger), notifications: plain(notifications), settings: settings.data() || null,
    }, null, 2));
    console.log(`Backup written: ${file}`);
  }

  // --- group duplicate member documents -----------------------------------
  const groups = new Map();
  const skipped = [];
  for (const d of members.docs) {
    const number = String(d.data().memberNumber || '').trim().toUpperCase();
    if (!number) {
      skipped.push(`${d.id}: no memberNumber`);
      continue;
    }
    if (!groups.has(number)) groups.set(number, []);
    groups.get(number).push(d);
  }
  const canonicalOf = (docs) =>
    docs.find((d) => d.id === d.data().id) ||
    docs.find((d) => d.id.startsWith('mem_')) ||
    docs.find((d) => d.id !== d.data().memberNumber) ||
    docs[0];

  // --- per member -----------------------------------------------------------
  const writes = []; // [kind, ref, data?]
  const idRemap = new Map(); // duplicate doc id → kept doc id
  const phonesSeen = new Map();
  const credentialsFile = path.join(outDir('out'), `new-passwords-${runStamp}.csv`);
  let created = 0, reused = 0, tempCount = 0, keptPassword = 0, maxNumber = 0;
  let authDisabled = false;
  const contribution = currentContribution(settings.data());

  for (const [number, docs] of groups) {
    const canon = canonicalOf(docs);
    const data = canon.data();
    for (const d of docs) {
      if (d.id === canon.id) continue;
      idRemap.set(d.id, canon.id);
      writes.push(['delete', d.ref]);
    }
    const n = /(\d+)$/.exec(number);
    if (n) maxNumber = Math.max(maxNumber, parseInt(n[1], 10));

    // 1. Firebase Auth login
    const email = authEmailFor(number);
    let user = await auth.getUserByEmail(email).catch((e) => {
      if (e.code === 'auth/user-not-found') return null;
      if (e.code === 'auth/configuration-not-found') {
        authDisabled = true;
        if (!APPLY) return null;
        throw new Error(
          'Firebase Authentication is not enabled. Firebase console → Authentication → Get started → ' +
            'Sign-in method → Email/Password → Enable, then run this again.');
      }
      throw e;
    });
    let mustChange = data.mustChangePassword === true;
    if (user) {
      reused++;
    } else {
      const legacy = typeof data.password === 'string' ? data.password.trim() : '';
      const isHash = /^[0-9a-f]{64}$/i.test(legacy);
      let password;
      if (legacy && !isHash && legacy.length >= 6 && legacy !== '123456') {
        password = legacy;
        keptPassword++;
      } else {
        password = temporaryPassword();
        mustChange = true;
        tempCount++;
      }
      created++;
      if (APPLY) {
        user = await auth.createUser({ email, password, displayName: data.name || number });
        if (mustChange && password !== legacy) {
          if (!fs.existsSync(credentialsFile)) fs.writeFileSync(credentialsFile, '﻿memberNumber,name,phone,temporaryPassword\n');
          fs.appendFileSync(credentialsFile, `${number},"${String(data.name || '').replace(/"/g, '""')}",${data.phone || ''},${password}\n`);
        }
      }
    }
    const uid = user ? user.uid : `(new login for ${number})`;

    // 2. users/{uid}
    const roles = Array.from(new Set([...(Array.isArray(data.roles) ? data.roles : []), 'MEMBER']));
    if (user) writes.push(['set', db.collection('users').doc(uid), { memberId: canon.id, memberNumber: number, roles }]);

    // 3. member document
    const update = { id: canon.id, memberNumber: number, mustChangePassword: mustChange, password: FieldValue.delete() };
    if (user) update.authUid = uid;
    writes.push(['update', canon.ref, update]);

    // 4. phone login
    const phone = normalizeBdPhone(data.phone);
    if (phone) {
      if (phonesSeen.has(phone) && phonesSeen.get(phone) !== number) {
        skipped.push(`${number}: phone ${phone} is also used by ${phonesSeen.get(phone)} — phone login not set`);
      } else {
        phonesSeen.set(phone, number);
        writes.push(['set', db.collection('loginLookup').doc(phone), { memberNumber: number }]);
      }
    }

    // 6. accounts
    const ids = new Set(docs.map((d) => d.id));
    const mine = accounts.docs.filter((a) => ids.has(a.data().memberId) || a.data().memberNumber === number);
    for (const a of mine) {
      if (a.data().memberId !== canon.id) writes.push(['update', a.ref, { memberId: canon.id, memberNumber: number }]);
    }
    if (mine.length === 0) {
      if (contribution == null) {
        skipped.push(`${number}: has no account and settings/system has no contribution rule — run setup-settings.js first`);
      } else {
        const accId = `acc_${canon.id}_0`;
        writes.push(['set', db.collection('accounts').doc(accId), {
          id: accId, memberId: canon.id, memberNumber: number,
          accountNumber: `ACC-${number.replace(/\D/g, '') || '000001'}-01`, label: 'প্রধান হিসাব', status: 'ACTIVE',
          openedAt: data.joinedAt || new Date().toISOString(), monthlyContribution: contribution,
          currentBalance: (data.summary && data.summary.currentBalance) || 0,
          totalContributed: (data.summary && data.summary.totalDeposited) || 0,
        }]);
      }
    }
  }

  // 5. repoint records that referenced a duplicate document
  for (const coll of [payments, ledger, notifications]) {
    for (const d of coll.docs) {
      const kept = idRemap.get(d.data().memberId);
      if (kept) writes.push(['update', d.ref, { memberId: kept }]);
    }
  }

  // 7. member code counter
  const last = Math.max(maxNumber, (counter.data() && counter.data().last) || 1000);
  writes.push(['set', db.collection('counters').doc('members'), { last }]);

  // --- report / apply -------------------------------------------------------
  const count = (k) => writes.filter((w) => w[0] === k).length;
  console.log(`\nMembers           : ${groups.size} (${idRemap.size} duplicate documents to merge)`);
  console.log(`Logins            : ${created} to create, ${reused} already exist`);
  console.log(`Passwords         : ${keptPassword} keep their old password, ${tempCount} get a temporary one`);
  console.log(`Firestore writes  : ${count('set')} set, ${count('update')} update, ${count('delete')} delete`);
  console.log(`Next member code  : MEM-${String(last + 1).padStart(6, '0')}`);
  if (skipped.length) console.log(`\nNeeds attention:\n - ${skipped.join('\n - ')}`);
  if (authDisabled) {
    console.log('\nFirebase Authentication is NOT enabled for this project. Before --apply:');
    console.log('  Firebase console → Authentication → Get started → Sign-in method → Email/Password → Enable.');
  }

  if (!APPLY) {
    console.log('\nDry run only. Run `node migrate.js --apply` to make these changes.');
    return;
  }
  for (let i = 0; i < writes.length; i += 400) {
    const batch = db.batch();
    for (const [kind, ref, d] of writes.slice(i, i + 400)) {
      if (kind === 'delete') batch.delete(ref);
      else if (kind === 'update') batch.update(ref, d);
      else batch.set(ref, d, { merge: true });
    }
    await batch.commit();
  }
  console.log('\nDone.');
  if (fs.existsSync(credentialsFile)) {
    console.log(`Temporary passwords: ${credentialsFile}`);
    console.log('Give each member their own password privately, then delete this file.');
  }
}

function currentContribution(settings) {
  const rules = (settings && settings.contributionRules) || [];
  const month = thisMonth();
  const match = rules.filter((r) => r.effectiveFrom <= month).sort((a, b) => (a.effectiveFrom < b.effectiveFrom ? 1 : -1))[0];
  return match ? match.amount : null;
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
