# Debt Ridder — notes for Claude

- Owner: Chirag (GitHub `cchigu`). Windows PC, projects under `C:\Users\cchig\DEV`. Phone: Samsung S23 Ultra (SM-S918U1), USB debugging set up.
- Same workflow as his other Flutter apps (Let's get it done, Distraction Killa, SE Study Tracker): build **one milestone at a time** from README.md, run `flutter analyze`, `flutter test` and a release build before each push, commit per milestone, tick the README checkbox, then wait for him to test on the phone and say "go".
- He gives short instructions and reports what he sees on the phone; explain any manual steps in plain, numbered steps.
- Don't track `pubspec.lock` (his local Flutter version differs; it blocks `git pull`).
- Never ask him to paste the Plaid secret, bank passwords or tokens into chat. Plaid secret goes into Firebase Functions secrets (`firebase functions:secrets:set PLAID_SECRET`), set by him.
- Plaid Trial plan: 10 Production Items total, slots are never freed. Develop against Sandbox only until Milestone 2 is solid; then he links real accounts once.
- Firebase: its own project for Debt Ridder (separate from his other apps); Cloud Functions need the Blaze plan — set a $1 budget alert.
