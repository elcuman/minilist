// POST /functions/v1/polar-webhook  — called by Polar, not by the browser.
// Deploy with JWT verification OFF (Polar does not send a Supabase token):
//   supabase functions deploy polar-webhook --no-verify-jwt
// Secrets: POLAR_WEBHOOK_SECRET, POLAR_PRODUCT_ID (SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are provided by Supabase)
import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyWebhook, WebhookError } from "../_shared/polar.ts";
import { type Db, handleEvent, type Payment } from "./handler.ts";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const db: Db = {
  async firstDelivery(id, type) {
    const { data, error } = await admin.from("polar_events").upsert({ webhook_id: id, type }, { onConflict: "webhook_id", ignoreDuplicates: true }).select("webhook_id");
    if (error) throw error;
    return (data ?? []).length > 0;
  },
  async pageExists(pageId) {
    const { data, error } = await admin.from("pages").select("id").eq("id", pageId).maybeSingle();
    if (error) throw error;
    return !!data;
  },
  async setPlan(pageId, plan, source) {
    const { error } = await admin.from("pages").update({ plan, plan_source: source }).eq("id", pageId);
    if (error) throw error;
  },
  async upsertPayment(p: Payment) {
    const { error } = await admin.from("payments").upsert({ ...p, provider: "polar", updated_at: new Date().toISOString() }, { onConflict: "order_id" });
    if (error) throw error;
  },
  async paymentByOrder(orderId) {
    const { data, error } = await admin.from("payments").select("order_id,page_id,user_id,checkout_id,amount,currency,status").eq("order_id", orderId).maybeSingle();
    if (error) throw error;
    return data as Payment | null;
  },
  async paidOrdersForPage(pageId, exceptOrderId) {
    const { count, error } = await admin.from("payments").select("order_id", { count: "exact", head: true }).eq("page_id", pageId).eq("status", "paid").neq("order_id", exceptOrderId);
    if (error) throw error;
    return count ?? 0;
  },
};

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  const secret = Deno.env.get("POLAR_WEBHOOK_SECRET");
  if (!secret) return new Response("not configured", { status: 500 });
  const body = await req.text();
  try {
    await verifyWebhook(body, req.headers, secret);
  } catch (e) {
    if (e instanceof WebhookError) return new Response("invalid signature", { status: 403 });
    throw e;
  }
  let evt: any;
  try { evt = JSON.parse(body); } catch { return new Response("bad json", { status: 400 }); }
  try {
    const out = await handleEvent(req.headers.get("webhook-id")!, evt, db, Deno.env.get("POLAR_PRODUCT_ID") ?? undefined);
    return new Response(JSON.stringify(out), { status: 200, headers: { "Content-Type": "application/json" } });
  } catch (e) {
    console.error("polar-webhook failed", e);
    // 500 makes Polar retry; the event row was written, so remove it to allow the retry to run again
    await admin.from("polar_events").delete().eq("webhook_id", req.headers.get("webhook-id")!);
    return new Response("error", { status: 500 });
  }
});
