/**
 * Price-increase alerts: after a bank sync, tells the person's phone when a
 * recurring charge costs more than before. The recurring-charge math copies
 * the app's (lib/logic/bills.dart and incomeKey in lib/logic/income.dart);
 * test/bill_cases.json and the tests keep the two in step.
 */
import { getFirestore } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";

import { Categorizer, notify, type Edit, type Rule, type Txn } from "./budgets";

const NOISE = new Set([
  "des",
  "id",
  "indn",
  "ppd",
  "ccd",
  "web",
  "co",
  "ach",
  "dir",
  "dep",
  "direct",
  "deposit",
  "payroll",
  "pay",
  "payment",
  "the",
  "inc",
  "llc",
  "corp",
  "ltd",
  "from",
  "transfer",
  "credit",
  "online",
  "electronic",
]);

/** Words in card descriptions that don't name the merchant. */
const MERCHANT_NOISE = new Set([
  "com",
  "www",
  "net",
  "debit",
  "pmt",
  "purchase",
  "pos",
  "recurring",
  "usa",
  "us",
  "autopay",
  "auto",
  "bill",
  "sq",
  "tst",
  "paypal",
]);

/** US state codes, which banks add after the merchant ("NETFLIX.COM CA"). */
const STATES = new Set("al ak az ar ca co ct de fl ga hi id il in ia ks ky la me md ma mi mn ms mo mt ne nv nh nj nm ny nc nd oh ok or pa ri sc sd tn tx ut vt va wa wv wi wy dc".split(" "));

/** "NETFLIX.COM 866-579 CA" and "Netflix" → "netflix". */
export function merchantKey(title: string): string {
  const words = title
    .toLowerCase()
    .replace(/[^a-z]+/g, " ")
    .split(" ")
    .filter((w) => w !== "" && !MERCHANT_NOISE.has(w))
    .filter((w, i) => i === 0 || !STATES.has(w))
    .filter((w) => w.length > 1 && !NOISE.has(w))
    .slice(0, 2);
  return words.length === 0 ? "charge" : words.join("_");
}

export function median(values: number[]): number {
  if (values.length === 0) return 0;
  const s = [...values].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  return s.length % 2 === 1 ? s[mid] : Math.round((s[mid - 1] + s[mid]) / 2);
}

export type Cycle = "weekly" | "biweekly" | "monthly" | "quarterly" | "yearly";

const DAY = 24 * 60 * 60 * 1000;
const dayNumber = (d: string) => Math.round(Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, +d.slice(8, 10)) / DAY);

/** The schedule that fits `dates` (YYYY-MM-DD, newest first), or null. */
export function detectCycle(dates: string[]): Cycle | null {
  if (dates.length < 2) return null;
  const recent = dates.slice(0, 8).map(dayNumber);
  const gaps = recent.slice(0, -1).map((d, i) => d - recent[i + 1]);
  if (gaps.length === 1) return gaps[0] >= 350 && gaps[0] <= 380 ? "yearly" : null;
  const m = median(gaps);
  const fits = (lo: number, hi: number, coreLo: number, coreHi: number) => {
    if (m < coreLo || m > coreHi) return false;
    const inside = gaps.filter((g) => g >= lo && g <= hi).length;
    return inside === gaps.length || (gaps.length >= 4 && inside >= gaps.length - 1);
  };
  if (fits(5, 9, 6, 8)) return "weekly";
  if (fits(12, 17, 13, 15)) return "biweekly";
  if (fits(24, 38, 27, 33)) return "monthly";
  if (fits(80, 102, 85, 97)) return "quarterly";
  if (fits(350, 380, 355, 375)) return "yearly";
  return null;
}

/** `amounts` newest first; the newest against the steady price before it. */
export function priceChange(amounts: number[]): { from: number; to: number } | null {
  if (amounts.length < 3) return null;
  const before = amounts.slice(1, 4);
  const m = median(before);
  const tolerance = Math.max(Math.round(m * 0.02), 50);
  if (before.some((a) => Math.abs(a - m) > tolerance)) return null;
  const latest = amounts[0];
  if (Math.abs(latest - m) < tolerance) return null;
  return { from: m, to: latest };
}

export interface PriceAlert {
  key: string;
  name: string;
  date: string;
  from: number;
  to: number;
}

const SPENDING = new Set(["essentials", "lifestyle", "other"]);

/**
 * Recurring charges whose newest charge (on or after `since`) costs more
 * than the steady price before it.
 */
export function findIncreases(
  cz: Categorizer,
  groups: Map<string, string>,
  txns: (Txn & { pending?: boolean })[],
  ignored: Set<string>,
  since: string,
): PriceAlert[] {
  const byKey = new Map<string, { name: string; days: Map<string, number> }>();
  const newestFirst = [...txns].sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
  for (const t of newestFirst) {
    if (t.pending || t.amountCents <= 0) continue;
    const title = cz.title(t);
    for (const s of cz.splits(t)) {
      if (s.amountCents <= 0 || !SPENDING.has(groups.get(s.categoryId) ?? "other")) continue;
      const key = merchantKey(title);
      const g = byKey.get(key) ?? { name: title, days: new Map<string, number>() };
      g.days.set(t.date, (g.days.get(t.date) ?? 0) + s.amountCents);
      byKey.set(key, g);
    }
  }
  const out: PriceAlert[] = [];
  for (const [key, g] of byKey) {
    if (ignored.has(key)) continue;
    const dates = [...g.days.keys()].sort().reverse();
    if (dates[0] < since || !detectCycle(dates)) continue;
    const change = priceChange(dates.slice(0, 6).map((d) => g.days.get(d) ?? 0));
    if (change && change.to > change.from) out.push({ key, name: g.name, date: dates[0], ...change });
  }
  return out;
}

const dollars = (cents: number) => `$${(cents / 100).toFixed(2)}`;

export function priceText(a: PriceAlert): { title: string; body: string } {
  return {
    title: `${a.name} went up ${dollars(a.to - a.from)}`,
    body: `Charged ${dollars(a.to)}, was ${dollars(a.from)}. Still worth it? Add it to your cancel list in Debt Ridder.`,
  };
}

/** After a sync: alerts for new price increases. Returns how many. */
export async function checkPrices(uid: string, now = new Date()): Promise<number> {
  const user = getFirestore().collection("users").doc(uid);
  const prefs = ((await user.get()).data()?.prefs ?? {}) as { priceAlerts?: boolean };
  if (!prefs.priceAlerts) return 0;
  const iso = (d: Date) => d.toISOString().slice(0, 10);
  const from = iso(new Date(now.getTime() - 400 * DAY));
  const since = iso(new Date(now.getTime() - 10 * DAY));

  const [cats, rules, edits, bills, txnSnap, sentSnap] = await Promise.all([
    user.collection("categories").get(),
    user.collection("rules").get(),
    user.collection("txnEdits").get(),
    user.collection("bills").get(),
    user.collection("transactions").where("date", ">=", from).get(),
    user.collection("priceAlerts").get(),
  ]);
  const groups = new Map(cats.docs.map((d) => [d.id, String(d.data().group ?? "other")]));
  const cz = new Categorizer(
    new Set(groups.keys()),
    rules.docs.map((d) => d.data() as Rule),
    new Map(edits.docs.map((d) => [d.id, d.data() as Edit])),
  );
  const ignored = new Set(bills.docs.filter((d) => d.data().ignored === true).map((d) => d.id));
  const sent = new Map(sentSnap.docs.map((d) => [d.id, String(d.data().date ?? "")]));
  const txns = txnSnap.docs.map((d) => ({ id: d.id, ...d.data() }) as Txn & { pending?: boolean });

  const fresh = findIncreases(cz, groups, txns, ignored, since).filter((a) => sent.get(a.key) !== a.date);
  if (fresh.length === 0) return 0;
  const phones = await notify(
    uid,
    fresh.map((a) => ({ ...priceText(a), tag: `price-${a.key}` })),
  );
  const batch = getFirestore().batch();
  for (const a of fresh) {
    batch.set(user.collection("priceAlerts").doc(a.key), { date: a.date, from: a.from, to: a.to });
  }
  await batch.commit();
  logger.info("price alerts", { uid, alerts: fresh.length, devices: phones });
  return fresh.length;
}
