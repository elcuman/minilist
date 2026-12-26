// Turns a verified Polar webhook event into database changes.
// Kept free of Supabase/HTTP so it can be tested on its own.

export interface Db {
  // true if this webhook id was not seen before (and is now recorded)
  firstDelivery(webhookId: string, type: string): Promise<boolean>;
  pageExists(pageId: string): Promise<boolean>;
  setPlan(pageId: string, plan: "pro" | "free", source: "polar" | null): Promise<void>;
  upsertPayment(p: Payment): Promise<void>;
  paymentByOrder(orderId: string): Promise<Payment | null>;
  paidOrdersForPage(pageId: string, exceptOrderId: string): Promise<number>;
}

export interface Payment {
  order_id: string;
  page_id: string;
  user_id: string | null;
  checkout_id: string | null;
  amount: number | null;
  currency: string | null;
  status: "paid" | "refunded" | "partially_refunded";
}

export type Outcome = { action: string; page_id?: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function handleEvent(
  webhookId: string,
  evt: { type?: string; data?: Record<string, any> },
  db: Db,
  productId?: string,
): Promise<Outcome> {
  const type = evt?.type ?? "";
  const d = evt?.data ?? {};
  if (type !== "order.paid" && type !== "order.refunded") return { action: "ignored" };
  if (!(await db.firstDelivery(webhookId, type))) return { action: "duplicate" };

  const orderId = String(d.id ?? "");
  if (!orderId) return { action: "no_order_id" };

  if (type === "order.paid") {
    const pageId = String(d.metadata?.page_id ?? "");
    if (!UUID.test(pageId)) return { action: "no_page_id" };
    if (productId && d.product_id && d.product_id !== productId) return { action: "other_product" };
    if (d.paid === false) return { action: "not_paid" };
    if (!(await db.pageExists(pageId))) return { action: "unknown_page", page_id: pageId };
    await db.upsertPayment({
      order_id: orderId,
      page_id: pageId,
      user_id: d.metadata?.user_id && UUID.test(String(d.metadata.user_id)) ? String(d.metadata.user_id) : null,
      checkout_id: d.checkout_id ?? null,
      amount: typeof d.total_amount === "number" ? d.total_amount : null,
      currency: d.currency ?? null,
      status: "paid",
    });
    await db.setPlan(pageId, "pro", "polar");
    return { action: "pro_granted", page_id: pageId };
  }

  // order.refunded: full refund takes Pro away, unless another paid order covers the page
  const pay = await db.paymentByOrder(orderId);
  if (!pay) return { action: "unknown_order" };
  const full = d.status === "refunded" ||
    (typeof d.refunded_amount === "number" && typeof d.total_amount === "number" && d.refunded_amount >= d.total_amount);
  await db.upsertPayment({ ...pay, status: full ? "refunded" : "partially_refunded" });
  if (!full) return { action: "partial_refund", page_id: pay.page_id };
  if ((await db.paidOrdersForPage(pay.page_id, orderId)) > 0) return { action: "refund_other_order_active", page_id: pay.page_id };
  await db.setPlan(pay.page_id, "free", null);
  return { action: "pro_revoked", page_id: pay.page_id };
}
