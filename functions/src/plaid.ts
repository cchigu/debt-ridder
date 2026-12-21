import { defineSecret, defineString } from "firebase-functions/params";
import { PlaidClient, PlaidEnvironment, PlaidError } from "plaid";

/** Set by the owner with `firebase functions:secrets:set`. Never in the repo. */
export const PLAID_CLIENT_ID = defineSecret("PLAID_CLIENT_ID");
export const PLAID_SECRET = defineSecret("PLAID_SECRET");

/** "sandbox" (fake banks) or "production" (real ones). In .env.debt-ridder. */
export const PLAID_ENV = defineString("PLAID_ENV", { default: "sandbox" });

export const plaidSecrets = [PLAID_CLIENT_ID, PLAID_SECRET];

let client: PlaidClient | undefined;

export function plaid(): PlaidClient {
  client ??= new PlaidClient({
    environment: PLAID_ENV.value() === "production" ? PlaidEnvironment.Production : PlaidEnvironment.Sandbox,
    clientId: PLAID_CLIENT_ID.value(),
    secret: PLAID_SECRET.value(),
    maxRetries: 2,
    timeoutInSeconds: 60,
  });
  return client;
}

/** Plaid's error code ("ITEM_LOGIN_REQUIRED", ...) from a thrown error, if any. */
export function plaidErrorCode(e: unknown): string | undefined {
  if (e instanceof PlaidError) {
    const body = e.body as { error_code?: string } | undefined;
    return body?.error_code;
  }
  return undefined;
}

/** A message safe to log or show: never includes request headers (which hold
 * the secret). */
export function describePlaidError(e: unknown): string {
  if (e instanceof PlaidError) {
    const body = e.body as { error_code?: string; error_message?: string } | undefined;
    return `${body?.error_code ?? e.statusCode ?? "PLAID_ERROR"}: ${body?.error_message ?? e.message}`;
  }
  return e instanceof Error ? e.message : String(e);
}
