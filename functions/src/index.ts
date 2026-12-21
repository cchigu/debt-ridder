// Debt Ridder's server: the only place that talks to Plaid. The app calls the
// callable functions below; Plaid calls plaidWebhook when data changes.
import { initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";
import * as logger from "firebase-functions/logger";
import { FieldValue } from "firebase-admin/firestore";
import { HttpsError, onCall, onRequest, type CallableRequest } from "firebase-functions/v2/https";

import { describePlaidError, plaid, plaidErrorCode, plaidSecrets, PLAID_ENV } from "./plaid";
import { db, deleteItemData, secretItemRef, statusForError, syncItem, userItemRef } from "./sync";
import { notify } from "./budgets";
import { verifyPlaidWebhook } from "./webhookVerify";
import { duplicateOf, inEnvironment, keepBill, TEST_DATA_COLLECTIONS, type StoredItem } from "./cleanup";

initializeApp();
setGlobalOptions({ region: "us-central1", maxInstances: 3, memory: "512MiB" });

const ANDROID_PACKAGE = "com.cchigu.debt_ridder";
const callOpts = { secrets: plaidSecrets, timeoutSeconds: 300 };

function requireUid(req: CallableRequest): string {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  return uid;
}

/** The signed-in user's Item, or an error if it's someone else's. */
async function ownItem(uid: string, itemId: unknown) {
  if (typeof itemId !== "string" || !itemId) throw new HttpsError("invalid-argument", "Missing itemId.");
  const item = (await secretItemRef(itemId).get()).data();
  if (!item || item.uid !== uid) throw new HttpsError("not-found", "That connection doesn't exist.");
  return item;
}

function webhookUrl(): string {
  const project = process.env.GCLOUD_PROJECT ?? JSON.parse(process.env.FIREBASE_CONFIG ?? "{}").projectId;
  return `https://us-central1-${project}.cloudfunctions.net/plaidWebhook`;
}

/** Bank logins linked so far in the current Plaid environment. Removing one
 * doesn't lower this: on Plaid's free plan the slot stays used. */
async function loginsUsed(uid: string): Promise<number> {
  const user = (await db().collection("users").doc(uid).get()).data();
  return Number(user?.plaidLoginsLinked?.[PLAID_ENV.value()] ?? 0);
}

function toHttpsError(e: unknown): HttpsError {
  if (e instanceof HttpsError) return e;
  logger.error("plaid call failed", { error: describePlaidError(e) });
  return new HttpsError("internal", describePlaidError(e), { plaidErrorCode: plaidErrorCode(e) ?? null });
}

/**
 * A token for Plaid Link on the phone. With itemId: update mode, to fix a
 * login or add newly opened accounts without using another Item slot.
 */
export const createLinkToken = onCall(callOpts, async (req) => {
  const uid = requireUid(req);
  const data = (req.data ?? {}) as { itemId?: string; newAccounts?: boolean };
  const base = {
    client_name: "Debt Ridder",
    language: "en",
    country_codes: ["US" as const],
    user: { client_user_id: uid },
    webhook: webhookUrl(),
    android_package_name: ANDROID_PACKAGE,
  };
  try {
    if (data.itemId) {
      const item = await ownItem(uid, data.itemId);
      const res = await plaid().link.createToken({
        ...base,
        access_token: item.accessToken,
        update: data.newAccounts ? { account_selection_enabled: true } : undefined,
      });
      return { linkToken: res.link_token, environment: PLAID_ENV.value(), loginsUsed: await loginsUsed(uid) };
    }
    const res = await plaid().link.createToken({
      ...base,
      products: ["transactions"],
      required_if_supported_products: ["liabilities"],
      transactions: { days_requested: 730 },
    });
    return { linkToken: res.link_token, environment: PLAID_ENV.value(), loginsUsed: await loginsUsed(uid) };
  } catch (e) {
    throw toHttpsError(e);
  }
});

async function storedItems(uid: string): Promise<{ id: string; data: StoredItem }[]> {
  const snap = await db().collection("users").doc(uid).collection("items").get();
  return snap.docs.map((d) => ({ id: d.id, data: d.data() as StoredItem }));
}

/** After Link succeeds: trade its one-time token for a permanent one, kept
 * only on the server, then pull in the accounts. A bank that's already
 * linked is refused before the trade (which is what uses a slot), unless
 * allowDuplicate says it's a different login. */
export const exchangePublicToken = onCall(callOpts, async (req) => {
  const uid = requireUid(req);
  const { publicToken, institutionId, allowDuplicate } = (req.data ?? {}) as {
    publicToken?: string;
    institutionId?: string;
    allowDuplicate?: boolean;
  };
  if (!publicToken) throw new HttpsError("invalid-argument", "Missing publicToken.");
  if (!allowDuplicate) {
    const dup = duplicateOf(
      (await storedItems(uid)).map((i) => i.data),
      institutionId,
      PLAID_ENV.value(),
    );
    if (dup) {
      throw new HttpsError("already-exists", `${dup.institutionName ?? "That bank"} is already linked.`, {
        duplicate: true,
        institutionName: dup.institutionName ?? null,
      });
    }
  }
  try {
    const client = plaid();
    const { access_token, item_id } = await client.item.exchangePublicToken({ public_token: publicToken });
    const { item } = await client.item.get({ access_token });
    let institutionName = item.institution_name ?? "";
    if (!institutionName && item.institution_id) {
      const inst = await client.institutions.getById({ institution_id: item.institution_id, country_codes: ["US"] });
      institutionName = inst.institution.name;
    }
    institutionName ||= "Bank";

    await secretItemRef(item_id).set({ uid, accessToken: access_token, institutionName });
    await db()
      .collection("users")
      .doc(uid)
      .set({ plaidLoginsLinked: { [PLAID_ENV.value()]: FieldValue.increment(1) } }, { merge: true });
    await userItemRef(uid, item_id).set({
      institutionName,
      institutionId: item.institution_id ?? null,
      environment: PLAID_ENV.value(),
      status: "ok",
      createdAt: Date.now(),
    });
    await syncItem(item_id);
    return { itemId: item_id, institutionName };
  } catch (e) {
    throw toHttpsError(e);
  }
});

/** Pull to refresh: re-sync every connection the user has, or just one. */
export const refreshItems = onCall(callOpts, async (req) => {
  const uid = requireUid(req);
  const { itemId } = (req.data ?? {}) as { itemId?: string };
  // Only connections made in the current environment: Sandbox ones can't be
  // read with Production keys.
  const ids = itemId
    ? [(await ownItem(uid, itemId)) && itemId]
    : (await storedItems(uid)).filter((i) => inEnvironment(i.data, PLAID_ENV.value())).map((i) => i.id);
  const results = await Promise.allSettled(ids.map((id) => syncItem(id)));
  const failed = results.filter((r) => r.status === "rejected").length;
  return { items: ids.length, failed };
});

/** Disconnects a bank and deletes its accounts and transactions here. On
 * Plaid's free plan this does NOT give the Item slot back. */
export const removeItem = onCall(callOpts, async (req) => {
  const uid = requireUid(req);
  const { itemId } = (req.data ?? {}) as { itemId?: string };
  const item = await ownItem(uid, itemId);
  try {
    await plaid().item.remove({ access_token: item.accessToken });
  } catch (e) {
    // Already gone at Plaid: still clean up here.
    logger.warn("item remove failed", { itemId, error: describePlaidError(e) });
  }
  await deleteItemData(uid, itemId!);
  await secretItemRef(itemId!).delete();
  await userItemRef(uid, itemId!).delete();
  return { removed: true };
});

/** Before going live: removes every Sandbox (test) connection with its
 * accounts and transactions, and the data built from them (see
 * TEST_DATA_COLLECTIONS). Settings, categories, rules, budgets, credit scores
 * and things typed in by hand stay. */
export const clearTestData = onCall(callOpts, async (req) => {
  const uid = requireUid(req);
  const user = db().collection("users").doc(uid);
  const test = (await storedItems(uid)).filter((i) => inEnvironment(i.data, "sandbox"));
  for (const { id } of test) {
    const secret = (await secretItemRef(id).get()).data();
    if (secret?.accessToken && PLAID_ENV.value() === "sandbox") {
      try {
        await plaid().item.remove({ access_token: secret.accessToken });
      } catch (e) {
        logger.warn("test item remove failed", { itemId: id, error: describePlaidError(e) });
      }
    }
    await deleteItemData(uid, id);
    await secretItemRef(id).delete();
    await userItemRef(uid, id).delete();
  }
  let docs = 0;
  for (const name of [...TEST_DATA_COLLECTIONS, "bills"]) {
    const snap = await user.collection(name).get();
    const gone = snap.docs.filter((d) => name !== "bills" || !keepBill(d.id));
    for (let i = 0; i < gone.length; i += 450) {
      const batch = db().batch();
      gone.slice(i, i + 450).forEach((d) => batch.delete(d.ref));
      await batch.commit();
    }
    docs += gone.length;
  }
  return { connections: test.length, docs };
});

const TRANSACTION_UPDATE_CODES = new Set([
  "SYNC_UPDATES_AVAILABLE",
  "INITIAL_UPDATE",
  "HISTORICAL_UPDATE",
  "DEFAULT_UPDATE",
  "TRANSACTIONS_REMOVED",
]);

/** Plaid tells us when there's new data or a login broke. */
export const plaidWebhook = onRequest({ secrets: plaidSecrets, timeoutSeconds: 300 }, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("POST only");
    return;
  }
  const ok = await verifyPlaidWebhook(req.header("plaid-verification"), req.rawBody).catch((e) => {
    logger.warn("webhook verification error", { error: describePlaidError(e) });
    return false;
  });
  if (!ok) {
    res.status(401).send("bad signature");
    return;
  }

  const body = req.body as {
    webhook_type?: string;
    webhook_code?: string;
    item_id?: string;
    error?: { error_code?: string; error_message?: string } | null;
  };
  const { webhook_type: type, webhook_code: code, item_id: itemId } = body;
  logger.info("webhook", { type, code, itemId });
  if (!itemId) {
    res.status(200).send("ok");
    return;
  }
  const item = (await secretItemRef(itemId).get()).data();
  if (!item) {
    res.status(200).send("unknown item");
    return;
  }
  const userItem = userItemRef(item.uid, itemId);

  try {
    // SYNC_UPDATES_AVAILABLE is the main signal; Plaid also sends the older
    // update codes (seen in Sandbox), so sync on those too. A second sync
    // waits for the running one, so duplicates are harmless.
    if (type === "TRANSACTIONS" && TRANSACTION_UPDATE_CODES.has(code ?? "")) {
      await syncItem(itemId, { accounts: true, transactions: true });
    } else if (type === "LIABILITIES" && code === "DEFAULT_UPDATE") {
      await syncItem(itemId, { accounts: true, liabilities: true });
    } else if (type === "ITEM") {
      switch (code) {
        case "ERROR":
          await userItem.set(
            {
              status: statusForError(body.error?.error_code),
              errorCode: body.error?.error_code ?? null,
              errorMessage: body.error?.error_message ?? null,
            },
            { merge: true },
          );
          break;
        case "LOGIN_REPAIRED":
          await userItem.set({ status: "ok", errorCode: null, errorMessage: null }, { merge: true });
          await syncItem(itemId);
          break;
        case "PENDING_EXPIRATION":
        case "PENDING_DISCONNECT":
          await userItem.set({ status: "expiring" }, { merge: true });
          break;
        case "USER_PERMISSION_REVOKED":
        case "USER_ACCOUNT_REVOKED":
          await userItem.set({ status: "revoked" }, { merge: true });
          break;
        case "NEW_ACCOUNTS_AVAILABLE":
          await userItem.set({ newAccountsAvailable: true }, { merge: true });
          break;
      }
    }
  } catch (e) {
    logger.error("webhook handling failed", { itemId, type, code, error: describePlaidError(e) });
  }
  // Always 200 once verified, so Plaid doesn't retry for our own errors.
  res.status(200).send("ok");
});

/** Sends a sample budget alert to the person's phones, to check they arrive. */
export const sendTestAlert = onCall({ timeoutSeconds: 60 }, async (req) => {
  const uid = requireUid(req);
  const phones = await notify(uid, [
    {
      title: "Debt Ridder alerts are on",
      body: "You'll get a note like this when a budget reaches 80% or 100%.",
      tag: "test",
    },
  ]);
  return { phones };
});
