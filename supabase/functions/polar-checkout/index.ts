// POST /functions/v1/polar-checkout  { page_id }  — called by the signed-in page owner.
// Creates a Polar checkout session for one baby's page and returns { url }.
// Secrets: POLAR_ACCESS_TOKEN, POLAR_PRODUCT_ID, POLAR_SERVER (sandbox|production), SITE_URL
import { createClient } from "npm:@supabase/supabase-js@2";
import { cors, json, POLAR_VERSION, polarBase } from "../_shared/polar.ts";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const token = Deno.env.get("POLAR_ACCESS_TOKEN"), product = Deno.env.get("POLAR_PRODUCT_ID");
  const site = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
  if (!token || !product || !site) return json({ error: "Payments are not set up yet." }, 503);

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: u, error: ue } = await admin.auth.getUser(jwt);
  if (ue || !u?.user) return json({ error: "Please sign in again." }, 401);
  const user = u.user;

  let pageId = "";
  try { pageId = String((await req.json())?.page_id ?? ""); } catch { /* empty body */ }
  const { data: page, error: pe } = await admin.from("pages").select("id,owner,plan,baby_name,slug").eq("id", pageId).maybeSingle();
  if (pe) return json({ error: "Could not load the page." }, 500);
  if (!page || page.owner !== user.id) return json({ error: "Page not found." }, 404);
  if (page.plan !== "free") return json({ error: "This page is already Pro." }, 409);

  const res = await fetch(`${polarBase()}/v1/checkouts/`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Polar-Version": POLAR_VERSION, "Content-Type": "application/json" },
    body: JSON.stringify({
      products: [product],
      external_customer_id: user.id,
      customer_email: user.email ?? undefined,
      metadata: { page_id: page.id, user_id: user.id, slug: page.slug },
      success_url: `${site}/?paid={CHECKOUT_ID}#/panel`,
      return_url: `${site}/#/panel`,
    }),
  });
  if (!res.ok) {
    console.error("polar checkout failed", res.status, await res.text());
    return json({ error: "Could not open checkout." }, 502);
  }
  const ck = await res.json();
  if (!ck?.url) return json({ error: "Could not open checkout." }, 502);
  return json({ url: ck.url });
});
