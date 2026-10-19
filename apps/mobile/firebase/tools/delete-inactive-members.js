// Permanently deletes members whose status is not ACTIVE, with everything
// that belongs only to them.
//
//   node delete-inactive-members.js                         # dry run
//   node delete-inactive-members.js --apply                 # all inactive members
//   node delete-inactive-members.js MEM-413728 --apply      # only these codes (must be inactive)
//
// Deleted: member document(s), accounts, users/{uid} links, Firebase Auth
// logins, loginLookup entries (code and phone), their membership application,
// notifications and transaction-ID records.
// Kept: audit logs (append-only by design).
// Skipped for safety: members with any payment or ledger entry — deleting
// those would change the society's books.
// A JSON backup of everything deleted is written to ./backups first.
const fs = require('fs');
const path = require('path');
const { APPLY, positional, db, auth, authEmailFor, normalizeBdPhone, outDir, stamp, banner } = require('./common');

async function main() {
  banner('Delete inactive members');
  const only = new Set(positional.map((c) => c.toUpperCase()));
  const snap = await db.collection('members').get();

  // Group documents by member code (older versions stored duplicates).
  const byCode = new Map();
  for (const d of snap.docs) {
    const code = String(d.data().memberNumber || '').toUpperCase();
    if (!code) continue;
    if (!byCode.has(code)) byCode.set(code, []);
    byCode.get(code).push(d);
  }

  const plan = [];
  const skipped = [];
  for (const [code, docs] of byCode) {
    const status = docs[0].data().status || 'ACTIVE';
    if (status === 'ACTIVE' || (only.size && !only.has(code))) continue;
    const ids = docs.map((d) => d.id);
    const data = docs[0].data();

    const q = async (coll, field, values) => {
      const out = [];
      for (const v of values) out.push(...(await db.collection(coll).where(field, '==', v).get()).docs);
      return out;
    };
    const payments = await q('payments', 'memberId', ids);
    const ledger = await q('ledger', 'memberId', ids);
    if (payments.length || ledger.length) {
      skipped.push(`${code} (${data.name}): has ${payments.length} payment(s) and ${ledger.length} ledger entr(ies) — not deleted`);
      continue;
    }

    const accounts = [...(await q('accounts', 'memberId', ids)), ...(await q('accounts', 'memberNumber', [code]))];
    const users = await q('users', 'memberId', ids);
    const notifications = await q('notifications', 'memberId', ids);
    const txIds = await q('transactionIds', 'memberId', ids);
    const applications = await q('applications', 'memberNumber', [code]);

    // Every Firebase login that belongs to this member.
    const uids = new Set([...users.map((u) => u.id), ...docs.map((d) => d.data().authUid).filter(Boolean)]);
    const emails = [authEmailFor(code), data.emailLogin && data.email ? String(data.email).toLowerCase() : null].filter(Boolean);
    for (const e of emails) {
      const u = await auth.getUserByEmail(e).catch(() => null);
      if (u) uids.add(u.uid);
    }
    let pageToken;
    do {
      const page = await auth.listUsers(1000, pageToken);
      for (const u of page.users) if ((u.email || '').startsWith(`${code.toLowerCase()}.r`)) uids.add(u.uid); // reset aliases
      pageToken = page.pageToken;
    } while (pageToken);

    const lookups = [db.collection('loginLookup').doc(code)];
    const phone = normalizeBdPhone(data.phone);
    if (phone) {
      const l = await db.collection('loginLookup').doc(phone).get();
      if (l.exists && l.data().memberNumber === code) lookups.push(l.ref);
    }

    const unique = (arr) => [...new Map(arr.map((d) => [d.ref.path, d])).values()];
    plan.push({
      code, name: data.name, uids: [...uids],
      docs: [...docs, ...unique(accounts), ...users, ...notifications, ...txIds, ...applications],
      refs: lookups,
    });
  }

  for (const p of plan) {
    const kinds = {};
    for (const d of p.docs) kinds[d.ref.parent.id] = (kinds[d.ref.parent.id] || 0) + 1;
    console.log(`${p.code} ${p.name}: ${Object.entries(kinds).map(([k, n]) => `${k} ${n}`).join(', ')}, logins ${p.uids.length}`);
  }
  if (skipped.length) console.log(`\nSkipped:\n - ${skipped.join('\n - ')}`);
  if (!plan.length) return console.log('\nNothing to delete.');
  if (!APPLY) return console.log('\nDry run only. Add --apply to delete permanently.');

  const backup = path.join(outDir('backups'), `deleted-members-${stamp()}.json`);
  fs.writeFileSync(backup, JSON.stringify(plan.map((p) => ({
    code: p.code, uids: p.uids,
    documents: p.docs.map((d) => ({ path: d.ref.path, data: d.data() })),
  })), null, 2));
  console.log(`\nBackup: ${backup}`);

  for (const p of plan) {
    const batch = db.batch();
    for (const d of p.docs) batch.delete(d.ref);
    for (const r of p.refs) batch.delete(r);
    await batch.commit();
    for (const uid of p.uids) await auth.deleteUser(uid).catch((e) => console.log(`  login ${uid}: ${e.message}`));
    console.log(`Deleted ${p.code} ${p.name}`);
  }
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
