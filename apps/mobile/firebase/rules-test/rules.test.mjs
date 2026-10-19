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
await check('president signs', assertSucceeds(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), sign('m_Pres', 'PRESIDENT'))));
await check('cannot mark APPROVED with one signature', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { status: 'APPROVED' })));
await check('cannot change the amount while pending', assertFails(updateDoc(doc(as('uPres'), 'societyTransactions/t1'), { amount: 5 })));
await check('secretary signs and completes', assertSucceeds(updateDoc(doc(as('uSec'), 'societyTransactions/t1'), { ...sign('m_Sec', 'SECRETARY'), status: 'APPROVED', approvedAt: now })));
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

console.log(`\n${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
