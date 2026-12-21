// Going live: rules for duplicate logins and for clearing Sandbox test data.

/** A connection as stored in users/{uid}/items. */
export interface StoredItem {
  institutionId?: string | null;
  institutionName?: string;
  environment?: string;
}

/** The connection already linked at [institutionId] in [env], if any. On the
 * Trial plan every exchanged token uses one of 10 lifetime slots, so a second
 * login at the same bank is stopped before the exchange unless the person
 * says it's a different login. */
export function duplicateOf(
  items: StoredItem[],
  institutionId: string | null | undefined,
  env: string,
): StoredItem | undefined {
  if (!institutionId) return undefined;
  return items.find((i) => i.institutionId === institutionId && (i.environment ?? "sandbox") === env);
}

/** Whether a stored connection belongs to [env] (old ones without a field
 * were all made in Sandbox). */
export const inEnvironment = (item: StoredItem, env: string) => (item.environment ?? "sandbox") === env;

/** Collections under users/{uid} that are built from linked-bank data and go
 * away with the test banks. Kept: categories, rules, budgets, prefs, credit
 * scores, accounts typed in by hand and bills added by hand. */
export const TEST_DATA_COLLECTIONS = ["netWorth", "txnEdits", "incomeSources", "budgetAlerts", "priceAlerts"];

/** Bill changes are kept only for bills added by hand. */
export const keepBill = (id: string) => id.startsWith("manual_");
