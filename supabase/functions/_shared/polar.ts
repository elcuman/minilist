// Polar (polar.sh) helpers shared by polar-checkout and polar-webhook.
// Polar is the Merchant of Record: it charges the customer and handles sales tax.

export const POLAR_VERSION = "2026-10";

export function polarBase(server = Deno.env.get("POLAR_SERVER") ?? "sandbox"): string {
  return server === "production" ? "https://api.polar.sh" : "https://sandbox-api.polar.sh";
}

const te = new TextEncoder();

function b64decode(s: string): Uint8Array {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function b64encode(buf: ArrayBuffer): string {
  let s = "";
  for (const b of new Uint8Array(buf)) s += String.fromCharCode(b);
  return btoa(s);
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

// Candidate HMAC keys for a Polar webhook secret.
// - Secrets created on or after 8 Sep 2026 follow Standard Webhooks: key = base64-decoded part after "whsec_".
// - Older secrets use Polar's original HMAC: key = UTF-8 bytes of the whole secret string.
// Trying both is what Polar's own SDKs do, so either kind of secret works here.
export function candidateKeys(secret: string): Uint8Array[] {
  const keys: Uint8Array[] = [te.encode(secret)];
  if (secret.startsWith("whsec_")) {
    try { keys.unshift(b64decode(secret.slice(6))); } catch { /* not base64: old-style only */ }
  }
  return keys;
}

export async function sign(key: Uint8Array, msgId: string, ts: string, body: string): Promise<string> {
  const k = await crypto.subtle.importKey("raw", key as BufferSource, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return b64encode(await crypto.subtle.sign("HMAC", k, te.encode(`${msgId}.${ts}.${body}`)));
}

export class WebhookError extends Error {}

// Verifies Standard Webhooks headers. Throws WebhookError when the request is not from Polar.
export async function verifyWebhook(
  body: string,
  headers: Headers,
  secret: string,
  now = Math.floor(Date.now() / 1000),
  toleranceSec = 300,
): Promise<void> {
  const id = headers.get("webhook-id"), ts = headers.get("webhook-timestamp"), sig = headers.get("webhook-signature");
  if (!id || !ts || !sig) throw new WebhookError("missing webhook headers");
  const t = Number(ts);
  if (!Number.isFinite(t) || Math.abs(now - t) > toleranceSec) throw new WebhookError("timestamp outside tolerance");
  const given = sig.split(" ").map((p) => p.trim()).filter((p) => p.startsWith("v1,")).map((p) => p.slice(3));
  if (!given.length) throw new WebhookError("no v1 signature");
  for (const key of candidateKeys(secret)) {
    const expected = await sign(key, id, ts, body);
    if (given.some((g) => safeEqual(g, expected))) return;
  }
  throw new WebhookError("signature mismatch");
}

export const cors = {
  "Access-Control-Allow-Origin": Deno.env.get("SITE_URL") ?? "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}
