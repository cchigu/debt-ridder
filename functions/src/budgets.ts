/**
 * Budget alerts: after a bank sync, tells the person's phone when a budget
 * reaches 80% or 100% this month. The categorizing and budget math copy the
 * app's (lib/logic/categorize.dart and lib/logic/budget.dart);
 * test/category_cases.json and the tests keep the two in step.
 */
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import * as logger from "firebase-functions/logger";

export interface Txn {
  id: string;
  accountId: string;
  amountCents: number;
  /** YYYY-MM-DD */
  date: string;
  name: string;
  merchantName?: string | null;
  pfcPrimary?: string | null;
  pfcDetailed?: string | null;
  pendingTransactionId?: string | null;
}

export interface Rule {
  pattern: string;
  mode?: string;
  accountId?: string | null;
  renameTo?: string | null;
  categoryId?: string | null;
  order?: number;
}

export interface Split {
  categoryId: string;
  amountCents: number;
}

export interface Edit {
  categoryId?: string | null;
  rename?: string | null;
  splits?: Split[];
}

export interface BudgetDoc {
  limitCents: number;
  rollover?: boolean;
  /** YYYY-MM */
  since?: string | null;
  carryInCents?: number;
}

export type Level = 0 | 80 | 100;

const UNCATEGORIZED = "uncategorized";

/** Plaid's category → a built-in category id (as in the app). */
export function automaticCategory(primary?: string | null, detailed?: string | null, outflow = true): string {
  const d = detailed ?? "";
  switch (primary) {
    case "INCOME":
      return d === "INCOME_WAGES" ? "paycheck" : "other_income";
    case "TRANSFER_OUT":
      if (d === "TRANSFER_OUT_SAVINGS") return "savings";
      if (d === "TRANSFER_OUT_INVESTMENT_AND_RETIREMENT_FUNDS") return "investments";
      return "transfer";
    case "TRANSFER_IN":
    case "LOAN_DISBURSEMENTS":
      return "transfer";
    case "LOAN_PAYMENTS":
      return d === "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT" ? "card_payment" : "loan_payment";
    case "BANK_FEES":
      return "interest_fees";
    case "ENTERTAINMENT":
      return "entertainment";
    case "FOOD_AND_DRINK":
      if (d === "FOOD_AND_DRINK_GROCERIES") return "groceries";
      if (d === "FOOD_AND_DRINK_COFFEE") return "coffee";
      return "dining";
    case "GENERAL_MERCHANDISE":
      return d === "GENERAL_MERCHANDISE_GIFTS_AND_NOVELTIES" ? "gifts" : "shopping";
    case "HOME_IMPROVEMENT":
      return "shopping";
    case "MEDICAL":
      return "health";
    case "PERSONAL_CARE":
      return "personal_care";
    case "GENERAL_SERVICES":
      if (d === "GENERAL_SERVICES_INSURANCE") return "insurance";
      if (d === "GENERAL_SERVICES_AUTOMOTIVE") return "car";
      return UNCATEGORIZED;
    case "GOVERNMENT_AND_NON_PROFIT":
      return d === "GOVERNMENT_AND_NON_PROFIT_DONATIONS" ? "gifts" : UNCATEGORIZED;
    case "TRANSPORTATION":
      return d === "TRANSPORTATION_GAS" ? "gas" : "car";
    case "TRAVEL":
      return "travel";
    case "RENT_AND_UTILITIES":
      if (d === "RENT_AND_UTILITIES_RENT") return "housing";
      if (d === "RENT_AND_UTILITIES_TELEPHONE" || d === "RENT_AND_UTILITIES_INTERNET_AND_CABLE") {
        return "phone_internet";
      }
      return "utilities";
    default:
      return outflow ? UNCATEGORIZED : "other_income";
  }
}

const validRule = (r: Rule) => r.pattern.trim() !== "" && (!!r.renameTo?.trim() || !!r.categoryId?.trim());

export function ruleMatches(r: Rule, t: Txn): boolean {
  if (r.accountId && t.accountId !== r.accountId) return false;
  const p = r.pattern.trim().toLowerCase();
  if (!p) return false;
  const test = (s?: string | null) => {
    if (!s) return false;
    const v = s.toLowerCase();
    if (r.mode === "startsWith") return v.startsWith(p);
    if (r.mode === "equals") return v.trim() === p;
    return v.includes(p);
  };
  return test(t.name) || test(t.merchantName);
}

/** Puts transactions into categories the same way the app does. */
export class Categorizer {
  private rules: Rule[];

  constructor(
    private categoryIds: Set<string>,
    rules: Rule[],
    private edits: Map<string, Edit>,
  ) {
    this.rules = rules.filter(validRule).sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
  }

  private known(id?: string | null): string {
    return id && this.categoryIds.has(id) ? id : UNCATEGORIZED;
  }

  private editFor(t: Txn): Edit | undefined {
    return this.edits.get(t.id) ?? (t.pendingTransactionId ? this.edits.get(t.pendingTransactionId) : undefined);
  }

  /** The name the app shows: the person's rename, a rule's, or the bank's. */
  title(t: Txn): string {
    const rename = this.editFor(t)?.rename?.trim();
    if (rename) return rename;
    const rule = this.rules.find((r) => ruleMatches(r, t));
    const renameTo = rule?.renameTo?.trim();
    if (renameTo) return renameTo;
    return t.merchantName?.trim() ? t.merchantName : t.name;
  }

  splits(t: Txn): Split[] {
    const edit = this.editFor(t);
    if (edit?.splits && edit.splits.length > 1) {
      return edit.splits.map((s) => ({ categoryId: this.known(s.categoryId), amountCents: s.amountCents }));
    }
    const rule = this.rules.find((r) => ruleMatches(r, t));
    const id = edit?.categoryId
      ? edit.categoryId
      : rule?.categoryId
        ? rule.categoryId
        : automaticCategory(t.pfcPrimary, t.pfcDetailed, t.amountCents > 0);
    return [{ categoryId: this.known(id), amountCents: t.amountCents }];
  }
}

/** "2026-12" plus n months. */
export function addMonths(month: string, n: number): string {
  const [y, m] = month.split("-").map(Number);
  const total = y * 12 + (m - 1) + n;
  return `${Math.floor(total / 12)}-${String((total % 12) + 1).padStart(2, "0")}`;
}

/** The month (YYYY-MM) at [now] for someone [offsetMinutes] from UTC. */
export function localMonth(now: Date, offsetMinutes = 0): string {
  return new Date(now.getTime() + offsetMinutes * 60_000).toISOString().slice(0, 7);
}

export function level(spentCents: number, availableCents: number): Level {
  if (spentCents <= 0) return 0;
  if (availableCents <= 0 || spentCents >= availableCents) return 100;
  if (spentCents >= availableCents * 0.8) return 80;
  return 0;
}

/** category id → month → net cents (Plaid's sign, so spending is +). */
export type MonthTotals = Map<string, Map<string, number>>;

export function monthTotals(cz: Categorizer, txns: Txn[]): MonthTotals {
  const out: MonthTotals = new Map();
  for (const t of txns) {
    const m = t.date.slice(0, 7);
    for (const s of cz.splits(t)) {
      const byMonth = out.get(s.categoryId) ?? new Map<string, number>();
      byMonth.set(m, (byMonth.get(m) ?? 0) + s.amountCents);
      out.set(s.categoryId, byMonth);
    }
  }
  return out;
}

/** What rolled over into [month] (as carryInto in the app). */
export function carryInto(categoryId: string, b: BudgetDoc, totals: MonthTotals, month: string): number {
  if (!b.rollover) return 0;
  let carry = b.carryInCents ?? 0;
  for (let m = b.since ?? month; m < month; m = addMonths(m, 1)) {
    carry += b.limitCents - (totals.get(categoryId)?.get(m) ?? 0);
  }
  return carry;
}

export interface BudgetCheck {
  categoryId: string;
  spentCents: number;
  availableCents: number;
  level: Level;
}

export function checkAll(budgets: Map<string, BudgetDoc>, totals: MonthTotals, month: string): BudgetCheck[] {
  return [...budgets.entries()].map(([categoryId, b]) => {
    const spentCents = totals.get(categoryId)?.get(month) ?? 0;
    const availableCents = b.limitCents + carryInto(categoryId, b, totals, month);
    return { categoryId, spentCents, availableCents, level: level(spentCents, availableCents) };
  });
}

const dollars = (cents: number) =>
  `$${Math.round(Math.abs(cents) / 100).toLocaleString("en-US")}`;

export function alertText(name: string, c: BudgetCheck): { title: string; body: string } {
  if (c.level === 100) {
    const over = c.spentCents - c.availableCents;
    return {
      title: over > 0 ? `${name} is over budget` : `${name} budget used up`,
      body: `${dollars(c.spentCents)} of ${dollars(c.availableCents)} spent this month${over > 0 ? ` (${dollars(over)} over)` : ""}.`,
    };
  }
  const pct = Math.round((c.spentCents / c.availableCents) * 100);
  return {
    title: `${name}: ${pct}% of budget used`,
    body: `${dollars(c.spentCents)} of ${dollars(c.availableCents)} spent this month, ${dollars(c.availableCents - c.spentCents)} left.`,
  };
}

/**
 * Checks the person's budgets and notifies their phones of any that newly
 * reached 80% or 100% this month. Returns how many alerts were sent.
 */
export async function checkBudgets(uid: string, now = new Date()): Promise<number> {
  const user = getFirestore().collection("users").doc(uid);
  const prefs = ((await user.get()).data()?.prefs ?? {}) as { budgetAlerts?: boolean; utcOffsetMinutes?: number };
  if (!prefs.budgetAlerts) return 0;

  const budgetSnap = await user.collection("budgets").get();
  if (budgetSnap.empty) return 0;
  const budgets = new Map(budgetSnap.docs.map((d) => [d.id, d.data() as BudgetDoc]));
  const month = localMonth(now, prefs.utcOffsetMinutes ?? 0);
  let from = month;
  for (const b of budgets.values()) {
    if (b.rollover && b.since && b.since < from) from = b.since;
  }

  const [cats, rules, edits, txnSnap, alertSnap] = await Promise.all([
    user.collection("categories").get(),
    user.collection("rules").get(),
    user.collection("txnEdits").get(),
    user.collection("transactions").where("date", ">=", `${from}-01`).get(),
    user.collection("budgetAlerts").doc(month).get(),
  ]);
  const names = new Map(cats.docs.map((d) => [d.id, String(d.data().name ?? d.id)]));
  const cz = new Categorizer(
    new Set(names.keys()),
    rules.docs.map((d) => d.data() as Rule),
    new Map(edits.docs.map((d) => [d.id, d.data() as Edit])),
  );
  const txns = txnSnap.docs.map((d) => ({ id: d.id, ...d.data() }) as Txn);
  const sent = (alertSnap.data() ?? {}) as Record<string, number>;

  const fresh = checkAll(budgets, monthTotals(cz, txns), month).filter(
    (c) => names.has(c.categoryId) && c.level > (sent[c.categoryId] ?? 0),
  );
  if (fresh.length === 0) return 0;

  const tokens = await notify(
    uid,
    fresh.map((c) => ({ ...alertText(names.get(c.categoryId)!, c), tag: `budget-${c.categoryId}` })),
  );
  await user
    .collection("budgetAlerts")
    .doc(month)
    .set(Object.fromEntries(fresh.map((c) => [c.categoryId, c.level])), { merge: true });
  logger.info("budget alerts", { uid, month, alerts: fresh.length, devices: tokens });
  return fresh.length;
}

/**
 * Sends each message to every phone the person turned alerts on with.
 * Returns how many phones there were.
 */
export async function notify(uid: string, messages: { title: string; body: string; tag: string }[]): Promise<number> {
  const devices = getFirestore().collection("users").doc(uid).collection("devices");
  const tokens = (await devices.get()).docs.map((d) => d.id);
  if (tokens.length === 0) return 0;
  for (const { title, body, tag } of messages) {
    const res = await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
      android: { priority: "high", notification: { tag } },
    });
    // Forget phones that uninstalled the app or reset their address.
    res.responses.forEach((r, i) => {
      const code = r.error?.code;
      if (code === "messaging/registration-token-not-registered" || code === "messaging/invalid-registration-token") {
        void devices.doc(tokens[i]).delete();
      } else if (r.error) {
        logger.warn("notification failed", { uid, code });
      }
    });
  }
  return tokens.length;
}
