-- =====================================================================
-- Minilist — Supabase (Postgres) şeması v1
-- Hediye listesi + anılar/dilekler + 18 yaşında açılacak mektuplar
-- + dijital anı defteri + Free/Pro planı
-- Misafirler hesap açmaz: tüm misafir yazmaları RPC fonksiyonlarıyla yapılır.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- Tipler ----------
create type plan_tier       as enum ('free', 'pro');
create type baby_gender     as enum ('unknown', 'girl', 'boy');
create type ui_locale       as enum ('tr', 'en');
create type member_role     as enum ('owner', 'editor');
create type item_source     as enum ('parent', 'guest_suggestion');
create type moderation      as enum ('pending', 'approved', 'rejected');
create type memory_kind     as enum ('wish', 'photo', 'voice', 'letter');
create type book_status     as enum ('collecting', 'ready');
create type payment_status  as enum ('pending', 'paid', 'refunded', 'failed');

-- ---------- Kullanıcılar (yalnızca ebeveynler ve admin) ----------
create table profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  locale       ui_locale not null default 'tr',
  is_admin     boolean   not null default false,   -- Pro hediye etme vb.
  created_at   timestamptz not null default now()
);

-- ---------- Aile sayfası ----------
create table pages (
  id               uuid primary key default gen_random_uuid(),
  slug             text unique not null check (slug ~ '^[a-z0-9-]{3,40}$'),  -- minilist.co/ela
  baby_name        text not null,
  gender           baby_gender not null default 'unknown',   -- tema bunu izler
  due_date         date,                                      -- "kaçıncı haftadasın" → hesaplanır
  birth_date       date,                                      -- doğumdan sonra girilir
  theme            text not null default 'default',
  locale           ui_locale not null default 'tr',
  plan             plan_tier not null default 'free',
  pro_granted_by   uuid references profiles(id),              -- admin hediyesi
  shipping_address text,                                      -- GİZLİ: yalnızca reserve_gift döner
  is_published     boolean not null default true,
  created_at       timestamptz not null default now()
);

-- Sayfa yetkisi: oluşturan + eş + devir (owner değişebilir)
create table page_members (
  page_id uuid references pages(id) on delete cascade,
  user_id uuid references profiles(id) on delete cascade,
  role    member_role not null default 'editor',
  primary key (page_id, user_id)
);

-- Devir daveti (sayfayı başkası kurup ebeveyne aktarabilir)
create table page_invites (
  token      text primary key default encode(gen_random_bytes(18), 'hex'),
  page_id    uuid not null references pages(id) on delete cascade,
  role       member_role not null default 'owner',
  expires_at timestamptz not null default now() + interval '14 days',
  used_at    timestamptz
);

-- ---------- Hediye listesi ----------
create table gift_items (
  id              uuid primary key default gen_random_uuid(),
  page_id         uuid not null references pages(id) on delete cascade,
  title           text not null,
  url             text,
  image_url       text,
  store           text,                      -- amazon.ae, trendyol, noon...
  price           numeric(12,2),
  currency        text not null default 'TRY',
  qty_wanted      int  not null default 1 check (qty_wanted > 0),
  is_group_gift   boolean not null default false,
  target_amount   numeric(12,2),             -- ortak hediye bütçesi
  source          item_source not null default 'parent',
  status          moderation not null default 'approved',  -- misafir önerisi 'pending' gelir
  suggested_by    text,
  sort_order      int not null default 0,
  created_at      timestamptz not null default now()
);

create table gift_reservations (
  id           uuid primary key default gen_random_uuid(),
  item_id      uuid not null references gift_items(id) on delete cascade,
  page_id      uuid not null references pages(id) on delete cascade,
  guest_name   text not null,
  qty          int not null default 1 check (qty > 0),
  amount       numeric(12,2),               -- ortak hediyede katkı
  note_to_baby text,                        -- anı defterine de akar
  guest_token  text not null default encode(gen_random_bytes(12), 'hex'), -- misafir kendi kaydını iptal edebilsin
  created_at   timestamptz not null default now()
);

-- ---------- Anılar, dilekler, fotoğraf, ses, mektup ----------
create table memories (
  id          uuid primary key default gen_random_uuid(),
  page_id     uuid not null references pages(id) on delete cascade,
  author_name text not null,
  relation    text,                          -- babaanne, teyze, arkadaş...
  kind        memory_kind not null,
  body        text,                          -- dilek / mektup metni
  media_path  text,                          -- storage: memory-media/<page_id>/<uuid>
  unlock_at   date,                          -- yalnızca 'letter': 18. doğum günü
  status      moderation not null default 'pending',
  created_at  timestamptz not null default now(),
  check (kind <> 'letter' or unlock_at is not null)
);

-- Misafirlerden isim önerisi
create table name_suggestions (
  id          uuid primary key default gen_random_uuid(),
  page_id     uuid not null references pages(id) on delete cascade,
  author_name text not null,
  name        text not null,
  status      moderation not null default 'pending',
  created_at  timestamptz not null default now()
);

-- ---------- Anı defteri ----------
create table memory_books (
  page_id      uuid primary key references pages(id) on delete cascade,
  status       book_status not null default 'collecting',
  title        text,
  share_token  text unique default encode(gen_random_bytes(16), 'hex'), -- kalıcı link
  pdf_path     text,                         -- yalnızca Pro
  generated_at timestamptz
);

-- ---------- Ödemeler (Polar) ----------
create table payments (
  id           uuid primary key default gen_random_uuid(),
  page_id      uuid not null references pages(id) on delete cascade,
  provider     text not null default 'polar',
  provider_ref text unique,                  -- Polar checkout/order id (webhook ile)
  amount       numeric(12,2) not null,
  currency     text not null,
  status       payment_status not null default 'pending',
  created_at   timestamptz not null default now()
);

create index on gift_items (page_id, sort_order);
create index on gift_reservations (item_id);
create index on memories (page_id, status, created_at);
create index on name_suggestions (page_id);

-- =====================================================================
-- Yardımcı fonksiyonlar
-- =====================================================================
create or replace function is_member(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from page_members where page_id = p and user_id = auth.uid())
      or exists (select 1 from profiles where id = auth.uid() and is_admin);
$$;

create or replace function is_pro(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select plan = 'pro' from pages where id = p;
$$;

-- =====================================================================
-- Herkese açık görünümler (adres ve onaysız içerik yok)
-- =====================================================================
create view public_pages with (security_invoker = false) as
  select id, slug, baby_name, gender, due_date, birth_date, theme, locale, plan
  from pages where is_published;

create view public_items with (security_invoker = false) as
  select i.id, i.page_id, i.title, i.url, i.image_url, i.store, i.price, i.currency,
         i.qty_wanted, i.is_group_gift, i.target_amount, i.sort_order,
         coalesce(sum(r.qty), 0)    as qty_reserved,
         coalesce(sum(r.amount), 0) as amount_collected
  from gift_items i
  left join gift_reservations r on r.item_id = i.id
  where i.status = 'approved'
  group by i.id;

-- Mühürlü mektuplar: tarih gelene kadar metin ve medya gizli (ebeveyn dahil)
create view public_memories with (security_invoker = false) as
  select id, page_id, author_name, relation, kind, created_at, unlock_at,
         case when kind = 'letter' and unlock_at > current_date then null else body end       as body,
         case when kind = 'letter' and unlock_at > current_date then null else media_path end as media_path
  from memories where status = 'approved';

-- =====================================================================
-- RLS: tablolar kapalı, erişim üyelik + RPC ile
-- =====================================================================
alter table profiles          enable row level security;
alter table pages             enable row level security;
alter table page_members      enable row level security;
alter table page_invites      enable row level security;
alter table gift_items        enable row level security;
alter table gift_reservations enable row level security;
alter table memories          enable row level security;
alter table name_suggestions  enable row level security;
alter table memory_books      enable row level security;
alter table payments          enable row level security;

create policy "own profile" on profiles for all using (id = auth.uid()) with check (id = auth.uid());

create policy "members read page"   on pages for select using (is_member(id));
create policy "members update page" on pages for update using (is_member(id))
  with check (is_member(id));          -- plan değişimi yalnızca webhook/admin (trigger aşağıda)

create policy "members see members" on page_members for select using (is_member(page_id));

create policy "members manage items" on gift_items for all using (is_member(page_id)) with check (is_member(page_id));
create policy "members see reservations" on gift_reservations for select using (is_member(page_id));
create policy "members moderate memories" on memories for select using (is_member(page_id) and kind <> 'letter');
create policy "members update memories" on memories for update using (is_member(page_id));
create policy "members delete memories" on memories for delete using (is_member(page_id));
create policy "members names" on name_suggestions for all using (is_member(page_id)) with check (is_member(page_id));
create policy "members book" on memory_books for select using (is_member(page_id));
create policy "members payments" on payments for select using (is_member(page_id));

-- Ebeveyn plan alanını kendisi Pro yapamasın
create or replace function guard_plan() returns trigger language plpgsql as $$
begin
  if new.plan is distinct from old.plan
     and coalesce(auth.role(), '') <> 'service_role'
     and not exists (select 1 from profiles where id = auth.uid() and is_admin) then
    raise exception 'plan can only change via payment or admin';
  end if;
  return new;
end $$;
create trigger pages_guard_plan before update on pages for each row execute function guard_plan();

-- =====================================================================
-- RPC: sayfa oluşturma (giriş yapmış ebeveyn)
-- =====================================================================
create or replace function create_page(p_slug text, p_baby_name text, p_weeks int, p_locale ui_locale default 'tr')
returns uuid language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  insert into pages (slug, baby_name, due_date, locale)
  values (lower(p_slug), p_baby_name,
          case when p_weeks between 1 and 42 then current_date + (40 - p_weeks) * 7 end,
          p_locale)
  returning id into pid;
  insert into page_members values (pid, auth.uid(), 'owner');
  insert into memory_books (page_id) values (pid);
  return pid;
end $$;

-- =====================================================================
-- RPC: misafir işlemleri (anon) — tek kapı
-- =====================================================================
create or replace function reserve_gift(p_item uuid, p_name text, p_qty int default 1,
                                        p_amount numeric default null, p_note text default null)
returns table (reservation_id uuid, guest_token text, shipping_address text)
language plpgsql security definer set search_path = public as $$
declare it gift_items; taken int; rid uuid; tok text;
begin
  select * into it from gift_items where id = p_item and status = 'approved' for update;
  if not found then raise exception 'item not found'; end if;
  if length(trim(p_name)) < 2 then raise exception 'name required'; end if;

  if not it.is_group_gift then
    select coalesce(sum(qty), 0) into taken from gift_reservations where item_id = p_item;
    if taken + p_qty > it.qty_wanted then raise exception 'already reserved'; end if;
  elsif p_amount is null or p_amount <= 0 then
    raise exception 'amount required for group gift';
  end if;

  insert into gift_reservations (item_id, page_id, guest_name, qty, amount, note_to_baby)
  values (p_item, it.page_id, trim(p_name), p_qty, p_amount, nullif(trim(p_note), ''))
  returning id, gift_reservations.guest_token into rid, tok;

  return query select rid, tok, (select pg.shipping_address from pages pg where pg.id = it.page_id);
end $$;

create or replace function cancel_reservation(p_id uuid, p_token text) returns void
language sql security definer set search_path = public as $$
  delete from gift_reservations where id = p_id and guest_token = p_token;
$$;

create or replace function add_memory(p_page uuid, p_name text, p_kind memory_kind,
                                      p_body text default null, p_media text default null,
                                      p_relation text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare mid uuid; pg pages; n int;
begin
  select * into pg from pages where id = p_page and is_published;
  if not found then raise exception 'page not found'; end if;

  -- Pro özellikleri
  if p_kind in ('voice', 'letter') and pg.plan <> 'pro' then raise exception 'pro feature'; end if;
  -- Ücretsiz planda anı sınırı
  if pg.plan = 'free' then
    select count(*) into n from memories where page_id = p_page;
    if n >= 50 then raise exception 'free limit reached'; end if;
  end if;

  insert into memories (page_id, author_name, relation, kind, body, media_path, unlock_at, status)
  values (p_page, trim(p_name), p_relation, p_kind, p_body, p_media,
          case when p_kind = 'letter'
               then coalesce(pg.birth_date, pg.due_date, current_date) + interval '18 years' end,
          case when p_kind = 'letter' then 'approved'::moderation else 'pending'::moderation end)
  returning id into mid;
  return mid;
end $$;

create or replace function suggest_item(p_page uuid, p_name text, p_title text, p_url text)
returns uuid language sql security definer set search_path = public as $$
  insert into gift_items (page_id, title, url, source, status, suggested_by)
  values (p_page, p_title, p_url, 'guest_suggestion', 'pending', trim(p_name))
  returning id;
$$;

create or replace function suggest_name(p_page uuid, p_author text, p_name text)
returns uuid language sql security definer set search_path = public as $$
  insert into name_suggestions (page_id, author_name, name) values (p_page, trim(p_author), trim(p_name))
  returning id;
$$;

-- Devir: davet linkini açan giriş yapmış kullanıcı sahip olur
create or replace function accept_invite(p_token text) returns uuid
language plpgsql security definer set search_path = public as $$
declare inv page_invites;
begin
  select * into inv from page_invites where token = p_token and used_at is null and expires_at > now() for update;
  if not found then raise exception 'invalid invite'; end if;
  insert into page_members values (inv.page_id, auth.uid(), inv.role)
    on conflict (page_id, user_id) do update set role = excluded.role;
  update page_invites set used_at = now() where token = p_token;
  return inv.page_id;
end $$;

-- Admin: sayfaya ücretsiz Pro
create or replace function admin_grant_pro(p_page uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and is_admin) then raise exception 'admin only'; end if;
  update pages set plan = 'pro', pro_granted_by = auth.uid() where id = p_page;
end $$;

-- =====================================================================
-- Yetkiler
-- =====================================================================
revoke all on all tables in schema public from anon;
grant select on public_pages, public_items, public_memories to anon, authenticated;
grant execute on function reserve_gift, cancel_reservation, add_memory, suggest_item, suggest_name to anon, authenticated;
grant execute on function create_page, accept_invite, admin_grant_pro to authenticated;

-- =====================================================================
-- Storage (Supabase panelinden ya da SQL ile)
--  bucket: memory-media  (private)  → misafir yüklemesi imzalı upload URL ile (Edge Function)
--  bucket: book-pdfs     (private)  → yalnızca Pro, imzalı indirme linki
-- Polar webhook → Edge Function (service_role) → payments.status = 'paid' + pages.plan = 'pro'
-- =====================================================================

-- =====================================================================
-- v1.1 — KOLAY ÜRÜN EKLEME + FİYAT / STOK ALARMI
-- Akış: link yapıştır / paylaş menüsü / liste içe aktar
--   → Edge Function "fetch-product" (JSON-LD + Open Graph + mağaza API'leri)
--   → ad, görsel, fiyat, para birimi, stok otomatik dolar
-- Periyodik kontrol: pg_cron → Edge Function "price-check" → price_history
--   → koşul sağlanırsa notifications kuyruğu → e-posta / web push / WhatsApp
-- =====================================================================

create type alarm_kind     as enum ('price_below', 'price_drop_pct', 'back_in_stock');
create type notify_channel as enum ('email', 'push', 'whatsapp');
create type import_status  as enum ('queued', 'running', 'done', 'failed');

-- Ürün kartına otomatik doldurulan alanlar
alter table gift_items
  add column canonical_url   text,          -- takip parametreleri temizlenmiş link (tekilleştirme)
  add column affiliate_url   text,          -- misafirin tıkladığı link (komisyon)
  add column external_id     text,          -- ASIN, Trendyol contentId, Noon SKU...
  add column in_stock        boolean,
  add column last_price      numeric(12,2),
  add column lowest_price    numeric(12,2),
  add column last_checked_at timestamptz,
  add column track_price     boolean not null default true;

create unique index gift_items_page_canonical on gift_items (page_id, canonical_url) where canonical_url is not null;

-- Fiyat geçmişi (grafik + "son 30 günün en düşüğü" rozeti)
create table price_history (
  id         bigint generated always as identity primary key,
  item_id    uuid not null references gift_items(id) on delete cascade,
  price      numeric(12,2),
  currency   text,
  in_stock   boolean,
  checked_at timestamptz not null default now()
);
create index on price_history (item_id, checked_at desc);

-- Alarmlar: ebeveyn (hesaplı) ya da misafir (e-posta ile, hesapsız)
create table price_alerts (
  id            uuid primary key default gen_random_uuid(),
  item_id       uuid not null references gift_items(id) on delete cascade,
  page_id       uuid not null references pages(id) on delete cascade,
  user_id       uuid references profiles(id) on delete cascade,  -- ebeveyn
  guest_email   text,                                            -- misafir
  kind          alarm_kind not null,
  target_price  numeric(12,2),            -- price_below
  drop_pct      int check (drop_pct between 1 and 90),   -- price_drop_pct
  channel       notify_channel not null default 'email',
  is_active     boolean not null default true,
  unsub_token   text not null default encode(gen_random_bytes(12), 'hex'),
  last_fired_at timestamptz,
  created_at    timestamptz not null default now(),
  check (user_id is not null or guest_email is not null),
  check (kind <> 'price_below'    or target_price is not null),
  check (kind <> 'price_drop_pct' or drop_pct is not null)
);
create index on price_alerts (item_id) where is_active;

-- Gönderim kuyruğu (Edge Function okur, gönderir, sent_at yazar)
create table notifications (
  id         bigint generated always as identity primary key,
  alert_id   uuid references price_alerts(id) on delete set null,
  channel    notify_channel not null,
  recipient  text not null,
  payload    jsonb not null,             -- ürün, eski/yeni fiyat, link, dil
  sent_at    timestamptz,
  error      text,
  created_at timestamptz not null default now()
);

-- Toplu içe aktarma (Amazon wish list, Trendyol koleksiyon, CSV/Google Sheet)
create table import_jobs (
  id         uuid primary key default gen_random_uuid(),
  page_id    uuid not null references pages(id) on delete cascade,
  source_url text not null,
  status     import_status not null default 'queued',
  items_found int, items_added int,
  error      text,
  created_at timestamptz not null default now()
);

alter table price_history enable row level security;
alter table price_alerts  enable row level security;
alter table notifications enable row level security;   -- yalnızca service_role
alter table import_jobs   enable row level security;

create policy "members price history" on price_history for select
  using (exists (select 1 from gift_items i where i.id = item_id and is_member(i.page_id)));
create policy "members own alerts" on price_alerts for all
  using (user_id = auth.uid() and is_member(page_id)) with check (user_id = auth.uid() and is_member(page_id));
create policy "members imports" on import_jobs for all using (is_member(page_id)) with check (is_member(page_id));

-- Misafir alarmı (hesapsız): "Fiyatı düşünce bana haber ver"
create or replace function guest_create_alert(p_item uuid, p_email text, p_kind alarm_kind,
                                              p_target numeric default null, p_pct int default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare it gift_items; aid uuid;
begin
  select * into it from gift_items where id = p_item and status = 'approved';
  if not found then raise exception 'item not found'; end if;
  if p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email'; end if;
  if (select count(*) from price_alerts where guest_email = lower(p_email) and is_active) >= 20 then
    raise exception 'too many alerts';
  end if;
  insert into price_alerts (item_id, page_id, guest_email, kind, target_price, drop_pct)
  values (p_item, it.page_id, lower(p_email), p_kind, p_target, p_pct)
  returning id into aid;
  return aid;
end $$;

create or replace function unsubscribe_alert(p_token text) returns void
language sql security definer set search_path = public as $$
  update price_alerts set is_active = false where unsub_token = p_token;
$$;

-- Fiyat kontrolünden sonra çağrılır (service_role): geçmişe yazar, alarmları tetikler
create or replace function record_price(p_item uuid, p_price numeric, p_currency text, p_in_stock boolean)
returns int language plpgsql security definer set search_path = public as $$
declare it gift_items; a price_alerts; fired int := 0; hit boolean; rcpt text;
begin
  select * into it from gift_items where id = p_item for update;
  if not found then return 0; end if;

  insert into price_history (item_id, price, currency, in_stock) values (p_item, p_price, p_currency, p_in_stock);

  for a in select * from price_alerts where item_id = p_item and is_active
             and (last_fired_at is null or last_fired_at < now() - interval '24 hours') loop
    hit := case a.kind
      when 'price_below'    then p_price is not null and p_price <= a.target_price
      when 'price_drop_pct' then p_price is not null and it.last_price is not null
                                 and p_price <= it.last_price * (100 - a.drop_pct) / 100.0
      when 'back_in_stock'  then coalesce(it.in_stock, true) = false and p_in_stock
    end;
    if hit then
      rcpt := coalesce(a.guest_email, (select email from auth.users where id = a.user_id));
      insert into notifications (alert_id, channel, recipient, payload)
      values (a.id, a.channel, rcpt, jsonb_build_object(
        'item', it.title, 'url', coalesce(it.affiliate_url, it.url),
        'old_price', it.last_price, 'new_price', p_price, 'currency', p_currency,
        'kind', a.kind, 'unsub', a.unsub_token));
      update price_alerts set last_fired_at = now() where id = a.id;
      fired := fired + 1;
    end if;
  end loop;

  update gift_items set last_price = p_price, in_stock = p_in_stock, last_checked_at = now(),
         lowest_price = least(coalesce(lowest_price, p_price), p_price)
  where id = p_item;
  return fired;
end $$;

-- public_items görünümüne fiyat/stok alanları (sütunlar değiştiği için yeniden oluşturulur)
drop view if exists public_items;
create view public_items with (security_invoker = false) as
  select i.id, i.page_id, i.title, coalesce(i.affiliate_url, i.url) as url, i.image_url, i.store,
         coalesce(i.last_price, i.price) as price, i.currency, i.in_stock, i.lowest_price,
         i.qty_wanted, i.is_group_gift, i.target_amount, i.sort_order,
         coalesce(sum(r.qty), 0)    as qty_reserved,
         coalesce(sum(r.amount), 0) as amount_collected
  from gift_items i
  left join gift_reservations r on r.item_id = i.id
  where i.status = 'approved'
  group by i.id;

grant select on public_items to anon, authenticated;
grant execute on function guest_create_alert, unsubscribe_alert to anon, authenticated;
revoke execute on function record_price from anon, authenticated;

-- Zamanlama (Supabase'de pg_cron + pg_net açıkken):
-- select cron.schedule('price-check', '0 */6 * * *',
--   $$ select net.http_post(url := '<PROJECT_URL>/functions/v1/price-check',
--        headers := jsonb_build_object('Authorization', 'Bearer <SERVICE_ROLE_KEY>')) $$);

-- =====================================================================
-- v1.2 — ÖDÜNÇ ALMA
-- Ebeveyn bir ürünü "ödünç de olur" diye işaretler (beşik, ana kucağı, puset...).
-- Misafir satın almak yerine "Bende var, ödünç veririm" der; iade tarihi verir.
-- İade tarihinden 7 gün önce ebeveyne hatırlatma, iade edilince kayıt kapanır.
-- =====================================================================

create type reservation_kind as enum ('buy', 'contribute', 'lend');

alter table gift_items
  add column accepts_loan boolean not null default false;   -- "ödünç de olur"

alter table gift_reservations
  add column kind           reservation_kind not null default 'buy',
  add column lender_contact text,           -- telefon/e-posta: yalnızca ebeveyn görür
  add column loan_until     date,           -- iade tarihi (boşsa "ihtiyaç bitince")
  add column condition_note text,           -- "2 yaşında, temiz, kılıfı yıkandı"
  add column returned_at    timestamptz,
  add column reminder_sent_at timestamptz,
  add constraint loan_fields check (kind = 'lend' or (loan_until is null and returned_at is null));

alter table notifications add column reservation_id uuid references gift_reservations(id) on delete set null;

-- Misafir: ödünç verme teklifi
create or replace function offer_loan(p_item uuid, p_name text, p_contact text,
                                      p_until date default null, p_condition text default null,
                                      p_note text default null)
returns table (reservation_id uuid, guest_token text, shipping_address text)
language plpgsql security definer set search_path = public as $$
declare it gift_items; taken int; rid uuid; tok text;
begin
  select * into it from gift_items where id = p_item and status = 'approved' for update;
  if not found then raise exception 'item not found'; end if;
  if not it.accepts_loan then raise exception 'item does not accept loans'; end if;
  if length(trim(p_name)) < 2 or length(trim(coalesce(p_contact, ''))) < 5 then
    raise exception 'name and contact required';
  end if;
  if p_until is not null and p_until <= current_date then raise exception 'return date must be in the future'; end if;

  select coalesce(sum(qty), 0) into taken from gift_reservations where item_id = p_item and kind <> 'contribute';
  if taken >= it.qty_wanted then raise exception 'already covered'; end if;

  insert into gift_reservations (item_id, page_id, guest_name, qty, kind, lender_contact,
                                 loan_until, condition_note, note_to_baby)
  values (p_item, it.page_id, trim(p_name), 1, 'lend', trim(p_contact),
          p_until, nullif(trim(p_condition), ''), nullif(trim(p_note), ''))
  returning id, gift_reservations.guest_token into rid, tok;

  return query select rid, tok, (select pg.shipping_address from pages pg where pg.id = it.page_id);
end $$;

-- Ebeveyn: iade edildi olarak işaretle
create or replace function mark_returned(p_reservation uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update gift_reservations set returned_at = now()
  where id = p_reservation and kind = 'lend' and is_member(page_id);
  if not found then raise exception 'not allowed'; end if;
end $$;

-- Günlük cron: iade tarihine 7 gün kala ebeveyn(ler)e hatırlatma kuyruğa
create or replace function queue_loan_reminders() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  with due as (
    update gift_reservations r set reminder_sent_at = now()
    where kind = 'lend' and returned_at is null and reminder_sent_at is null
      and loan_until is not null and loan_until <= current_date + 7
    returning r.id, r.page_id, r.item_id, r.guest_name, r.lender_contact, r.loan_until
  )
  insert into notifications (reservation_id, channel, recipient, payload)
  select d.id, 'email', u.email,
         jsonb_build_object('type', 'loan_return', 'item', i.title, 'lender', d.guest_name,
                            'contact', d.lender_contact, 'return_by', d.loan_until)
  from due d
  join gift_items i on i.id = d.item_id
  join page_members m on m.page_id = d.page_id
  join auth.users u on u.id = m.user_id;
  get diagnostics n = row_count;
  return n;
end $$;

-- Satın alma/katkı akışı ödünç verilmiş adetleri de saysın
create or replace function reserve_gift(p_item uuid, p_name text, p_qty int default 1,
                                        p_amount numeric default null, p_note text default null)
returns table (reservation_id uuid, guest_token text, shipping_address text)
language plpgsql security definer set search_path = public as $$
declare it gift_items; taken int; rid uuid; tok text;
begin
  select * into it from gift_items where id = p_item and status = 'approved' for update;
  if not found then raise exception 'item not found'; end if;
  if length(trim(p_name)) < 2 then raise exception 'name required'; end if;

  if not it.is_group_gift then
    select coalesce(sum(qty), 0) into taken from gift_reservations where item_id = p_item and kind <> 'contribute';
    if taken + p_qty > it.qty_wanted then raise exception 'already reserved'; end if;
  elsif p_amount is null or p_amount <= 0 then
    raise exception 'amount required for group gift';
  end if;

  insert into gift_reservations (item_id, page_id, guest_name, qty, amount, note_to_baby, kind)
  values (p_item, it.page_id, trim(p_name), p_qty, p_amount, nullif(trim(p_note), ''),
          case when it.is_group_gift then 'contribute'::reservation_kind else 'buy'::reservation_kind end)
  returning id, gift_reservations.guest_token into rid, tok;

  return query select rid, tok, (select pg.shipping_address from pages pg where pg.id = it.page_id);
end $$;

drop view if exists public_items;
create view public_items with (security_invoker = false) as
  select i.id, i.page_id, i.title, coalesce(i.affiliate_url, i.url) as url, i.image_url, i.store,
         coalesce(i.last_price, i.price) as price, i.currency, i.in_stock, i.lowest_price,
         i.qty_wanted, i.is_group_gift, i.target_amount, i.accepts_loan, i.sort_order,
         coalesce(sum(r.qty)    filter (where r.kind <> 'contribute'), 0) as qty_reserved,
         coalesce(sum(r.qty)    filter (where r.kind = 'lend'), 0)        as qty_loaned,
         coalesce(sum(r.amount) filter (where r.kind = 'contribute'), 0)  as amount_collected
  from gift_items i
  left join gift_reservations r on r.item_id = i.id
  where i.status = 'approved'
  group by i.id;

grant select on public_items to anon, authenticated;
grant execute on function offer_loan to anon, authenticated;
grant execute on function mark_returned to authenticated;
revoke execute on function queue_loan_reminders from anon, authenticated;
-- select cron.schedule('loan-reminders', '0 9 * * *', $$ select queue_loan_reminders() $$);

-- =====================================================================
-- Yetki sıkılaştırma (canlıya yüklenen sürümle aynı)
-- Postgres fonksiyonlara varsayılan olarak herkese çalıştırma izni verir; yalnızca gerekenleri aç.
-- =====================================================================
revoke execute on all functions in schema public from public, anon;
grant execute on function reserve_gift, cancel_reservation, add_memory, suggest_item, suggest_name,
  guest_create_alert, unsubscribe_alert, offer_loan to anon, authenticated;
grant execute on function create_page, accept_invite, admin_grant_pro, mark_returned, is_member to authenticated;
revoke execute on function record_price, queue_loan_reminders from authenticated;
