// POST /functions/v1/fetch-product
// Body: { url?: string, text?: string, page_id?: string, save?: boolean,
//         capture?: { title, image, price, currency, in_stock } }   // butondan gelen sayfa verisi
// Yanıt: { item: {...}, needs_review: boolean, saved_id?: string }
//
// - Giriş yapmış ebeveyn çağırır (açık proxy olmasın diye).
// - Amazon: sayfa ÇEKİLMEZ. ASIN + ortaklık linki URL'den çıkarılır; başlık/görsel/fiyat
//   butonun yakaladığı "capture" verisinden ya da ebeveynden gelir. (Creators API açılınca: amazonLookup)
// - Diğer mağazalar: sayfa çekilir, JSON-LD / Open Graph ayrıştırılır.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { describeUrl, extractUrl, parseProductHtml, isShortLink } from '../_shared/product.mjs';
import { fetchHtml, resolveRedirects } from '../_shared/fetch-page.mjs';

const CORS = {
  'access-control-allow-origin': Deno.env.get('APP_ORIGIN') ?? '*',
  'access-control-allow-headers': 'authorization, content-type, apikey, x-client-info',
  'access-control-allow-methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'content-type': 'application/json' } });

const AFFILIATE_TAGS = {
  amazon_ae: Deno.env.get('AMAZON_TAG_AE') ?? '',
  amazon_tr: Deno.env.get('AMAZON_TAG_TR') ?? '',
  amazon_sa: Deno.env.get('AMAZON_TAG_SA') ?? '',
};

// Creators API erişimi gelince burası doldurulur; şimdilik null döner.
async function amazonLookup(_asin: string, _store: string): Promise<null | Record<string, unknown>> {
  return null;
}

const clean = (s: unknown, max = 300) => (typeof s === 'string' ? s.replace(/\s+/g, ' ').trim().slice(0, max) : null) || null;
const num = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v >= 0 && v < 1e8 ? Math.round(v * 100) / 100 : null);
const httpUrl = (v: unknown) => { try { const u = new URL(String(v)); return /^https?:$/.test(u.protocol) ? u.toString() : null; } catch { return null; } };

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return json({ error: 'login_required' }, 401);

  let body: any;
  try { body = await req.json(); } catch { return json({ error: 'bad_json' }, 400); }

  let url = body.url || extractUrl(body.text);
  if (!url) return json({ error: 'no_url' }, 400);

  try {
    if (isShortLink(url)) url = await resolveRedirects(url);
    const d = describeUrl(url, AFFILIATE_TAGS);
    const cap = body.capture ?? {};

    const item: Record<string, unknown> = {
      url: d.canonical_url,
      canonical_url: d.canonical_url,
      affiliate_url: d.affiliate_url !== d.canonical_url ? d.affiliate_url : null,
      external_id: d.external_id,
      store: d.store,
      title: clean(cap.title) ?? d.title_hint,
      image_url: httpUrl(cap.image),
      price: num(cap.price),
      currency: clean(cap.currency, 3) ?? d.currency,
      in_stock: typeof cap.in_stock === 'boolean' ? cap.in_stock : null,
    };

    if (d.is_amazon) {
      const a = d.external_id ? await amazonLookup(d.external_id, d.store) : null;
      if (a) Object.assign(item, Object.fromEntries(Object.entries(a).filter(([, v]) => v != null)));
    } else if (!item.title || item.price == null) {
      const { finalUrl, html } = await fetchHtml(url);
      const p = parseProductHtml(html, finalUrl);
      item.title ??= p.title;
      item.image_url ??= p.image;
      item.price ??= p.price;
      item.currency = p.currency ?? item.currency;
      item.in_stock ??= p.in_stock;
    }

    const needs_review = !item.title || !item.image_url || item.price == null;

    if (body.save && body.page_id) {
      if (!item.title) return json({ item, needs_review: true, error: 'title_required' }, 422);
      const { data, error } = await supabase.from('gift_items').insert({
        page_id: body.page_id,
        title: item.title, url: item.url, canonical_url: item.canonical_url,
        affiliate_url: item.affiliate_url, external_id: item.external_id, store: item.store,
        image_url: item.image_url, price: item.price, last_price: item.price,
        lowest_price: item.price, currency: item.currency ?? 'TRY', in_stock: item.in_stock,
        last_checked_at: item.price != null ? new Date().toISOString() : null,
      }).select('id').single();
      if (error) {
        if (error.code === '23505') return json({ item, error: 'already_on_list' }, 409);
        return json({ item, error: 'save_failed' }, 403);   // RLS: bu sayfanın üyesi değil
      }
      return json({ item, needs_review, saved_id: data.id });
    }
    return json({ item, needs_review });
  } catch (e) {
    const code = e instanceof Error ? e.message : 'fetch_failed';
    // Çekme başarısızsa bile URL'den çıkarılanı döndür: ebeveyn eksikleri elle tamamlar
    try { return json({ item: describeUrl(url, AFFILIATE_TAGS), needs_review: true, warning: code }); }
    catch { return json({ error: code }, 400); }
  }
});
