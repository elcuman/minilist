-- 05 — Polar ödemeleri (Pro, bebek sayfası başına tek seferlik)
-- Yalnızca edge function'lar (service_role) yazar; tarayıcı kendi ödemelerini okuyabilir.

create table if not exists public.payments (
  order_id    text primary key,
  provider    text not null default 'polar' check (provider in ('polar')),
  page_id     uuid not null references public.pages(id) on delete cascade,
  user_id     uuid references auth.users(id) on delete set null,
  checkout_id text,
  amount      integer,
  currency    text,
  status      text not null check (status in ('paid', 'refunded', 'partially_refunded')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists payments_page_idx on public.payments(page_id);

-- Aynı webhook tekrar gelirse (Polar en az bir kez gönderir) ikinci kez işlenmesin
create table if not exists public.polar_events (
  webhook_id  text primary key,
  type        text not null,
  received_at timestamptz not null default now()
);

alter table public.payments enable row level security;
alter table public.polar_events enable row level security;

drop policy if exists pay_own_select on public.payments;
create policy pay_own_select on public.payments for select to authenticated
  using (exists (select 1 from public.pages g where g.id = page_id and g.owner = (select auth.uid())));

revoke all on public.payments, public.polar_events from anon, authenticated;
grant select on public.payments to authenticated;
grant all on public.payments, public.polar_events to service_role;

-- Webhook pages.plan'ı service_role ile günceller; protect_page_cols tetikleyicisi is_admin() çağırdığı için
-- service_role bu fonksiyonları çalıştırabilmeli (Supabase'de genelde zaten açıktır, burada garanti altına alınır).
grant execute on all functions in schema public to service_role;
