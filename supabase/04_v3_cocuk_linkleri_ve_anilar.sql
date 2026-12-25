-- =====================================================================
-- Minilist v3: her çocuğa ayrı sayfa/link, misafir fotoğraf anıları
-- 00_sema_v2.sql sonrasında çalıştırılır. Tekrar çalıştırılabilir değildir.
-- =====================================================================

-- 1) Bir hesap birden çok bebek sayfası açabilir (her çocuk = ayrı link)
alter table public.pages drop constraint if exists pages_owner_key;
create index if not exists pages_owner_idx on public.pages(owner);
alter table public.pages alter column lang set default 'en';

create function public.page_guard() returns trigger
 language plpgsql security definer set search_path to 'public'
as $$
begin
  if is_admin() then return new; end if;
  if new.slug = any (array['admin','api','app','blog','demo','en','tr','fonts','help','index','integrations','landing',
      'login','new','p','panel','pricing','privacy','robots','sitemap','signup','supabase','support','terms','www']) then
    raise exception 'Bu bağlantı kullanılamaz, başka bir tane seçin.';
  end if;
  if (select count(*) from pages where owner = auth.uid()) >= 10 then
    raise exception 'Bir hesapta en fazla 10 bebek sayfası olabilir.';
  end if;
  return new;
end $$;
create trigger page_guard before insert on public.pages for each row execute function public.page_guard();

create or replace function public.claim_transfer(p_token text) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare tr page_transfers;
begin
  if auth.uid() is null then raise exception 'Önce giriş yapın'; end if;
  select * into tr from page_transfers where token = p_token for update;
  if not found or tr.used_at is not null or tr.expires_at < now() then
    raise exception 'Davet bağlantısı geçersiz veya süresi dolmuş.';
  end if;
  if (select count(*) from pages where owner = auth.uid()) >= 10 then
    raise exception 'Bir hesapta en fazla 10 bebek sayfası olabilir.';
  end if;
  update pages set owner = auth.uid() where id = tr.page_id;
  update page_transfers set used_at = now() where token = p_token;
end $$;

-- 2) Misafir anıları: fotoğraf + birkaç satır, sahibi onaylayınca görünür
create table public.memories (
  id          bigint generated always as identity primary key,
  page_id     uuid not null references public.pages(id) on delete cascade,
  name        text not null check (length(name) between 1 and 80),
  relation    text check (length(relation) <= 40),
  body        text check (length(body) <= 600),
  photo_path  text check (photo_path is null or photo_path ~ '^[0-9a-f-]{36}/g/[0-9a-f-]{36}\.jpg$'),
  approved    boolean not null default false,
  created_at  timestamptz not null default now(),
  check (body is not null or photo_path is not null)
);
create index memories_page_idx on public.memories(page_id);
alter table public.memories enable row level security;
create policy own_select on public.memories for select to authenticated using (is_owner(page_id));
create policy own_update on public.memories for update to authenticated using (is_owner(page_id)) with check (is_owner(page_id));
create policy own_delete on public.memories for delete to authenticated using (is_owner(page_id));
revoke all on public.memories from anon, authenticated;
grant select, update, delete on public.memories to authenticated;

create function public.guest_photo_count(pid uuid) returns int
 language sql stable security definer set search_path to 'public'
as $$ select count(*)::int from storage.objects
      where bucket_id = 'photos' and public.photo_page(name) = pid and name like '%/g/%' $$;

create function public.page_id_exists(pid uuid) returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select pid is not null and exists (select 1 from pages where id = pid) $$;

create function public.owner_photo_count(pid uuid) returns int
 language sql stable security definer set search_path to 'public'
as $$ select count(*)::int from storage.objects
      where bucket_id = 'photos' and public.photo_page(name) = pid and name not like '%/g/%' $$;

create function public.guest_memory(p_slug text, p_name text, p_body text, p_photo text default null,
                                    p_rel text default null, p_pw text default null) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare pid uuid;
begin
  pid := guest_page(p_slug, p_pw);
  if length(trim(coalesce(p_name, ''))) not between 1 and 80 or length(coalesce(p_body, '')) > 600
     or (nullif(trim(coalesce(p_body, '')), '') is null and p_photo is null) then
    raise exception 'invalid';
  end if;
  if p_photo is not null and (split_part(p_photo, '/', 1) <> pid::text
     or not exists (select 1 from storage.objects where bucket_id = 'photos' and name = p_photo)) then
    raise exception 'invalid photo';
  end if;
  if (select count(*) from memories where page_id = pid) >= 500 then raise exception 'Bu sayfa anı sınırına ulaştı'; end if;
  insert into memories(page_id, name, body, photo_path, relation)
  values (pid, trim(p_name), nullif(trim(coalesce(p_body, '')), ''), p_photo, nullif(p_rel, ''));
end $$;

-- Misafir fotoğraf yükleme: <sayfa-id>/g/<uuid>.jpg, sayfa başına 300 fotoğraf
drop policy if exists ph_guest_ins on storage.objects;
create policy ph_guest_ins on storage.objects for insert to anon, authenticated with check (
  bucket_id = 'photos'
  and name ~ '^[0-9a-f-]{36}/g/[0-9a-f-]{36}\.jpg$'
  and public.page_id_exists(public.photo_page(name))
  and public.guest_photo_count(public.photo_page(name)) < 300);

-- Sahibin kendi fotoğraf kotası misafir fotoğraflarından ayrı sayılır
drop policy if exists ph_ins on storage.objects;
create policy ph_ins on storage.objects for insert to authenticated with check (
  bucket_id = 'photos'
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
  and public.is_owner(public.photo_page(name))
  and public.owner_photo_count(public.photo_page(name)) < 30);

-- 3) get_page onaylı anıları da döndürür
create or replace function public.get_page(p_slug text, p_pw text default null) returns jsonb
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
        else '[]'::jsonb end,
    'memories', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'relation', m.relation, 'body', m.body,
                          'photo_path', m.photo_path, 'created_at', m.created_at) order by m.id)
                          from memories m where m.page_id = g.id and m.approved), '[]'::jsonb));
end $$;

-- 4) Yetkiler
revoke execute on function public.page_guard(), public.guest_photo_count(uuid), public.page_id_exists(uuid), public.owner_photo_count(uuid),
  public.guest_memory(text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.guest_memory(text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.guest_photo_count(uuid), public.page_id_exists(uuid), public.photo_page(text) to anon, authenticated;
grant execute on function public.owner_photo_count(uuid) to authenticated;
grant execute on function public.page_guard() to authenticated;
grant execute on function public.get_page(text, text) to anon, authenticated;
