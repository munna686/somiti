# ব্যাচ ১৮ ক্ষুদ্র সঞ্চয় — Samiti App (Flutter)

One app for members **and** the society's officers, for the system described in `../../requirment.md`.
It runs on Android/iOS and in a browser; staff use the **Admin panel** inside the same app, which switches
to a side-rail layout on wide screens so it works as the web panel.
Bangla is the default language; English can be switched on from the login screen or **More**.

## Run it

Requires Flutter ≥ 3.27 (installed here at `C:\src\flutter`, on the user PATH).

```bash
flutter pub get
flutter run -d chrome             # web — use this as the admin panel
flutter run -d emulator-5554      # Android emulator (or pick it in Android Studio)
flutter test                      # unit + widget tests
```

By default the app runs against an **in-memory mock backend** with seed data. All demo logins use password
`123456` (the reset OTP is also `123456`):

| Role | Phone | What they can do |
| --- | --- | --- |
| Member (Rahim) | `01711000001` | Pay, see ledger, profile, nominee |
| Accountant (Karim) | `01711000002` | Verify / reject payments, ask for clarification |
| Secretary (Salma) | `01711000003` | Waive late fees, activate/deactivate members, approve applications |
| President (Jalil) | `01711000004` | Everything, plus settings |

Officers are members too: they log in normally and tap **Open admin panel** on Home (or go to `/admin` in the browser).

Because the mock lives inside the app, every login on one device shares the same data — submit a payment as the
member, log out, log in as the accountant and verify it. **More → Dev: today's date** moves the mock's clock so you can
try the deadline (e.g. set 12 October to see the ৳50 late fee, or 1 November to see the next month's due appear).

To use the real API:

```bash
flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

## Business rules

- **Monthly due** = active accounts × the contribution in force for that month (versioned by effective month).
- **Due by the 10th** (configurable). A month still unpaid after the due day + grace days gets a **৳50 late fee**
  (configurable). A payment *submitted* by the deadline is not penalised even if it is verified later; a rejected
  submission doesn't count.
- **Arrears carry forward.** Home and Pay show the oldest unpaid month first and the total owed.
- **Waivers**: the Secretary (or President) can waive a month's late fee with a reason; the member is notified and it
  is audit-logged. A fee that has already been collected can't be waived.
- **Payment methods** are switched on/off from settings. For bKash/Nagad/Rocket the number is **Personal**
  (members do "Cash In" at an agent or "Send Money") or **Merchant** (members do "Payment"); the payment
  instructions members see follow that choice automatically.
- **Inactive members** can't log in and get no new dues; reactivating starts dues again from the current month.
- **Membership applications** (from the login screen) include photo, NID, address, number of accounts and nominee.
  Approving one creates the member, their accounts and the current month's due.

### Who can do what

Defined once in `lib/core/permissions.dart` (the backend must enforce the same matrix):

| Permission | Accountant | Secretary | President |
| --- | --- | --- | --- |
| Open admin panel, view members/dues/payments | ✓ | ✓ | ✓ |
| Verify / reject payments | ✓ | | ✓ |
| Waive late fees | | ✓ | ✓ |
| Activate / deactivate members, approve applications | | ✓ | ✓ |
| Payment methods, contribution amount, due day, late fee | | | ✓ |
| Audit log | ✓ | ✓ | ✓ |

## Screens

| Area | Screens |
| --- | --- |
| Public | Login, forgot/reset password (OTP), membership application |
| Member | Home (due, deadline, arrears), Accounts, Monthly payment, Submit transaction, Payments, Ledger + PDF/CSV, DPS, Society, Notifications, Contribution history, Profile (photo, contact), Nominee |
| Admin | Dashboard, Verify queue + review (screenshot zoom, duplicate warning), Dues by month + late-fee waiver, Members + detail, Applications, Settings (payment methods, contribution rules), Audit log |

## Design rules followed

- **No financial calculation on the device.** Dues, charges, late fees, totals and running balances come from the
  server. The only thing the client parses is what people type.
- **Money is integer paisa** everywhere (`core/money.dart`), displayed as `৳ 1,25,000.00`.
- **Nothing hard-coded**: amounts, due day, late fee, wallet numbers and instructions come from settings.
- **Submitting a transaction ID only creates a `PENDING_VERIFICATION` submission.** Balances change only when an
  accountant verifies it.
- **Idempotency:** each submit form sends an `Idempotency-Key`; it is reused on network retries and replaced only
  after a definite server rejection.
- **Past months are never recalculated**: each month keeps the amount, due day and grace days it was generated with.
- Tokens are kept in the platform keystore (`flutter_secure_storage`) with automatic refresh on 401.
- Dates are shown in Asia/Dhaka.

## Code layout

```
lib/
  core/        config, money, dates, phone, errors, permissions, l10n (bn/en), theme
  data/        models (+ admin_models), SamitiRepository interface, ApiSamitiRepository (REST), MockSamitiRepository
  state/       Riverpod providers (auth, locale, member and admin data, dev date)
  services/    PDF/CSV statement export
  ui/screens/  member screens
  ui/admin/    admin panel screens
  ui/widgets/  shared widgets (adaptive shell, paged list, images)
  router.dart  go_router: public, member (/home…) and admin (/admin…) areas
```

## API contract the backend must provide

Envelope: `{ success, data, message }` / `{ success: false, error: { code, message, details } }`.
Amounts are integer paisa, dates ISO-8601 UTC, lists are `{ items, nextCursor }`.

| Method | Path | Notes |
| --- | --- | --- |
| POST | `/auth/login`, `/auth/refresh`, `/auth/logout` | `{accessToken, refreshToken}`; inactive → `AUTH_ACCOUNT_DISABLED` |
| POST | `/auth/password/otp`, `/auth/password/reset` | |
| POST | `/applications` | public, multipart (photo) |
| GET / PATCH | `/me` | profile, roles, nominee, `summary` (incl. `arrearMonths`, `totalOutstanding`) |
| POST / PUT | `/me/photo`, `/me/nominee` | |
| GET | `/settings/public` | org, payment methods (`walletType`, instructions bn/en), `dueDay`, `lateFee`, `graceDays` |
| GET | `/members/:id/accounts` | ownership enforced server-side |
| GET | `/contributions/current`, `/contributions/history` | oldest unpaid month first; `lines`, `quotes`, `lateFee`, `waivedLateFee` |
| POST | `/payments/submit` | multipart, `Idempotency-Key` header |
| GET | `/payments/my`, `/payments/:id` | |
| GET | `/ledger/my` | `accountId`, `type`, `paymentMethod`, `month`, `from`, `to`, `cursor` |
| GET | `/dps`, `/society/overview` | only member-visible aggregates |
| GET / POST | `/notifications`, `/notifications/:id/read` | |
| GET | `/admin/dashboard` | staff |
| GET | `/payments?status=` , `/payments/:id/review` | verification queue |
| POST | `/payments/:id/verify`, `/reject`, `/clarify` | accountant, president |
| GET | `/contributions/dues?month=&filter=`, `/contributions/dues/summary?month=` | staff |
| POST | `/contributions/:cycleId/waive-late-fee` | secretary, president; reason required |
| GET / PATCH | `/members?q=&status=`, `/members/:id`, `/members/:id/status` | |
| GET / POST | `/admin/applications`, `/admin/applications/:id/approve`, `/reject` | secretary, president |
| GET / PATCH | `/settings/contribution`, `/settings/payment-methods/:method` | president |
| GET | `/audit-logs` | staff |

The mock (`data/mock_repository.dart`) implements these rules and is covered by the tests in `test/`.
