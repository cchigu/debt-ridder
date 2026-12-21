import { createHash, generateKeyPairSync, sign } from "node:crypto";
import { beforeEach, describe, expect, it, vi } from "vitest";

const { publicKey, privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const jwk = publicKey.export({ format: "jwk" });

vi.mock("../src/plaid", () => ({
  plaid: () => ({
    webhook: {
      getVerificationKey: async () => ({ key: { ...jwk, kid: "k1", alg: "ES256", use: "sig", created_at: 0, expired_at: null } }),
    },
  }),
}));

const { verifyPlaidWebhook } = await import("../src/webhookVerify");

const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");

function token(body: Buffer, iat: number, kid = "k1") {
  const h = enc({ alg: "ES256", kid, typ: "JWT" });
  const p = enc({ iat, request_body_sha256: createHash("sha256").update(body).digest("hex") });
  const s = sign("sha256", Buffer.from(`${h}.${p}`), { key: privateKey, dsaEncoding: "ieee-p1363" }).toString("base64url");
  return `${h}.${p}.${s}`;
}

describe("verifyPlaidWebhook", () => {
  const body = Buffer.from('{"webhook_type":"TRANSACTIONS","webhook_code":"SYNC_UPDATES_AVAILABLE"}');
  const now = 1_800_000_000_000;
  beforeEach(() => vi.clearAllMocks());

  it("accepts a fresh, correctly signed webhook", async () => {
    expect(await verifyPlaidWebhook(token(body, now / 1000 - 10), body, now)).toBe(true);
  });
  it("rejects a changed body", async () => {
    expect(await verifyPlaidWebhook(token(body, now / 1000), Buffer.from("{}"), now)).toBe(false);
  });
  it("rejects an old one (replay)", async () => {
    expect(await verifyPlaidWebhook(token(body, now / 1000 - 600), body, now)).toBe(false);
  });
  it("rejects a forged signature and missing headers", async () => {
    const t = token(body, now / 1000).split(".");
    const forged = `${t[0]}.${t[1]}.${Buffer.alloc(64).toString("base64url")}`;
    expect(await verifyPlaidWebhook(forged, body, now)).toBe(false);
    expect(await verifyPlaidWebhook(undefined, body, now)).toBe(false);
    expect(await verifyPlaidWebhook("a.b", body, now)).toBe(false);
  });
});
