// Undoes imported payments for one month, so members pay it themselves.
//
//   node unpay-month.js 2026-12            (dry run)
//   node unpay-month.js 2026-12 --apply    (backup first, then writes)
//
// Only entries written by import-history.js (ledger ids mig_*) are removed;
// real verified payments are kept. The month's cycles keep noLateFee, so no
// late fee is charged for a month that was shown as paid until now.
const fs = require('fs');
const path = require('path');
const { APPLY, positional, db, banner, outDir, stamp } = require('./common');

const MONTH = positional[0];
if (!/^\d{4}-\d{2}$/.test(MONTH || '')) {
  console.error('Usage: node unpay-month.js YYYY-MM [--apply]');
  process.exit(1);
}
const taka = (p) => `৳${(p / 100).toLocaleString('en-IN')}`;

(async () => {
  banner(`Mark ${MONTH} unpaid`);
  const [cyclesSnap, ledgerSnap, accountsSnap, membersSnap, statsSnap] = await Promise.all([
    db.collection('cycles').where('month', '==', MONTH).get(),
    db.collection('ledger').where('cycleMonth', '==', MONTH).get(),
    db.collection('accounts').get(),
    db.collection('members').get(),
    db.doc('stats/society').get(),
  ]);
  const imported = ledgerSnap.docs.filter((d) => d.id.startsWith('mig_'));
  const real = ledgerSnap.docs.filter((d) => !d.id.startsWith('mig_'));

  const minusByAccount = {};
  for (const d of imported) minusByAccount[d.data().accountId] = (minusByAccount[d.data().accountId] || 0) + d.data().amount;
  const realByAccount = {};
  for (const d of real) realByAccount[d.data().accountId] = (realByAccount[d.data().accountId] || 0) + d.data().amount;

  const ops = []; // [kind, ref, data]
  for (const d of imported) ops.push(['delete', d.ref]);

  for (const d of cyclesSnap.docs) {
    const c = d.data();
    const byAccount = {};
    for (const l of c.lines || []) if (realByAccount[l.accountId]) byAccount[l.accountId] = realByAccount[l.accountId];
    const paid = Object.values(byAccount).reduce((t, v) => t + v, 0);
    ops.push(['update', d.ref, { paid, paidByAccount: byAccount, lateFee: 0, noLateFee: true }]);
  }

  const accounts = accountsSnap.docs.map((d) => ({ ref: d.ref, id: d.id, ...d.data() }));
  for (const a of accounts) {
    const minus = minusByAccount[a.id] || 0;
    if (!minus) continue;
    ops.push(['update', a.ref, { currentBalance: a.currentBalance - minus, totalContributed: a.totalContributed - minus }]);
  }

  let totalMinus = 0;
  const report = [];
  for (const m of membersSnap.docs) {
    const mine = accounts.filter((a) => a.memberId === m.id);
    const minus = mine.reduce((t, a) => t + (minusByAccount[a.id] || 0), 0);
    if (!minus) continue;
    totalMinus += minus;
    const s = m.data().summary || {};
    const cycle = cyclesSnap.docs.find((d) => d.data().memberId === m.id)?.data();
    const owed = Math.max(0, (cycle?.base || 0) - mine.reduce((t, a) => t + (realByAccount[a.id] || 0), 0));
    ops.push(['update', m.ref, {
      'summary.totalDeposited': (s.totalDeposited || 0) - minus,
      'summary.currentBalance': (s.currentBalance || 0) - minus,
      'summary.paidThisMonth': (cycle?.base || 0) - owed,
      'summary.totalOutstanding': owed,
      'summary.nextDue': owed,
    }]);
    report.push({ member: m.data().memberNumber, name: m.data().name, removed: taka(minus), nowOwes: taka(owed) });
  }
  const totalBefore = statsSnap.data()?.totalMemberDeposits || 0;
  ops.push(['set', db.doc('stats/society'), { totalMemberDeposits: totalBefore - totalMinus, asOf: new Date().toISOString() }]);
  ops.push(['create', db.collection('auditLogs').doc(), {
    action: 'HISTORY_MONTH_UNPAID', entity: 'cycles', entityId: MONTH,
    summary: `${MONTH} set unpaid for ${report.length} members (${taka(totalMinus)} of imported payments removed); members pay it themselves`,
    actorId: 'unpay-month', actorName: 'unpay-month.js', actorRole: 'ADMIN', at: new Date().toISOString(),
  }]);

  console.table(report);
  console.log(`\nImported ledger entries to delete: ${imported.length}. Real payments kept: ${real.length}.`);
  console.log(`Total deposits: ${taka(totalBefore)} → ${taka(totalBefore - totalMinus)}. Writes: ${ops.length}`);
  if (!APPLY) return console.log('\nDry run only. Add --apply to write.');

  const file = path.join(outDir('backups'), `before-unpay-${MONTH}-${stamp()}.json`);
  fs.writeFileSync(file, JSON.stringify({
    cycles: Object.fromEntries(cyclesSnap.docs.map((d) => [d.id, d.data()])),
    ledger: Object.fromEntries(ledgerSnap.docs.map((d) => [d.id, d.data()])),
    accounts: Object.fromEntries(accountsSnap.docs.map((d) => [d.id, d.data()])),
    members: Object.fromEntries(membersSnap.docs.map((d) => [d.id, d.data().summary])),
    stats: statsSnap.data() || null,
  }, null, 1));
  console.log(`\nBackup: ${file}`);
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    for (const [kind, ref, data] of ops.slice(i, i + 400)) {
      if (kind === 'delete') batch.delete(ref);
      else if (kind === 'update') batch.update(ref, data);
      else if (kind === 'set') batch.set(ref, data, { merge: true });
      else batch.set(ref, data);
    }
    await batch.commit();
  }
  console.log('Done.');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
