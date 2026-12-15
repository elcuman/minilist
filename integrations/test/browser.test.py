import json, threading, http.server, functools, urllib.parse, pathlib, sys
from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
PUB = ROOT / 'web' / 'public'
class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=str(PUB), **k)
    def log_message(self, *a): pass
    def translate_path(self, path):   # Vercel cleanUrls gibi: /add -> /add.html
        base = path.split('?')[0].split('#')[0]
        if base == '/add': path = '/add.html' + path[len(base):]
        return super().translate_path(path)
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 8787), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()

import re
src = (ROOT / 'web' / 'button' / 'minilist-button.js').read_text()
src = re.sub(r'/\*[\s\S]*?\*/', '', src).replace('__MINILIST_APP__', 'http://localhost:8787')
fails = 0
def check(name, cond, info=''):
    global fails
    print(('ok   ' if cond else 'FAIL ') + name, '' if cond else info)
    fails += 0 if cond else 1

with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
    ctx = b.new_context()
    def serve(fx):
        body = (ROOT/'test'/'fixtures'/fx).read_text()
        return lambda route: route.fulfill(status=200, content_type='text/html; charset=utf-8', body=body)
    ctx.route('**/*', lambda r: r.abort() if not any(r.request.url.startswith(h) for h in ('https://www.amazon.ae/','https://www.trendyol.com/','http://localhost:8787/','http://127.0.0.1:8787/')) else r.fallback())
    ctx.route('https://www.amazon.ae/**', serve('amazon.html'))
    ctx.route('https://www.trendyol.com/**', serve('trendyol.html'))
    ctx.route('http://localhost:8787/**', lambda r: r.continue_(url=r.request.url.replace('localhost', '127.0.0.1')))

    def run(url):
        pg = ctx.new_page(); pg.goto(url)
        pg.evaluate("window.__opened=null; window.open=(u)=>{window.__opened=u; return {};}")
        pg.evaluate(src)
        u = pg.evaluate('window.__opened'); pg.close()
        return json.loads(urllib.parse.unquote(u.split('#d=')[1])), u

    d, u = run('https://www.amazon.ae/Graco-Stroller/dp/B0911111AA/ref=sr_1')
    check('amazon: başlık', d['title'] == 'Graco Modes Pramette Travel System, Stroller', d)
    check('amazon: en büyük görsel', d['image'] == 'https://m.media-amazon.com/images/I/big.jpg', d)
    check('amazon: fiyat', d['price'] == 1249.0, d)
    check('amazon: para birimi', d['currency'] == 'AED', d)
    check('amazon: stok', d['in_stock'] is True, d)
    check('amazon: add sayfasına gider', u.startswith('http://localhost:8787/add#d='), u)

    d, _ = run('https://www.trendyol.com/x/muslin-p-123?boutiqueId=1')
    check('trendyol: json-ld başlık', d['title'] == "Müslin Örtü 3'lü", d)
    check('trendyol: TR fiyat', d['price'] == 459.9, d)
    check('trendyol: görsel', d['image'] == 'https://cdn.dsmcdn.com/muslin.jpg', d)

    # --- add.html sahte Supabase ile ---
    mock = """
    window.__inserts = [];
    window.MINILIST = { app: 'https://minilist.co', mock: {
      auth: { getSession: async () => ({ data: { session: { user: { id: 'u1' } } } }),
              getUser: async () => ({ data: { user: { id: 'u1' } } }) },
      functions: { invoke: async (n, { body }) => ({ data: { needs_review: false, item: {
        store: 'amazon_ae', is_amazon: true, canonical_url: 'https://www.amazon.ae/dp/B0911111AA',
        affiliate_url: 'https://www.amazon.ae/dp/B0911111AA?tag=minilist-21', external_id: 'B0911111AA',
        title: body.capture?.title, image_url: body.capture?.image, price: body.capture?.price, currency: body.capture?.currency, in_stock: true } } }) },
      from: (t) => ({
        select: async () => ({ data: [{ page_id: 'p1', pages: { id: 'p1', baby_name: 'Ela', slug: 'ela' } }] }),
        insert: (row) => { window.__inserts.push([t, row]); const r = { data: { id: 'item-1' }, error: null };
          return Object.assign(Promise.resolve(r), { select: () => ({ single: async () => r }) }); },
      }) } };
    """
    pg = ctx.new_page(); pg.add_init_script(mock)
    errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
    cap = {'url':'https://www.amazon.ae/dp/B0911111AA','title':'Graco Stroller','image':'https://m.media-amazon.com/images/I/big.jpg','price':1249,'currency':'AED','in_stock':True}
    pg.goto('http://localhost:8787/add#d=' + urllib.parse.quote(json.dumps(cap)))
    pg.wait_for_selector('#item:not([hidden])', timeout=5000)
    check('add: başlık doldu', pg.input_value('input[name=title]') == 'Graco Stroller')
    check('add: fiyat doldu', pg.input_value('input[name=price]') == '1249')
    check('add: para birimi AED', pg.input_value('select[name=currency]') == 'AED')
    check('add: Amazon alarm notu', 'Amazon' in pg.inner_text('#alarmHint'), pg.inner_text('#alarmHint'))
    pg.check('input[name=accepts_loan]')
    pg.screenshot(path=str(ROOT/'test'/'add-form.png'), full_page=True)
    pg.click('#item button[type=submit]')
    pg.wait_for_selector('#done:not([hidden])', timeout=5000)
    ins = pg.evaluate('window.__inserts')
    check('add: gift_items eklendi', ins[0][0] == 'gift_items' and ins[0][1]['affiliate_url'].endswith('tag=minilist-21') and ins[0][1]['accepts_loan'] is True, ins)
    check('add: alarm eklendi', ins[1][0] == 'price_alerts' and ins[1][1]['drop_pct'] == 10, ins)
    check('add: liste linki', pg.get_attribute('#openList', 'href') == 'https://minilist.co/ela')
    pg.click('.lang button[data-lang=en]')
    check('add: EN çeviri', pg.inner_text('#done strong') == 'Added to your list.')
    check('add: JS hatası yok', not errs, errs)

    # paylaş menüsü (GET ?text=)
    pg2 = ctx.new_page(); pg2.add_init_script(mock)
    pg2.goto('http://localhost:8787/add?text=' + urllib.parse.quote('Bak: Graco https://www.amazon.ae/dp/B0911111AA.'))
    pg2.wait_for_selector('#item:not([hidden])', timeout=5000)
    check('share: linkten form açıldı', pg2.is_visible('#item'))
    b.close()
srv.shutdown()
print('FAILS', fails); sys.exit(1 if fails else 0)
