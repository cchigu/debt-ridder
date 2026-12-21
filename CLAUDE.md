# Debt Ridder — notes for Claude

- Owner: Chirag (GitHub `cchigu`). Windows PC, projects under `C:\Users\cchig\DEV`. Phone: Samsung S23 Ultra (SM-S918U1), USB debugging set up.
- Same workflow as his other Flutter apps (Let's get it done, Distraction Killa, SE Study Tracker): build **one milestone at a time** from README.md, run `flutter analyze`, `flutter test` and a release build before each push, commit per milestone, tick the README checkbox, then wait for him to test on the phone and say "go".
- He gives short instructions and reports what he sees on the phone; explain any manual steps in plain, numbered steps.
- Don't track `pubspec.lock` (his local Flutter version differs; it blocks `git pull`).
- Never ask him to paste the Plaid secret, bank passwords or tokens into chat. Plaid secret goes into Firebase Functions secrets (`firebase functions:secrets:set PLAID_SECRET`), set by him.
- Plaid Trial plan: 10 Production Items total, slots are never freed. Develop against Sandbox only until Milestone 2 is solid; then he links real accounts once.
- Firebase: its own project for Debt Ridder (separate from his other apps); Cloud Functions need the Blaze plan — set a $1 budget alert.
- Firebase project `debt-ridder` (Android app `com.cchigu.debt_ridder`). Google sign-in and Firestore (`nam5`) were set up from the CLI (`firebase deploy --only firestore` re-applies the rules). Google sign-in was enabled once with an `auth.providers.googleSignIn` block in `firebase.json` and `--only auth`; that block is not committed because it holds his email and the repo is public. This PC's debug-keystore SHA-1/SHA-256 are registered; release builds are signed with the debug key, so sign-in works in `flutter run --release`.
- Data lives under `users/{uid}/accounts` and `users/{uid}/categories`; money is whole cents (int). Plaid access tokens (Milestone 2) must go outside `users/` so the client rules deny them.
- Server: `functions/` (TypeScript, Node 24, Plaid Node SDK v53 = new `PlaidClient` style). Callables `createLinkToken`, `exchangePublicToken`, `refreshItems`, `removeItem`; HTTP `plaidWebhook` (verifies Plaid's ES256 JWT). Secrets `PLAID_CLIENT_ID`/`PLAID_SECRET` are set; `PLAID_ENV` lives in `functions/.env.debt-ridder` (`sandbox` now). Deploy: `firebase deploy --only functions,firestore:rules`. Tests: `cd functions && npm test`.
- Firestore: server writes `users/{uid}/items` (connections), `users/{uid}/transactions` (amount in Plaid's sign: + = money out) and linked fields on accounts (`source: plaid`, `itemId`, `plaidFields` = fields locked in the app). Name/type are set only when an account is first seen. Access tokens live in top-level `plaidItems/{itemId}`, denied to clients. `users/{uid}.plaidLoginsLinked.{env}` counts Items ever created (slots).
- Going live later: he sets the production secret, change `PLAID_ENV=production`, redeploy. Sandbox login: `user_good` / `pass_good`.

