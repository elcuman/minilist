# Veritabanı

**Yeni kurulum:** yalnızca `00_sema_v2.sql` dosyasını Supabase > SQL Editor'da çalıştırın (boş veritabanı).
Canlı projede (wkzjdcqpnosvvfsmqkjw) 15 Aralık 2026'da bu şema kuruldu.

`01_…`, `02_…`, `03_…` dosyaları eski kurulumun tarihçesidir; yeni kurulumda çalıştırmayın.

v2 ile gelenler: ödünç alma (`guest_lend`, `mark_returned`, `queue_loan_reminders`),
fiyat/stok alarmı (`guest_price_alert`, `record_price`, `price_history`, `notifications`),
ürün bağlantısı alanları (mağaza, ASIN, ortaklık linki) ve ücretsiz planda 25 ürün sınırının sunucuda uygulanması.
