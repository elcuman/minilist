// Minilist — ürün linki çözümleyici (Deno Edge Function'larda ve Node testlerinde ortak)
// Bağımlılık yok: regex tabanlı JSON-LD + Open Graph ayrıştırma.

const TRACKING_PARAMS = /^(utm_|fbclid|gclid|ref|ref_|tag|psc|th|smid|spm|pd_rd_|pf_rd_|content-id|_encoding|qid|sr|keywords|crid|sprefix|dib|dib_tag|boutiqueId|merchantId|sav|campaign)/i;

export const STORES = [
  { id: 'amazon_ae', host: /(^|\.)amazon\.ae$/i, currency: 'AED', amazon: true },
  { id: 'amazon_tr', host: /(^|\.)amazon\.com\.tr$/i, currency: 'TRY', amazon: true },
  { id: 'amazon_sa', host: /(^|\.)amazon\.sa$/i, currency: 'SAR', amazon: true },
  { id: 'amazon_de', host: /(^|\.)amazon\.de$/i, currency: 'EUR', amazon: true },
  { id: 'amazon_uk', host: /(^|\.)amazon\.co\.uk$/i, currency: 'GBP', amazon: true },
  { id: 'amazon_us', host: /(^|\.)amazon\.com$/i, currency: 'USD', amazon: true },
  { id: 'trendyol', host: /(^|\.)trendyol\.com$/i, currency: 'TRY' },
  { id: 'hepsiburada', host: /(^|\.)hepsiburada\.com$/i, currency: 'TRY' },
  { id: 'noon', host: /(^|\.)noon\.com$/i, currency: 'AED' },
  { id: 'mumzworld', host: /(^|\.)mumzworld\.com$/i, currency: 'AED' },
  { id: 'ebebek', host: /(^|\.)e-bebek\.com$/i, currency: 'TRY' },
];

const SHORT_HOSTS = /^(amzn\.to|amzn\.eu|a\.co|ty\.gl|hb\.biz)$/i;

export function detectStore(url) {
  const host = new URL(url).hostname.replace(/^www\./i, '');
  return STORES.find((s) => s.host.test(host)) || { id: 'other', host: null, currency: null };
}

export function isShortLink(url) {
  return SHORT_HOSTS.test(new URL(url).hostname.replace(/^www\./i, ''));
}

// Metinden ilk URL'yi çıkarır (paylaş menüsü "Şuna bak: Ürün adı https://..." gönderir)
export function extractUrl(text) {
  const m = String(text || '').match(/https?:\/\/[^\s<>"']+/i);
  return m ? m[0].replace(/[),.;!?]+$/, '') : null;
}

export function extractAsin(url) {
  const m = new URL(url).pathname.match(/\/(?:dp|gp\/product|gp\/aw\/d|exec\/obidos\/ASIN|o\/ASIN)\/([A-Z0-9]{10})(?:[/?]|$)/i);
  return m ? m[1].toUpperCase() : null;
}

// Takip parametrelerini atar; Amazon'u kısa /dp/ASIN biçimine indirger (tekilleştirme anahtarı)
export function canonicalUrl(url) {
  const u = new URL(url);
  u.hash = '';
  const store = detectStore(url);
  if (store.amazon) {
    const asin = extractAsin(url);
    if (asin) return `https://${u.hostname.replace(/^(?!www\.)/, 'www.')}/dp/${asin}`;
  }
  for (const k of [...u.searchParams.keys()]) if (TRACKING_PARAMS.test(k)) u.searchParams.delete(k);
  u.hostname = u.hostname.toLowerCase();
  return u.toString().replace(/\?$/, '');
}

// Amazon ortaklık etiketi ekler. tags: { amazon_ae: 'minilist-21', amazon_tr: 'minilisttr-21', ... }
export function withAffiliate(url, tags = {}) {
  const store = detectStore(url);
  const tag = tags[store.id];
  if (!store.amazon || !tag) return url;
  const u = new URL(canonicalUrl(url));
  u.searchParams.set('tag', tag);
  return u.toString();
}

// Amazon URL'sindeki "slug" kısmından okunabilir başlık (API yokken yedek)
export function titleFromAmazonSlug(url) {
  const m = new URL(url).pathname.match(/^\/([^/]+)\/dp\//i);
  if (!m) return null;
  try {
    const t = decodeURIComponent(m[1]).replace(/-/g, ' ').trim();
    return t.length > 3 ? t : null;
  } catch { return null; }
}

// ---------- HTML ayrıştırma ----------
const decode = (s) => String(s ?? '')
  .replace(/&quot;/g, '"').replace(/&#0?39;|&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>')
  .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d)).replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
  .replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();

function metaContent(html, keys) {
  for (const key of keys) {
    const re1 = new RegExp(`<meta[^>]+(?:property|name|itemprop)=["']${key}["'][^>]*content=["']([^"']*)["']`, 'i');
    const re2 = new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name|itemprop)=["']${key}["']`, 'i');
    const m = html.match(re1) || html.match(re2);
    if (m && m[1].trim()) return decode(m[1]);
  }
  return null;
}

function* walkJsonLd(node) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node)) { for (const n of node) yield* walkJsonLd(n); return; }
  yield node;
  if (node['@graph']) yield* walkJsonLd(node['@graph']);
  if (node.mainEntity) yield* walkJsonLd(node.mainEntity);
}

function isType(node, t) {
  const v = node['@type'];
  return Array.isArray(v) ? v.includes(t) : v === t;
}

function findJsonLdProduct(html) {
  const re = /<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi;
  let m;
  while ((m = re.exec(html))) {
    let data;
    try { data = JSON.parse(m[1].trim()); } catch {
      try { data = JSON.parse(m[1].trim().replace(/[\u0000-\u001f]+/g, ' ')); } catch { continue; }
    }
    for (const node of walkJsonLd(data)) {
      if (isType(node, 'Product')) return node;
      if (isType(node, 'ProductGroup') && node.hasVariant) {
        const v = [].concat(node.hasVariant)[0];
        return { ...v, name: v.name || node.name, image: v.image || node.image, brand: v.brand || node.brand };
      }
    }
  }
  return null;
}

function toNumber(v) {
  if (v == null || v === '') return null;
  if (typeof v === 'number') return v;
  let s = String(v).replace(/[^\d.,]/g, '');
  if (!s) return null;
  // "1.299,90" (TR/EU) ve "1,299.90" (EN) biçimleri
  const lastComma = s.lastIndexOf(','), lastDot = s.lastIndexOf('.');
  if (lastComma > lastDot) s = s.replace(/\./g, '').replace(',', '.');
  else s = s.replace(/,/g, '');
  const n = parseFloat(s);
  return Number.isFinite(n) ? n : null;
}

function firstImage(img) {
  if (!img) return null;
  const v = Array.isArray(img) ? img[0] : img;
  return typeof v === 'string' ? v : v.url || v.contentUrl || null;
}

function availabilityToStock(a) {
  if (!a) return null;
  const s = String(a).toLowerCase();
  if (/instock|in_stock|limitedavailability|preorder|presale|onlineonly/.test(s)) return true;
  if (/outofstock|out_of_stock|soldout|discontinued/.test(s)) return false;
  return null;
}

export function parseProductHtml(html, pageUrl) {
  const out = { title: null, image: null, price: null, currency: null, in_stock: null, brand: null, source: [] };
  const p = findJsonLdProduct(html);
  if (p) {
    out.source.push('jsonld');
    out.title = decode(p.name) || null;
    out.image = firstImage(p.image);
    out.brand = typeof p.brand === 'string' ? p.brand : p.brand?.name || null;
    const offers = [].concat(p.offers || []);
    const offer = offers.find((o) => o && (o.price != null || o.lowPrice != null || o.priceSpecification)) || offers[0];
    if (offer) {
      const spec = [].concat(offer.priceSpecification || [])[0];
      out.price = toNumber(offer.price ?? offer.lowPrice ?? spec?.price);
      out.currency = offer.priceCurrency || spec?.priceCurrency || null;
      out.in_stock = availabilityToStock(offer.availability);
    }
  }
  out.title ||= metaContent(html, ['og:title', 'twitter:title']);
  out.image ||= metaContent(html, ['og:image', 'og:image:secure_url', 'twitter:image']);
  if (out.price == null) {
    const mp = metaContent(html, ['product:price:amount', 'og:price:amount', 'price']);
    if (mp) { out.price = toNumber(mp); out.source.push('meta-price'); }
  }
  out.currency ||= metaContent(html, ['product:price:currency', 'og:price:currency', 'priceCurrency']);
  if (out.in_stock == null) out.in_stock = availabilityToStock(metaContent(html, ['product:availability', 'og:availability']));
  if (!out.title) {
    const t = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
    if (t) out.title = decode(t[1]);
  }
  if (out.title) out.title = out.title.replace(/\s*[|–-]\s*(Trendyol|Hepsiburada|noon|Mumzworld|e-bebek)\s*$/i, '').slice(0, 200);
  if (out.image && pageUrl) { try { out.image = new URL(out.image, pageUrl).toString(); } catch { /* yok say */ } }
  if (!out.currency && pageUrl) out.currency = detectStore(pageUrl).currency;
  return out;
}

// Sayfa çekmeden URL'den çıkarılabilen her şey (Amazon için tek yol)
export function describeUrl(rawUrl, tags = {}) {
  const url = new URL(rawUrl).toString();
  const store = detectStore(url);
  return {
    store: store.id,
    is_amazon: !!store.amazon,
    external_id: store.amazon ? extractAsin(url) : null,
    canonical_url: canonicalUrl(url),
    affiliate_url: withAffiliate(url, tags),
    title_hint: store.amazon ? titleFromAmazonSlug(url) : null,
    currency: store.currency,
  };
}
