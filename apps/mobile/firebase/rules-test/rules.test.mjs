import fs from 'fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, getDocs, collection, writeBatch, deleteDoc, arrayUnion, increment, query, where } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-somiti',
  firestore: { rules: fs.readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8085 },
});
await env.withSecurityRulesDisabled(async (c) => {
  const db = c.firestore();
  await setDoc(doc(db, 'settings/system'), { approvals: { societyTransactions: ['PRESIDENT', 'SECRETARY'] }, visibility: { totalDps: true } });
  const people = { Acc: ['MEMBER', 'ACCOUNTANT'], Pres: ['MEMBER', 'PRESIDENT'], Sec: ['MEMBER', 'SECRETARY'], Mem: ['MEMBER'], Adm: ['MEMBER', 'ADMIN', 'PRESIDENT'] };
  for (const [k, roles] of Object.entries(people)) {
    await setDoc(doc(db, `users/u${k}`), { memberId: `m_${k}`, memberNumber: `MEM-${k}`, roles });
    await setDoc(doc(db, `members/m_${k}`), { id: `m_${k}`, roles, authUid: `u${k}`, memberNumber: `MEM-${k}` });
  }
  await setDoc(doc(db, 'dpsAccounts/main'), { startMonth: '2026-04', monthlyInstallment: 1000000, paidMonths: [], principal: 0 });
  await setDoc(doc(db, 'stats/society'), {});
});
const as = (uid) => env.authenticatedContext(uid).firestore();
const now = new Date().toISOString();
const sign = (memberId, role) => ({ [`approvals.${role}`]: { byId: memberId, byName: 'x', at: now } });
const tx = (memberId, req = ['PRESIDENT', 'SECRETARY']) => ({
  status: 'PENDING_APPROVAL', createdById: memberId, amount: 1000000, approvals: {}, requiredApprovals: req,
  type: 'DPS_INSTALLMENT', month: '2026-10',
});
let pass = 0, fail = 0;
async function check(name, p) {
  try { await p; pass++; console.log('  ok  ', name); } catch (e) { fail++; console.log('  FAIL', name, '-', String(e.message).split('\n')[0]); }
}

console.log('Society transactions');
await check('accountant records an entry', assertSucceeds(setDoc(doc(as('uAcc'), 'societyTransactions/t1'), tx('m_Acc'))));
await check('fewer approvers than the setting is refused', assertFails(setDoc(doc(as('uAcc'), 'societyTransactions/t2'), tx('m_Acc', ['PRESIDENT']))));
await check('member cannot record', assertFails(setDoc(doc(as('uMem'), 'societyTransactions/t3'), tx('m_Mem'))));
await check('member cannot read transactions', assertFails(getDocs(collection(as('uMem'), 'societyTransactions'))));
await check('accountant cannot approve', assertFails(updateDoc(doc(as('uAcc'), 'societyTransactions/t1'), sign('m_Acc', 'ACCOUNTANT'))));
await check('president cannot sign as secretary', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), sign('m_Pres', 'SECRETARY'))));
await check('president cannot sign in another name', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), sign('m_Sec', 'PRESIDENT'))));
await check('a signature that does not approve is refused', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), sign('m_Pres', 'PRESIDENT'))));
await check('cannot approve without a signature', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { status: 'APPROVED' })));
await check('cannot change the amount while pending', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { amount: 5 })));
await check('president alone approves', assertSucceeds(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { ...sign('m_Pres', 'PRESIDENT'), status: 'APPROVED', approvedAt: now })));
await check('approved entry cannot be signed again', assertFails(updateDoc(doc(as('uSec'), 'societyTransactions/t1'), sign('m_Sec', 'SECRETARY'))));
await check('secretary records an entry', assertSucceeds(setDoc(doc(as('uSec'), 'societyTransactions/t5'), tx('m_Sec'))));
await check('secretary cannot approve own entry', assertFails(updateDoc(doc(as('uSec'), 'societyTransactions/t5'), { ...sign('m_Sec', 'SECRETARY'), status: 'APPROVED', approvedAt: now })));
await check('president approves the secretary\'s entry', assertSucceeds(updateDoc(doc(as('uPres'), 'societyTransactions/t5'), { ...sign('m_Pres', 'PRESIDENT'), status: 'APPROVED', approvedAt: now })));
await check('approved entry cannot be changed', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { status: 'REJECTED', rejectReason: 'x' })));
await check('secretary updates DPS progress', assertSucceeds(updateDoc(doc(as('uSec'), 'dpsAccounts/main'), { paidMonths: arrayUnion('2026-10'), principal: increment(1000000), updatedAt: now })));
await check('accountant cannot change DPS settings', assertFails(updateDoc(doc(as('uAcc'), 'dpsAccounts/main'), { monthlyInstallment: 1 })));
await check('member cannot change DPS progress', assertFails(updateDoc(doc(as('uMem'), 'dpsAccounts/main'), { principal: 1 })));
await check('member reads DPS (visible)', assertSucceeds(getDoc(doc(as('uMem'), 'dpsAccounts/main'))));
await check('staff update society stats', assertSucceeds(setDoc(doc(as('uSec'), 'stats/society'), { savingsBalance: increment(-1000000) }, { merge: true })));
await check('accountant records another', assertSucceeds(setDoc(doc(as('uAcc'), 'societyTransactions/t4'), tx('m_Acc'))));
await check('accountant cannot reject', assertFails(updateDoc(doc(as('uAcc'), 'societyTransactions/t4'), { status: 'REJECTED', rejectReason: 'x' })));
await check('secretary rejects', assertSucceeds(updateDoc(doc(as('uSec'), 'societyTransactions/t4'), { status: 'REJECTED', rejectReason: 'wrong', rejectedById: 'm_Sec', rejectedByName: 'Sec', rejectedAt: now })));

console.log('Monthly dues');
const cycle = { id: 'm_Mem_2026-10', memberId: 'm_Mem', month: '2026-10', base: 100000, paid: 0, lateFee: 0, waiverStatus: 'NONE' };
await check('accountant writes a new month', assertSucceeds(setDoc(doc(as('uAcc'), 'cycles/m_Mem_2026-10'), cycle)));
await check('a new month cannot start already paid', assertFails(setDoc(doc(as('uAcc'), 'cycles/m_Mem_2026-11'), { ...cycle, paid: 100000 })));
await check('member cannot create a month', assertFails(setDoc(doc(as('uMem'), 'cycles/m_Mem_2026-12'), { ...cycle, month: '2026-12' })));
await check('member reads own months', assertSucceeds(getDocs(query(collection(as('uMem'), 'cycles'), where('memberId', '==', 'm_Mem')))));
await check('member cannot read all months', assertFails(getDocs(collection(as('uMem'), 'cycles'))));
await check('member asks for a waiver', assertSucceeds(updateDoc(doc(as('uMem'), 'cycles/m_Mem_2026-10'), { waiverStatus: 'PENDING', waiverRequestReason: 'sick', waiverRequestedAt: now })));
await check('member cannot approve own waiver', assertFails(updateDoc(doc(as('uMem'), 'cycles/m_Mem_2026-10'), { waiverStatus: 'APPROVED', lateFee: 0 })));
await check('member cannot mark own month paid', assertFails(updateDoc(doc(as('uMem'), 'cycles/m_Mem_2026-10'), { paid: 100000 })));
await check('secretary waives the late fee', assertSucceeds(updateDoc(doc(as('uSec'), 'cycles/m_Mem_2026-10'), { lateFee: 0, waivedLateFee: 5000, waiverStatus: 'APPROVED' })));
await check('accountant credits an account balance', assertSucceeds(setDoc(doc(as('uPres'), 'accounts/a1'), { memberId: 'm_Mem', currentBalance: 0, totalContributed: 0, accountNumber: 'A1' }).then(() => updateDoc(doc(as('uAcc'), 'accounts/a1'), { currentBalance: 100000, totalContributed: 100000, lastPaymentAt: now }))));
await check('accountant cannot reassign an account', assertFails(updateDoc(doc(as('uAcc'), 'accounts/a1'), { memberId: 'm_Acc' })));

console.log('E-mail login');
const asWithEmail = (uid, email) => env.authenticatedContext(uid, { email }).firestore();
await check('member points own code at own e-mail', assertSucceeds(setDoc(doc(asWithEmail('uMem', 'mem@gmail.com'), 'loginLookup/MEM-Mem'), { memberNumber: 'MEM-Mem', email: 'mem@gmail.com' })));
await check('member cannot point own code at another address', assertFails(setDoc(doc(asWithEmail('uMem', 'mem@gmail.com'), 'loginLookup/MEM-Mem'), { memberNumber: 'MEM-Mem', email: 'attacker@gmail.com' })));
await check('member cannot change another code', assertFails(setDoc(doc(asWithEmail('uMem', 'mem@gmail.com'), 'loginLookup/MEM-Acc'), { memberNumber: 'MEM-Acc', email: 'mem@gmail.com' })));
await check('member sets own emailLogin flag', assertSucceeds(updateDoc(doc(as('uMem'), 'members/m_Mem'), { emailLogin: true })));
await check('member cannot change own summary', assertFails(updateDoc(doc(as('uMem'), 'members/m_Mem'), { summary: { currentBalance: 1 } })));
await check('anyone can look up a code entry', assertSucceeds(getDoc(doc(env.unauthenticatedContext().firestore(), 'loginLookup/MEM-Mem'))));

console.log('Password reset');
const reset = (uid, member, roles, newUid, oldUid) => {
  const db = as(uid);
  const b = writeBatch(db);
  b.update(doc(db, `members/${member}`), { authUid: newUid, mustChangePassword: true });
  b.set(doc(db, `users/${newUid}`), { memberId: member, memberNumber: 'X', roles });
  if (oldUid) b.delete(doc(db, `users/${oldUid}`));
  b.set(doc(db, `loginLookup/MEM-${member}`), { memberNumber: 'X', email: 'x@members.somiti.app' });
  return b.commit();
};
await check('secretary resets a member', assertSucceeds(reset('uSec', 'm_Mem', ['MEMBER'], 'uMem2', 'uMem')));
await check('secretary resets the accountant', assertSucceeds(reset('uSec', 'm_Acc', ['MEMBER', 'ACCOUNTANT'], 'uAcc2', 'uAcc')));
await check('secretary resets the president (same powers)', assertSucceeds(reset('uSec', 'm_Pres', ['MEMBER', 'PRESIDENT'], 'uPres2', 'uPres')));
await check('secretary cannot reset the admin', assertFails(reset('uSec', 'm_Adm', ['MEMBER', 'ADMIN', 'PRESIDENT'], 'uAdm2', 'uAdm')));
await check('secretary cannot add roles while resetting', assertFails(reset('uSec', 'm_Mem', ['MEMBER', 'ACCOUNTANT'], 'uMem3', 'uMem2')));
await check('accountant cannot reset', assertFails(reset('uAcc2', 'm_Mem', ['MEMBER'], 'uMem4', 'uMem2')));
await check('old login no longer linked after reset', assertFails(getDoc(doc(as('uMem'), 'members/m_Mem'))));
await check('new login reads own member doc', assertSucceeds(getDoc(doc(as('uMem2'), 'members/m_Mem'))));
await check('president resets the secretary', assertSucceeds(reset('uPres2', 'm_Sec', ['MEMBER', 'SECRETARY'], 'uSec2', 'uSec')));
await check('secretary cannot delete the admin login', assertFails(deleteDoc(doc(as('uSec2'), 'users/uAdm'))));

console.log('Membership approval');
const approve = (uid, id, roles) => {
  const db = as(uid);
  const b = writeBatch(db);
  b.set(doc(db, `members/${id}`), { id, roles, authUid: `u_${id}` });
  b.set(doc(db, `users/u_${id}`), { memberId: id, roles });
  return b.commit();
};
await check('secretary approves a plain member', assertSucceeds(approve('uSec2', 'm_new1', ['MEMBER'])));
await check('secretary cannot create an accountant', assertFails(approve('uSec2', 'm_new2', ['MEMBER', 'ACCOUNTANT'])));
await check('president cannot create an accountant (admin only)', assertFails(approve('uPres2', 'm_new3', ['MEMBER', 'ACCOUNTANT'])));
await check('admin creates an accountant', assertSucceeds(approve('uAdm', 'm_new4', ['MEMBER', 'ACCOUNTANT'])));

console.log('Roles');
await check('president cannot change roles', assertFails(updateDoc(doc(as('uPres2'), 'users/uMem2'), { roles: ['MEMBER', 'ACCOUNTANT'] })));
await check('secretary cannot change a member role', assertFails(updateDoc(doc(as('uSec2'), 'members/m_Mem'), { roles: ['MEMBER', 'ACCOUNTANT'] })));
await check('admin changes roles', assertSucceeds(updateDoc(doc(as('uAdm'), 'users/uMem2'), { roles: ['MEMBER', 'ACCOUNTANT'] })));
await check('secretary changes settings', assertSucceeds(setDoc(doc(as('uSec2'), 'settings/system'), { lateFee: 5000 }, { merge: true })));
await check('accountant cannot change settings', assertFails(setDoc(doc(as('uAcc2'), 'settings/system'), { lateFee: 0 }, { merge: true })));
await check('secretary can confirm a payment', assertSucceeds(env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'payments/p1'), { memberId: 'm_Mem', status: 'PENDING_VERIFICATION', amount: 1 })).then(() => updateDoc(doc(as('uSec2'), 'payments/p1'), { status: 'VERIFIED' }))));
await check('secretary cannot link a login to the president', assertFails(setDoc(doc(as('uSec2'), 'users/u_evil'), { memberId: 'm_Pres', roles: ['MEMBER'] })));

console.log('Notices and push');
// Earlier sections moved the secretary to uSec2 and promoted uMem2; use fresh logins.
await env.withSecurityRulesDisabled(async (c) => {
  await setDoc(doc(c.firestore(), 'users/uPlain'), { memberId: 'm_Plain', memberNumber: 'MEM-Plain', roles: ['MEMBER'] });
  await setDoc(doc(c.firestore(), 'members/m_Plain'), { id: 'm_Plain', roles: ['MEMBER'], authUid: 'uPlain', memberNumber: 'MEM-Plain' });
});
const ntf = (memberId, uid, extra = {}) => ({ memberId, type: 'NOTICE', title: 't', body: 'b', read: false, createdAt: now, createdByUid: uid, ...extra });
await check('secretary sends a member a notice', assertSucceeds(setDoc(doc(as('uSec2'), 'notifications/n1'), ntf('m_Plain', 'uSec2'))));
await check('cannot write a notification in another login\'s name', assertFails(setDoc(doc(as('uSec2'), 'notifications/n2'), ntf('m_Plain', 'uPres'))));
await check('cannot pre-mark a notification as pushed', assertFails(setDoc(doc(as('uSec2'), 'notifications/n3'), ntf('m_Plain', 'uSec', { pushedAt: now }))));
await check('member cannot notify another member', assertFails(setDoc(doc(as('uPlain'), 'notifications/n4'), ntf('m_Sec', 'uPlain'))));
await check('old app without createdByUid still works', assertSucceeds(setDoc(doc(as('uSec2'), 'notifications/n5'), { memberId: 'm_Plain', type: 'X', title: 't', body: 'b', read: false, createdAt: now })));
await check('secretary records a notice', assertSucceeds(setDoc(doc(as('uSec2'), 'notices/x1'), { title: 't', body: 'b', sentById: 'm_Sec', sentAt: now })));
await check('accountant cannot record a notice', assertFails(setDoc(doc(as('uAcc'), 'notices/x2'), { title: 't', body: 'b', sentById: 'm_Acc', sentAt: now })));
await check('member cannot read notices', assertFails(getDocs(collection(as('uPlain'), 'notices'))));
const tok = (memberId, uid) => ({ memberId, uid, platform: 'android', updatedAt: now });
await check('member saves own push token', assertSucceeds(setDoc(doc(as('uPlain'), 'pushTokens/tok1'), tok('m_Plain', 'uPlain'))));
await check('cannot save a token for someone else', assertFails(setDoc(doc(as('uPlain'), 'pushTokens/tok2'), tok('m_Sec', 'uPlain'))));
await check('another login on the same phone takes the token over', assertSucceeds(setDoc(doc(as('uSec2'), 'pushTokens/tok1'), tok('m_Sec', 'uSec2'))));
await check('nobody reads push tokens', assertFails(getDoc(doc(as('uSec2'), 'pushTokens/tok1'))));
await check('previous owner cannot delete the taken-over token', assertFails(deleteDoc(doc(as('uPlain'), 'pushTokens/tok1'))));
await check('owner deletes own token on logout', assertSucceeds(deleteDoc(doc(as('uSec2'), 'pushTokens/tok1'))));
await check('deleting a missing token is fine', assertSucceeds(deleteDoc(doc(as('uPlain'), 'pushTokens/none'))));
await check('nobody writes push events', assertFails(setDoc(doc(as('uAdm'), 'pushEvents/e1'), { at: now })));

console.log('Investments');
// Same writes as FirebaseSamitiRepository: accountant asks, president OR
// secretary approves (one is enough), accountant records entries.
const inv = (memberId, extra = {}) => ({
  name: 'FDR', type: 'FIXED_DEPOSIT', provider: 'Bank', accountNumber: '1', principalAmount: 5000000,
  startDate: now, maturityDate: now, status: 'PENDING_APPROVAL', createdById: memberId, createdByName: 'x',
  createdAt: now, requiredApprovals: ['PRESIDENT', 'SECRETARY'], approvals: {}, ...extra,
});
const rejectAs = (memberId) => ({ status: 'REJECTED', rejectReason: 'no', rejectedById: memberId, rejectedByName: 'x', rejectedAt: now });
await check('accountant requests an investment', assertSucceeds(setDoc(doc(as('uAcc2'), 'investments/i1'), inv('m_Acc'))));
await check('president requests an investment', assertSucceeds(setDoc(doc(as('uAdm'), 'investments/i5'), inv('m_Adm'))));
await check('president cannot approve own request', assertFails(updateDoc(doc(as('uAdm'), 'investments/i5'), { ...sign('m_Adm', 'PRESIDENT'), status: 'ACTIVE' })));
await check('secretary approves the president\'s request', assertSucceeds(updateDoc(doc(as('uSec2'), 'investments/i5'), { ...sign('m_Sec', 'SECRETARY'), status: 'ACTIVE' })));
await check('secretary requests an investment', assertSucceeds(setDoc(doc(as('uSec2'), 'investments/i6'), inv('m_Sec'))));
await check('secretary cannot approve own request', assertFails(updateDoc(doc(as('uSec2'), 'investments/i6'), { ...sign('m_Sec', 'SECRETARY'), status: 'ACTIVE' })));
await check('president approves the secretary\'s request', assertSucceeds(updateDoc(doc(as('uAdm'), 'investments/i6'), { ...sign('m_Adm', 'PRESIDENT'), status: 'ACTIVE' })));
await check('request cannot be in another name', assertFails(setDoc(doc(as('uAdm'), 'investments/i2'), inv('m_Sec'))));
await check('member cannot request', assertFails(setDoc(doc(as('uPlain'), 'investments/i2'), inv('m_Plain'))));
await check('request cannot drop an approver', assertFails(setDoc(doc(as('uAcc2'), 'investments/i2'), inv('m_Acc', { requiredApprovals: ['ACCOUNTANT'] }))));
await check('member cannot read investments', assertFails(getDocs(collection(as('uPlain'), 'investments'))));
await check('accountant cannot approve', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i1'), { ...sign('m_Acc', 'ACCOUNTANT'), status: 'ACTIVE' })));
await check('president cannot sign as secretary', assertFails(updateDoc(doc(as('uAdm'), 'investments/i1'), { ...sign('m_Adm', 'SECRETARY'), status: 'ACTIVE' })));
await check('cannot change the principal while approving', assertFails(updateDoc(doc(as('uAdm'), 'investments/i1'), { ...sign('m_Adm', 'PRESIDENT'), status: 'ACTIVE', principalAmount: 1 })));
await check('no entries before approval', assertFails(setDoc(doc(as('uAcc2'), 'investmentAdjustments/early'), { investmentId: 'i1', type: 'PROFIT_BENEFIT', amount: 100, status: 'APPROVED', createdById: 'm_Acc' })));
await check('president alone approves (ACTIVE)', assertSucceeds(updateDoc(doc(as('uAdm'), 'investments/i1'), { ...sign('m_Adm', 'PRESIDENT'), status: 'ACTIVE' })));
await check('approved investment cannot be signed again', assertFails(updateDoc(doc(as('uSec2'), 'investments/i1'), sign('m_Sec', 'SECRETARY'))));
await check('staff moves stats on approval', assertSucceeds(setDoc(doc(as('uAdm'), 'stats/society'), { savingsBalance: increment(-5000000), totalInvestments: increment(5000000) }, { merge: true })));
await check('active principal cannot be edited', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i1'), { principalAmount: 1 })));
await check('cannot close without a final settlement', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i1'), { status: 'MATURED', closedByAdjustmentId: 'none', closedAt: now })));
await check('accountant requests another', assertSucceeds(setDoc(doc(as('uAcc2'), 'investments/i3'), inv('m_Acc'))));
await check('pending request cannot jump to MATURED', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i3'), { status: 'MATURED' })));
await check('accountant cannot reject', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i3'), rejectAs('m_Acc'))));
await check('secretary rejects', assertSucceeds(updateDoc(doc(as('uSec2'), 'investments/i3'), rejectAs('m_Sec'))));
await check('secretary approves the accountant\'s request alone', assertSucceeds(setDoc(doc(as('uAcc2'), 'investments/i4'), inv('m_Acc'))
  .then(() => updateDoc(doc(as('uSec2'), 'investments/i4'), { ...sign('m_Sec', 'SECRETARY'), status: 'ACTIVE' }))));

// Entries: accountant, president or secretary records; one approval from
// someone else (president or secretary) makes it count.
const adj = (createdById, extra = {}) => ({
  investmentId: 'i1', type: 'PROFIT_BENEFIT', amount: 40000, month: '2026-12', date: now, status: 'PENDING_APPROVAL',
  createdById, createdByName: 'x', createdAt: now, requiredApprovals: ['PRESIDENT', 'SECRETARY'], approvals: {}, ...extra,
});
const approveEntry = (memberId, role) => ({ ...sign(memberId, role), status: 'APPROVED' });
await check('accountant records an entry', assertSucceeds(setDoc(doc(as('uAcc2'), 'investmentAdjustments/j1'), adj('m_Acc'))));
await check('president records an entry', assertSucceeds(setDoc(doc(as('uAdm'), 'investmentAdjustments/j2'), adj('m_Adm'))));
await check('secretary records an entry', assertSucceeds(setDoc(doc(as('uSec2'), 'investmentAdjustments/j3'), adj('m_Sec'))));
await check('member cannot record an entry', assertFails(setDoc(doc(as('uPlain'), 'investmentAdjustments/jx'), adj('m_Plain'))));
await check('an entry cannot start approved', assertFails(setDoc(doc(as('uAcc2'), 'investmentAdjustments/jx'), adj('m_Acc', { status: 'APPROVED' }))));
await check('no entries on a rejected request', assertFails(setDoc(doc(as('uAcc2'), 'investmentAdjustments/jx'), adj('m_Acc', { investmentId: 'i3' }))));
await check('accountant cannot approve an entry', assertFails(updateDoc(doc(as('uAcc2'), 'investmentAdjustments/j1'), approveEntry('m_Acc', 'ACCOUNTANT'))));
await check('president approves the accountant\'s entry', assertSucceeds(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j1'), approveEntry('m_Adm', 'PRESIDENT'))));
await check('president cannot approve own entry', assertFails(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j2'), approveEntry('m_Adm', 'PRESIDENT'))));
await check('secretary approves the president\'s entry', assertSucceeds(updateDoc(doc(as('uSec2'), 'investmentAdjustments/j2'), approveEntry('m_Sec', 'SECRETARY'))));
await check('secretary cannot approve own entry', assertFails(updateDoc(doc(as('uSec2'), 'investmentAdjustments/j3'), approveEntry('m_Sec', 'SECRETARY'))));
await check('cannot change the amount while approving', assertFails(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j3'), { ...approveEntry('m_Adm', 'PRESIDENT'), amount: 1 })));
await check('president rejects the secretary\'s entry', assertSucceeds(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j3'), rejectAs('m_Adm'))));
await check('approved entry cannot be changed', assertFails(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j1'), { amount: 1 })));
await check('entries cannot be deleted', assertFails(deleteDoc(doc(as('uAdm'), 'investmentAdjustments/j1'))));
await check('settlement entry is recorded pending', assertSucceeds(setDoc(doc(as('uAcc2'), 'investmentAdjustments/j6'), adj('m_Acc', { type: 'MATURITY_SETTLEMENT', amount: 6000000 }))));
await check('approving a settlement without closing is refused', assertFails(updateDoc(doc(as('uAdm'), 'investmentAdjustments/j6'), approveEntry('m_Adm', 'PRESIDENT'))));
await check('cannot close on an unapproved settlement', assertFails(updateDoc(doc(as('uAcc2'), 'investments/i1'), { status: 'MATURED', closedByAdjustmentId: 'j6', closedAt: now })));
const closeBy = (uid, memberId, role, adjId) => {
  const db = as(uid);
  const b = writeBatch(db);
  b.update(doc(db, `investmentAdjustments/${adjId}`), approveEntry(memberId, role));
  b.update(doc(db, 'investments/i1'), { status: 'MATURED', closedByAdjustmentId: adjId, closedAt: now });
  return b.commit();
};
await check('approving the settlement closes the investment in one write', assertSucceeds(closeBy('uAdm', 'm_Adm', 'PRESIDENT', 'j6')));
await check('closed investment takes no more entries', assertFails(setDoc(doc(as('uAcc2'), 'investmentAdjustments/j7'), adj('m_Acc'))));
await check('closed investment cannot reopen', assertFails(updateDoc(doc(as('uAdm'), 'investments/i1'), { status: 'ACTIVE' })));

console.log('Expenses');
const exp = (createdById, extra = {}) => ({
  head: 'ENTERTAINMENT', amount: 150000, month: '2026-12', date: now, status: 'PENDING_APPROVAL',
  createdById, createdByName: 'x', createdAt: now, requiredApprovals: ['PRESIDENT', 'SECRETARY'], approvals: {}, ...extra,
});
await check('accountant records an expense', assertSucceeds(setDoc(doc(as('uAcc2'), 'expenses/e1'), exp('m_Acc'))));
await check('president records an expense', assertSucceeds(setDoc(doc(as('uAdm'), 'expenses/e2'), exp('m_Adm', { head: 'DONATION' }))));
await check('secretary records an expense', assertSucceeds(setDoc(doc(as('uSec2'), 'expenses/e3'), exp('m_Sec', { head: 'NEW_BOOK' }))));
await check('member cannot record an expense', assertFails(setDoc(doc(as('uPlain'), 'expenses/ex'), exp('m_Plain'))));
await check('member cannot read expenses', assertFails(getDoc(doc(as('uPlain'), 'expenses/e1'))));
await check('expense cannot start approved', assertFails(setDoc(doc(as('uAcc2'), 'expenses/ex'), exp('m_Acc', { status: 'APPROVED' }))));
await check('expense cannot be in another name', assertFails(setDoc(doc(as('uAcc2'), 'expenses/ex'), exp('m_Adm'))));
await check('expense cannot drop an approver', assertFails(setDoc(doc(as('uAcc2'), 'expenses/ex'), exp('m_Acc', { requiredApprovals: ['ACCOUNTANT'] }))));
await check('expense amount must be positive', assertFails(setDoc(doc(as('uAcc2'), 'expenses/ex'), exp('m_Acc', { amount: 0 }))));
await check('accountant cannot approve an expense', assertFails(updateDoc(doc(as('uAcc2'), 'expenses/e1'), approveEntry('m_Acc', 'ACCOUNTANT'))));
await check('cannot change the amount while approving an expense', assertFails(updateDoc(doc(as('uAdm'), 'expenses/e1'), { ...approveEntry('m_Adm', 'PRESIDENT'), amount: 1 })));
await check('president approves the accountant\'s expense', assertSucceeds(updateDoc(doc(as('uAdm'), 'expenses/e1'), approveEntry('m_Adm', 'PRESIDENT'))));
await check('president cannot approve own expense', assertFails(updateDoc(doc(as('uAdm'), 'expenses/e2'), approveEntry('m_Adm', 'PRESIDENT'))));
await check('secretary approves the president\'s expense', assertSucceeds(updateDoc(doc(as('uSec2'), 'expenses/e2'), approveEntry('m_Sec', 'SECRETARY'))));
await check('secretary cannot approve own expense', assertFails(updateDoc(doc(as('uSec2'), 'expenses/e3'), approveEntry('m_Sec', 'SECRETARY'))));
await check('accountant cannot reject an expense', assertFails(updateDoc(doc(as('uAcc2'), 'expenses/e3'), rejectAs('m_Acc'))));
await check('president rejects the secretary\'s expense', assertSucceeds(updateDoc(doc(as('uAdm'), 'expenses/e3'), rejectAs('m_Adm'))));
await check('approved expense cannot be changed', assertFails(updateDoc(doc(as('uAdm'), 'expenses/e1'), { amount: 1 })));
await check('approved expense cannot be re-signed', assertFails(updateDoc(doc(as('uSec2'), 'expenses/e1'), approveEntry('m_Sec', 'SECRETARY'))));
await check('expenses cannot be deleted', assertFails(deleteDoc(doc(as('uAdm'), 'expenses/e1'))));
await check('staff reads expenses', assertSucceeds(getDoc(doc(as('uAcc2'), 'expenses/e1'))));

console.log(`\n${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
