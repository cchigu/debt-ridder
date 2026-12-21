# Debt Ridder

A personal finance app for Android (Samsung S23 Ultra) that pulls every card, loan and bank account into one place, tracks income and spending, budgets by category, and tells you exactly how much to pay on each card and loan every month to get out of debt as cheaply as possible.

**Stack:** Flutter · Firebase (Auth, Firestore, Cloud Functions) · Plaid (Transactions + Liabilities, free Trial plan)

## Milestones

- [x] **1. Foundation** — Flutter app, Firebase login, accounts, categories, light/dark theme. Runs against Plaid Sandbox (fake banks) only.
- [x] **2. Plaid connection** — Cloud Functions for Link token, token exchange, `/transactions/sync` and webhooks. One unified purchase feed across all accounts with search and filters. Liabilities data: APR, minimum payment, due date and statement balance per card; loan details.
- [x] **3. Categories & rules** — auto-categorization, custom rename/recategorize rules, split transactions, card payments and transfers excluded so nothing is double counted.
- [x] **4. Income** — paycheck detection, income sources and pay schedule, income vs. spending per month.
- [x] **5. Budgets** — monthly limit per category, optional rollover, alerts at 80% / 100%, "safe to spend until next payday", optional give-every-dollar-a-job mode.
- [x] **6. Debt optimizer** — monthly payment plan per card and loan:
  - all minimums first (no late fees or penalty APR)
  - 0% promo balances cleared before expiry; deferred-interest promos first
  - extra money to highest APR (avalanche), with a snowball comparison
  - warning when buying on a card that carries a balance (no grace period)
  - optional credit-score mode: pay high-utilization cards before statement close
  - loans at minimum until higher-APR cards are gone; prepayment-penalty check
  - debt-free date, total interest, month-by-month schedule, what-if slider, windfalls
  - payments are made in the bank apps; the app ticks them off when they post
- [x] **7. Bills & subscriptions** — recurring-charge detection, bill calendar, reminders before due dates, price-increase alerts, cancel list with links.
- [x] **8. Cash-flow forecast & net worth** — 30–90 day projected checking balance with overdraft warning; assets minus debts over time.
- [x] **9. Reports & monthly review** — spending trends, income-to-spending flow chart, debt-free countdown, CSV export.
- [x] **10. Polish** — home-screen widget (safe-to-spend + next bill), fingerprint lock, app icon.
- [x] **11. Credit score & consolidation** — monthly credit score entry with history next to credit used; balance-transfer and consolidation-loan calculator compared with the current plan (fees, promo end, interest, debt-free date).
- [ ] **12. Ask about my money** — AI chat (Claude, through a Cloud Function so the API key stays on the server) that answers questions from a summary of accounts, spending, budgets, bills and the debt plan. Read-only; no advice beyond the math.
- [ ] **13. Go live** — Plaid Production: link the real banks and cards once (10 lifetime slots), check balances, APRs, due dates and categories against the bank apps.

## Rules for this project

- **Plaid Trial = 10 Production Items, permanently.** Removing an Item does not free a slot. All development uses Sandbox. Real accounts are linked once, after Milestone 2 is solid. Broken logins are fixed with Link *update mode*, which reuses the same Item.
- **No secrets in the app or the repo.** The Plaid secret and access tokens live only in Cloud Functions (Firebase secrets / server-only Firestore paths that client rules deny).
- The app is read-only toward banks. It never moves money.
- The payoff plan is math on balances and APRs, not financial advice.

## Running on the phone

```
git pull
flutter pub get
flutter run --release
```
