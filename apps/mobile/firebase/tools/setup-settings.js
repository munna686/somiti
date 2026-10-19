// Checks Firestore `settings/system`; creates it from the template if missing.
//
//   node setup-settings.js            # report only
//   node setup-settings.js --apply    # create if missing / switch off demo numbers
//
// Earlier app versions wrote demo payment numbers into this document. Members
// could send real money to those numbers, so --apply turns those methods off;
// the president then enters the real numbers in Admin → Settings.
const fs = require('fs');
const path = require('path');
const { APPLY, db, banner } = require('./common');

const DEMO_NUMBERS = new Set(['01811000222', '01911000333', '017110004449', '0123-4567890-01', '+8801700000000']);
const REQUIRED = ['org', 'contributionRules', 'dueDay', 'lateFee', 'graceDays', 'allowPartialPayment', 'paymentMethods'];

async function main() {
  banner('settings/system');
  const ref = db.collection('settings').doc('system');
  const snap = await ref.get();

  if (!snap.exists) {
    console.log('settings/system does NOT exist.');
    const template = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'settings.system.example.json'), 'utf8'));
    if (APPLY) {
      await ref.set(template);
      console.log('Created settings/system from settings.system.example.json.');
      console.log('All wallets are OFF and all charges are 0 — the president must fill them in (Admin → Settings).');
    } else {
      console.log('Run with --apply to create it from settings.system.example.json.');
    }
    return;
  }

  const s = snap.data();
  const problems = [];
  for (const f of REQUIRED) if (s[f] === undefined || s[f] === null) problems.push(`missing field: ${f}`);
  if (!s.org || !s.org.name) problems.push('missing field: org.name');
  if (!Array.isArray(s.contributionRules) || s.contributionRules.length === 0) problems.push('contributionRules is empty');

  console.log(`Organisation : ${s.org && s.org.name}`);
  for (const r of s.contributionRules || []) console.log(`Contribution : from ${r.effectiveFrom} → ৳${(r.amount / 100).toFixed(2)} per account`);
  console.log(`Due day      : ${s.dueDay}   Late fee: ৳${((s.lateFee || 0) / 100).toFixed(2)}   Grace days: ${s.graceDays}   Partial: ${s.allowPartialPayment}`);
  console.log(`Visibility   : ${JSON.stringify(s.visibility || 'not set (all hidden)')}`);

  const methods = Array.isArray(s.paymentMethods) ? s.paymentMethods : [];
  let demo = 0;
  const fixed = methods.map((m) => {
    const isDemo = m.accountNumber && DEMO_NUMBERS.has(String(m.accountNumber).trim());
    const charge = m.charge ? `bps ${m.charge.bps || 0}, fixed ${m.charge.fixed || 0}, min ${m.charge.min || 0}` : 'none (free)';
    console.log(`  ${m.method.padEnd(14)} ${m.enabled ? 'ON ' : 'off'}  ${m.accountNumber || '-'}  charge: ${charge}${isDemo ? '   <-- DEMO NUMBER' : ''}`);
    if (isDemo && m.enabled) {
      demo++;
      return { ...m, enabled: false };
    }
    return m;
  });
  if (s.org && DEMO_NUMBERS.has(String(s.org.phone || ''))) problems.push('org.phone is the demo number +8801700000000');

  // Monthly dues are never generated for months before this.
  console.log(`Dues start   : ${s.duesStartMonth || 'not set'}`);
  if (!s.duesStartMonth) {
    const d = new Date(Date.now() + 6 * 3600 * 1000);
    const month = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
    problems.push(`duesStartMonth is not set (default: ${month}, the month the app started)`);
    if (APPLY) {
      await snap.ref.set({ duesStartMonth: month }, { merge: true });
      console.log(`Set duesStartMonth = ${month}.`);
    }
  }

  // Savings/DPS entries need these roles' approval (president + secretary by default).
  const approvers = s.approvals && s.approvals.societyTransactions;
  console.log(`Approvers    : ${approvers ? approvers.join(' + ') : 'not set'}`);
  if (!Array.isArray(approvers) || approvers.length === 0) {
    problems.push('approvals.societyTransactions is not set (default: PRESIDENT + SECRETARY)');
    if (APPLY) {
      await snap.ref.set({ approvals: { societyTransactions: ['PRESIDENT', 'SECRETARY'] } }, { merge: true });
      console.log('Set approvals.societyTransactions = PRESIDENT + SECRETARY.');
    }
  }

  if (demo > 0) {
    problems.push(`${demo} payment method(s) are ON with demo numbers`);
    if (APPLY) {
      await snap.ref.update({ paymentMethods: fixed });
      console.log(`\nSwitched off ${demo} method(s) that used demo numbers.`);
    }
  }

  console.log(problems.length ? `\nProblems:\n - ${problems.join('\n - ')}` : '\nsettings/system looks complete.');
  if (problems.length && !APPLY) console.log('\nRun with --apply to fix what can be fixed automatically; fill the rest in Admin → Settings or the Firebase console.');
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
