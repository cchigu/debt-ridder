// Turns Plaid's accounts, liabilities and transactions into the documents the
// app reads. Pure functions, so they can be tested without Plaid or Firestore.
import type { Plaid } from "plaid";

/** The app's account types (lib/models/account.dart). */
export type AppAccountType =
  | "checking"
  | "savings"
  | "creditCard"
  | "personalLoan"
  | "autoLoan"
  | "otherLoan"
  | "investment";

/** Dollars to whole cents. */
export const cents = (dollars: number): number => Math.round(dollars * 100);

const optCents = (dollars: number | null | undefined): number | null =>
  dollars == null ? null : cents(dollars);

/** "2027-01-15" → 15. */
export function dayOfMonth(date: string | null | undefined): number | null {
  if (!date) return null;
  const day = Number(date.slice(8, 10));
  return Number.isInteger(day) && day >= 1 && day <= 31 ? day : null;
}

/**
 * Which app type a Plaid account becomes, or null for kinds the app doesn't
 * track ("other"). Investment accounts count toward net worth only.
 */
export function appType(type: string, subtype: string | null | undefined): AppAccountType | null {
  switch (type) {
    case "depository":
      return subtype === "checking" || subtype === "prepaid" || subtype === "paypal" || subtype === "cash management"
        ? "checking"
        : "savings";
    case "credit":
      return "creditCard";
    case "loan":
      if (subtype === "auto") return "autoLoan";
      if (subtype === "consumer" || subtype === "loan" || subtype === "line of credit") return "personalLoan";
      return "otherLoan"; // student, mortgage, home equity, ...
    case "investment":
      return "investment";
    default:
      return null;
  }
}

/** All of an Item's liabilities, by account id. */
export interface LiabilityIndex {
  credit: Map<string, Plaid.CreditCardLiability>;
  student: Map<string, Plaid.StudentLoan>;
  mortgage: Map<string, Plaid.MortgageLiability>;
  loan: Map<string, Plaid.LoanLiability>;
  lineOfCredit: Map<string, Plaid.LineOfCreditLiability>;
}

export function indexLiabilities(l: Plaid.LiabilitiesObject | null | undefined): LiabilityIndex {
  const by = <T extends { account_id: string | null }>(list: T[] | null | undefined) =>
    new Map((list ?? []).filter((x) => x.account_id).map((x) => [x.account_id as string, x]));
  return {
    credit: by(l?.credit),
    student: by(l?.student),
    mortgage: by(l?.mortgage),
    loan: by(l?.loan),
    lineOfCredit: by(l?.line_of_credit),
  };
}

/** The rate a card charges on purchases: the purchase APR, else the highest
 * ordinary one (not cash advance or penalty). */
export function purchaseApr(aprs: Plaid.Apr[] | null | undefined): number | null {
  const list = aprs ?? [];
  const purchase = list.find((a) => a.apr_type === "purchase_apr");
  if (purchase) return purchase.apr_percentage;
  const ordinary = list.filter((a) => a.apr_type !== "cash_apr" && a.apr_type !== "penalty_apr" && a.apr_type !== "special");
  return ordinary.length ? Math.max(...ordinary.map((a) => a.apr_percentage)) : null;
}

/** Fields the server fills on an account document. Fields Plaid doesn't send
 * are left out, so whatever the person typed for them stays. */
export interface MappedAccount {
  /** Written only when the account is first seen; the person may rename it
   * or change its type afterwards. */
  initial: { name: string; type: AppAccountType; archived: boolean };
  /** Written every sync. */
  fields: Record<string, unknown>;
  /** Which editable fields came from the bank, so the app can lock them. */
  plaidFields: string[];
}

export function mapAccount(
  account: Plaid.AccountBase,
  liabilities: LiabilityIndex,
  institutionName: string,
  itemId: string,
): MappedAccount | null {
  const type = appType(account.type, account.subtype);
  if (type == null) return null;
  const b = account.balances;
  const id = account.account_id;
  const f: Record<string, unknown> = {
    source: "plaid",
    itemId,
    institution: institutionName,
    mask: account.mask ?? "",
    plaidName: account.official_name || account.name,
    plaidType: account.type,
    plaidSubtype: account.subtype ?? null,
    availableCents: optCents(b.available),
  };
  const fromBank = new Set<string>();
  const put = (key: string, value: unknown) => {
    if (value === null || value === undefined) return;
    f[key] = value;
    fromBank.add(key);
  };

  // Cash: money in the account. Cards and loans: amount owed, positive.
  put("balanceCents", optCents(b.current ?? b.available));

  if (type === "creditCard") {
    put("creditLimitCents", optCents(b.limit));
    const c = liabilities.credit.get(id);
    if (c) {
      put("apr", purchaseApr(c.aprs));
      const special = c.aprs.find((a) => a.apr_type === "special");
      // Plaid says a promo rate exists but not when it ends; the person adds
      // the end date in the app.
      put("promoApr", special?.apr_percentage);
      // How much of the balance is on the promo rate (e.g. a balance transfer).
      put("promoBalanceCents", optCents(special?.balance_subject_to_apr));
      put("minPaymentCents", optCents(c.minimum_payment_amount));
      put("dueDay", dayOfMonth(c.next_payment_due_date));
      put("statementCloseDay", dayOfMonth(c.last_statement_issue_date));
      f.lastStatementBalanceCents = optCents(c.last_statement_balance);
      f.nextPaymentDueDate = c.next_payment_due_date ?? null;
      f.lastPaymentCents = optCents(c.last_payment_amount);
      f.lastPaymentDate = c.last_payment_date ?? null;
      f.isOverdue = c.is_overdue ?? null;
    }
  } else if (type !== "checking" && type !== "savings" && type !== "investment") {
    const student = liabilities.student.get(id);
    const mortgage = liabilities.mortgage.get(id);
    const loan = liabilities.loan.get(id);
    const loc = liabilities.lineOfCredit.get(id);
    if (student) {
      put("apr", student.interest_rate_percentage);
      put("minPaymentCents", optCents(student.minimum_payment_amount));
      put("dueDay", dayOfMonth(student.next_payment_due_date));
      f.nextPaymentDueDate = student.next_payment_due_date ?? null;
      f.isOverdue = student.is_overdue ?? null;
    } else if (mortgage) {
      put("apr", mortgage.interest_rate?.percentage);
      put("minPaymentCents", optCents(mortgage.next_monthly_payment));
      put("dueDay", dayOfMonth(mortgage.next_payment_due_date));
      f.nextPaymentDueDate = mortgage.next_payment_due_date ?? null;
      f.hasPrepaymentPenalty = mortgage.has_prepayment_penalty ?? null;
    } else if (loan) {
      put("apr", loan.interest_rate?.percentage);
      put("minPaymentCents", optCents(loan.next_payment_amount));
      put("dueDay", dayOfMonth(loan.next_payment_due_date));
      f.nextPaymentDueDate = loan.next_payment_due_date ?? null;
      f.payoffCents = optCents(loan.payoff_amount);
      f.maturityDate = loan.maturity_date ?? null;
      if (loan.principal_balance != null && b.current == null) put("balanceCents", cents(loan.principal_balance));
    } else if (loc) {
      put("apr", loc.interest_rate?.percentage ?? purchaseApr(loc.aprs));
      put("minPaymentCents", optCents(loc.minimum_payment_amount ?? loc.next_payment_amount));
      put("dueDay", dayOfMonth(loc.next_payment_due_date));
      f.nextPaymentDueDate = loc.next_payment_due_date ?? null;
    }
  }

  return {
    initial: { name: account.name || account.official_name || "Account", type, archived: false },
    fields: f,
    plaidFields: [...fromBank].sort(),
  };
}

/**
 * A transaction document. Amount keeps Plaid's sign: positive is money
 * leaving the account (a purchase), negative is money coming in.
 */
export function mapTransaction(t: Plaid.Transaction, itemId: string): Record<string, unknown> {
  return {
    accountId: t.account_id,
    itemId,
    amountCents: cents(t.amount),
    currency: t.iso_currency_code ?? t.unofficial_currency_code ?? "USD",
    date: t.date,
    authorizedDate: t.authorized_date ?? null,
    name: t.name,
    merchantName: t.merchant_name ?? null,
    logoUrl: t.logo_url ?? null,
    website: t.website ?? null,
    pending: t.pending,
    pendingTransactionId: t.pending_transaction_id ?? null,
    pfcPrimary: t.personal_finance_category?.primary ?? null,
    pfcDetailed: t.personal_finance_category?.detailed ?? null,
    pfcIconUrl: t.personal_finance_category_icon_url ?? null,
    paymentChannel: t.payment_channel ?? null,
  };
}
