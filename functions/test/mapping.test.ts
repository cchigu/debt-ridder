import { describe, expect, it } from "vitest";
import type { Plaid } from "plaid";

import { appType, cents, dayOfMonth, indexLiabilities, mapAccount, mapTransaction, purchaseApr } from "../src/mapping";

const account = (over: Partial<Plaid.AccountBase>): Plaid.AccountBase =>
  ({
    account_id: "acc",
    balances: { available: null, current: null, limit: null, iso_currency_code: "USD", unofficial_currency_code: null },
    mask: "0000",
    name: "Plaid Checking",
    official_name: "Plaid Gold Standard 0% Interest Checking",
    type: "depository",
    subtype: "checking",
    ...over,
  }) as Plaid.AccountBase;

const apr = (apr_type: string, apr_percentage: number) =>
  ({ apr_type, apr_percentage, balance_subject_to_apr: null, interest_charge_amount: null }) as Plaid.Apr;

describe("helpers", () => {
  it("cents round correctly", () => {
    expect(cents(19.99)).toBe(1999);
    expect(cents(0.1 + 0.2)).toBe(30);
    expect(cents(-4.55)).toBe(-455);
  });
  it("day of month", () => {
    expect(dayOfMonth("2027-01-15")).toBe(15);
    expect(dayOfMonth(null)).toBeNull();
    expect(dayOfMonth("junk")).toBeNull();
  });
  it("account types", () => {
    expect(appType("depository", "checking")).toBe("checking");
    expect(appType("depository", "savings")).toBe("savings");
    expect(appType("depository", "money market")).toBe("savings");
    expect(appType("credit", "credit card")).toBe("creditCard");
    expect(appType("loan", "auto")).toBe("autoLoan");
    expect(appType("loan", "consumer")).toBe("personalLoan");
    expect(appType("loan", "student")).toBe("otherLoan");
    expect(appType("investment", "401k")).toBe("investment");
    expect(appType("other", null)).toBeNull();
  });
  it("purchase APR beats others; falls back to highest ordinary", () => {
    expect(purchaseApr([apr("cash_apr", 29.99), apr("purchase_apr", 21.24)])).toBe(21.24);
    expect(purchaseApr([apr("cash_apr", 29.99), apr("balance_transfer_apr", 18)])).toBe(18);
    expect(purchaseApr([apr("special", 0)])).toBeNull();
    expect(purchaseApr([])).toBeNull();
  });
});

describe("mapAccount", () => {
  it("checking: balance only, never card fields", () => {
    const m = mapAccount(
      account({ balances: { available: 100, current: 110.5, limit: null, iso_currency_code: "USD", unofficial_currency_code: null } }),
      indexLiabilities(null),
      "First Platypus Bank",
      "item1",
    )!;
    expect(m.initial).toEqual({ name: "Plaid Checking", type: "checking", archived: false });
    expect(m.fields.balanceCents).toBe(11050);
    expect(m.fields.availableCents).toBe(10000);
    expect(m.fields.institution).toBe("First Platypus Bank");
    expect(m.fields.source).toBe("plaid");
    expect(m.fields.itemId).toBe("item1");
    expect(m.fields).not.toHaveProperty("apr");
    expect(m.plaidFields).toEqual(["balanceCents"]);
  });

  it("credit card with liabilities fills everything the bank sends", () => {
    const card = account({
      account_id: "card1",
      type: "credit",
      subtype: "credit card",
      name: "Plaid Credit Card",
      balances: { available: 6590, current: 410, limit: 7000, iso_currency_code: "USD", unofficial_currency_code: null },
    });
    const liabilities = indexLiabilities({
      credit: [
        {
          account_id: "card1",
          aprs: [apr("balance_transfer_apr", 15.24), apr("cash_apr", 28.45), apr("purchase_apr", 12.5), { ...apr("special", 0), balance_subject_to_apr: 1500.5 }],
          is_overdue: false,
          last_payment_amount: 168.25,
          last_payment_date: "2026-12-01",
          last_statement_issue_date: "2026-12-03",
          last_statement_balance: 1708.77,
          minimum_payment_amount: 20,
          next_payment_due_date: "2027-01-28",
        },
      ],
      mortgage: null,
      student: null,
    } as Plaid.LiabilitiesObject);
    const m = mapAccount(card, liabilities, "Bank", "item1")!;
    expect(m.initial.type).toBe("creditCard");
    expect(m.fields).toMatchObject({
      balanceCents: 41000,
      creditLimitCents: 700000,
      apr: 12.5,
      promoApr: 0,
      promoBalanceCents: 150050,
      minPaymentCents: 2000,
      dueDay: 28,
      statementCloseDay: 3,
      lastStatementBalanceCents: 170877,
      nextPaymentDueDate: "2027-01-28",
      isOverdue: false,
    });
    expect(m.plaidFields).toEqual(["apr", "balanceCents", "creditLimitCents", "dueDay", "minPaymentCents", "promoApr", "promoBalanceCents", "statementCloseDay"]);
    // Plaid never sends a promo end date or deferred-interest flag.
    expect(m.fields).not.toHaveProperty("promoEnds");
    expect(m.fields).not.toHaveProperty("deferredInterest");
  });

  it("card without liabilities: balance and limit only, typed fields kept", () => {
    const m = mapAccount(
      account({ type: "credit", subtype: "credit card", balances: { available: null, current: 50, limit: 1000, iso_currency_code: "USD", unofficial_currency_code: null } }),
      indexLiabilities(null),
      "Bank",
      "i",
    )!;
    expect(m.plaidFields).toEqual(["balanceCents", "creditLimitCents"]);
    expect(m.fields).not.toHaveProperty("apr");
    expect(m.fields).not.toHaveProperty("minPaymentCents");
  });

  it("auto loan from the generic loan liability", () => {
    const m = mapAccount(
      account({ account_id: "car", type: "loan", subtype: "auto", name: "Auto Loan", balances: { available: null, current: 14200.37, limit: null, iso_currency_code: "USD", unofficial_currency_code: null } }),
      indexLiabilities({
        credit: null,
        mortgage: null,
        student: null,
        loan: [
          {
            account_id: "car",
            interest_rate: { percentage: 6.9, type: "fixed" },
            next_payment_amount: 412.5,
            next_payment_due_date: "2027-01-09",
            payoff_amount: 14250,
            maturity_date: "2029-06-09",
          } as Plaid.LoanLiability,
        ],
      } as Plaid.LiabilitiesObject),
      "Bank",
      "i",
    )!;
    expect(m.initial.type).toBe("autoLoan");
    expect(m.fields).toMatchObject({ balanceCents: 1420037, apr: 6.9, minPaymentCents: 41250, dueDay: 9, payoffCents: 1425000 });
  });

  it("student loan", () => {
    const m = mapAccount(
      account({ account_id: "stu", type: "loan", subtype: "student", balances: { available: null, current: 65262, limit: null, iso_currency_code: "USD", unofficial_currency_code: null } }),
      indexLiabilities({
        credit: null,
        mortgage: null,
        student: [{ account_id: "stu", interest_rate_percentage: 5.25, minimum_payment_amount: 25, next_payment_due_date: "2027-01-15", is_overdue: false } as Plaid.StudentLoan],
      } as Plaid.LiabilitiesObject),
      "Bank",
      "i",
    )!;
    expect(m.fields).toMatchObject({ apr: 5.25, minPaymentCents: 2500, dueDay: 15 });
  });

  it("keeps investment accounts' value for net worth, without loan fields", () => {
    const m = mapAccount(
      account({
        type: "investment" as Plaid.AccountType,
        subtype: "ira" as Plaid.AccountSubtype,
        name: "IRA",
        balances: { available: null, current: 12345.67, limit: null, iso_currency_code: "USD", unofficial_currency_code: null },
      }),
      indexLiabilities(null),
      "B",
      "i",
    )!;
    expect(m.initial.type).toBe("investment");
    expect(m.fields.balanceCents).toBe(1234567);
    expect(m.fields.apr).toBeUndefined();
    expect(mapAccount(account({ type: "other" as Plaid.AccountType }), indexLiabilities(null), "B", "i")).toBeNull();
  });
});

describe("mapTransaction", () => {
  it("keeps Plaid's sign and the useful fields", () => {
    const t = mapTransaction(
      {
        transaction_id: "t1",
        account_id: "card1",
        amount: 89.4,
        iso_currency_code: "USD",
        unofficial_currency_code: null,
        date: "2026-12-18",
        authorized_date: "2026-12-17",
        name: "SparkFun",
        merchant_name: "SparkFun",
        logo_url: null,
        website: "sparkfun.com",
        pending: false,
        pending_transaction_id: null,
        personal_finance_category: { primary: "GENERAL_MERCHANDISE", detailed: "GENERAL_MERCHANDISE_ELECTRONICS" },
        payment_channel: "online",
      } as unknown as Plaid.Transaction,
      "item1",
    );
    expect(t).toMatchObject({
      accountId: "card1",
      itemId: "item1",
      amountCents: 8940,
      date: "2026-12-18",
      merchantName: "SparkFun",
      pfcPrimary: "GENERAL_MERCHANDISE",
      pending: false,
    });
    expect(mapTransaction({ amount: -1200, date: "2026-12-15", name: "Payroll", pending: false } as Plaid.Transaction, "i").amountCents).toBe(-120000);
  });
});
