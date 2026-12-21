import { describe, expect, it } from "vitest";

import { duplicateOf, inEnvironment, keepBill, TEST_DATA_COLLECTIONS } from "../src/cleanup";

describe("duplicate logins", () => {
  const items = [
    { institutionId: "ins_3", institutionName: "Chase", environment: "production" },
    { institutionId: "ins_5", institutionName: "Citi", environment: "sandbox" },
    { institutionId: "ins_9", institutionName: "Old test bank" },
  ];

  it("finds the same bank in the same environment", () => {
    expect(duplicateOf(items, "ins_3", "production")?.institutionName).toBe("Chase");
  });

  it("ignores test banks once live, and banks not linked yet", () => {
    expect(duplicateOf(items, "ins_5", "production")).toBeUndefined();
    expect(duplicateOf(items, "ins_1", "production")).toBeUndefined();
    expect(duplicateOf(items, null, "production")).toBeUndefined();
  });

  it("treats connections without an environment as Sandbox", () => {
    expect(duplicateOf(items, "ins_9", "sandbox")?.institutionName).toBe("Old test bank");
    expect(inEnvironment(items[2], "sandbox")).toBe(true);
    expect(inEnvironment(items[2], "production")).toBe(false);
  });
});

describe("clearing test data", () => {
  it("keeps bills added by hand and never touches typed-in data", () => {
    expect(keepBill("manual_rent")).toBe(true);
    expect(keepBill("netflix")).toBe(false);
    for (const kept of ["categories", "rules", "budgets", "creditScores", "accounts", "devices"]) {
      expect(TEST_DATA_COLLECTIONS).not.toContain(kept);
    }
  });
});
