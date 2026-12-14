# Firebase setup

With the default build (`USE_FIREBASE=true`), the app reads every business setting from the Firestore document **`settings/system`**. Nothing financial is hardcoded in the app, and nothing falls back to demo data. If the document or a required field is missing, the app shows *"settings not configured (settings/system.&lt;field&gt;)"*.

## 1. Create `settings/system`

Firebase console → Firestore → collection `settings` → document `system`. Use [settings.system.example.json](settings.system.example.json) as the template: every wallet method starts disabled and every charge starts at zero, so only the values you enter will be live.

All money values are **integer paisa** (৳1,000 = `100000`).

| Field | Required | Meaning |
| --- | --- | --- |
| `org.name` | yes | Society name (`nameBn`, `phone`, `address`, `registrationNumber` are optional) |
| `contributionRules[]` | yes, at least one | `{effectiveFrom: "YYYY-MM", amount}`. Each month uses the newest rule that started on or before it, so old months keep their old amount |
| `dueDay` | yes | Day of the month contributions are due (1–28) |
| `lateFee` | yes | Late fee per month, in paisa |
| `graceDays` | yes | Days after `dueDay` before the late fee applies |
| `allowPartialPayment` | yes | `true` lets members pay less than the full total |
| `paymentMethods[]` | yes | Wallet or bank number, number type, on/off, proof required, and `charge` |
| `paymentMethods[].charge` | no (missing = free) | `{bps, fixed, perAccount, min, max}`. `bps` 200 = 2%. The charge is `fixed + perAccount × accounts + due × bps / 10000`, clamped to `min`/`max` |
| `visibility` | no (missing = all hidden) | Which society totals members see: `totalSavings`, `totalDps`, `totalMemberDeposits`, `totalMembers` |
| `reminders` | no (missing = on, from the 1st, 10:00, late every 3 days) | `{enabled, startDay, hour, lateEveryDays}`: contribution reminders each phone schedules itself, daily from `startDay` until the deadline, then after the late fee. Edited in **Admin → Notices** |
| `pushEndpoint` | no (missing = no push, inbox only) | URL of the push sender, e.g. `https://somiti-push.vercel.app/api/send`. See [apps/push](../../push/README.md) |

After the document exists, the **president** can change everything from **Admin → Settings**:
- **Payment methods:** number, personal or merchant, on/off, proof required, and the charge.
- **Contribution rules:** a new amount from a future month, the due day, the late fee, the grace days, and partial payments.
- **Member visibility.**

Every change is written to `auditLogs`. The organisation info (`org`) is edited in the console.

DPS accounts live in the `dpsAccounts` collection. Members see them only when `visibility.totalDps` is on.

## 2. Collections the app uses

`settings`, `members`, `accounts`, `applications`, `payments`, `transactionIds` (one document per provider + transaction ID, which blocks duplicates), `ledger`, `notifications`, `auditLogs`, `dpsAccounts`, `notices` (sent from Admin → Notices; each member gets a copy in `notifications`), `pushTokens` (one per phone, read only by the push sender), `pushEvents` (written only by the push sender, so each event is pushed once).

## 3. Security (free Spark plan)

- **Login** uses Firebase Authentication (Email/Password provider). Each member's login is `<member-code>@members.somiti.app`; members type their member code or phone. Passwords are no longer stored in Firestore.
- **`users/{uid}`** links a login to a member and holds the roles. [firestore.rules](firestore.rules) reads roles from there:
  - members see only their own data;
  - only the accountant and president verify payments;
  - only the president changes settings or roles;
  - ledger entries and audit logs cannot be edited or deleted.
- **Limits without Cloud Functions:** staff actions such as verifying a payment run on the staff member's phone, under the rules above. A dishonest *staff* member could still post wrong numbers, but members can't, and every action is logged in `auditLogs`.

## 4. Admin scripts (`tools/`)

Run from this folder after `npm install`. Every script is a dry run unless you add `--apply`. They find the service-account key in `~/.somiti-secrets/`.

| Script | Purpose |
| --- | --- |
| `node setup-settings.js` | Checks `settings/system`; `--apply` creates it from the template and switches off demo numbers |
| `node migrate.js` | Moves existing members onto Firebase Auth (backup first, temporary passwords to `out/`) |
| `node deploy-rules.js` | Publishes `firestore.rules` (after the migration, once members have the new app) |
| `node reset-password.js MEM-001023` | Gives a member a new temporary password (there is no free SMS OTP) |
| `node register-android-app.js <package>` | Registers an Android package and writes `google-services.json` |
| `node enable-email-login.js` | Moves members with their own e-mail to e-mail login (member code keeps working) |
| `node send-credentials.js [MEM-…]` | E-mails members their login details and a set-password link (needs `~/.somiti-secrets/gmail.txt`) |
| `node require-email-verification.js` | Marks all e-mails unverified; e-mail users must verify at next login |
| `node delete-inactive-members.js [MEM-…]` | Deletes inactive members with no payments (backup first) |

Monthly dues live in `cycles/{memberId}_{YYYY-MM}`. With no server on the free plan, a staff device writes new months and late fees whenever someone opens the admin dashboard or dues report, or verifies a payment. Until then, members see the same figures computed on their phone. `settings/system.duesStartMonth` stops arrears from being created for months before the app started.

The service-account key grants full admin access. Keep it in `~/.somiti-secrets/`, never commit it or put it in the app, and rotate it in the Google Cloud console if it was ever shared.
