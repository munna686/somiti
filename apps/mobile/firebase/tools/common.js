// Shared helpers for the admin scripts. Every script is a dry run unless it is
// given --apply.
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { initializeApp, cert } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

const args = process.argv.slice(2);
const APPLY = args.includes('--apply');
const positional = args.filter((a) => !a.startsWith('--'));

/** The service-account key: --key <file>, $GOOGLE_APPLICATION_CREDENTIALS, or ~/.somiti-secrets/*adminsdk*.json */
function findKey() {
  const i = args.indexOf('--key');
  if (i >= 0 && args[i + 1]) return args[i + 1];
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) return process.env.GOOGLE_APPLICATION_CREDENTIALS;
  const dir = path.join(os.homedir(), '.somiti-secrets');
  const found = fs.existsSync(dir) && fs.readdirSync(dir).find((f) => f.includes('adminsdk') && f.endsWith('.json'));
  if (found) return path.join(dir, found);
  console.error('Service-account key not found. Put it in ~/.somiti-secrets/ or pass --key <file>.');
  process.exit(1);
}

const keyFile = findKey();
const serviceAccount = JSON.parse(fs.readFileSync(keyFile, 'utf8'));
initializeApp({ credential: cert(serviceAccount), projectId: serviceAccount.project_id });
const db = getFirestore();
const auth = getAuth();

/** Must match FirebaseSamitiRepository.authEmailFor in the app. */
const authEmailFor = (memberNumber) => `${String(memberNumber).trim().toLowerCase()}@members.somiti.app`;

/** Same rule as lib/core/phone.dart: returns +8801XXXXXXXXX or null. */
function normalizeBdPhone(input) {
  const digits = String(input || '').replace(/[\s\-()]/g, '');
  const m = /^(?:\+?88)?(01[3-9]\d{8})$/.exec(digits);
  return m ? `+88${m[1]}` : null;
}

/** 8 characters without look-alikes (0/O, 1/I/L). */
function temporaryPassword() {
  const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  return Array.from(crypto.randomBytes(8), (b) => chars[b % chars.length]).join('');
}

const thisMonth = () => {
  const d = new Date(Date.now() + 6 * 3600 * 1000); // Asia/Dhaka
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
};

function outDir(name) {
  const dir = path.join(__dirname, name);
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

const stamp = () => new Date().toISOString().replace(/[:.]/g, '-');

function banner(title) {
  console.log(`\n=== ${title} — project ${serviceAccount.project_id} — ${APPLY ? 'APPLY (writes!)' : 'DRY RUN (no writes)'} ===\n`);
}

module.exports = {
  APPLY, positional, db, auth, FieldValue, authEmailFor, normalizeBdPhone, temporaryPassword,
  thisMonth, outDir, stamp, banner, projectId: serviceAccount.project_id,
};
