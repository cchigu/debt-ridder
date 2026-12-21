// Checks that a webhook really came from Plaid: the Plaid-Verification header
// is an ES256 JWT, signed with a key Plaid publishes, over the body's SHA-256.
import { createHash, createPublicKey, timingSafeEqual, verify, type JsonWebKey, type KeyObject } from "node:crypto";

import { plaid } from "./plaid";

const keys = new Map<string, KeyObject>();

const b64url = (s: string) => Buffer.from(s, "base64url");

export async function verifyPlaidWebhook(jwt: string | undefined, rawBody: Buffer, now = Date.now()): Promise<boolean> {
  if (!jwt) return false;
  const parts = jwt.split(".");
  if (parts.length !== 3) return false;
  const [h, p, s] = parts;
  let header: { alg?: string; kid?: string };
  let payload: { iat?: number; request_body_sha256?: string };
  try {
    header = JSON.parse(b64url(h).toString("utf8"));
    payload = JSON.parse(b64url(p).toString("utf8"));
  } catch {
    return false;
  }
  if (header.alg !== "ES256" || !header.kid) return false;

  let key = keys.get(header.kid);
  if (!key) {
    const res = await plaid().webhook.getVerificationKey({ key_id: header.kid });
    const jwk = res.key;
    if (jwk.expired_at != null) return false;
    key = createPublicKey({ key: { kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y } as JsonWebKey, format: "jwk" });
    keys.set(header.kid, key);
  }

  const signed = verify("sha256", Buffer.from(`${h}.${p}`), { key, dsaEncoding: "ieee-p1363" }, b64url(s));
  if (!signed) return false;

  // Reject replays: Plaid's token is fresh for 5 minutes.
  if (typeof payload.iat !== "number" || now / 1000 - payload.iat > 5 * 60) return false;

  const actual = createHash("sha256").update(rawBody).digest("hex");
  const claimed = payload.request_body_sha256 ?? "";
  return claimed.length === actual.length && timingSafeEqual(Buffer.from(claimed), Buffer.from(actual));
}
