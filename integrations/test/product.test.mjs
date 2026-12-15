import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  detectStore, extractUrl, extractAsin, canonicalUrl, withAffiliate,
  titleFromAmazonSlug, parseProductHtml, describeUrl, isShortLink,
} from '../supabase/functions/_shared/product.mjs';

const TAGS = { amazon_ae: 'minilist-21', amazon_tr: 'minilisttr-21' };

test('mağaza tespiti', () => {
  assert.equal(detectStore('https://www.amazon.ae/dp/B07XYZ1234').id, 'amazon_ae');
  assert.equal(detectStore('https://www.amazon.com.tr/dp/B07XYZ1234').id, 'amazon_tr');
  assert.equal(detectStore('https://www.trendyol.com/x/y-p-123').id, 'trendyol');
  assert.equal(detectStore('https://www.noon.com/uae-en/x/N123/p/').id, 'noon');
  assert.equal(detectStore('https://example.com/a').id, 'other');
  assert.ok(isShortLink('https://amzn.to/3abcDEF'));
});

test('paylaş metninden link', () => {
  assert.equal(extractUrl('Şuna bak: Chicco Puset https://ty.gl/abc123.'), 'https://ty.gl/abc123');
  assert.equal(extractUrl('link yok'), null);
});

test('ASIN ve kanonik Amazon linki', () => {
  const u = 'https://www.amazon.ae/Philips-Avent-Baby-Monitor/dp/B08ABCDEF1/ref=sr_1_3?keywords=monitor&qid=1&th=1';
  assert.equal(extractAsin(u), 'B08ABCDEF1');
  assert.equal(canonicalUrl(u), 'https://www.amazon.ae/dp/B08ABCDEF1');
  assert.equal(extractAsin('https://www.amazon.com.tr/gp/product/B0C1234567?psc=1'), 'B0C1234567');
  assert.equal(titleFromAmazonSlug(u), 'Philips Avent Baby Monitor');
});

test('ortaklık etiketi', () => {
  assert.equal(withAffiliate('https://amazon.ae/x/dp/B08ABCDEF1?tag=baskasi-21', TAGS), 'https://www.amazon.ae/dp/B08ABCDEF1?tag=minilist-21');
  assert.equal(withAffiliate('https://www.amazon.com.tr/dp/B0C1234567', TAGS), 'https://www.amazon.com.tr/dp/B0C1234567?tag=minilisttr-21');
  // etiketi olmayan pazar ve Amazon dışı mağaza değişmez
  assert.equal(withAffiliate('https://www.amazon.de/dp/B0C1234567', TAGS), 'https://www.amazon.de/dp/B0C1234567');
  assert.equal(withAffiliate('https://www.trendyol.com/a-p-1', TAGS), 'https://www.trendyol.com/a-p-1');
});

test('takip parametreleri temizlenir', () => {
  assert.equal(
    canonicalUrl('https://www.Trendyol.com/chicco/puset-p-12345?boutiqueId=61&merchantId=99&utm_source=wa&v=2#reviews'),
    'https://www.trendyol.com/chicco/puset-p-12345?v=2');
});

test('JSON-LD Product (Trendyol benzeri, TR fiyat biçimi)', () => {
  const html = `<html><head><title>x</title>
  <script type="application/ld+json">{"@context":"https://schema.org","@type":"Product","name":"Chicco Liteway Puset &amp; Ana Kucağı",
  "image":["https://cdn.example.com/p1.jpg"],"brand":{"@type":"Brand","name":"Chicco"},
  "offers":{"@type":"Offer","price":"12.499,90","priceCurrency":"TRY","availability":"https://schema.org/InStock"}}</script></head></html>`;
  const r = parseProductHtml(html, 'https://www.trendyol.com/chicco/puset-p-1');
  assert.equal(r.title, 'Chicco Liteway Puset & Ana Kucağı');
  assert.equal(r.price, 12499.9);
  assert.equal(r.currency, 'TRY');
  assert.equal(r.in_stock, true);
  assert.equal(r.brand, 'Chicco');
  assert.equal(r.image, 'https://cdn.example.com/p1.jpg');
});

test('@graph içinde ürün + stok yok', () => {
  const html = `<script type="application/ld+json">{"@graph":[{"@type":"WebPage"},{"@type":["Product"],"name":"Bebek Telsizi",
  "image":{"url":"/img/m.png"},"offers":[{"@type":"Offer","price":349,"priceCurrency":"AED","availability":"OutOfStock"}]}]}</script>`;
  const r = parseProductHtml(html, 'https://www.noon.com/uae-en/monitor/N1/p/');
  assert.equal(r.price, 349);
  assert.equal(r.in_stock, false);
  assert.equal(r.image, 'https://www.noon.com/img/m.png');
});

test('JSON-LD yoksa Open Graph + meta fiyat', () => {
  const html = `<meta property="og:title" content="Müslin Örtü 3&#39;lü | Hepsiburada">
  <meta content="https://img.hb.com/m.jpg" property="og:image">
  <meta property="product:price:amount" content="1,299.50"><meta property="product:price:currency" content="TRY">`;
  const r = parseProductHtml(html, 'https://www.hepsiburada.com/muslin-p-HB1');
  assert.equal(r.title, "Müslin Örtü 3'lü");
  assert.equal(r.price, 1299.5);
  assert.equal(r.currency, 'TRY');
  assert.equal(r.image, 'https://img.hb.com/m.jpg');
});

test('ProductGroup varyantı', () => {
  const html = `<script type="application/ld+json">{"@type":"ProductGroup","name":"Body Seti","image":"https://x/y.jpg",
  "hasVariant":[{"@type":"Product","offers":{"price":"199.99","priceCurrency":"TRY"}}]}</script>`;
  const r = parseProductHtml(html, 'https://www.e-bebek.com/body');
  assert.equal(r.title, 'Body Seti');
  assert.equal(r.price, 199.99);
});

test('describeUrl — Amazon sayfa çekmeden', () => {
  const d = describeUrl('https://www.amazon.ae/Graco-Stroller/dp/B0911111AA/ref=x', TAGS);
  assert.deepEqual(d, {
    store: 'amazon_ae', is_amazon: true, external_id: 'B0911111AA',
    canonical_url: 'https://www.amazon.ae/dp/B0911111AA',
    affiliate_url: 'https://www.amazon.ae/dp/B0911111AA?tag=minilist-21',
    title_hint: 'Graco Stroller', currency: 'AED',
  });
});
