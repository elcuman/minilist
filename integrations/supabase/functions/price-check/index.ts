// pg_cron her 6 saatte bir çağırır. Header: x-cron-secret: <CRON_SECRET>
// Takipteki ürünlerin fiyat/stok bilgisini çeker, record_price ile kaydeder (alarmlar orada tetiklenir).
// Amazon ürünleri Creators API erişimi gelene kadar atlanır.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { parseProductHtml, detectStore } from '../_shared/product.mjs';
import { fetchHtml } from '../_shared/fetch-page.mjs';

const BATCH = Number(Deno.env.get('PRICE_CHECK_BATCH') ?? 40);
const AMAZON_ENABLED = Deno.env.get('AMAZON_CREATORS_API') === 'on';
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

Deno.serve(async (req) => {
  if (req.headers.get('x-cron-secret') !== Deno.env.get('CRON_SECRET')) return new Response('forbidden', { status: 403 });

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const cutoff = new Date(Date.now() - 6 * 3600_000).toISOString();

  // deno-lint-ignore no-explicit-any
  let q: any = db.from('gift_items')
    .select('id, url, canonical_url, store, currency')
    .eq('track_price', true).eq('status', 'approved').not('url', 'is', null)
    .or(`last_checked_at.is.null,last_checked_at.lt.${cutoff}`)
    .order('last_checked_at', { ascending: true, nullsFirst: true })
    .limit(BATCH);
  if (!AMAZON_ENABLED) q = q.or('store.is.null,store.not.like.amazon_%');

  const { data: items, error } = await q;
  if (error) return new Response(JSON.stringify({ error: error.message }), { status: 500 });

  const report = { checked: 0, alarms: 0, failed: 0 };
  const lastHit = new Map<string, number>();   // aynı mağazaya art arda yüklenmeyelim

  for (const it of items ?? []) {
    const store = detectStore(it.canonical_url ?? it.url).id;
    const wait = 1500 - (Date.now() - (lastHit.get(store) ?? 0));
    if (wait > 0) await sleep(wait);
    lastHit.set(store, Date.now());

    try {
      const { finalUrl, html } = await fetchHtml(it.canonical_url ?? it.url);
      const p = parseProductHtml(html, finalUrl);
      if (p.price == null && p.in_stock == null) throw new Error('no_data');
      const { data: fired } = await db.rpc('record_price', {
        p_item: it.id, p_price: p.price, p_currency: p.currency ?? it.currency, p_in_stock: p.in_stock ?? true,
      });
      report.checked++;
      report.alarms += fired ?? 0;
    } catch {
      report.failed++;
      // Tekrar tekrar aynı bozuk ürünü denememek için yalnızca kontrol zamanını ilerlet
      await db.from('gift_items').update({ last_checked_at: new Date().toISOString() }).eq('id', it.id);
    }
  }
  return new Response(JSON.stringify(report), { headers: { 'content-type': 'application/json' } });
});
