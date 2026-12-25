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
