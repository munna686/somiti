// Push sender for the Sanchay Samiti app (free Vercel serverless function).
//
// Firebase Cloud Messaging is free, but sending needs the service-account key,
// which must never be in the app. This function holds it (env var
// FIREBASE_SERVICE_ACCOUNT) and only ever sends what Firestore already says:
// the request names documents, never the text of a message.
//
// POST /api/send   (JSON body, optional `Authorization: Bearer <Firebase ID token>`)
//
//   { "notificationIds": ["..."] }
//       Push notification documents the caller just created (signed in;
//       `createdByUid` must be the caller). Each is pushed once.
//   { "event": "APPLICATION_SUBMITTED", "id": "<applicationId>" }   (no login)
//   { "event": "PAYMENT_SUBMITTED",     "id": "<paymentId>" }       (the payer)
//   { "event": "WAIVER_REQUESTED",      "id": "<cycleId>" }         (the member)
//       Tell the committee. Members cannot write staff notifications under the
//       security rules, so this function writes them, once per event.
//
// Device tokens live in `pushTokens/{token}` = { memberId, uid, platform, updatedAt }.

const { initializeApp, cert, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

if (!getApps().length) {
  initializeApp({ credential: cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT || '{}')) });
}
const db = getFirestore();

const LEADERS = ['PRESIDENT', 'SECRETARY', 'ADMIN'];
const STAFF = [...LEADERS, 'ACCOUNTANT'];
/** Requests about anything older than this are ignored (no replays). */
const FRESH_MS = 30 * 60 * 1000;
const MAX_IDS = 100;

const fresh = (iso) => {
  const t = Date.parse(iso || '');
  return Number.isFinite(t) && Date.now() - t < FRESH_MS && t - Date.now() < 5 * 60 * 1000;
};
const taka = (paisa) => `৳${Math.round((Number(paisa) || 0) / 100).toLocaleString('en-IN')}`;
const chunks = (list, n) => Array.from({ length: Math.ceil(list.length / n) }, (_, i) => list.slice(i * n, i * n + n));

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

/** The signed-in member behind the request, or null without a token. */
async function callerOf(req) {
  const m = /^Bearer (.+)$/.exec(req.headers.authorization || '');
  if (!m) return null;
  let token;
  try {
    token = await getAuth().verifyIdToken(m[1]);
  } catch {
    throw new HttpError(401, 'invalid token');
  }
  const user = (await db.doc(`users/${token.uid}`).get()).data();
  if (!user || !user.memberId) throw new HttpError(403, 'login is not linked to a member');
  return { uid: token.uid, memberId: user.memberId, roles: user.roles || [] };
}

/** Member ids of everyone holding one of [roles]. */
async function memberIdsWithRoles(roles, except) {
  const snap = await db.collection('users').where('roles', 'array-contains-any', roles).get();
  const ids = new Set(snap.docs.map((d) => d.data().memberId).filter(Boolean));
  if (except) ids.delete(except);
  return [...ids];
}

/** Records an event once; false when it was already handled. */
async function once(key) {
  try {
    await db.collection('pushEvents').doc(key).create({ at: new Date().toISOString() });
    return true;
  } catch (e) {
    if (e.code === 6 /* ALREADY_EXISTS */) return false;
    throw e;
  }
}

/** Writes one inbox notification per member and returns them ready to push. */
async function writeNotifications(memberIds, type, title, body, route) {
  const now = new Date().toISOString();
  const batch = db.batch();
  const items = memberIds.map((memberId) => {
    const ref = db.collection('notifications').doc();
    batch.set(ref, { memberId, type, title, body, route, read: false, createdAt: now, pushedAt: now, createdBy: 'push' });
    return { id: ref.id, memberId, type, title, body, route };
  });
  if (items.length) await batch.commit();
  return items;
}

/** Sends each item to every device of its member; drops dead tokens. */
async function push(items) {
  if (!items.length) return { sent: 0, failed: 0 };
  const memberIds = [...new Set(items.map((i) => i.memberId))];
  const tokensOf = new Map();
  for (const group of chunks(memberIds, 30)) {
    const snap = await db.collection('pushTokens').where('memberId', 'in', group).get();
    for (const d of snap.docs) {
      const list = tokensOf.get(d.data().memberId) || [];
      list.push(d.id);
      tokensOf.set(d.data().memberId, list);
    }
  }
  const messages = [];
  for (const it of items) {
    for (const token of tokensOf.get(it.memberId) || []) {
      messages.push({
        token,
        notification: { title: it.title, body: it.body },
        data: { type: String(it.type || ''), route: String(it.route || ''), notificationId: String(it.id || '') },
        android: {
          priority: 'high',
          notification: { channelId: 'somiti_default', icon: 'ic_notification', color: '#1E3A8A', sound: 'default' },
        },
        apns: { payload: { aps: { sound: 'default' } } },
      });
    }
  }
  let sent = 0;
  let failed = 0;
  const dead = [];
  for (const group of chunks(messages, 500)) {
    const res = await getMessaging().sendEach(group);
    res.responses.forEach((r, i) => {
      if (r.success) return sent++;
      failed++;
      const code = r.error && r.error.code;
      if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token' ||
          code === 'messaging/invalid-argument') {
        dead.push(group[i].token);
      }
    });
  }
  await Promise.all(dead.map((t) => db.collection('pushTokens').doc(t).delete().catch(() => {})));
  return { sent, failed, devices: messages.length };
}

// --- requests -----------------------------------------------------------------

async function pushNotificationDocs(ids, caller) {
  if (!caller) throw new HttpError(401, 'login required');
  if (!Array.isArray(ids) || ids.length > MAX_IDS) throw new HttpError(400, 'notificationIds must be a list (max 100)');
  const items = [];
  for (const id of [...new Set(ids.map(String))]) {
    const ref = db.collection('notifications').doc(id);
    const snap = await ref.get();
    const n = snap.data();
    if (!n || n.pushedAt || n.createdByUid !== caller.uid || !fresh(n.createdAt)) continue;
    try {
      // Only the first request for a document pushes it.
      await ref.update({ pushedAt: new Date().toISOString() }, { lastUpdateTime: snap.updateTime });
    } catch {
      continue;
    }
    items.push({ id, memberId: n.memberId, type: n.type, title: n.title, body: n.body, route: n.route });
  }
  return push(items);
}

const events = {
  async APPLICATION_SUBMITTED(id) {
    const a = (await db.doc(`applications/${id}`).get()).data();
    if (!a || a.status !== 'PENDING' || !fresh(a.submittedAt)) throw new HttpError(404, 'no new application');
    if (!(await once(`APPLICATION_SUBMITTED_${id}`))) return { duplicate: true };
    const to = await memberIdsWithRoles(LEADERS);
    return push(await writeNotifications(to, 'APPLICATION_SUBMITTED', 'নতুন সদস্য আবেদন',
      `${a.name} (${a.accounts}টি হিসাব) সদস্য হওয়ার আবেদন করেছেন। আবেদন নম্বর ${a.reference}।`,
      '/admin/more/applications'));
  },

  async PAYMENT_SUBMITTED(id, caller) {
    if (!caller) throw new HttpError(401, 'login required');
    const p = (await db.doc(`payments/${id}`).get()).data();
    if (!p || p.memberId !== caller.memberId || p.status !== 'PENDING_VERIFICATION' || !fresh(p.submittedAt)) {
      throw new HttpError(404, 'no new payment');
    }
    if (!(await once(`PAYMENT_SUBMITTED_${id}`))) return { duplicate: true };
    const to = await memberIdsWithRoles(STAFF, caller.memberId);
    return push(await writeNotifications(to, 'PAYMENT_TO_VERIFY', 'নতুন পেমেন্ট যাচাই করুন',
      `${p.memberName} (${p.memberNumber}) ${taka(p.amount)} জমা দিয়েছেন — ${p.reference}।`,
      `/admin/payments/${id}`));
  },

  async WAIVER_REQUESTED(id, caller) {
    if (!caller) throw new HttpError(401, 'login required');
    const c = (await db.doc(`cycles/${id}`).get()).data();
    if (!c || c.memberId !== caller.memberId || c.waiverStatus !== 'PENDING' || !fresh(c.waiverRequestedAt)) {
      throw new HttpError(404, 'no new waiver request');
    }
    if (!(await once(`WAIVER_REQUESTED_${id}_${c.waiverRequestedAt}`))) return { duplicate: true };
    const m = (await db.doc(`members/${caller.memberId}`).get()).data() || {};
    const to = await memberIdsWithRoles(LEADERS, caller.memberId);
    return push(await writeNotifications(to, 'WAIVER_REQUESTED', 'বিলম্ব ফি মওকুফের আবেদন',
      `${m.name || ''} (${m.memberNumber || ''}) ${c.month} মাসের বিলম্ব ফি মওকুফ চেয়েছেন: ${c.waiverRequestReason || ''}`,
      '/admin/dues'));
  },
};

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only' });
  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : req.body || {};
    const caller = await callerOf(req);
    let result;
    if (body.notificationIds) {
      result = await pushNotificationDocs(body.notificationIds, caller);
    } else if (events[body.event] && typeof body.id === 'string' && body.id) {
      result = await events[body.event](body.id, caller);
    } else {
      throw new HttpError(400, 'unknown request');
    }
    return res.status(200).json(result);
  } catch (e) {
    const status = e.status || 500;
    if (status === 500) console.error(e);
    return res.status(status).json({ error: status === 500 ? 'internal error' : e.message });
  }
};
