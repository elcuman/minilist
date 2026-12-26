// deno test supabase/functions/tests/polar_test.ts
// tiny local asserts (no network needed)
const assert = (c: unknown, m = "assertion failed") => { if (!c) throw new Error(m); };
const assertEquals = (a: unknown, b: unknown) => { const x = JSON.stringify(a), y = JSON.stringify(b); if (x !== y) throw new Error(`${x} !== ${y}`); };
async function assertRejects(f: () => Promise<unknown>, E: new (...a: any[]) => Error) { try { await f(); } catch (e) { if (e instanceof E) return; throw e; } throw new Error("expected rejection"); }
import { candidateKeys, sign, verifyWebhook, WebhookError } from "../_shared/polar.ts";
import { type Db, handleEvent, type Payment } from "../polar-webhook/handler.ts";

const PAGE = "11111111-2222-4333-8444-555555555555";
const USER = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee";
const NEW_SECRET = "whsec_" + btoa("0123456789abcdef0123456789abcdef");
const OLD_SECRET = "whsec_oldstyle-polar-secret";

async function headersFor(secret: string, body: string, id = "msg_1", ts = Math.floor(Date.now() / 1000)) {
  const key = candidateKeys(secret)[0];
  return new Headers({ "webhook-id": id, "webhook-timestamp": String(ts), "webhook-signature": "v1," + (await sign(key, id, String(ts), body)) });
}

Deno.test("accepts new Standard Webhooks secret", async () => {
  const body = '{"type":"order.paid"}';
  await verifyWebhook(body, await headersFor(NEW_SECRET, body), NEW_SECRET);
});

Deno.test("accepts old Polar HMAC secret", async () => {
  const body = '{"type":"order.paid"}';
  await verifyWebhook(body, await headersFor(OLD_SECRET, body), OLD_SECRET);
});

Deno.test("matches the Standard Webhooks reference vector", async () => {
  // from github.com/standard-webhooks/standard-webhooks spec test vectors
  const secret = "whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw";
  const body = '{"test": 2432232314}';
  const h = new Headers({ "webhook-id": "msg_p5jXN8AQM9LWM0D4loKWxJek", "webhook-timestamp": "1614265330", "webhook-signature": "v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=" });
  await verifyWebhook(body, h, secret, 1614265330);
});

Deno.test("rejects tampered body, wrong secret, stale timestamp, missing headers", async () => {
  const body = '{"type":"order.paid"}';
  const h = await headersFor(NEW_SECRET, body);
  await assertRejects(() => verifyWebhook(body + " ", h, NEW_SECRET), WebhookError);
  await assertRejects(() => verifyWebhook(body, h, "whsec_" + btoa("x".repeat(32))), WebhookError);
  const old = await headersFor(NEW_SECRET, body, "m", Math.floor(Date.now() / 1000) - 3600);
  await assertRejects(() => verifyWebhook(body, old, NEW_SECRET), WebhookError);
  await assertRejects(() => verifyWebhook(body, new Headers(), NEW_SECRET), WebhookError);
});

function memDb() {
  const seen = new Set<string>(), pages = new Map([[PAGE, { plan: "free", src: null as string | null }]]);
  const pay = new Map<string, Payment>();
  const db: Db = {
    async firstDelivery(id) { if (seen.has(id)) return false; seen.add(id); return true; },
    async pageExists(id) { return pages.has(id); },
    async setPlan(id, plan, src) { pages.set(id, { plan, src }); },
    async upsertPayment(p) { pay.set(p.order_id, p); },
    async paymentByOrder(o) { return pay.get(o) ?? null; },
    async paidOrdersForPage(id, ex) { return [...pay.values()].filter((p) => p.page_id === id && p.status === "paid" && p.order_id !== ex).length; },
  };
  return { db, pages, pay };
}

const paid = (id = "ord_1") => ({ type: "order.paid", data: { id, paid: true, product_id: "prod_pro", total_amount: 1900, currency: "usd", checkout_id: "ck_1", metadata: { page_id: PAGE, user_id: USER } } });

Deno.test("order.paid grants Pro once; duplicates ignored", async () => {
  const { db, pages, pay } = memDb();
  assertEquals((await handleEvent("w1", paid(), db, "prod_pro")).action, "pro_granted");
  assertEquals(pages.get(PAGE), { plan: "pro", src: "polar" });
  assertEquals(pay.get("ord_1")?.amount, 1900);
  assertEquals((await handleEvent("w1", paid(), db, "prod_pro")).action, "duplicate");
});

Deno.test("ignores other products, unknown pages, bad page ids, other events", async () => {
  const { db, pages } = memDb();
  const other = paid(); other.data.product_id = "prod_other";
  assertEquals((await handleEvent("w2", other, db, "prod_pro")).action, "other_product");
  const unk = paid(); unk.data.metadata.page_id = "99999999-2222-4333-8444-555555555555";
  assertEquals((await handleEvent("w3", unk, db)).action, "unknown_page");
  const bad = paid(); bad.data.metadata.page_id = "x'; drop table pages";
  assertEquals((await handleEvent("w4", bad, db)).action, "no_page_id");
  assertEquals((await handleEvent("w5", { type: "checkout.created", data: {} }, db)).action, "ignored");
  assertEquals(pages.get(PAGE)?.plan, "free");
});

Deno.test("full refund removes Pro, partial keeps it", async () => {
  const { db, pages, pay } = memDb();
  await handleEvent("w1", paid(), db);
  assertEquals((await handleEvent("w2", { type: "order.refunded", data: { id: "ord_1", status: "partially_refunded", refunded_amount: 500, total_amount: 1900 } }, db)).action, "partial_refund");
  assertEquals(pages.get(PAGE)?.plan, "pro");
  assertEquals((await handleEvent("w3", { type: "order.refunded", data: { id: "ord_1", status: "refunded", refunded_amount: 1900, total_amount: 1900 } }, db)).action, "pro_revoked");
  assertEquals(pages.get(PAGE), { plan: "free", src: null });
  assertEquals(pay.get("ord_1")?.status, "refunded");
});

Deno.test("refund of one order keeps Pro when another paid order exists", async () => {
  const { db, pages } = memDb();
  await handleEvent("w1", paid("ord_1"), db);
  await handleEvent("w2", paid("ord_2"), db);
  assertEquals((await handleEvent("w3", { type: "order.refunded", data: { id: "ord_1", status: "refunded" } }, db)).action, "refund_other_order_active");
  assert(pages.get(PAGE)?.plan === "pro");
});
