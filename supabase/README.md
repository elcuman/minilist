# Veritabanı

**Yeni kurulum:** yalnızca `00_sema_v2.sql` dosyasını Supabase > SQL Editor'da çalıştırın (boş veritabanı).
Canlı projede (wkzjdcqpnosvvfsmqkjw) 15 Aralık 2026'da bu şema kuruldu.

`01_…`, `02_…`, `03_…` dosyaları eski kurulumun tarihçesidir; yeni kurulumda çalıştırmayın.

v2 ile gelenler: ödünç alma (`guest_lend`, `mark_returned`, `queue_loan_reminders`),
fiyat/stok alarmı (`guest_price_alert`, `record_price`, `price_history`, `notifications`),
ürün bağlantısı alanları (mağaza, ASIN, ortaklık linki) ve ücretsiz planda 25 ürün sınırının sunucuda uygulanması.

## 04_v3_cocuk_linkleri_ve_anilar.sql (v3)

`00_sema_v2.sql` sonrasında SQL Editor'da bir kez çalıştırın.

- Bir hesap en fazla 10 bebek sayfası açabilir; her bebeğin kendi linki olur (`/lily`, `/noah-smith`).
- Ayrılmış linkler (`blog`, `panel`, `privacy` ...) alınamaz.
- Yeni sayfaların varsayılan dili İngilizce.
- `memories` tablosu: misafirler fotoğraf + birkaç satır bırakır (`guest_memory`), sahip onaylayınca anı duvarında ve anı defterinde görünür.
- Misafir fotoğrafları `photos/<sayfa-id>/g/<uuid>.jpg` altına gider (sayfa başına 300); sahibin kendi 30 fotoğraf kotasından ayrı sayılır.

## v4 — Polar ile ödeme (Pro, bebek sayfası başına tek seferlik)

Polar satıcı kaydı (Merchant of Record) olur: kartı o çeker, satış vergisini o öder. Ücret işlem başına %4 + 40¢.

Akış: Panel "Upgrade to Pro" → `polar-checkout` fonksiyonu Polar ödeme sayfası açar (metadata'da `page_id`) →
müşteri öder → Polar `order.paid` webhook'u → `polar-webhook` imzayı doğrular → `pages.plan='pro'`, `plan_source='polar'`.
Tam iade (`order.refunded`) Pro'yu geri alır. Aynı webhook ikinci kez gelirse `polar_events` sayesinde atlanır.

1. SQL editor'da `05_polar.sql` çalıştır (payments + polar_events tabloları).
2. Önce **sandbox.polar.sh** üzerinde: Organization → Products → "Minilist Pro" (tek seferlik, ör. $19) → ürün ID'sini kopyala.
   Settings → Developers → Access Token oluştur (checkouts:write).
3. Fonksiyonları yayınla:
   ```
   supabase functions deploy polar-checkout
   supabase functions deploy polar-webhook --no-verify-jwt
   ```
4. Polar → Settings → Webhooks → Add endpoint:
   `https://wkzjdcqpnosvvfsmqkjw.supabase.co/functions/v1/polar-webhook`, olaylar: `order.paid`, `order.refunded`. Secret'ı kopyala.
5. Supabase → Edge Functions → Secrets (değerleri kendin gir, kimseyle paylaşma):
   `POLAR_ACCESS_TOKEN`, `POLAR_WEBHOOK_SECRET`, `POLAR_PRODUCT_ID`, `POLAR_SERVER=sandbox`, `SITE_URL=https://minilist-flame.vercel.app`
6. `index.html` içinde `PAYMENTS=true` yap, yayınla. Sandbox'ta test kartıyla dene.
7. Canlıya geçiş: polar.sh'de aynı ürün/token/webhook'u oluştur, secret'ları değiştir, `POLAR_SERVER=production`.

Test: `deno test --allow-env supabase/functions/tests/polar_test.ts`
