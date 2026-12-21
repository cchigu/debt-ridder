import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

import {
  addMonths,
  alertText,
  automaticCategory,
  carryInto,
  Categorizer,
  checkAll,
  level,
  localMonth,
  monthTotals,
  ruleMatches,
  type BudgetDoc,
  type Txn,
} from "../src/budgets";

const cases = JSON.parse(readFileSync(new URL("./category_cases.json", import.meta.url), "utf8")) as {
  primary: string | null;
  detailed: string | null;
  outflow: boolean;
  expected: string;
}[];

const ids = new Set([
  "paycheck", "other_income", "groceries", "dining", "coffee", "shopping", "gifts", "savings", "card_payment",
  "transfer", "uncategorized", "travel", "car",
]);

let n = 0;
const txn = (date: string, amountCents: number, over: Partial<Txn> = {}): Txn => ({
  id: `t${n++}`,
  accountId: "card",
  amountCents,
  date,
  name: "Thing",
  ...over,
});
const grocery = (date: string, cents: number) =>
  txn(date, cents, { name: "Kroger", pfcPrimary: "FOOD_AND_DRINK", pfcDetailed: "FOOD_AND_DRINK_GROCERIES" });

describe("categorizing, same as the app", () => {
  it("automatic categories match the app for every Plaid category", () => {
    expect(cases.length).toBeGreaterThan(200);
    for (const c of cases) {
      expect(automaticCategory(c.primary, c.detailed, c.outflow), JSON.stringify(c)).toBe(c.expected);
    }
  });

  it("hand edit, then first matching rule, then automatic; splits; pending edits carry over", () => {
    const amazon = txn("2026-12-03", 3000, { name: "AMZN Mktp US*2K4", pfcPrimary: "GENERAL_MERCHANDISE" });
    const posted = txn("2026-12-04", 500, { name: "Cafe", pendingTransactionId: "pend" });
    const split = txn("2026-12-05", 10000, { name: "Target" });
    const cz = new Categorizer(
      ids,
      [
        { pattern: "amzn", categoryId: "shopping", order: 1 },
        { pattern: "AMZN Mktp", categoryId: "gifts", order: 0 },
        { pattern: "nothing to do" },
        { pattern: "kroger", categoryId: "travel", accountId: "chk" },
      ],
      new Map([
        ["pend", { categoryId: "coffee" }],
        [split.id, { splits: [{ categoryId: "groceries", amountCents: 6000 }, { categoryId: "gone", amountCents: 4000 }] }],
      ]),
    );
    expect(cz.splits(amazon)).toEqual([{ categoryId: "gifts", amountCents: 3000 }]);
    expect(cz.splits(posted)[0].categoryId).toBe("coffee");
    expect(cz.splits(split)).toEqual([
      { categoryId: "groceries", amountCents: 6000 },
      { categoryId: "uncategorized", amountCents: 4000 },
    ]);
    // Account-only rule doesn't apply to the card.
    expect(cz.splits(grocery("2026-12-01", 100))[0].categoryId).toBe("groceries");
    expect(ruleMatches({ pattern: "starbucks" }, txn("2026-12-01", 5, { name: "SQ *SBUX", merchantName: "Starbucks" }))).toBe(true);
    expect(ruleMatches({ pattern: "sq", mode: "equals" }, txn("2026-12-01", 5, { name: "SQ *SBUX" }))).toBe(false);
    expect(ruleMatches({ pattern: "sq", mode: "startsWith" }, txn("2026-12-01", 5, { name: "SQ *SBUX" }))).toBe(true);
  });
});

describe("budget math, same as the app", () => {
  it("months", () => {
    expect(addMonths("2026-12", 1)).toBe("2027-01");
    expect(addMonths("2026-01", -1)).toBe("2025-12");
    expect(localMonth(new Date("2027-01-01T03:00:00Z"), -300)).toBe("2026-12"); // 10pm in New York
    expect(localMonth(new Date("2027-01-01T03:00:00Z"))).toBe("2027-01");
  });

  it("levels at 80% and 100%", () => {
    expect(level(0, 40000)).toBe(0);
    expect(level(31999, 40000)).toBe(0);
    expect(level(32000, 40000)).toBe(80);
    expect(level(40000, 40000)).toBe(100);
    expect(level(100, 0)).toBe(100);
    expect(level(-500, 40000)).toBe(0);
  });

  it("rollover carries unspent and overspent money", () => {
    const cz = new Categorizer(ids, [], new Map());
    const totals = monthTotals(cz, [
      grocery("2026-10-05", 30000),
      grocery("2026-11-05", 45000),
      grocery("2026-12-02", 20000),
      grocery("2026-12-03", -1000),
    ]);
    const b: BudgetDoc = { limitCents: 40000, rollover: true, since: "2026-10", carryInCents: 500 };
    // 500 + (400-300) + (400-450) = 550 dollars... in cents:
    expect(carryInto("groceries", b, totals, "2026-12")).toBe(500 + 10000 - 5000);
    expect(carryInto("groceries", { ...b, rollover: false }, totals, "2026-12")).toBe(0);
    const [c] = checkAll(new Map([["groceries", b]]), totals, "2026-12");
    expect(c).toEqual({ categoryId: "groceries", spentCents: 19000, availableCents: 45500, level: 0 });
  });

  it("alert wording", () => {
    expect(alertText("Groceries", { categoryId: "groceries", spentCents: 32800, availableCents: 40000, level: 80 })).toEqual({
      title: "Groceries: 82% of budget used",
      body: "$328 of $400 spent this month, $72 left.",
    });
    expect(alertText("Dining out", { categoryId: "dining", spentCents: 43000, availableCents: 40000, level: 100 })).toEqual({
      title: "Dining out is over budget",
      body: "$430 of $400 spent this month ($30 over).",
    });
  });
});
