# Push sender (free Vercel function)

Firebase Cloud Messaging is free on the Spark plan, but sending a push needs the
service-account key, which must never be inside the app. Cloud Functions need the
paid Blaze plan, so this small function runs on Vercel's free Hobby plan instead.

It never takes message text from the caller. A request only names Firestore
documents, and the function pushes what Firestore already holds:

| Request | Who | What happens |
| --- | --- | --- |
| `{notificationIds: [...]}` | signed-in user | Pushes notifications the caller just wrote (`createdByUid` = caller, under 30 min old, once each) |
| `{event: "APPLICATION_SUBMITTED", id}` | anyone | New application → president, secretary, admin |
| `{event: "PAYMENT_SUBMITTED", id}` | the payer | New payment → all staff |
| `{event: "WAIVER_REQUESTED", id}` | the member | Late-fee waiver request → president, secretary, admin |

Each event is handled once (`pushEvents/{key}`). Phones register in
`pushTokens/{token}`, and dead tokens are deleted automatically.

Contribution reminders (daily before the late fee, then after the deadline) do
**not** use this function. Each phone schedules them itself.

## Deploy (one time)

```sh
cd apps/push
npm install
npx vercel login                          # or: --token <token>
npx vercel link                           # new project, e.g. "somiti-push"
npx vercel env add FIREBASE_SERVICE_ACCOUNT production
#   paste the whole content of ~/.somiti-secrets/*-firebase-adminsdk-*.json
npx vercel --prod
```

Then put the URL in Firestore (`settings/system`):

```
pushEndpoint: "https://somiti-push.vercel.app/api/send"
```

The app reads it from there, so changing it needs no new APK. Without
`pushEndpoint`, everything still lands in the in-app inbox, just without a push.

## Check

```sh
curl -X POST https://somiti-push.vercel.app/api/send -H "content-type: application/json" -d "{}"
# → 400 {"error":"unknown request"}   (the function is up)
```

Logs: Vercel dashboard → project → Logs.

If the key is ever leaked, rotate it in the Google Cloud console, then update the
env var and redeploy.
