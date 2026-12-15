-- =====================================================================
-- Minilist şema v2 — boş bir veritabanına tek seferde kurulur.
-- 15 Aralık 2026: temel şema index.html'in kullandığı tablolar/fonksiyonlar ile
-- 01, 02, 03 dosyalarının son hâlinden yeniden oluşturuldu ve şu özellikler eklendi:
--   * Ödünç alma (ürün "ödünç de olur", misafir ödünç verir, iade hatırlatması)
--   * Fiyat / stok alarmı (misafir e-postayla, ebeveyn hesabıyla)
--   * Ürün bağlantısından otomatik bilgi için alanlar (mağaza, ASIN, ortaklık linki, fiyat geçmişi)
--   * Ücretsiz planda 25 ürün sınırı sunucuda da uygulanır
-- 01/02/03 dosyaları tarihçe olarak kalır; yeni kurulumda yalnızca bu dosya çalıştırılır.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- Tablolar
-- ---------------------------------------------------------------------
create table public.pages (
  id              uuid primary key default gen_random_uuid(),
  owner           uuid unique default auth.uid() references auth.users(id) on delete cascade,
  slug            text not null unique check (slug ~ '^[a-z0-9-]{2,60}$'),
  baby_name       text not null check (length(baby_name) between 1 and 60),
  parents         text check (length(parents) <= 120),
  lang            text not null default 'tr' check (lang in ('tr', 'en')),
  theme           text not null default 'neutral' check (theme in ('neutral', 'girl', 'boy')),
  palette         text check (palette in ('lilac', 'rose', 'sea', 'sage', 'apricot')),
  due_date        date,
  born            boolean not null default false,
  letters_open_at date,
  wishlist_url    text check (wishlist_url is null or (wishlist_url ~* '^https?://' and length(wishlist_url) <= 500)),
  greeting        text check (length(greeting) <= 600),
  name_story      text check (length(name_story) <= 600),
  sibling         text check (length(sibling) <= 80),
  cover_path      text check (cover_path is null or cover_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),
  pw_hash         text,
  plan            text not null default 'free' check (plan in ('free', 'pro')),
  plan_source     text check (plan_source in ('polar', 'admin')),
  ref             text check (length(ref) <= 80),
  consent_at      timestamptz,
  created_at      timestamptz not null default now()
);

create table public.products (
  id              bigint generated always as identity primary key,
  page_id         uuid not null references public.pages(id) on delete cascade,
  name            text not null check (length(name) between 1 and 120),
  category        text check (length(category) <= 60),
  quantity        int not null default 1 check (quantity between 1 and 50),
  target_amount   numeric(12,2) not null default 0 check (target_amount >= 0),
  link            text check (length(link) <= 500),
  image           text check (length(image) <= 500),
  description     text check (length(description) <= 500),
  -- v2: ödünç ve ürün bilgisi
  accepts_loan    boolean not null default false,
  store           text,
  external_id     text,
  canonical_url   text,
  affiliate_url   text,
  currency        text not null default 'TRY',
  in_stock        boolean,
  last_price      numeric(12,2),
  lowest_price    numeric(12,2),
  last_checked_at timestamptz,
  track_price     boolean not null default true,
  created_at      timestamptz not null default now()
);
create index on public.products (page_id);

create table public.reservations (
  id               bigint generated always as identity primary key,
  product_id       bigint not null references public.products(id) on delete cascade,
  name             text not null check (length(name) between 1 and 80),
  note             text check (length(note) <= 300),
  quantity         int not null default 1 check (quantity between 1 and 50),
  amount           numeric(12,2) not null default 0 check (amount >= 0),
  relation         text check (relation in ('anneanne','babaanne','dede','teyze','hala','dayi','amca','kuzen','kardes','arkadas')),
  -- v2: ödünç
  kind             text not null default 'buy' check (kind in ('buy', 'contribute', 'lend')),
  lender_contact   text check (length(lender_contact) <= 120),
  loan_until       date,
  condition_note   text check (length(condition_note) <= 200),
  returned_at      timestamptz,
  reminder_sent_at timestamptz,
  created_at       timestamptz not null default now(),
  check (kind = 'lend' or (lender_contact is null and loan_until is null and returned_at is null))
);
create index on public.reservations (product_id);

create table public.letters (
  id         bigint generated always as identity primary key,
  page_id    uuid not null references public.pages(id) on delete cascade,
  name       text not null check (length(name) between 1 and 80),
  body       text not null check (length(body) between 1 and 1000),
  relation   text check (relation in ('anneanne','babaanne','dede','teyze','hala','dayi','amca','kuzen','kardes','arkadas')),
  created_at timestamptz not null default now()
);
create index on public.letters (page_id);

create table public.name_suggestions (
  id         bigint generated always as identity primary key,
  page_id    uuid not null references public.pages(id) on delete cascade,
  name       text not null check (length(name) between 1 and 60),
  from_name  text not null check (length(from_name) between 1 and 80),
  note       text check (length(note) <= 200),
  created_at timestamptz not null default now()
);
create index on public.name_suggestions (page_id);

create table public.product_suggestions (
  id         bigint generated always as identity primary key,
  page_id    uuid not null references public.pages(id) on delete cascade,
  name       text not null check (length(name) between 1 and 120),
  from_name  text not null check (length(from_name) between 1 and 80),
  link       text check (length(link) <= 500),
  note       text check (length(note) <= 300),
  created_at timestamptz not null default now()
);
create index on public.product_suggestions (page_id);

create table public.updates (
  id         bigint generated always as identity primary key,
  page_id    uuid not null references public.pages(id) on delete cascade,
  body       text not null check (length(body) between 1 and 2000),
  week       int check (week between 1 and 42),
  photo_path text check (photo_path is null or photo_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),
  hearts     int not null default 0,
  created_at timestamptz not null default now()
);
create index on public.updates (page_id);

-- Tahmin oyunu arayüzden kaldırıldı; istatistik fonksiyonu sayısını okuduğu için tablo duruyor.
create table public.guesses (
  id           bigint generated always as identity primary key,
  page_id      uuid not null references public.pages(id) on delete cascade,
  name         text not null,
  gender       text check (gender in ('kiz', 'erkek')),
  guess_name   text,
  guess_date   date,
  guess_weight int,
  created_at   timestamptz not null default now()
);

create table public.admins        (user_id uuid primary key references auth.users(id) on delete cascade);
create table public.stats_viewers (user_id uuid primary key references auth.users(id) on delete cascade);

create table public.page_transfers (
  token      text primary key default encode(extensions.gen_random_bytes(18), 'hex'),
  page_id    uuid not null references public.pages(id) on delete cascade,
  email      text,
  created_by uuid references auth.users(id) on delete set null,
  expires_at timestamptz not null default now() + interval '30 days',
  used_at    timestamptz,
  created_at timestamptz not null default now()
);

create table public.rate_log (
  id      bigint generated always as identity primary key,
  ip      text not null,
  page_id uuid,
  at      timestamptz not null default now()
);
create index on public.rate_log (ip, page_id, at);

-- v2: fiyat geçmişi, alarmlar, bildirim kuyruğu
create table public.price_history (
  id         bigint generated always as identity primary key,
  product_id bigint not null references public.products(id) on delete cascade,
  price      numeric(12,2),
  currency   text,
  in_stock   boolean,
  checked_at timestamptz not null default now()
);
create index on public.price_history (product_id, checked_at desc);

create table public.price_alerts (
  id            uuid primary key default gen_random_uuid(),
  product_id    bigint not null references public.products(id) on delete cascade,
  user_id       uuid references auth.users(id) on delete cascade,
  guest_email   text check (guest_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  kind          text not null check (kind in ('price_below', 'price_drop_pct', 'back_in_stock')),
  target_price  numeric(12,2),
  drop_pct      int check (drop_pct between 1 and 90),
  is_active     boolean not null default true,
  unsub_token   text not null default encode(extensions.gen_random_bytes(12), 'hex'),
  last_fired_at timestamptz,
  created_at    timestamptz not null default now(),
  check (user_id is not null or guest_email is not null),
  check (kind <> 'price_below'    or target_price is not null),
  check (kind <> 'price_drop_pct' or drop_pct is not null)
);
create index on public.price_alerts (product_id) where is_active;

create table public.notifications (
  id             bigint generated always as identity primary key,
  alert_id       uuid references public.price_alerts(id) on delete set null,
  reservation_id bigint references public.reservations(id) on delete set null,
  channel        text not null default 'email',
  recipient      text not null,
  payload        jsonb not null,
  sent_at        timestamptz,
  error          text,
  created_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Yardımcı fonksiyonlar
-- ---------------------------------------------------------------------
create function public.is_admin() returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select exists (select 1 from admins where user_id = auth.uid()) $$;

create function public.is_stats_viewer() returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select exists (select 1 from stats_viewers where user_id = auth.uid()) $$;

create function public.is_owner(pid uuid) returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select auth.uid() is not null and exists (select 1 from pages where id = pid and owner = auth.uid()) $$;

create function public.client_ip() returns text
 language sql stable set search_path to 'public'
as $$ select coalesce(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1), '') $$;

-- Misafir işlemleri için hız sınırı: aynı IP'den aynı sayfaya saatte en fazla 60 işlem. Kayıtlar 1 gün tutulur.
create function public.rate_ok(pid uuid) returns boolean
 language plpgsql security definer set search_path to 'public'
as $$
begin
  delete from rate_log where at < now() - interval '1 day';
  if (select count(*) from rate_log where ip = client_ip() and page_id = pid and at > now() - interval '1 hour') >= 60 then
    return false;
  end if;
  insert into rate_log(ip, page_id) values (client_ip(), pid);
  return true;
end $$;

create function public.slug_exists(p_slug text) returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select exists (select 1 from pages where slug = p_slug) $$;

create function public.photo_page(p_name text) returns uuid
 language plpgsql immutable
as $$
declare s text := split_part(p_name, '/', 1);
begin
  if s ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return s::uuid; end if;
  return null;
end $$;

create function public.photo_count(pid uuid) returns int
 language sql stable security definer set search_path to 'public'
as $$ select count(*)::int from storage.objects where bucket_id = 'photos' and public.photo_page(name) = pid $$;

create function public.page_pw_ok(g pages, p_pw text) returns boolean
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if g.pw_hash is null or is_owner(g.id) then return true; end if;
  if p_pw is null or length(p_pw) > 100 then return false; end if;
  if (select count(*) from rate_log where ip = client_ip() and page_id = g.id and at > now() - interval '1 hour') >= 30 then
    raise exception 'Çok fazla deneme, lütfen daha sonra tekrar deneyin';
  end if;
  if extensions.crypt(p_pw, g.pw_hash) = g.pw_hash then return true; end if;
  insert into rate_log(ip, page_id) values (client_ip(), g.id);
  return false;
end $$;

create function public.guest_page(p_slug text, p_pw text default null) returns uuid
 language plpgsql security definer set search_path to 'public'
as $$
declare g pages;
begin
  select * into g from pages where slug = p_slug;
  if not found then raise exception 'not found'; end if;
  if not rate_ok(g.id) then raise exception 'Çok fazla deneme, lütfen daha sonra tekrar deneyin'; end if;
  if not page_pw_ok(g, p_pw) then raise exception 'Sayfa şifresi gerekli'; end if;
  return g.id;
end $$;

-- ---------------------------------------------------------------------
-- Korunan sayfa alanları
-- ---------------------------------------------------------------------
create function public.protect_page_cols() returns trigger
 language plpgsql security invoker set search_path to 'public'
as $$
begin
  if current_user in ('anon', 'authenticated') and not is_admin() then
    if tg_op = 'INSERT' then
      new.owner := auth.uid();
      new.plan := 'free';
      new.plan_source := null;
      new.pw_hash := null;
      if new.consent_at is not null then new.consent_at := now(); end if;
      if new.ref is not null and not slug_exists(new.ref) then new.ref := null; end if;
    elsif new.id is distinct from old.id
       or new.owner is distinct from old.owner
       or new.slug is distinct from old.slug
       or new.plan is distinct from old.plan
       or new.plan_source is distinct from old.plan_source
       or new.created_at is distinct from old.created_at
       or new.pw_hash is distinct from old.pw_hash
       or new.ref is distinct from old.ref
       or new.consent_at is distinct from old.consent_at then
      raise exception 'Bu alan değiştirilemez';
    end if;
  end if;
  return new;
end $$;
create trigger protect_page_cols before insert or update on public.pages
  for each row execute function public.protect_page_cols();

-- Ücretsiz planda 25 ürün sınırı (tarayıcıdaki kontrol atlanabilir).
create function public.product_limit() returns trigger
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if (select plan from pages where id = new.page_id) = 'free'
     and (select count(*) from products where page_id = new.page_id) >= 25 then
    raise exception 'Ücretsiz planda en fazla 25 ürün eklenebilir. Pro ile sınırsız.';
  end if;
  return new;
end $$;
create trigger product_limit before insert on public.products
  for each row execute function public.product_limit();

-- ---------------------------------------------------------------------
-- Satır güvenliği (RLS): her tablo kapalı; ebeveyn kendi sayfasını yönetir, misafirler RPC kullanır
-- ---------------------------------------------------------------------
alter table public.pages               enable row level security;
alter table public.products            enable row level security;
alter table public.reservations        enable row level security;
alter table public.letters             enable row level security;
alter table public.name_suggestions    enable row level security;
alter table public.product_suggestions enable row level security;
alter table public.updates             enable row level security;
alter table public.guesses             enable row level security;
alter table public.admins              enable row level security;
alter table public.stats_viewers       enable row level security;
alter table public.page_transfers      enable row level security;
alter table public.rate_log            enable row level security;
alter table public.price_history       enable row level security;
alter table public.price_alerts        enable row level security;
alter table public.notifications       enable row level security;

create policy own_select on public.pages for select to authenticated using (owner = auth.uid() or is_admin());
create policy own_insert on public.pages for insert to authenticated with check (owner = auth.uid());
create policy own_update on public.pages for update to authenticated using (owner = auth.uid() or is_admin()) with check (owner = auth.uid() or is_admin());
create policy own_delete on public.pages for delete to authenticated using (owner = auth.uid());

create policy own_all on public.products for all to authenticated
  using (is_owner(page_id) or is_admin()) with check (is_owner(page_id) or is_admin());
create policy own_select on public.reservations for select to authenticated
  using (exists (select 1 from products p where p.id = product_id and is_owner(p.page_id)));
create policy own_delete on public.reservations for delete to authenticated
  using (exists (select 1 from products p where p.id = product_id and is_owner(p.page_id)));

create policy own_select on public.letters for select to authenticated using (is_owner(page_id));
create policy own_delete on public.letters for delete to authenticated using (is_owner(page_id));
create policy own_select on public.name_suggestions for select to authenticated using (is_owner(page_id));
create policy own_delete on public.name_suggestions for delete to authenticated using (is_owner(page_id));
create policy own_select on public.product_suggestions for select to authenticated using (is_owner(page_id));
create policy own_delete on public.product_suggestions for delete to authenticated using (is_owner(page_id));
create policy own_all on public.updates for all to authenticated using (is_owner(page_id)) with check (is_owner(page_id));
create policy own_select on public.guesses for select to authenticated using (is_owner(page_id));

create policy own_select on public.price_history for select to authenticated
  using (exists (select 1 from products p where p.id = product_id and is_owner(p.page_id)));
create policy own_all on public.price_alerts for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid()
    and exists (select 1 from products p where p.id = product_id and is_owner(p.page_id)));

-- ---------------------------------------------------------------------
-- Sayfa okuma (misafir)
-- ---------------------------------------------------------------------
create function public.get_page(p_slug text, p_pw text default null) returns jsonb
 language plpgsql volatile security definer set search_path to 'public'
as $$
declare g pages;
begin
  select * into g from pages where slug = p_slug;
  if not found then return null; end if;
  if not page_pw_ok(g, p_pw) then
    return jsonb_build_object('locked', true, 'wrong', p_pw is not null,
      'lang', g.lang, 'theme', g.theme, 'palette', g.palette);
  end if;
  return jsonb_build_object(
    'page', (to_jsonb(g) - 'owner' - 'plan_source' - 'pw_hash' - 'ref' - 'consent_at') || jsonb_build_object('has_pw', g.pw_hash is not null),
    'products', coalesce((select jsonb_agg(to_jsonb(p) - 'track_price' - 'last_checked_at' order by p.id)
                          from products p where p.page_id = g.id), '[]'::jsonb),
    'totals', coalesce((select jsonb_agg(jsonb_build_object('product_id', r.product_id, 'qty', r.qty, 'amt', r.amt, 'lent', r.lent, 'lenders', r.lenders))
        from (select product_id,
                     coalesce(sum(case when amount = 0 then quantity end), 0)::int as qty,
                     coalesce(sum(amount), 0) as amt,
                     coalesce(sum(case when kind = 'lend' then quantity end), 0)::int as lent,
                     coalesce(jsonb_agg(name) filter (where kind = 'lend'), '[]'::jsonb) as lenders
              from reservations
              where product_id in (select id from products where page_id = g.id)
              group by product_id) r), '[]'::jsonb),
    'updates', coalesce((select jsonb_agg(to_jsonb(u) order by u.id desc) from updates u where u.page_id = g.id), '[]'::jsonb),
    'letters', case when g.letters_open_at is not null and g.letters_open_at <= current_date
        then coalesce((select jsonb_agg(jsonb_build_object('name', l.name, 'body', l.body, 'relation', l.relation) order by l.id)
                       from letters l where l.page_id = g.id), '[]'::jsonb)
        else '[]'::jsonb end,
    'guesses', case when g.born
        then coalesce((select jsonb_agg(to_jsonb(s) order by s.id) from guesses s where s.page_id = g.id), '[]'::jsonb)
        else '[]'::jsonb end);
end $$;

-- ---------------------------------------------------------------------
-- Misafir işlemleri
-- ---------------------------------------------------------------------
create function public.guest_letter(p_slug text, p_name text, p_body text, p_rel text default null, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if length(trim(coalesce(p_name, ''))) not between 1 and 80
     or length(trim(coalesce(p_body, ''))) not between 1 and 1000 then
    raise exception 'invalid';
  end if;
  insert into letters(page_id, name, body, relation)
  values (guest_page(p_slug, p_pw), trim(p_name), trim(p_body), nullif(p_rel, ''));
end $$;

create function public.guest_reserve(p_slug text, p_product bigint, p_name text, p_note text, p_qty integer, p_amount numeric,
                                     p_rel text default null, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid; p products; taken int;
begin
  pid := guest_page(p_slug, p_pw);
  select * into p from products where id = p_product and page_id = pid for update;
  if not found then raise exception 'not found'; end if;
  if p_amount < 0 or p_amount > 100000 or p_qty < 1 or p_qty > 50 or length(coalesce(p_name, '')) not between 1 and 80
    then raise exception 'invalid'; end if;
  if p.target_amount = 0 then
    select coalesce(sum(quantity), 0) into taken from reservations where product_id = p_product and amount = 0;
    if taken + p_qty > p.quantity then raise exception 'Bu ürün zaten ayrıldı'; end if;
  end if;
  insert into reservations(product_id, name, note, quantity, amount, relation, kind)
  values (p_product, p_name, left(p_note, 300), p_qty, p_amount, nullif(p_rel, ''),
          case when p_amount > 0 then 'contribute' else 'buy' end);
end $$;

-- v2: ödünç verme
create function public.guest_lend(p_slug text, p_product bigint, p_name text, p_contact text,
                                  p_until date default null, p_condition text default null, p_note text default null,
                                  p_rel text default null, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid; p products; taken int;
begin
  pid := guest_page(p_slug, p_pw);
  select * into p from products where id = p_product and page_id = pid for update;
  if not found then raise exception 'not found'; end if;
  if not p.accepts_loan or p.target_amount > 0 then raise exception 'Bu ürün ödünç kabul etmiyor'; end if;
  if length(trim(coalesce(p_name, ''))) not between 1 and 80 or length(trim(coalesce(p_contact, ''))) not between 5 and 120 then
    raise exception 'Adınızı ve size ulaşılacak telefon veya e-postayı yazın';
  end if;
  if p_until is not null and p_until <= current_date then raise exception 'İade tarihi ileri bir tarih olmalı'; end if;
  select coalesce(sum(quantity), 0) into taken from reservations where product_id = p_product and amount = 0;
  if taken >= p.quantity then raise exception 'Bu ürün zaten ayrıldı'; end if;
  insert into reservations(product_id, name, note, quantity, amount, relation, kind, lender_contact, loan_until, condition_note)
  values (p_product, trim(p_name), left(p_note, 300), 1, 0, nullif(p_rel, ''), 'lend',
          trim(p_contact), p_until, nullif(left(trim(p_condition), 200), ''));
end $$;

create function public.guest_suggest(p_slug text, p_name text, p_from text, p_note text, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid;
begin
  if length(trim(coalesce(p_name, ''))) not between 1 and 60
     or length(trim(coalesce(p_from, ''))) not between 1 and 80
     or length(coalesce(p_note, '')) > 200 then
    raise exception 'invalid';
  end if;
  pid := guest_page(p_slug, p_pw);
  if (select count(*) from name_suggestions where page_id = pid) >= 200 then raise exception 'Çok fazla öneri var'; end if;
  insert into name_suggestions(page_id, name, from_name, note) values (pid, trim(p_name), trim(p_from), nullif(trim(p_note), ''));
end $$;

create function public.guest_product_suggest(p_slug text, p_name text, p_from text, p_link text, p_note text, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid;
begin
  if length(trim(coalesce(p_name, ''))) not between 1 and 120
     or length(trim(coalesce(p_from, ''))) not between 1 and 80 then
    raise exception 'invalid';
  end if;
  pid := guest_page(p_slug, p_pw);
  if (select count(*) from product_suggestions where page_id = pid) >= 100 then raise exception 'Çok fazla öneri var'; end if;
  insert into product_suggestions(page_id, name, from_name, link, note)
  values (pid, trim(p_name), trim(p_from), case when p_link ~* '^https?://' then left(p_link, 500) end, left(p_note, 300));
end $$;

create function public.heart(uid bigint, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare s text;
begin
  select g.slug into s from updates u join pages g on g.id = u.page_id where u.id = uid;
  if s is null then raise exception 'not found'; end if;
  perform guest_page(s, p_pw);
  update updates set hearts = hearts + 1 where id = uid;
end $$;

-- v2: misafir fiyat/stok alarmı (hesapsız, e-postayla)
create function public.guest_price_alert(p_slug text, p_product bigint, p_email text, p_kind text,
                                         p_target numeric default null, p_pct int default null, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid;
begin
  pid := guest_page(p_slug, p_pw);
  if not exists (select 1 from products where id = p_product and page_id = pid) then raise exception 'not found'; end if;
  if p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Geçerli bir e-posta yazın'; end if;
  if (select count(*) from price_alerts where guest_email = lower(p_email) and is_active) >= 20 then
    raise exception 'Bu e-postayla çok fazla alarm var';
  end if;
  insert into price_alerts(product_id, guest_email, kind, target_price, drop_pct)
  values (p_product, lower(trim(p_email)), p_kind, p_target, coalesce(p_pct, case when p_kind = 'price_drop_pct' then 10 end));
end $$;

create function public.unsubscribe_alert(p_token text) returns void
 language sql security definer set search_path to 'public'
as $$ update price_alerts set is_active = false where unsub_token = p_token $$;

-- ---------------------------------------------------------------------
-- Ebeveyn işlemleri
-- ---------------------------------------------------------------------
create function public.set_page_password(pid uuid, p_pw text) returns void
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if auth.uid() is null or not is_owner(pid) then raise exception 'forbidden'; end if;
  if p_pw is null or p_pw = '' then
    update pages set pw_hash = null where id = pid;
  elsif length(p_pw) not between 4 and 100 then
    raise exception 'Şifre 4 ile 100 karakter arasında olmalı';
  else
    update pages set pw_hash = extensions.crypt(p_pw, extensions.gen_salt('bf', 10)) where id = pid;
  end if;
end $$;

-- v2: ödünç alınan ürün iade edildi
create function public.mark_returned(p_reservation bigint) returns void
 language plpgsql security definer set search_path to 'public'
as $$
begin
  update reservations r set returned_at = now()
  from products p
  where r.id = p_reservation and p.id = r.product_id and r.kind = 'lend' and is_owner(p.page_id);
  if not found then raise exception 'forbidden'; end if;
end $$;

-- Devir: sahibi (veya admin) tek kullanımlık, 30 gün geçerli bir bağlantı üretir; yenisi eskisini geçersiz kılar.
create function public.create_transfer(p_page uuid, p_email text default null) returns text
 language plpgsql security definer set search_path to 'public'
as $$
declare t text;
begin
  if auth.uid() is null or not (is_owner(p_page) or is_admin()) then raise exception 'forbidden'; end if;
  update page_transfers set used_at = now() where page_id = p_page and used_at is null;
  insert into page_transfers(page_id, email, created_by) values (p_page, nullif(left(trim(p_email), 200), ''), auth.uid())
  returning token into t;
  return t;
end $$;

create function public.claim_transfer(p_token text) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare tr page_transfers;
begin
  if auth.uid() is null then raise exception 'Önce giriş yapın'; end if;
  select * into tr from page_transfers where token = p_token for update;
  if not found or tr.used_at is not null or tr.expires_at < now() then
    raise exception 'Davet bağlantısı geçersiz veya süresi dolmuş.';
  end if;
  if exists (select 1 from pages where owner = auth.uid()) then raise exception 'Bu hesabın zaten bir sayfası var.'; end if;
  update pages set owner = auth.uid() where id = tr.page_id;
  update page_transfers set used_at = now() where token = p_token;
end $$;

create function public.delete_my_account() returns void
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if auth.uid() is null then raise exception 'forbidden'; end if;
  delete from pages where owner = auth.uid();
  delete from auth.users where id = auth.uid();
end $$;

-- ---------------------------------------------------------------------
-- Yönetim ve istatistik
-- ---------------------------------------------------------------------
create function public.admin_list_pages()
 returns table(id uuid, slug text, baby_name text, email text, plan text, plan_source text, products int, letters int, created_at timestamptz)
 language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  return query
    select g.id, g.slug, g.baby_name, u.email::text, g.plan, g.plan_source,
      (select count(*)::int from products p where p.page_id = g.id),
      (select count(*)::int from letters l where l.page_id = g.id),
      g.created_at
    from pages g left join auth.users u on u.id = g.owner
    order by g.created_at desc;
end $$;

create function public.admin_set_plan(pid uuid, new_plan text) returns void
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  if new_plan not in ('free', 'pro') then raise exception 'invalid'; end if;
  update pages set plan = new_plan, plan_source = case when new_plan = 'pro' then 'admin' end where id = pid;
end $$;

create function public.stats_list_pages()
 returns table(code text, created_on date, plan text, lang text, born boolean, has_pw boolean,
               products int, reservations int, contributions int, letters int,
               updates int, hearts int, name_suggestions int, product_suggestions int, guesses int, photos int, referred int)
 language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if not (is_admin() or is_stats_viewer()) then raise exception 'forbidden'; end if;
  return query
    select left(md5(g.id::text), 6), g.created_at::date, g.plan, g.lang, g.born, g.pw_hash is not null,
      (select count(*)::int from products p where p.page_id = g.id),
      (select count(*)::int from reservations r join products p on p.id = r.product_id where p.page_id = g.id and r.amount = 0),
      (select count(*)::int from reservations r join products p on p.id = r.product_id where p.page_id = g.id and r.amount > 0),
      (select count(*)::int from letters l where l.page_id = g.id),
      (select count(*)::int from updates u where u.page_id = g.id),
      (select coalesce(sum(u.hearts), 0)::int from updates u where u.page_id = g.id),
      (select count(*)::int from name_suggestions s where s.page_id = g.id),
      (select count(*)::int from product_suggestions s where s.page_id = g.id),
      (select count(*)::int from guesses s where s.page_id = g.id),
      (select count(*)::int from storage.objects o where o.bucket_id = 'photos' and public.photo_page(o.name) = g.id),
      (select count(*)::int from pages x where x.ref = g.slug)
    from pages g
    order by g.created_at desc;
end $$;

-- ---------------------------------------------------------------------
-- v2: fiyat kontrolü (sunucu) ve ödünç hatırlatması (cron)
-- ---------------------------------------------------------------------
create function public.record_price(p_product bigint, p_price numeric, p_currency text, p_in_stock boolean) returns int
 language plpgsql security definer set search_path to 'public'
as $$
declare p products; a price_alerts; fired int := 0; hit boolean; rcpt text;
begin
  select * into p from products where id = p_product for update;
  if not found then return 0; end if;
  insert into price_history(product_id, price, currency, in_stock) values (p_product, p_price, p_currency, p_in_stock);
  for a in select * from price_alerts where product_id = p_product and is_active
             and (last_fired_at is null or last_fired_at < now() - interval '24 hours') loop
    hit := case a.kind
      when 'price_below'    then p_price is not null and p_price <= a.target_price
      when 'price_drop_pct' then p_price is not null and p.last_price is not null
                                 and p_price <= p.last_price * (100 - a.drop_pct) / 100.0
      when 'back_in_stock'  then coalesce(p.in_stock, true) = false and p_in_stock
    end;
    if hit then
      rcpt := coalesce(a.guest_email, (select email from auth.users where id = a.user_id));
      insert into notifications(alert_id, recipient, payload)
      values (a.id, rcpt, jsonb_build_object('type', 'price', 'item', p.name, 'url', coalesce(p.affiliate_url, p.link),
        'old_price', p.last_price, 'new_price', p_price, 'currency', p_currency, 'kind', a.kind, 'unsub', a.unsub_token));
      update price_alerts set last_fired_at = now() where id = a.id;
      fired := fired + 1;
    end if;
  end loop;
  update products set last_price = p_price, in_stock = p_in_stock, last_checked_at = now(),
         lowest_price = least(coalesce(lowest_price, p_price), p_price)
  where id = p_product;
  return fired;
end $$;

create function public.queue_loan_reminders() returns int
 language plpgsql security definer set search_path to 'public'
as $$
declare n int;
begin
  with due as (
    update reservations r set reminder_sent_at = now()
    where kind = 'lend' and returned_at is null and reminder_sent_at is null
      and loan_until is not null and loan_until <= current_date + 7
    returning r.id, r.product_id, r.name, r.lender_contact, r.loan_until
  )
  insert into notifications(reservation_id, recipient, payload)
  select d.id, u.email, jsonb_build_object('type', 'loan_return', 'item', p.name, 'lender', d.name,
                                           'contact', d.lender_contact, 'return_by', d.loan_until)
  from due d join products p on p.id = d.product_id
  join pages g on g.id = p.page_id join auth.users u on u.id = g.owner;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------
-- Fotoğraf deposu
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 3145728, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists ph_ins on storage.objects;
create policy ph_ins on storage.objects for insert to authenticated with check (
  bucket_id = 'photos'
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
  and public.is_owner(public.photo_page(name))
  and public.photo_count(public.photo_page(name)) < 30);
drop policy if exists ph_sel on storage.objects;
create policy ph_sel on storage.objects for select to authenticated using (
  bucket_id = 'photos' and public.is_owner(public.photo_page(name)));
drop policy if exists ph_del on storage.objects;
create policy ph_del on storage.objects for delete to authenticated using (
  bucket_id = 'photos' and public.is_owner(public.photo_page(name)));

-- ---------------------------------------------------------------------
-- Yetkiler: fonksiyonlar varsayılan olarak herkese açıktır; yalnızca gerekenleri aç
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function public.get_page(text, text), public.guest_letter(text, text, text, text, text),
  public.guest_reserve(text, bigint, text, text, integer, numeric, text, text),
  public.guest_lend(text, bigint, text, text, date, text, text, text, text),
  public.guest_suggest(text, text, text, text, text), public.guest_product_suggest(text, text, text, text, text, text),
  public.heart(bigint, text), public.guest_price_alert(text, bigint, text, text, numeric, int, text),
  public.unsubscribe_alert(text), public.is_admin(), public.is_owner(uuid)
  to anon, authenticated;

grant execute on function public.is_stats_viewer(), public.slug_exists(text), public.photo_count(uuid),
  public.set_page_password(uuid, text), public.mark_returned(bigint),
  public.create_transfer(uuid, text), public.claim_transfer(text), public.delete_my_account(),
  public.admin_list_pages(), public.admin_set_plan(uuid, text), public.stats_list_pages()
  to authenticated;

-- RLS politikalarının ve tetikleyicilerin çağırdığı yardımcılar (çağıran rolün izni gerekir)
grant execute on function public.photo_page(text), public.protect_page_cols(), public.product_limit() to authenticated;

-- ---------------------------------------------------------------------
-- Zamanlanmış işler (pg_cron ve pg_net açıkken, Edge Function'lar kurulduktan sonra)
-- select cron.schedule('loan-reminders', '0 9 * * *', $$ select public.queue_loan_reminders() $$);
-- select cron.schedule('price-check', '0 */6 * * *', $$ select net.http_post(
--   url := 'https://wkzjdcqpnosvvfsmqkjw.supabase.co/functions/v1/price-check',
--   headers := jsonb_build_object('x-cron-secret', '<CRON_SECRET>')) $$);
-- ---------------------------------------------------------------------
