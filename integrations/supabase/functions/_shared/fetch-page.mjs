// Güvenli sayfa çekme: yalnızca http(s), özel ağ adresleri engelli, zaman aşımı ve boyut sınırı.
// Kısa linkleri (amzn.to, ty.gl...) yönlendirmeleri tek tek kontrol ederek açar.

const PRIVATE_HOST = /^(localhost|.*\.local|.*\.internal|0\.0\.0\.0|127\.\d+\.\d+\.\d+|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+|169\.254\.\d+\.\d+|\[?::1\]?|\[?f[cd][0-9a-f]{2}:.*)$/i;

const UA = 'Mozilla/5.0 (compatible; MinilistBot/1.0; +https://minilist.co/bot)';

export function assertPublicUrl(raw) {
  let u;
  try { u = new URL(raw); } catch { throw new Error('invalid_url'); }
  if (!/^https?:$/.test(u.protocol)) throw new Error('invalid_url');
  if (PRIVATE_HOST.test(u.hostname)) throw new Error('blocked_host');
  return u;
}

export async function resolveRedirects(raw, maxHops = 5) {
  let url = assertPublicUrl(raw).toString();
  for (let i = 0; i < maxHops; i++) {
    const res = await fetch(url, { method: 'HEAD', redirect: 'manual', headers: { 'user-agent': UA }, signal: AbortSignal.timeout(5000) });
    const loc = res.headers.get('location');
    if (res.status >= 300 && res.status < 400 && loc) { url = assertPublicUrl(new URL(loc, url).toString()).toString(); continue; }
    return url;
  }
  return url;
}

export async function fetchHtml(raw, { maxBytes = 2_000_000, timeoutMs = 8000, lang = 'tr-TR,tr;q=0.9,en;q=0.8' } = {}) {
  let url = assertPublicUrl(raw).toString();
  let res;
  for (let hop = 0; hop < 5; hop++) {
    res = await fetch(url, {
      redirect: 'manual',
      headers: { 'user-agent': UA, accept: 'text/html,application/xhtml+xml', 'accept-language': lang },
      signal: AbortSignal.timeout(timeoutMs),
    });
    const loc = res.headers.get('location');
    if (res.status >= 300 && res.status < 400 && loc) { url = assertPublicUrl(new URL(loc, url).toString()).toString(); continue; }
    break;
  }
  if (!res.ok) throw new Error(`http_${res.status}`);
  const type = res.headers.get('content-type') || '';
  if (!/html/i.test(type)) throw new Error('not_html');

  const reader = res.body.getReader();
  const chunks = [];
  let size = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > maxBytes) { await reader.cancel(); break; }
    chunks.push(value);
  }
  const buf = new Uint8Array(size > maxBytes ? chunks.reduce((n, c) => n + c.length, 0) : size);
  let off = 0;
  for (const c of chunks) { buf.set(c, off); off += c.length; }
  return { finalUrl: url, html: new TextDecoder('utf-8').decode(buf) };
}
