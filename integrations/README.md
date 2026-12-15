# Minilist — ürün ekleme entegrasyonları

Bu paket, ebeveynin herhangi bir mağazadan listeye ürün eklemesini kolaylaştırır ve fiyat/stok alarmlarını besler.

## İçerik

| Yol | Ne işe yarar |
|---|---|
| `supabase/migrations/…_minilist_schema.sql` | Tüm veritabanı: liste, anılar, mektuplar, anı defteri, Pro, ödünç alma, fiyat alarmı |
| `supabase/functions/fetch-product` | Link (veya paylaşılan metin) → ad, görsel, fiyat, stok, ASIN, ortaklık linki. İstenirse doğrudan listeye kaydeder |
| `supabase/functions/price-check` | Cron ile çalışır; fiyatları kontrol eder, `record_price` ile alarmları tetikler |
| `supabase/functions/_shared/product.mjs` | Mağaza tespiti, link temizleme, Amazon ASIN + etiket, JSON-LD / Open Graph ayrıştırma |
| `supabase/functions/_shared/fetch-page.mjs` | Güvenli sayfa çekme (özel ağ adresleri engelli, zaman aşımı, boyut sınırı) |
| `web/public/add.html` | "Minilist'e ekle" ekranı (TR/EN). Butondan, telefon paylaş menüsünden ya da link yapıştırarak açılır |
| `web/public/install-button.html` | Yer imi butonunu kurma sayfası |
| `web/public/bookmarklet.txt` | Hazır `javascript:` linki (minilist.co için derlendi) |
| `web/public/manifest.webmanifest` | Android'de "Paylaş → Minilist" için share target |
| `web/button/minilist-button.js` | Butonun okunabilir kaynağı; `npm run build:button` ile derlenir |

## Ürün nasıl eklenir?

1. **Bilgisayar:** Yer imleri çubuğundaki *Minilist'e ekle* butonu. Kullanıcının açık olan ürün sayfasından bilgiyi okur (Amazon dahil), `minilist.co/add` ekranını doldurulmuş açar.
2. **Android:** Siteyi ana ekrana ekleyince mağaza uygulamasında *Paylaş → Minilist* çıkar.
3. **iPhone / her yer:** Linki kopyala, `minilist.co/add`'de yapıştır.

Ekran; liste seçimi, ad/fiyat/görsel düzeltme, adet, ortak hediye, "ödünç de olur" ve "%10 düşünce haber ver" alarmını tek sayfada sunar.

## Amazon notu

- Amazon sayfaları sunucudan **çekilmez**. ASIN ve ortaklık etiketi linkten çıkarılır; ad/görsel/fiyatı buton kullanıcının kendi tarayıcısında okur.
- Amazon fiyat takibi, Associates hesabı nitelikli satışa ulaşıp **Creators API** erişimi açılana kadar kapalıdır (`AMAZON_CREATORS_API=on` + `fetch-product` içindeki `amazonLookup`). Bu süre içinde Amazon alarmları kaydedilir ama tetiklenmez; ekran bunu kullanıcıya söyler.

## Kurulum

```bash
supabase link --project-ref <REF>
supabase db push                                     # şemayı yükler
supabase secrets set APP_ORIGIN=https://minilist.co \
  AMAZON_TAG_AE=<ae-etiketi> AMAZON_TAG_TR=<tr-etiketi> CRON_SECRET=<uzun-rastgele>
supabase functions deploy fetch-product
supabase functions deploy price-check --no-verify-jwt   # cron gizli başlıkla çağırır
```

Cron (SQL editöründe, `pg_cron` ve `pg_net` açıkken):

```sql
select cron.schedule('price-check', '0 */6 * * *', $$
  select net.http_post(url := 'https://<REF>.supabase.co/functions/v1/price-check',
                       headers := jsonb_build_object('x-cron-secret', '<CRON_SECRET>')) $$);
select cron.schedule('loan-reminders', '0 9 * * *', $$ select queue_loan_reminders() $$);
```

`web/public/add.html` içindeki `__SUPABASE_URL__` ve `__SUPABASE_ANON_KEY__` değerlerini doldurun (anon key herkese açık olabilir; erişimi RLS korur). `web/public` klasörü Vercel'e olduğu gibi yüklenebilir (`vercel.json` `/add` adresini açar). Manifest ikonları (`/icons/…`) eklenmeli.

## Testler

```bash
npm test                 # 11 birim testi + 19 tarayıcı testi (sahte Amazon/Trendyol sayfası, sahte Supabase)
npm run check:functions  # Deno tip kontrolü
```

## Bilinen sınırlar

- Bazı mağazalar bot isteklerini engelleyebilir; o zaman `fetch-product` yalnızca linkten çıkarılanı döner ve ekran eksikleri ebeveyne doldurtur. Butonla eklemede bu sorun yoktur.
- `fetch-page` özel IP'leri ada göre engeller; DNS'i özel IP'ye çözülen alan adlarına karşı ek koruma için Supabase'in çıkış kısıtlamaları kullanılmalı.
- Bildirim gönderen fonksiyon (`notifications` kuyruğunu e-posta/push ile gönderen) bu pakette yok; e-posta sağlayıcısı seçilince eklenecek.
