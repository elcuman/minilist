/* Minilist'e ekle — yer imi (bookmarklet) kaynağı.
   Kullanıcının o an açık olan ürün sayfasından başlık, görsel, fiyat ve stok bilgisini okur,
   minilist.co/add sayfasını bu bilgiyle açar. Dışarıdan script yüklemez (Amazon CSP'si engeller).
   build.mjs bu dosyayı "javascript:" linkine çevirir. Bu dosyada tek satırlık yorum kullanmayın. */
(function () {
  var APP = '__MINILIST_APP__';
  var d = document;
  function txt(sel) { var e = d.querySelector(sel); return e ? (e.textContent || '').replace(/\s+/g, ' ').trim() : ''; }
  function attr(sel, a) { var e = d.querySelector(sel); return e ? (e.getAttribute(a) || '') : ''; }
  function meta(k) { return attr('meta[property="' + k + '"]', 'content') || attr('meta[name="' + k + '"]', 'content'); }
  function num(s) {
    if (s == null || s === '') return null;
    if (typeof s === 'number') return s;
    s = String(s).replace(/[^\d.,]/g, '');
    if (!s) return null;
    if (s.lastIndexOf(',') > s.lastIndexOf('.')) s = s.replace(/\./g, '').replace(',', '.'); else s = s.replace(/,/g, '');
    var n = parseFloat(s);
    return isFinite(n) ? n : null;
  }
  function stock(a) {
    a = String(a || '').toLowerCase();
    if (/instock|in stock|stokta|mevcut|limitedavailability|preorder/.test(a)) return true;
    if (/outofstock|out of stock|unavailable|tükendi|stokta yok|soldout/.test(a)) return false;
    return null;
  }
  function jsonLd() {
    var s = d.querySelectorAll('script[type="application/ld+json"]');
    for (var i = 0; i < s.length; i++) {
      var data;
      try { data = JSON.parse(s[i].textContent); } catch (e) { continue; }
      var q = [].concat(data);
      while (q.length) {
        var n = q.shift();
        if (!n || typeof n !== 'object') continue;
        if (n['@graph']) q = q.concat(n['@graph']);
        var t = [].concat(n['@type'] || []);
        if (t.indexOf('Product') > -1) return n;
        if (t.indexOf('ProductGroup') > -1 && n.hasVariant) { var v = [].concat(n.hasVariant)[0] || {}; v.name = v.name || n.name; v.image = v.image || n.image; return v; }
      }
    }
    return null;
  }
  function img(x) { if (!x) return ''; x = [].concat(x)[0]; return typeof x === 'string' ? x : (x.url || x.contentUrl || ''); }

  var out = { url: location.href, title: '', image: '', price: null, currency: '', in_stock: null, via: 'button' };
  var isAmazon = /(^|\.)amazon\./i.test(location.hostname);

  if (isAmazon) {
    out.title = txt('#productTitle') || txt('#title');
    var im = d.querySelector('#landingImage, #imgBlkFront, #main-image');
    if (im) {
      var dyn = im.getAttribute('data-a-dynamic-image');
      var best = '';
      if (dyn) { try { var o = JSON.parse(dyn), w = 0; for (var k in o) { if (o[k][0] > w) { w = o[k][0]; best = k; } } } catch (e) {} }
      out.image = im.getAttribute('data-old-hires') || best || im.getAttribute('src') || '';
    }
    out.price = num(txt('#corePrice_feature_div .a-offscreen') || txt('#corePriceDisplay_desktop_feature_div .a-offscreen') || txt('#apex_desktop .a-offscreen') || txt('.a-price .a-offscreen') || attr('#twister-plus-price-data-price', 'value'));
    var cur = txt('#corePrice_feature_div .a-price-symbol') || txt('.a-price-symbol');
    out.currency = /AED|د\.إ/.test(cur) ? 'AED' : /TL|₺/.test(cur) ? 'TRY' : /SAR|ر\.س/.test(cur) ? 'SAR' : /€/.test(cur) ? 'EUR' : /£/.test(cur) ? 'GBP' : /\$/.test(cur) ? 'USD' : '';
    var av = txt('#availability');
    out.in_stock = av ? stock(av) : (out.price != null ? true : null);
  }

  var p = jsonLd();
  if (p) {
    out.title = out.title || String(p.name || '').trim();
    out.image = out.image || img(p.image);
    var of = [].concat(p.offers || [])[0] || {};
    if (out.price == null) out.price = num(of.price != null ? of.price : of.lowPrice);
    out.currency = out.currency || of.priceCurrency || '';
    if (out.in_stock == null) out.in_stock = stock(of.availability);
  }
  out.title = out.title || meta('og:title') || d.title;
  out.image = out.image || meta('og:image');
  if (out.price == null) out.price = num(meta('product:price:amount') || meta('og:price:amount'));
  out.currency = out.currency || meta('product:price:currency') || meta('og:price:currency');
  if (out.image) { try { out.image = new URL(out.image, location.href).href; } catch (e) {} }
  out.title = String(out.title || '').slice(0, 200);

  var target = APP + '/add#d=' + encodeURIComponent(JSON.stringify(out));
  var w = window.open(target, 'minilist_add', 'width=460,height=780,noopener=no');
  if (!w) location.href = target;
})();
