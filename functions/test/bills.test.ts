import { describe, expect, it } from "vitest";

import cases from "./bill_cases.json";
import { detectCycle, findIncreases, merchantKey, priceChange, priceText } from "../src/bills";
import { Categorizer, type Txn } from "../src/budgets";

describe("same answers as the app", () => {
  it.each(cases.keys)("merchant key of $title", ({ title, key }) => {
    expect(merchantKey(title)).toBe(key);
  });
  it.each(cases.cycles)("cycle of %#", ({ dates, cycle }) => {
    expect(detectCycle(dates)).toBe(cycle);
  });
  it.each(cases.prices)("price change %#", ({ amounts, change }) => {
    expect(priceChange(amounts)).toEqual(change);
  });
});

describe("price increases after a sync", () => {
  const groups = new Map([
    ["entertainment", "lifestyle"],
    ["subscriptions", "lifestyle"],
    ["groceries", "essentials"],
    ["transfer", "transfers"],
    ["uncategorized", "other"],
  ]);
  const cz = new Categorizer(new Set(groups.keys()), [], new Map([["n5", { rename: "Netflix" }]]));
  let n = 0;
  const txn = (date: string, cents: number, name = "NETFLIX.COM CA", extra: Partial<Txn> = {}): Txn => ({
    id: `t${n++}`,
    accountId: "visa",
    amountCents: cents,
    date,
    name,
    pfcPrimary: "ENTERTAINMENT",
    pfcDetailed: "ENTERTAINMENT_TV_AND_MOVIES",
    ...extra,
  });
  const netflix = [
    txn("2026-08-05", 1549),
    txn("2026-09-05", 1549),
    txn("2026-10-05", 1549),
    txn("2026-11-05", 1549),
    { ...txn("2026-12-05", 1799, "NFLX DIGITAL"), id: "n5" }, // renamed by the person
  ];

  it("finds a recurring charge that went up", () => {
    const found = findIncreases(cz, groups, netflix, new Set(), "2026-12-01");
    expect(found).toEqual([{ key: "netflix", name: "Netflix", date: "2026-12-05", from: 1549, to: 1799 }]);
    expect(priceText(found[0])).toEqual({
      title: "Netflix went up $2.50",
      body: "Charged $17.99, was $15.49. Still worth it? Add it to your cancel list in Debt Ridder.",
    });
  });

  it("not when it's old news, ignored, pending, cheaper or not spending", () => {
    expect(findIncreases(cz, groups, netflix, new Set(), "2026-12-10")).toEqual([]);
    expect(findIncreases(cz, groups, netflix, new Set(["netflix"]), "2026-12-01")).toEqual([]);
    const pending = [...netflix.slice(0, 4), { ...netflix[4], pending: true }];
    expect(findIncreases(cz, groups, pending as Txn[], new Set(), "2026-12-01")).toEqual([]);
    const cheaper = [...netflix.slice(0, 4), txn("2026-12-05", 999)];
    expect(findIncreases(cz, groups, cheaper, new Set(), "2026-12-01")).toEqual([]);
    const transfers = netflix.map((t) => ({ ...t, pfcPrimary: "TRANSFER_OUT", pfcDetailed: "TRANSFER_OUT_ACCOUNT_TRANSFER" }));
    expect(findIncreases(cz, groups, transfers, new Set(), "2026-12-01")).toEqual([]);
  });

  it("not for shopping that isn't on a schedule", () => {
    const shop = ["2026-11-02", "2026-11-09", "2026-11-28", "2026-12-04"].map((d, i) =>
      txn(d, [5000, 5000, 5000, 8000][i], "TRADER JOES", { pfcPrimary: "FOOD_AND_DRINK", pfcDetailed: "FOOD_AND_DRINK_GROCERIES" }),
    );
    expect(findIncreases(cz, groups, shop, new Set(), "2026-12-01")).toEqual([]);
  });
});
