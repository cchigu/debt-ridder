// Copies one Plaid Item (one bank login) into the owner's Firestore data.
import { FieldValue, getFirestore, type DocumentReference, type WriteBatch } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";

import type { Plaid } from "plaid";

import { checkPrices } from "./bills";
import { checkBudgets } from "./budgets";
import { indexLiabilities, mapAccount, mapTransaction, type LiabilityIndex } from "./mapping";
import { describePlaidError, plaid, plaidErrorCode } from "./plaid";

export const db = () => getFirestore();

/**
 * plaidItems/{itemId}: the server-only half of an Item, holding its access
 * token. Firestore rules deny every client access to it.
 */
export interface SecretItem {
  uid: string;
  accessToken: string;
  cursor?: string;
  institutionName: string;
  /** Set while a sync runs, so two can't run at once. */
  lockedUntil?: number;
  /** Another sync was asked for while one ran: run again when done. */
  again?: boolean;
}

export const secretItemRef = (itemId: string) =>
  db().collection("plaidItems").doc(itemId) as DocumentReference<SecretItem>;

/** users/{uid}/items/{itemId}: what the app shows about a connection. */
export const userItemRef = (uid: string, itemId: string) =>
  db().collection("users").doc(uid).collection("items").doc(itemId);

const accountsCol = (uid: string) => db().collection("users").doc(uid).collection("accounts");
const transactionsCol = (uid: string) => db().collection("users").doc(uid).collection("transactions");

/** Item states the app understands. */
export type ItemStatus = "ok" | "login_required" | "expiring" | "revoked" | "error";

export function statusForError(code: string | undefined): ItemStatus {
  switch (code) {
    case "ITEM_LOGIN_REQUIRED":
    case "INVALID_CREDENTIALS":
    case "INVALID_MFA":
    case "ITEM_LOCKED":
    case "USER_SETUP_REQUIRED":
    case "MFA_NOT_SUPPORTED":
    case "NO_ACCOUNTS":
    case "INSUFFICIENT_CREDENTIALS":
      return "login_required";
    case "ACCESS_NOT_GRANTED":
    case "ITEM_NOT_FOUND":
    case "USER_PERMISSION_REVOKED":
      return "revoked";
    default:
      return "error";
  }
}

/** What to refresh. */
export interface SyncParts {
  accounts?: boolean;
  liabilities?: boolean;
  transactions?: boolean;
}

const ALL: SyncParts = { accounts: true, liabilities: true, transactions: true };
const LOCK_MS = 4 * 60 * 1000;

/**
 * Syncs an Item, unless another sync of it is running; then that one runs
 * again when it finishes, so nothing is missed.
 */
export async function syncItem(itemId: string, parts: SyncParts = ALL): Promise<void> {
  const ref = secretItemRef(itemId);
  const got = await db().runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const item = snap.data();
    if (!item) return null;
    if ((item.lockedUntil ?? 0) > Date.now()) {
      tx.update(ref, { again: true });
      return null;
    }
    tx.update(ref, { lockedUntil: Date.now() + LOCK_MS, again: false });
    return item;
  });
  if (!got) return;

  let item: SecretItem = got;
  try {
    for (let round = 0; round < 3; round++) {
      await syncOnce(itemId, item, round === 0 ? parts : ALL);
      const fresh = (await ref.get()).data();
      if (!fresh?.again) break;
      await ref.update({ again: false, lockedUntil: Date.now() + LOCK_MS });
      item = fresh;
    }
  } finally {
    await ref.update({ lockedUntil: 0 }).catch(() => undefined);
  }
}

async function syncOnce(itemId: string, item: SecretItem, parts: SyncParts): Promise<void> {
  const { uid, accessToken } = item;
  try {
    if (parts.accounts || parts.liabilities) await syncAccounts(uid, itemId, item.institutionName, accessToken);
    const changed = parts.transactions ? await syncTransactions(uid, itemId, item) : 0;
    await userItemRef(uid, itemId).set(
      { status: "ok", errorCode: null, errorMessage: null, lastSyncedAt: Date.now() },
      { merge: true },
    );
    if (changed > 0) {
      // Never let an alert problem mark the bank connection as broken.
      await checkBudgets(uid).catch((e) => logger.warn("budget alerts failed", { uid, error: String(e) }));
      await checkPrices(uid).catch((e) => logger.warn("price alerts failed", { uid, error: String(e) }));
    }
  } catch (e) {
    const code = plaidErrorCode(e);
    logger.warn("sync failed", { itemId, error: describePlaidError(e) });
    await userItemRef(uid, itemId).set(
      { status: statusForError(code), errorCode: code ?? null, errorMessage: describePlaidError(e) },
      { merge: true },
    );
    if (!code) throw e;
  }
}

/** Accounts with balances, plus card and loan details where the bank has them. */
async function syncAccounts(uid: string, itemId: string, institutionName: string, accessToken: string) {
  const client = plaid();
  const { accounts, item } = await client.accounts.get({ access_token: accessToken });

  let liabilities: LiabilityIndex = indexLiabilities(null);
  const hasLiabilities = [...(item.products ?? []), ...(item.consented_products ?? [])].includes("liabilities");
  if (hasLiabilities && accounts.some((a) => a.type === "credit" || a.type === "loan")) {
    try {
      const res = await client.liabilities.get({ access_token: accessToken });
      liabilities = indexLiabilities(res.liabilities);
    } catch (e) {
      // Some banks don't share these; balances still sync.
      logger.info("no liabilities", { itemId, error: describePlaidError(e) });
    }
  }
  await writeAccounts(uid, itemId, institutionName, accounts, liabilities);
}

async function writeAccounts(
  uid: string,
  itemId: string,
  institutionName: string,
  accounts: Plaid.AccountBase[],
  liabilities: LiabilityIndex,
) {
  const col = accountsCol(uid);
  const mapped = accounts
    .map((a) => ({ id: a.account_id, m: mapAccount(a, liabilities, institutionName, itemId) }))
    .filter((x): x is { id: string; m: NonNullable<typeof x.m> } => x.m != null);
  if (!mapped.length) return;
  const existing = await db().getAll(...mapped.map((x) => col.doc(x.id)));
  const exists = new Set(existing.filter((s) => s.exists).map((s) => s.id));
  const batch = db().batch();
  for (const { id, m } of mapped) {
    batch.set(
      col.doc(id),
      {
        ...(exists.has(id) ? {} : m.initial),
        ...m.fields,
        plaidFields: m.plaidFields,
        updatedAt: Date.now(),
      },
      { merge: true },
    );
  }
  batch.set(
    userItemRef(uid, itemId),
    { accountIds: mapped.map((x) => x.id) },
    { merge: true },
  );
  await batch.commit();
}

/** New, changed and removed transactions since the saved cursor. */
/** Returns how many transactions were added, changed or removed. */
async function syncTransactions(uid: string, itemId: string, item: SecretItem): Promise<number> {
  const client = plaid();
  const startCursor = item.cursor;
  for (let attempt = 0; attempt < 3; attempt++) {
    const added: Plaid.Transaction[] = [];
    const modified: Plaid.Transaction[] = [];
    const removed: Plaid.RemovedTransaction[] = [];
    let cursor = startCursor;
    let status: string | undefined;
    try {
      let more = true;
      while (more) {
        const page = await client.transactions.sync({
          access_token: item.accessToken,
          cursor,
          count: 500,
        });
        added.push(...page.added);
        modified.push(...page.modified);
        removed.push(...page.removed);
        cursor = page.next_cursor;
        more = page.has_more;
        status = page.transactions_update_status;
      }
    } catch (e) {
      // The bank changed data mid-way: start the whole pass over.
      if (plaidErrorCode(e) === "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION") continue;
      throw e;
    }

    const col = transactionsCol(uid);
    const writes: ((b: WriteBatch) => void)[] = [
      ...[...added, ...modified].map((t) => (b: WriteBatch) =>
        b.set(col.doc(t.transaction_id), { ...mapTransaction(t, itemId), updatedAt: Date.now() }, { merge: true }),
      ),
      ...removed.map((r) => (b: WriteBatch) => b.delete(col.doc(r.transaction_id))),
    ];
    for (let i = 0; i < writes.length; i += 450) {
      const batch = db().batch();
      for (const w of writes.slice(i, i + 450)) w(batch);
      await batch.commit();
    }
    // Save the cursor only after the data is written, so a crash re-fetches.
    await secretItemRef(itemId).update({ cursor: cursor ?? FieldValue.delete() });
    await userItemRef(uid, itemId).set(
      { transactionsStatus: status ?? null, lastTransactionsSyncAt: Date.now() },
      { merge: true },
    );
    logger.info("transactions synced", { itemId, added: added.length, modified: modified.length, removed: removed.length });
    return added.length + modified.length + removed.length;
  }
  throw new Error("Transactions kept changing during sync; will retry on the next update.");
}

/** Deletes an Item's accounts and transactions from the owner's data. */
export async function deleteItemData(uid: string, itemId: string): Promise<void> {
  for (const col of [accountsCol(uid), transactionsCol(uid)]) {
    for (;;) {
      const snap = await col.where("itemId", "==", itemId).limit(450).get();
      if (snap.empty) break;
      const batch = db().batch();
      snap.docs.forEach((d) => batch.delete(d.ref));
      await batch.commit();
    }
  }
}
