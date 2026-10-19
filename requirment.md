# Sanchay Samiti Digital Management System

## Master Product + Engineering Prompt

You are a senior software architect, product designer, backend engineer, mobile engineer, database engineer, security engineer, and DevOps engineer.

I want you to design and build a complete production-ready digital management system for a Bangladeshi **Sanchay Samiti / Savings Society**.

The system will have:

1. Mobile App for members/users
2. Web-based Admin Panel
3. Backend REST API
4. MongoDB database
5. Payment integration for bKash, Nagad and Rocket
6. Complete accounting/ledger system
7. Savings account management
8. DPS management
9. Monthly contribution management
10. Multiple accounts per user
11. Audit logs
12. Role-based access control
13. Reports and dashboards
14. Notification system

The system must be highly dynamic and configurable from the Admin Panel.

---

# 1. BUSINESS CONTEXT

We have a Sanchay Samiti.

There are four major roles:

* President (সভাপতি)
* Secretary (সেক্রেটারি)
* Accountant (অ্যাকাউন্ট্যান্ট)
* Member/User (সদস্য)

Each member can have **multiple savings/share accounts** under their profile.

For example:

User A has:

* Account #1
* Account #2

Current monthly contribution per account is:

1000 BDT

Therefore:

2 accounts × 1000 BDT = 2000 BDT

If payment gateway/cash-out/payment processing charge is applicable, the user may need to pay:

2000 + applicable charge

The exact amount must be dynamically configurable.

---

# 2. CORE REQUIREMENT

The entire system must be dynamic.

The admin should NOT need to modify source code for normal business configuration.

Admin should be able to configure:

* Monthly contribution amount
* Effective date
* Payment charges
* bKash number/account
* Nagad number/account
* Rocket number/account
* DPS amount
* DPS frequency
* DPS start date
* DPS maturity date
* Interest/profit configuration if applicable
* Late payment rules
* Grace period
* Penalty
* Member status
* Account status
* Notification settings
* Other business rules

All important financial configurations must be stored in MongoDB.

---

# 3. USER TYPES / RBAC

Implement proper Role-Based Access Control.

## President

Can:

* View overall financial dashboard
* View total members
* View total active accounts
* View total monthly collection
* View total savings balance
* View total DPS balance
* View financial reports
* View transactions
* View ledgers
* Approve selected sensitive operations
* View audit logs

President should generally have high-level oversight access.

---

## Secretary

Can:

* Manage members
* Create members
* Update member information
* View member accounts
* Manage member status
* View monthly dues
* View payment records
* Generate reports
* Send announcements/notifications
* View operational information

---

## Accountant

Can:

* Manage payments
* Verify payment transactions
* Manage cash collections
* Manage bank/savings account transactions
* Manage DPS entries
* Post accounting transactions
* View and manage member ledgers
* Reconcile payments
* Generate financial reports

Financial posting operations must be protected by proper permissions.

---

## Member/User

Can:

* Login
* View profile
* View all their accounts
* View monthly payable amount
* View payment history
* Submit payment transaction ID
* Upload payment proof if required
* View payment verification status
* View complete personal ledger
* View total deposited amount
* View current balance
* View savings fund information
* View DPS information
* View notifications
* Download statements
* View monthly contribution history

A member must NEVER be able to modify financial ledger entries directly.

---

# 4. MULTIPLE ACCOUNTS PER MEMBER

This is extremely important.

One member may have multiple accounts.

Example:

Member:

Rahim

Accounts:

1. Account A
2. Account B
3. Account C

Monthly contribution:

1000 BDT/account

Therefore:

3 × 1000 = 3000 BDT

The system should automatically calculate:

monthlyDue = activeAccountCount × configuredMonthlyContribution

If applicable:

totalPayable = monthlyDue + applicablePaymentCharge

The user should see a breakdown such as:

Accounts: 2
Monthly contribution/account: ৳1,000
Subtotal: ৳2,000
Payment charge: ৳40
Total payable: ৳2,040

Do NOT hardcode 1000.

It must come from configuration.

---

# 5. ACCOUNT MODEL

Separate:

## Member

and

## Savings Account / Share Account

A Member can have many Accounts.

Example:

Member ID:
MEM-000123

Accounts:

ACC-0001
ACC-0002

Each account must have:

* Account number
* Member ID
* Opening date
* Status
* Monthly contribution rule
* Contribution amount
* Current balance
* Total contributed
* Last payment date
* Next due date

Possible account statuses:

* ACTIVE
* INACTIVE
* SUSPENDED
* CLOSED

---

# 6. MONTHLY CONTRIBUTION SYSTEM

Every month the system should generate dues automatically.

For example:

September 2026

User has 2 active accounts.

Contribution/account = ৳1,000

Due = ৳2,000

The system should create a monthly obligation/collection record.

Example:

Contribution Cycle:

2026-09

Member: Rahim

Accounts: 2

Base Due: 2000

Payment Charge: 40

Total Payable: 2040

Status:

* UNPAID
* PARTIALLY_PAID
* PAYMENT_SUBMITTED
* UNDER_REVIEW
* PAID
* OVERDUE
* WAIVED

The system must support partial payments if the business rules require it.

---

# 7. PAYMENT SYSTEM

Payment methods:

1. bKash
2. Nagad
3. Rocket
4. Cash
5. Bank Transfer

The architecture should support adding additional payment providers later.

Create a generic payment abstraction:

PaymentProvider

with implementations:

* BKASH
* NAGAD
* ROCKET
* CASH
* BANK_TRANSFER

---

# 8. TRANSACTION ID FLOW

Important:

A user may pay using bKash/Nagad/Rocket.

After payment, the user submits:

* Payment method
* Transaction ID
* Amount
* Payment date
* Optional screenshot/proof

Example:

Member:
Rahim

Accounts:
2

Monthly due:
৳2,000

Charge:
৳40

Total:
৳2,040

User pays.

Then enters:

Payment Method: bKash
Transaction ID: ABC123XYZ
Amount: 2040

The system creates:

PaymentSubmission

status:

PENDING_VERIFICATION

The transaction should NOT immediately become a confirmed accounting entry merely because the user entered a transaction ID.

---

# 9. PAYMENT VERIFICATION

Support two modes.

## Mode A — Automatic Verification

If official provider APIs/webhooks are available:

* bKash API
* Nagad API
* Rocket API

Use official APIs wherever commercially/technically available.

Payment status should be confirmed through:

* API verification
* Webhook
* Provider callback

Never rely only on user-submitted Transaction ID.

---

## Mode B — Manual Verification

If automatic verification is unavailable:

Accountant/Admin can verify manually.

Workflow:

PENDING_VERIFICATION

↓

ACCOUNTANT_REVIEW

↓

VERIFIED

or

↓

REJECTED

When verified:

1. Payment becomes successful
2. Monthly obligation becomes PAID
3. Ledger entry is created
4. Member balance is updated
5. Accounting transaction is posted
6. Notification is sent
7. Audit log is created

---

# 10. DUPLICATE TRANSACTION PROTECTION

Very important.

The system must prevent the same provider transaction ID from being credited twice.

Use unique constraints/indexes where appropriate.

Example:

provider + transactionId

must be unique.

If a user submits:

bKash + TX123

and TX123 already exists:

Do not create another financial credit.

Show:

"This transaction has already been submitted/processed."

Also protect against race conditions at database level.

---

# 11. LEDGER SYSTEM

This is the most important part of the application.

Do NOT calculate financial balances only from editable fields.

Use a proper immutable transaction/ledger architecture.

Each financial event should create a ledger entry.

Example:

Member Deposit

Debit:
Payment/Cash/Bank account

Credit:
Member savings account

Depending on accounting implementation, use a consistent double-entry or sub-ledger model.

Every ledger entry should contain:

* transactionId
* referenceId
* memberId
* accountId
* type
* amount
* debit/credit
* date
* description
* paymentMethod
* createdBy
* verifiedBy
* timestamp

Financial ledger entries should not be physically deleted.

If a correction is needed:

Create a reversal/adjustment transaction.

---

# 12. MEMBER LEDGER

Member should see:

## Account Summary

Total accounts:
2

Total deposited:
৳25,000

Current balance:
৳25,000

Pending:
৳2,000

Next due:
৳2,000

Then detailed ledger:

Date | Description | Account | Credit | Debit | Balance

Example:

01 Sep 2026 | Monthly Contribution | ACC-001 | ৳1,000 | - | ৳1,000

01 Sep 2026 | Monthly Contribution | ACC-002 | ৳1,000 | - | ৳1,000

05 Oct 2026 | Monthly Contribution | ACC-001 | ৳1,000 | - | ৳2,000

etc.

Member should be able to filter by:

* Date
* Account
* Transaction type
* Payment method
* Month

And download:

* PDF statement
* CSV/Excel statement

---

# 13. SAVINGS FUND

All members' contributions are pooled into the society's savings/bank account.

The system must track the society-level financial position.

Example:

Total member deposits:
৳1,500,000

Society savings/bank account:
৳1,500,000

Then a portion is transferred to DPS.

Example:

DPS investment:
৳500,000

Remaining savings:
৳1,000,000

The system must clearly distinguish:

## Member Liability / Member Balance

from

## Society Cash/Bank Balance

and

## DPS Investment

Do not incorrectly treat society bank balance as automatically equal to distributable member balances if other expenses, income, liabilities, or investments exist.

---

# 14. SOCIETY FINANCIAL DASHBOARD

Admin dashboard should show:

### Members

* Total members
* Active members
* Inactive members
* New members this month

### Accounts

* Total accounts
* Active accounts
* Closed accounts

### Collection

* Today's collection
* This month's collection
* Previous month's collection
* Total collection

### Outstanding

* Total unpaid
* Total overdue
* Partially paid

### Fund

* Total member deposits
* Society bank/savings balance
* Cash balance
* DPS principal
* DPS profit/interest if applicable
* Other assets
* Other liabilities

### Payment

* Pending verification
* Verified
* Rejected
* Failed
* Duplicate attempts

---

# 15. DPS MANAGEMENT

The society takes a fixed amount from the pooled savings and puts it into a DPS.

Example:

Every month:

৳100,000

is transferred into DPS.

This amount must be configurable.

Admin should be able to create a DPS configuration.

Fields:

* DPS name
* Provider/Bank
* Account number/reference
* Principal amount
* Frequency
* Start date
* Maturity date
* Expected return rate if applicable
* Status
* Notes

The system should track:

DPS Principal

DPS Profit/Interest

Maturity amount

Deposits/installments

Withdrawals/maturity

---

# 16. DPS TRANSACTION FLOW

Example:

Society bank balance:

৳1,500,000

Admin creates transfer:

৳100,000

from:

Society Savings Account

to:

DPS

After transaction:

Savings:

৳1,400,000

DPS principal:

৳100,000

The transaction must be reflected in the accounting ledger.

Admin must not simply edit "DPS balance" manually.

DPS balance should be derived from DPS transactions, with controlled adjustment mechanisms.

---

# 17. SAVINGS ACCOUNT MANAGEMENT

Create a SocietyAccount model.

Types:

* BANK
* CASH
* MOBILE_WALLET
* DPS
* OTHER

Example:

Society Bank Account

Opening balance:
৳0

Transactions:

Member collection:
+৳100,000

DPS transfer:
-৳50,000

Bank charge:
-৳500

Current balance:
৳49,500

Admin can configure multiple society accounts.

---

# 18. PAYMENT CHARGES

Payment charges must be configurable.

Possible configurations:

### Fixed

৳20

### Percentage

1.85%

### Per transaction

৳X

### Per account

৳X × account count

### Provider-specific

bKash:
X

Nagad:
Y

Rocket:
Z

The system must support:

* fixed charge
* percentage charge
* minimum charge
* maximum charge
* provider-specific charge
* effective date

Example:

Base due:
৳2,000

Charge:
2%

Charge:
৳40

Total:
৳2,040

Do not hardcode any charge.

---

# 19. CONFIGURATION MANAGEMENT

Admin should have:

## System Settings

### Contribution Settings

* Default monthly contribution
* Effective date
* Late fee
* Grace period

### Payment Settings

* bKash
* Nagad
* Rocket
* Bank
* Cash
* Provider fees

### DPS Settings

* Default DPS amount
* Frequency
* Default maturity rules

### Notification Settings

* SMS
* Push notification
* Email if enabled

### Organization Settings

* Society name
* Logo
* Address
* Phone
* Email
* Registration number
* Currency
* Timezone

---

# 20. MONTHLY CYCLE AUTOMATION

Create a monthly cycle job.

At the beginning of every month:

1. Identify active member accounts
2. Apply current contribution configuration
3. Create monthly obligations
4. Calculate total dues
5. Apply applicable charges
6. Generate invoices/payment requests
7. Send notifications

Example:

September 2026

Member A:
2 accounts

Monthly contribution:
৳1,000

Due:
৳2,000

Payment fee:
৳40

Payable:
৳2,040

The system should maintain historical configuration.

If contribution changes from:

৳1,000 → ৳1,200

from January 2027,

old months must remain ৳1,000.

Never recalculate historical obligations using the latest configuration.

---

# 21. CONFIGURATION VERSIONING

This is critical.

Financial configurations need effective dates.

Example:

Contribution Rule:

01 Jan 2026:
৳1,000

01 Jan 2027:
৳1,200

A September 2026 transaction must always use:

৳1,000

A January 2027 obligation should use:

৳1,200

Store configuration history.

---

# 22. DATABASE

Use:

MongoDB

Prefer:

MongoDB Atlas

Use Mongoose if using Node.js.

Suggested collections:

* users
* members
* accounts
* contributionRules
* contributionCycles
* paymentSubmissions
* paymentTransactions
* ledgerEntries
* societyAccounts
* societyTransactions
* dpsAccounts
* dpsTransactions
* notifications
* auditLogs
* roles
* permissions
* systemSettings
* invoices
* attachments
* sessions
* refreshTokens

Design proper indexes.

Important indexes:

users.email
users.phone

members.memberNumber

accounts.accountNumber
accounts.memberId

paymentTransactions.provider + transactionId

contributionCycles.memberId + month

ledgerEntries.memberId
ledgerEntries.accountId
ledgerEntries.createdAt

auditLogs.actorId
auditLogs.createdAt

---

# 23. DATABASE RELATIONSHIP DESIGN

Do not unnecessarily duplicate data.

Recommended conceptual relationship:

User
↓
Member
↓
Many Accounts
↓
Many Monthly Obligations
↓
Many Payment Submissions
↓
Verified Payment
↓
Ledger Entries

Separately:

Society
↓
Society Accounts
↓
Society Transactions

DPS:

Society
↓
DPS Account
↓
DPS Transactions

---

# 24. BACKEND

Recommended stack:

Node.js
TypeScript
NestJS or Express

Prefer:

NestJS + TypeScript

Use:

* REST API
* JWT authentication
* Refresh tokens
* RBAC
* DTO validation
* centralized error handling
* structured logging
* rate limiting
* security headers
* input validation
* MongoDB transactions where appropriate
* idempotency protection

Architecture:

Controller
→ Service
→ Repository/Data Layer
→ MongoDB

Keep business logic out of controllers.

---

# 25. API DESIGN

Create proper REST APIs.

Example:

POST /auth/login

POST /auth/refresh

POST /auth/logout

GET /me

GET /members

POST /members

GET /members/:id

PATCH /members/:id

GET /members/:id/accounts

POST /members/:id/accounts

GET /accounts/:id

GET /contributions/current

GET /contributions/history

POST /payments/submit

GET /payments/my

GET /payments/:id

POST /payments/:id/verify

POST /payments/:id/reject

GET /ledger/my

GET /ledger/member/:id

GET /society/accounts

POST /society/accounts

GET /society/transactions

POST /society/transactions

GET /dps

POST /dps

GET /dps/:id

POST /dps/:id/transactions

GET /reports/collection

GET /reports/ledger

GET /reports/dps

GET /dashboard

GET /settings

PATCH /settings

All endpoints must enforce permissions.

---

# 26. MOBILE APP

Recommended:

React Native + Expo

or Flutter.

If choosing React Native:

Use:

* TypeScript
* Expo
* React Navigation
* TanStack Query
* Zustand or Redux Toolkit
* secure token storage
* form validation

Mobile screens:

### Authentication

* Login
* OTP if required
* Forgot password
* Reset password

### Home

Show:

* Member name
* Total accounts
* Monthly due
* Paid this month
* Pending payment
* Total deposited
* Current balance
* Society savings overview
* DPS overview
* Notifications

### My Accounts

List all accounts.

Example:

Account 1
Status: Active
Monthly: ৳1,000
Balance: ৳50,000

Account 2
Status: Active
Monthly: ৳1,000
Balance: ৳30,000

### Monthly Payment

Show:

2 active accounts

Contribution:
৳2,000

Payment charge:
৳40

Total:
৳2,040

Buttons:

* Pay with bKash
* Pay with Nagad
* Pay with Rocket
* Bank Transfer
* Cash

### Submit Transaction

Fields:

Payment method

Transaction ID

Amount

Payment date

Screenshot

Submit

### Payment History

Status badges:

Pending
Verified
Rejected
Failed

### Ledger

Detailed financial history.

### DPS

Show:

Total DPS principal

Current DPS value

Profit/interest if applicable

### Society Overview

Show transparent high-level information:

Total society savings
Total DPS
Total member contribution

Only expose information that the admin has configured as public/member-visible.

---

# 27. ADMIN WEB PANEL

Use:

Next.js
TypeScript
Tailwind CSS
shadcn/ui

Admin sections:

Dashboard

Members

Accounts

Monthly Collections

Payments

Payment Verification

Ledger

Society Accounts

DPS

Reports

Notifications

Users & Roles

Settings

Audit Logs

---

# 28. ADMIN DASHBOARD UX

The dashboard should look professional and financial.

Cards:

Total Members
Active Accounts
This Month Collection
Outstanding
Society Savings
DPS
Pending Payments

Charts:

Monthly collection
Monthly outstanding
DPS growth
Member growth
Payment method distribution

Tables:

Recent payments
Pending verification
Recent ledger entries

---

# 29. PAYMENT VERIFICATION UI

Accountant should see:

Member

Account(s)

Expected amount

Submitted amount

Payment provider

Transaction ID

Date

Screenshot

Current status

Actions:

Verify

Reject

Request clarification

When verifying:

Show confirmation dialog:

"Verify ৳2,040 payment for Rahim?"

After confirmation:

* create ledger entry
* update contribution status
* update balances
* update society account
* create audit log
* send notification

All should happen transactionally where possible.

---

# 30. AUDIT LOG

Every sensitive operation must be logged.

Examples:

Member created

Account created

Contribution changed

Payment verified

Payment rejected

Ledger adjustment

DPS transaction

Society bank transaction

Role changed

Settings changed

Audit log:

* actor
* action
* entity
* entityId
* oldValue
* newValue
* timestamp
* IP if available
* user agent if available

Audit logs should be immutable.

---

# 31. SECURITY

Implement:

* password hashing with Argon2 or bcrypt
* JWT access tokens
* refresh token rotation
* secure token storage
* RBAC
* rate limiting
* brute force protection
* request validation
* MongoDB injection protection
* XSS protection
* CSRF protection where applicable
* secure HTTP headers
* file upload validation
* maximum upload size
* MIME type validation
* malware/security considerations for uploaded screenshots
* audit logs

Never expose:

* password hashes
* secret keys
* payment API credentials
* JWT secrets

in API responses.

Use environment variables/secrets manager.

---

# 32. FINANCIAL DATA INTEGRITY

This is extremely important.

Never allow a normal admin UI edit like:

currentBalance = 50000

Instead:

Balance should be derived from ledger/accounting transactions.

If correction is needed:

Create:

ADJUSTMENT
or
REVERSAL

transaction.

Financial records should be append-only wherever practical.

Use MongoDB transactions for multi-document financial operations where supported.

Implement idempotency keys for payment posting and critical financial APIs.

---

# 33. PAYMENT RECONCILIATION

Create reconciliation tools.

Accountant can search by:

Transaction ID

Provider

Date

Amount

Member

Status

System should show:

Expected amount

Submitted amount

Verified amount

Difference

Possible duplicate

Possible mismatch

---

# 34. NOTIFICATIONS

Support:

Push notification

SMS architecture

Email architecture

In-app notification

Events:

Monthly due generated

Payment submitted

Payment verified

Payment rejected

Payment overdue

DPS updated

Important society announcement

---

# 35. REPORTS

Admin reports:

### Collection Report

* Daily
* Weekly
* Monthly
* Yearly

### Member Statement

### Account Statement

### Payment Report

### Outstanding Report

### DPS Report

### Society Fund Report

### Income/Expense Report

### Ledger Report

Export:

PDF

CSV

Excel

---

# 36. IMPORTANT ACCOUNTING CONCEPT

Do not confuse:

Member balance

Society bank balance

DPS balance

Cash balance

Expenses

Liabilities

Assets

These should be separate concepts.

For example:

Member contributions may create a liability owed/attributable to members.

Society bank account is an asset.

DPS is an investment/asset.

Expenses reduce available cash/assets and must have proper accounting treatment.

Design the accounting model so these can be reconciled.

If necessary, implement a proper double-entry accounting ledger:

Chart of Accounts:

Assets

* Bank
* Cash
* DPS
* Other Assets

Liabilities

* Member Savings Liability
* Other Liabilities

Income

* Fees
* Other Income

Expenses

* Bank Charges
* Administrative Expense
* Other Expenses

Every financial transaction should have balanced debit and credit entries.

---

# 37. MEMBER VISIBILITY

Members should be able to see:

Their own:

* profile
* accounts
* contributions
* payment history
* ledger
* balance
* due
* payment status

For society-level information, configurable visibility:

Public to all members:

* total society savings
* total DPS
* total member deposits

Private:

* another member's individual balance
* another member's ledger
* private financial information

Admin can configure what aggregate information is visible.

---

# 38. FILE STORAGE

Payment screenshots and documents should NOT be stored directly in MongoDB as large binary data unless there is a strong reason.

Use object storage:

AWS S3
or Cloudflare R2
or compatible object storage.

Store:

* URL/key
* metadata
* uploader
* createdAt

Use signed URLs for private documents.

---

# 39. MOBILE PAYMENT UX

For each provider:

Show payment instructions.

Example:

bKash

1. Open bKash
2. Send money/payment to configured number
3. Complete payment
4. Enter Transaction ID
5. Submit

The exact instructions must be configurable from Admin Panel.

Same for:

Nagad

Rocket

Do not hardcode phone numbers in mobile code.

---

# 40. PAYMENT PROVIDER ARCHITECTURE

Create an interface similar to:

PaymentProvider {
initiatePayment()
verifyPayment()
handleWebhook()
getTransactionStatus()
}

Implement:

BkashProvider

NagadProvider

RocketProvider

MockPaymentProvider

The mock provider should be used in development/testing.

Production credentials must come from environment variables or secure secret storage.

Do not commit credentials to Git.

---

# 41. WEBHOOK SECURITY

For payment providers that support webhooks:

* verify signature
* validate payload
* validate amount
* validate merchant/account
* validate transaction ID
* prevent replay attacks
* implement idempotency
* log webhook events
* return correct HTTP responses

Never blindly trust webhook payloads.

---

# 42. TESTING

Create:

Unit tests

Integration tests

API tests

Database tests

Payment verification tests

Accounting tests

RBAC tests

End-to-end tests

Critical test scenarios:

1. Member with 1 account
2. Member with 2 accounts
3. Member with 10 accounts
4. Monthly contribution change
5. Payment fee change
6. Duplicate transaction ID
7. Wrong transaction amount
8. Partial payment
9. Payment rejection
10. Payment verification
11. Reversal
12. DPS transfer
13. Bank expense
14. Concurrent payment submission
15. Unauthorized member access
16. Accountant permission
17. President permission
18. Secretary permission

---

# 43. EDGE CASES

Handle:

* member has zero active accounts
* account suspended
* account closed
* member joins mid-month
* member leaves
* contribution amount changes
* payment submitted twice
* same transaction ID submitted by different users
* payment amount mismatch
* payment fee changes
* payment provider unavailable
* webhook arrives twice
* webhook arrives before user submission
* manual verification
* payment reversal
* refund
* DPS withdrawal
* bank reconciliation difference
* negative balance prevention
* leap year/month-end
* timezone issues
* financial year changes

---

# 44. DATA MODEL REQUIREMENT

Before coding:

Design complete MongoDB schema.

For every collection provide:

* field
* type
* required/optional
* default
* validation
* indexes
* relationships
* business meaning

Show the schema in a clear table.

Then provide Mongoose/TypeScript models.

---

# 45. PROJECT STRUCTURE

Create a scalable monorepo.

Suggested:

apps/
mobile/
admin/
api/

packages/
types/
config/
validation/
ui/

Infrastructure:

docker/

docs/

scripts/

.env.example

README.md

---

# 46. DEVELOPMENT ENVIRONMENT

Use:

Docker

Docker Compose

MongoDB

API

Admin

Optional:

Redis

Object storage emulator if needed

Mail testing service if needed

Provide:

docker-compose.yml

.env.example

seed script

development instructions

production deployment instructions

---

# 47. SEED DATA

Create realistic development seed data.

Roles:

PRESIDENT
SECRETARY
ACCOUNTANT
MEMBER

Example:

President

Secretary

Accountant

5 members

Each member with 1–3 accounts.

Create sample:

monthly obligations

payments

ledger entries

society bank account

DPS account

DPS transactions

notifications

audit logs

---

# 48. API DOCUMENTATION

Use OpenAPI/Swagger.

Every endpoint should document:

* authentication
* authorization
* request body
* response
* errors
* validation

---

# 49. ERROR HANDLING

Create standard API response structure.

Success:

{
"success": true,
"data": {},
"message": "..."
}

Error:

{
"success": false,
"error": {
"code": "...",
"message": "...",
"details": {}
}
}

Create consistent error codes.

Examples:

AUTH_INVALID_CREDENTIALS

PAYMENT_DUPLICATE_TRANSACTION

PAYMENT_AMOUNT_MISMATCH

PAYMENT_ALREADY_VERIFIED

ACCOUNT_NOT_ACTIVE

PERMISSION_DENIED

VALIDATION_ERROR

---

# 50. BANGLADESH LOCALIZATION

Primary language:

Bangla

Secondary:

English

Support:

৳ BDT

Bangladesh phone number format:

+880

Bangladesh timezone:

Asia/Dhaka

Dates should display in a Bangladesh-friendly format.

The UI should support Bangla labels.

Examples:

সদস্য

হিসাব

মাসিক জমা

পরিশোধযোগ্য

পরিশোধিত

বাকি

লেনদেন

হিসাবের খাতা

সঞ্চয়

ডিপিএস

পেমেন্ট

যাচাই

---

# 51. IMPORTANT LEGAL/COMPLIANCE DESIGN

Do not assume that this system is automatically legally compliant for operating a savings society or collecting deposits.

Create a compliance section in the architecture documentation.

Identify areas that may require confirmation from:

* Bangladesh Bank
* applicable financial regulators
* applicable cooperative/society authorities
* payment providers
* tax/accounting professionals

Do not make unsupported legal claims.

The software should include configurable:

* organization information
* registration number
* financial year
* transaction limits
* approval workflows
* audit logs

---

# 52. APPROVAL WORKFLOW

For sensitive financial operations, support optional maker-checker workflow.

Example:

Accountant creates adjustment.

Status:

PENDING_APPROVAL

President approves.

Status:

APPROVED

Then ledger is posted.

Admin should be able to configure which operations require approval.

Possible operations:

* large adjustment
* reversal
* DPS withdrawal
* society account transfer
* expense
* manual balance adjustment

---

# 53. SEARCH

Global search should support:

Member name

Member number

Phone

Account number

Transaction ID

Payment ID

DPS reference

Society transaction reference

---

# 54. DASHBOARD CALCULATION RULES

Document exactly how every dashboard number is calculated.

For example:

Total Member Deposits

=

Sum of verified member contribution ledger entries

minus

approved withdrawals/refunds

plus/minus

approved adjustments

DPS Principal

=

Sum of DPS principal deposits

minus

principal withdrawals

Society Bank Balance

=

Opening balance

* bank inflows

- bank outflows

Current Member Balance

=

verified member credits

* member debits/withdrawals

Do not rely on manually editable summary fields.

---

# 55. PERFORMANCE

The system should support at least:

10,000 members

50,000 accounts

Millions of ledger entries

Design indexes and pagination accordingly.

Never return huge datasets in one API response.

Use:

cursor pagination or proper page/limit pagination.

Reports should use optimized aggregation pipelines.

---

# 56. SECURITY OF MEMBER DATA

Members can only access their own data.

Example:

Member A must never be able to access:

/members/memberB

or:

/ledger/memberB

even if they know the ID.

Always enforce ownership at backend level.

Never rely only on mobile UI restrictions.

---

# 57. ADMIN PERMISSION MATRIX

Create a permission matrix.

Example:

| Permission          | President | Secretary       | Accountant | Member |
| ------------------- | --------- | --------------- | ---------- | ------ |
| View dashboard      | Yes       | Limited         | Yes        | Own    |
| Manage members      | Yes       | Yes             | Limited    | No     |
| Verify payments     | Yes       | No/Configurable | Yes        | No     |
| Manage ledger       | Yes       | Limited         | Yes        | Own    |
| Manage DPS          | Yes       | View            | Yes        | View   |
| Change contribution | Yes       | Optional        | No         | No     |
| View audit logs     | Yes       | Limited         | Limited    | No     |
| System settings     | Yes       | No              | No         | No     |

Make this configurable where appropriate.

---

# 58. UI DESIGN PRINCIPLES

Use a clean modern fintech/accounting UI.

Avoid overly complicated screens.

Use:

* cards
* tables
* charts
* filters
* status badges
* confirmation dialogs
* empty states
* loading states
* error states

For financial numbers:

Use proper BDT formatting.

Example:

৳ 1,25,000.00

---

# 59. MOBILE HOME SCREEN EXAMPLE

Header:

আসসালামু আলাইকুম, Rahim

Cards:

এই মাসের জমা
৳ 2,000

পরিশোধিত
৳ 2,000

মোট জমা
৳ 45,000

মোট হিসাব
2

Then:

### আমার হিসাব

Account 1
৳ 25,000

Account 2
৳ 20,000

### Society Overview

সর্বমোট সঞ্চয়
৳ 15,00,000

DPS
৳ 5,00,000

These aggregate society numbers should only appear if enabled by admin.

---

# 60. DEVELOPMENT STRATEGY

Do NOT attempt to generate the entire application blindly in one step.

Work in phases.

## Phase 1

Product architecture

* Requirements
* Architecture
* Database schema
* Entity relationships
* Accounting model
* Security model

## Phase 2

Backend foundation

* NestJS
* MongoDB
* Auth
* RBAC
* Users
* Members
* Accounts

## Phase 3

Contribution engine

* Monthly cycles
* Dynamic rules
* Dues
* Fees
* Historical configuration

## Phase 4

Payment system

* Payment abstraction
* bKash
* Nagad
* Rocket
* Transaction submission
* Verification
* Webhooks
* Idempotency

## Phase 5

Ledger/accounting

* Chart of accounts
* Double-entry/sub-ledger
* Member ledger
* Society ledger
* Reconciliation

## Phase 6

DPS

* DPS accounts
* Transactions
* Maturity
* Reporting

## Phase 7

Admin panel

* Dashboard
* Members
* Payments
* Ledger
* DPS
* Reports
* Settings

## Phase 8

Mobile app

* Authentication
* Dashboard
* Accounts
* Payments
* Ledger
* DPS
* Notifications

## Phase 9

Testing

## Phase 10

Deployment

---

# 61. HOW I WANT YOU TO WORK

Do not immediately dump thousands of lines of code.

First give me:

### A. Architecture

Explain the complete architecture.

### B. Technology Stack

Explain why each technology is selected.

### C. Database ER/relationship design

Show all entities and relationships.

### D. MongoDB schema

Show detailed schemas.

### E. Accounting model

Explain exactly how money flows through the system.

### F. Payment architecture

Explain bKash/Nagad/Rocket abstraction and verification.

### G. RBAC

Show permission matrix.

### H. API specification

Show major endpoints.

### I. Project structure

Show folder structure.

### J. Development roadmap

Break implementation into manageable milestones.

After I approve the architecture, start implementation phase-by-phase.

---

# 62. CRITICAL RULES

1. Never hardcode financial amounts.

2. Never trust client-side financial calculations.

3. Never trust a user-submitted transaction ID without verification workflow.

4. Never allow duplicate payment posting.

5. Never directly edit historical ledger entries.

6. Never expose another member's financial information.

7. Never store payment/API secrets in source code.

8. Never calculate historical dues using current configuration.

9. Every financial mutation must create an audit trail.

10. Financial transactions should be idempotent.

11. Use database-level uniqueness for transaction IDs.

12. Use database transactions for multi-step financial posting where supported.

13. Never allow negative balances unless explicitly supported by business rules.

14. All important settings must be configurable.

15. All money values must use a safe monetary representation. Avoid floating-point arithmetic for financial calculations.

16. Store amounts in integer minor units (e.g. paisa) or use Decimal128 where appropriate.

17. Every financial transaction must have a clear reference/source.

18. Never silently modify financial records.

19. All payment-provider integrations must be isolated behind interfaces.

20. Production payment integrations must use official provider documentation/API credentials.

---

# 63. FIRST RESPONSE REQUIREMENT

For your first response, DO NOT generate the complete application code.

Instead provide:

1. System architecture diagram in text
2. Technology stack
3. Complete MongoDB collection design
4. Relationship diagram
5. Accounting/ledger architecture
6. Payment architecture
7. Role/permission matrix
8. API architecture
9. Mobile app architecture
10. Admin panel architecture
11. Security architecture
12. Development phases
13. Important risks and edge cases
14. Recommended MVP scope

Then wait for my approval before moving to implementation.

When implementation starts, provide production-quality code with:

* TypeScript
* strong typing
* validation
* error handling
* tests
* comments only where useful
* clean architecture
* secure defaults
* environment configuration
* migrations/index creation where applicable
* seed scripts
* API documentation

Do not use placeholder pseudo-code for core financial functionality.

If an external payment API cannot be implemented without official credentials/documentation, clearly isolate the provider adapter and implement a mock/test provider rather than inventing undocumented API behavior.

The goal is a real-world, maintainable, secure, scalable digital Sanchay Samiti management platform—not a demo CRUD application.
