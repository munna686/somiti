// E-mails every member with an e-mail login their login details and a
// personal "set your password" link. Passwords are never sent (nobody can
// read them — Firebase stores only a hash).
//
//   node send-credentials.js                          # dry run: preview + recipient codes
//   node send-credentials.js MEM-000101 --apply       # send to one member (test)
//   node send-credentials.js --apply                  # send to everyone
//
// Sender: a Gmail account with an App Password, in
// ~/.somiti-secrets/gmail.txt — line 1 the address, line 2 the 16-character
// app password (Google Account → Security → 2-Step Verification → App passwords).
const fs = require('fs');
const os = require('os');
const path = require('path');
const { APPLY, positional, db, auth, outDir, banner } = require('./common');

const WEB_URL = 'https://batch18-somiti.vercel.app';
const APK_URL = `${WEB_URL}/download/somiti.apk`;
const ORG = 'ব্যাচ ১৮ ক্ষুদ্র সঞ্চয়';

const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function render({ name, code, email, link }) {
  const subject = `${ORG} — আপনার অ্যাপ লগইনের তথ্য`;
  const html = `<!doctype html><html><body style="font-family:'Noto Sans Bengali',Arial,sans-serif;background:#f1f5f9;padding:24px;color:#0f172a">
<div style="max-width:560px;margin:auto;background:#fff;border-radius:16px;padding:28px;border:1px solid #e2e8f0">
<h2 style="color:#0f766e;margin-top:0">${ORG}</h2>
<p>প্রিয় ${esc(name)},</p>
<p>সমিতির অ্যাপে আপনার লগইনের তথ্য নিচে দেওয়া হলো।</p>
<table style="border-collapse:collapse;margin:12px 0">
<tr><td style="padding:6px 16px 6px 0;color:#475569">সদস্য কোড</td><td style="padding:6px 0"><b>${esc(code)}</b></td></tr>
<tr><td style="padding:6px 16px 6px 0;color:#475569">লগইন ইমেইল</td><td style="padding:6px 0"><b>${esc(email)}</b></td></tr>
<tr><td style="padding:6px 16px 6px 0;color:#475569">পাসওয়ার্ড</td><td style="padding:6px 0">আপনার বর্তমান পাসওয়ার্ড</td></tr>
</table>
<p>লগইন করতে <b>সদস্য কোড</b> অথবা <b>ইমেইল</b> — যেকোনোটি আর আপনার পাসওয়ার্ড দিন।</p>
<p><b>পাসওয়ার্ড জানা নেই বা ভুলে গেছেন?</b> নিচের বাটনে চাপ দিয়ে নিজের নতুন পাসওয়ার্ড সেট করুন:</p>
<p style="text-align:center;margin:20px 0"><a href="${esc(link)}" style="background:#0f766e;color:#fff;padding:12px 22px;border-radius:10px;text-decoration:none;font-weight:bold">পাসওয়ার্ড সেট করুন</a></p>
<p style="color:#64748b;font-size:13px">এই লিংকটি কিছু সময় পর মেয়াদোত্তীর্ণ হয়। তখন অ্যাপের লগইন পাতায় “পাসওয়ার্ড ভুলে গেছেন?” চাপলে নতুন লিংক পাবেন।</p>
<hr style="border:none;border-top:1px solid #e2e8f0;margin:20px 0">
<p><b>অ্যাপ কোথায় পাবেন</b></p>
<ul>
<li>যেকোনো ফোন বা কম্পিউটারের ব্রাউজারে: <a href="${WEB_URL}">${WEB_URL}</a><br><span style="color:#64748b;font-size:13px">iPhone: Safari-তে খুলে Share → “Add to Home Screen” চাপলে অ্যাপের মতো ব্যবহার করতে পারবেন।</span></li>
<li>Android অ্যাপ: <a href="${APK_URL}">ডাউনলোড করুন</a></li>
</ul>
<p style="color:#64748b;font-size:13px">এই মেইল আপনার পাসওয়ার্ড জানতে চায় না, আর সমিতির কেউ কখনো আপনার পাসওয়ার্ড চাইবে না।</p>
</div></body></html>`;
  const text = `${ORG}\n\nপ্রিয় ${name},\n\nসদস্য কোড: ${code}\nলগইন ইমেইল: ${email}\nপাসওয়ার্ড: আপনার বর্তমান পাসওয়ার্ড\n\nসদস্য কোড বা ইমেইল দিয়ে লগইন করুন।\nপাসওয়ার্ড সেট করুন: ${link}\n\nWeb: ${WEB_URL}\nAndroid: ${APK_URL}\n`;
  return { subject, html, text };
}

async function main() {
  banner('E-mail login details to members');
  const only = new Set(positional.map((c) => c.toUpperCase()));
  const snap = await db.collection('members').where('emailLogin', '==', true).get();
  const recipients = [];
  for (const d of snap.docs) {
    const m = d.data();
    if (only.size && !only.has(String(m.memberNumber).toUpperCase())) continue;
    if ((m.status || 'ACTIVE') !== 'ACTIVE' || !m.authUid) continue;
    const u = await auth.getUser(m.authUid).catch(() => null);
    if (!u || !u.email) continue;
    recipients.push({ name: m.name, code: m.memberNumber, email: u.email });
  }
  const all = await db.collection('members').get();
  const noMail = all.docs.map((d) => d.data()).filter((m) => m.emailLogin !== true && (m.status || 'ACTIVE') === 'ACTIVE')
    .map((m) => `${m.memberNumber} ${m.name}`);

  console.log(`Recipients (${recipients.length}): ${recipients.map((r) => r.code).join(', ')}`);
  if (!only.size) console.log(`No e-mail login — tell these in person (${noMail.length}): ${noMail.join(', ')}`);

  const preview = path.join(outDir('out'), 'mail-preview.html');
  const sample = recipients[0] || { name: 'সদস্যের নাম', code: 'MEM-000000', email: 'member@gmail.com' };
  fs.writeFileSync(preview, render({ ...sample, link: `${WEB_URL}/#preview-link` }).html);
  console.log(`Preview: ${preview}`);
  if (!APPLY) return console.log('\nDry run only. Add --apply to send.');

  const credFile = path.join(os.homedir(), '.somiti-secrets', 'gmail.txt');
  if (!fs.existsSync(credFile)) {
    console.error(`Missing ${credFile} (line 1: Gmail address, line 2: app password).`);
    process.exit(1);
  }
  const [user, pass] = fs.readFileSync(credFile, 'utf8').split(/\r?\n/).map((s) => s.trim().replace(/\s+/g, ''));
  const nodemailer = require('nodemailer');
  const transport = nodemailer.createTransport({ service: 'gmail', auth: { user, pass } });
  await transport.verify();

  let sent = 0;
  for (const r of recipients) {
    try {
      const link = await auth.generatePasswordResetLink(r.email);
      const { subject, html, text } = render({ ...r, link });
      await transport.sendMail({ from: `"${ORG}" <${user}>`, to: r.email, subject, html, text });
      sent++;
      console.log(`sent ${r.code}`);
      await new Promise((ok) => setTimeout(ok, 1500)); // stay well under Gmail limits
    } catch (e) {
      console.log(`${r.code}: failed — ${e.message}`);
    }
  }
  console.log(`\nSent ${sent} of ${recipients.length}.`);
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
