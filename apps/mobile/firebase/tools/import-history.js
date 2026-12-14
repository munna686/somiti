// Records contributions members paid before the app, as fully paid months.
//
//   node import-history.js                 (dry run: shows what would change)
//   node import-history.js --apply         (backup first, then writes)
//
// Options: --from 2025-01 --to 2026-12 --rule 2025-01=500 --rule 2026-01=1000
// Amounts are taka per account per month. Every active account of every
// active member is marked paid for every month in the range.
//
// For each month it writes cycles/{memberId}_{month} as paid in full with no
// late fee, and one ledger entry per account (id mig_{accountId}_{month}, so
// running it again changes nothing). Account balances, member summaries and
// stats/society are recalculated from the cycles. Settings get the
// contribution rules and duesStartMonth = --from.
const fs = require('fs');
const path = require('path');
const { APPLY, db, banner, outDir, stamp } = require('./common');

const args = process.argv.slice(2);
const opt = (name, def) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : def;
};
const FROM = opt('from', '2025-01');
const TO = opt('to', '2026-12');
const ruleArgs = args.flatMap((a, i) => (a === '--rule' && args[i + 1] ? [args[i + 1]] : []));
const RULES = (ruleArgs.length ? ruleArgs : ['2025-01=500', '2026-01=1000'])
  .map((r) => {
    const [effectiveFrom, taka] = r.split('=');
    if (!/^\d{4}-\d{2}$/.test(effectiveFrom) || !(Number(taka) > 0)) throw new Error(`Bad --rule ${r}`);
    return { effectiveFrom, amount: Math.round(Number(taka) * 100) };
  })
  .sort((a, b) => a.effectiveFrom.localeCompare(b.effectiveFrom));

const addMonth = (m) => {
  const [y, mo] = m.split('-').map(Number);
  return mo === 12 ? `${y + 1}-01` : `${y}-${String(mo + 1).padStart(2, '0')}`;
};
const months = [];
for (let m = FROM; m <= TO; m = addMonth(m)) months.push(m);
const ruleFor = (rules, m) => [...rules].reverse().find((r) => r.effectiveFrom <= m)?.amount;
const taka = (p) => `৳${(p / 100).toLocaleString('en-IN')}`;

/** 23:59 Asia/Dhaka on the due day, as UTC — same as _dueDateOf in the app. */
function dueDateOf(month, dueDay) {
  const [y, m] = month.split('-').map(Number);
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return new Date(Date.UTC(y, m - 1, Math.min(dueDay, last), 23, 59) - 6 * 3600 * 1000).toISOString();
}

(async () => {
  banner('Import contribution history');
  for (const m of months) if (!ruleFor(RULES, m)) throw new Error(`No --rule covers ${m}`);

  const [settingsSnap, membersSnap, accountsSnap, cyclesSnap, ledgerSnap, statsSnap] = await Promise.all([
    db.doc('settings/system').get(),
    db.collection('members').get(),
    db.collection('accounts').get(),
    db.collection('cycles').get(),
    db.collection('ledger').get(),
    db.doc('stats/society').get(),
  ]);
  const settings = settingsSnap.data();
  if (!settings) throw new Error('settings/system is missing');

  // Settings: keep later rules, replace those inside the imported range.
  const keptRules = (settings.contributionRules || []).filter(
    (r) => !RULES.some((n) => n.effectiveFrom === r.effectiveFrom) && r.effectiveFrom > TO);
  const newRules = [...RULES, ...keptRules].sort((a, b) => a.effectiveFrom.localeCompare(b.effectiveFrom));
  console.log('Contribution rules:', JSON.stringify(settings.contributionRules), '→', JSON.stringify(newRules));
  console.log(`duesStartMonth: ${settings.duesStartMonth} → ${FROM}\n`);

  const accounts = accountsSnap.docs.map((d) => ({ ...d.data(), id: d.id }));
  const cycles = new Map(cyclesSnap.docs.map((d) => [d.id, d.data()]));
  // Existing ledger credits per account+month, so nothing is counted twice.
  const ledgerByKey = new Map();
  for (const d of ledgerSnap.docs) {
    const e = d.data();
    if (e.side !== 'CREDIT' || e.type !== 'CONTRIBUTION' || !e.cycleMonth || d.id.startsWith('mig_')) continue;
    const k = `${e.accountId}_${e.cycleMonth}`;
    ledgerByKey.set(k, [...(ledgerByKey.get(k) || []), { id: d.id, ...e }]);
  }

  const writes = []; // [ref, data, merge?]
  const now = new Date().toISOString();
  let grand = 0;
  const report = [];

  for (const md of membersSnap.docs) {
    const member = md.data();
    if ((member.status || 'ACTIVE') !== 'ACTIVE') {
      console.log(`skip ${member.memberNumber} ${member.name}: status ${member.status}`);
      continue;
    }
    const mine = accounts.filter((a) => a.memberId === md.id && a.status === 'ACTIVE')
      .sort((a, b) => a.accountNumber.localeCompare(b.accountNumber));
    if (!mine.length) {
      console.log(`skip ${member.memberNumber} ${member.name}: no active account`);
      continue;
    }
    const balance = Object.fromEntries(mine.map((a) => [a.id, 0]));

    for (const month of months) {
      const per = ruleFor(RULES, month);
      const id = `${md.id}_${month}`;
      const old = cycles.get(id) || {};
      const lines = mine.map((a) => ({ accountId: a.id, accountNumber: a.accountNumber, amount: per }));
      const base = per * mine.length;
      writes.push([db.collection('cycles').doc(id), {
        id, memberId: md.id, memberNumber: member.memberNumber, memberName: member.name, month,
        perAccount: per, lines, base, paid: base,
        paidByAccount: Object.fromEntries(mine.map((a) => [a.id, per])),
        lateFee: 0, lateFeeAmount: settings.lateFee ?? 0, graceDays: settings.graceDays ?? 0,
        dueDate: dueDateOf(month, settings.dueDay ?? 10), noLateFee: true,
        waivedLateFee: 0, waiverStatus: 'NONE',
        createdAt: old.createdAt || now, importedAt: now,
      }]);

      for (const a of mine) {
        balance[a.id] += per;
        const existing = ledgerByKey.get(`${a.id}_${month}`) || [];
        const already = existing.reduce((t, e) => t + (e.amount || 0), 0);
        if (already >= per) {
          // A real verified payment already covers this month: keep it, fix its running balance.
          for (const e of existing) writes.push([db.collection('ledger').doc(e.id), { balanceAfter: balance[a.id] }, true]);
          continue;
        }
        const ref = db.collection('ledger').doc(`mig_${a.id}_${month}`);
        writes.push([ref, {
          memberId: md.id, accountId: a.id, accountNumber: a.accountNumber,
          amount: per - already, balanceAfter: balance[a.id], cycleMonth: month,
          transactionRef: `TXN-MIG${month.replace('-', '')}`,
          referenceId: `IMPORT-${month}`,
          date: dueDateOf(month, settings.dueDay ?? 10),
          description: `Monthly Contribution ${month} (previous records)`,
          type: 'CONTRIBUTION', side: 'CREDIT', paymentMethod: 'CASH',
          createdBy: 'import-history', verifiedBy: 'import-history', imported: true,
        }]);
      }
    }

    let total = 0;
    for (const a of mine) {
      total += balance[a.id];
      writes.push([db.collection('accounts').doc(a.id), {
        totalContributed: balance[a.id], currentBalance: balance[a.id],
        openedAt: a.openedAt && a.openedAt.slice(0, 7) <= FROM ? a.openedAt : `${FROM}-01T00:00:00.000`,
      }, true]);
    }
    const lastMonth = months[months.length - 1];
    writes.push([md.ref, {
      startMonth: FROM,
      joinedAt: member.joinedAt && member.joinedAt.slice(0, 7) <= FROM ? member.joinedAt : `${FROM}-01T00:00:00.000`,
      summary: {
        ...(member.summary || {}),
        totalAccounts: mine.length, activeAccounts: mine.length,
        totalDeposited: total, currentBalance: total,
        paidThisMonth: ruleFor(RULES, lastMonth) * mine.length,
        arrearMonths: 0, totalOutstanding: 0, lateFee: 0, pendingVerification: 0,
        nextDue: (ruleFor(newRules, addMonth(lastMonth)) || 0) * mine.length,
      },
    }, true]);
    grand += total;
    report.push([member.memberNumber, member.name, mine.length, (member.summary?.totalDeposited) || 0, total]);
  }

  // Cycles of these members outside the range that are still unpaid are left alone.
  writes.push([db.doc('settings/system'), { contributionRules: newRules, duesStartMonth: FROM }, true]);
  writes.push([db.doc('stats/society'), { totalMemberDeposits: grand, asOf: now }, true]);
  writes.push([db.collection('auditLogs').doc(), {
    action: 'HISTORY_IMPORTED', entity: 'cycles', entityId: `${FROM}..${TO}`,
    summary: `Previous contributions ${FROM}..${TO} (${RULES.map((r) => `${r.effectiveFrom}: ${taka(r.amount)}`).join(', ')} per account), ${report.length} members, total ${taka(grand)}`,
    actorId: 'import-history', actorName: 'import-history.js', actorRole: 'ADMIN', at: now,
  }]);

  console.table(report.map(([no, name, acc, before, after]) => ({ member: no, name, accounts: acc, before: taka(before), after: taka(after) })));
  console.log(`\nMonths: ${FROM}..${TO} (${months.length}). Members: ${report.length}. Total deposits: ${taka(grand)} (was ${taka(statsSnap.data()?.totalMemberDeposits || 0)}).`);
  console.log(`Documents to write: ${writes.length}`);

  if (!APPLY) {
    console.log('\nDry run only. Add --apply to write.');
    return;
  }

  // Backup everything this script touches.
  const backup = {
    settings: settings, stats: statsSnap.data() || null,
    members: Object.fromEntries(membersSnap.docs.map((d) => [d.id, d.data()])),
    accounts: Object.fromEntries(accountsSnap.docs.map((d) => [d.id, d.data()])),
    cycles: Object.fromEntries(cyclesSnap.docs.map((d) => [d.id, d.data()])),
    ledger: Object.fromEntries(ledgerSnap.docs.map((d) => [d.id, d.data()])),
  };
  const file = path.join(outDir('backups'), `before-import-history-${stamp()}.json`);
  fs.writeFileSync(file, JSON.stringify(backup, null, 1));
  console.log(`\nBackup: ${file}`);

  for (let i = 0; i < writes.length; i += 400) {
    const batch = db.batch();
    for (const [ref, data, merge] of writes.slice(i, i + 400)) batch.set(ref, data, merge ? { merge: true } : {});
    await batch.commit();
    console.log(`  wrote ${Math.min(i + 400, writes.length)}/${writes.length}`);
  }
  console.log('Done.');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
