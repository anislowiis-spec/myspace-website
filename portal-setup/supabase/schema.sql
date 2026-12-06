-- MySpace Warehouse portal: database tables and security rules
-- Run this once in Supabase: Dashboard → SQL Editor → New query → paste → Run.
-- It is safe to run again: it creates what is missing and replaces the functions and rules.

-- ============ Tables ============

-- One row per person who can sign in (warehouse staff or a client company user).
-- A row is created automatically when someone signs up. New clients start as 'pending'.
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text not null,
  role        text not null default 'client' check (role in ('client', 'staff')),
  status      text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  client_code text,
  company     text not null default '',
  company_ar  text not null default '',
  contact     text not null default '',
  phone       text not null default '',
  city        text not null default '',
  created_at  timestamptz not null default now(),
  decided_at  timestamptz
);

-- Client companies (the forwarders in Iraq). Created when staff approve a sign-up.
create table if not exists public.clients (
  code       text primary key check (code ~ '^[A-Z]{2,5}$'),
  name       text not null,
  name_ar    text not null default '',
  city       text not null default '',
  city_ar    text not null default '',
  phone      text not null default '',
  email      text not null default '',
  created_at timestamptz not null default now()
);

alter table public.profiles drop constraint if exists profiles_client_code_fkey;
alter table public.profiles add constraint profiles_client_code_fkey
  foreign key (client_code) references public.clients(code) on update cascade;

-- Big packages sent to a client in Iraq
create table if not exists public.shipments (
  id         text primary key,
  client     text not null references public.clients(code) on update cascade,
  method     text not null check (method in ('Air', 'Sea')),
  boxes      int  not null default 1 check (boxes > 0),
  status     text not null check (status in ('packing', 'shipped', 'arrived')),
  created    date not null default current_date,
  shipped    date,
  arrived    date,
  awb        text,
  paid       boolean not null default false,
  updated_at timestamptz not null default now()
);

-- Each item that a supplier sends to the warehouse
create table if not exists public.packages (
  id          text primary key,
  tracking    text not null unique,
  carrier     text not null default '',
  client      text references public.clients(code) on update cascade,
  customer    text not null default '',
  description text not null default '',
  value       numeric(12,2) not null default 0,
  status      text not null check (status in ('expected', 'received', 'unknown', 'packed', 'shipped', 'arrived')),
  weight      numeric(8,2),
  received    date,
  shipment    text references public.shipments(id) on update cascade on delete set null,
  condition   text not null default 'good',
  note        text not null default '',
  photos      text[] not null default '{}',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists packages_client_idx on public.packages(client);
create index if not exists packages_shipment_idx on public.packages(shipment);

-- Activity feed shown to clients ("1 package received…")
create table if not exists public.activity (
  id         uuid primary key,
  d          date not null default current_date,
  client     text references public.clients(code) on update cascade on delete cascade,
  k          text not null,
  p          jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists activity_client_idx on public.activity(client);

-- Warehouse settings: one row only
create table if not exists public.settings (
  id            int primary key default 1 check (id = 1),
  require_photo boolean not null default false,
  pricing       jsonb not null default '{"air": 9, "sea": 4, "handling": 1.5}',
  next_ship     int not null default 1001
);
insert into public.settings (id) values (1) on conflict (id) do nothing;

-- ============ Helper functions ============

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'staff' and status = 'approved');
$$;

create or replace function public.my_client() returns text
language sql stable security definer set search_path = public as $$
  select client_code from profiles where id = auth.uid() and role = 'client' and status = 'approved';
$$;

-- New sign-up → profile row, always as a pending client (whatever the browser sends)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  insert into profiles (id, email, company, company_ar, contact, phone, city)
  values (new.id, new.email,
          left(coalesce(m->>'company', ''), 120), left(coalesce(m->>'company_ar', ''), 120),
          left(coalesce(m->>'contact', ''), 120), left(coalesce(m->>'phone', ''), 40),
          left(coalesce(m->>'city', ''), 80))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- The owner's email becomes warehouse admin automatically, but only after that email is confirmed
-- (so nobody else can claim it). Keep "Confirm email" turned on in Supabase Authentication settings.
alter table public.settings add column if not exists admin_email text not null default 'anis@myspaceapp.com';

create or replace function public.promote_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is not null
     and lower(new.email) = (select lower(admin_email) from settings where id = 1) then
    update profiles set role = 'staff', status = 'approved', decided_at = coalesce(decided_at, now())
    where id = new.id and not (role = 'staff' and status = 'approved');
  end if;
  return new;
end $$;
drop trigger if exists on_auth_user_verified on auth.users;
-- Named so it runs after on_auth_user_created (Postgres runs triggers in name order)
create trigger on_auth_user_verified after insert or update of email_confirmed_at on auth.users
  for each row execute function public.promote_admin();

-- Staff approve a sign-up: creates the client company and links the user to it
create or replace function public.approve_client(uid uuid, code text) returns void
language plpgsql security definer set search_path = public as $$
declare p profiles;
begin
  if not is_staff() then raise exception 'Only warehouse staff can approve accounts'; end if;
  code := upper(trim(code));
  if code !~ '^[A-Z]{2,5}$' then raise exception 'The suite code must be 2 to 5 English letters'; end if;
  select * into p from profiles where id = uid for update;
  if not found or p.role <> 'client' or p.status <> 'pending' then raise exception 'This request is not waiting for approval'; end if;
  if exists (select 1 from clients where clients.code = approve_client.code) then raise exception 'That suite code is already used'; end if;
  insert into clients (code, name, name_ar, city, city_ar, phone, email)
  values (code, p.company, p.company_ar, p.city, p.city, p.phone, p.email);
  update profiles set status = 'approved', client_code = code, decided_at = now() where id = uid;
end $$;

create or replace function public.decline_client(uid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_staff() then raise exception 'Only warehouse staff can decline accounts'; end if;
  update profiles set status = 'rejected', decided_at = now() where id = uid and role = 'client' and status = 'pending';
end $$;

-- Keep updated_at current
create or replace function public.touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists packages_touch on public.packages;
create trigger packages_touch before update on public.packages for each row execute function public.touch();
drop trigger if exists shipments_touch on public.shipments;
create trigger shipments_touch before update on public.shipments for each row execute function public.touch();

-- ============ Security rules (Row Level Security) ============
-- Staff see and change everything. A client sees only its own company's rows,
-- and may only register expected packages (and remove them while still expected).

alter table public.profiles  enable row level security;
alter table public.clients   enable row level security;
alter table public.shipments enable row level security;
alter table public.packages  enable row level security;
alter table public.activity  enable row level security;
alter table public.settings  enable row level security;

drop policy if exists "profiles: own or staff" on public.profiles;
create policy "profiles: own or staff" on public.profiles for select to authenticated
  using (id = auth.uid() or is_staff());

drop policy if exists "clients: read" on public.clients;
create policy "clients: read" on public.clients for select to authenticated
  using (is_staff() or code = my_client());
drop policy if exists "clients: staff write" on public.clients;
create policy "clients: staff write" on public.clients for all to authenticated
  using (is_staff()) with check (is_staff());

drop policy if exists "shipments: read" on public.shipments;
create policy "shipments: read" on public.shipments for select to authenticated
  using (is_staff() or client = my_client());
drop policy if exists "shipments: staff write" on public.shipments;
create policy "shipments: staff write" on public.shipments for all to authenticated
  using (is_staff()) with check (is_staff());

drop policy if exists "packages: read" on public.packages;
create policy "packages: read" on public.packages for select to authenticated
  using (is_staff() or client = my_client());
drop policy if exists "packages: staff write" on public.packages;
create policy "packages: staff write" on public.packages for all to authenticated
  using (is_staff()) with check (is_staff());
drop policy if exists "packages: client registers expected" on public.packages;
create policy "packages: client registers expected" on public.packages for insert to authenticated
  with check (client = my_client() and status = 'expected' and weight is null and received is null
              and shipment is null and cardinality(photos) = 0);
drop policy if exists "packages: client removes expected" on public.packages;
create policy "packages: client removes expected" on public.packages for delete to authenticated
  using (client = my_client() and status = 'expected');

drop policy if exists "activity: read" on public.activity;
create policy "activity: read" on public.activity for select to authenticated
  using (is_staff() or client = my_client());
drop policy if exists "activity: staff write" on public.activity;
create policy "activity: staff write" on public.activity for all to authenticated
  using (is_staff()) with check (is_staff());

drop policy if exists "settings: read" on public.settings;
create policy "settings: read" on public.settings for select to authenticated using (true);
drop policy if exists "settings: staff write" on public.settings;
create policy "settings: staff write" on public.settings for update to authenticated
  using (is_staff()) with check (is_staff());

-- Signed-in users only; nothing is readable without signing in
revoke all on public.profiles, public.clients, public.shipments, public.packages, public.activity, public.settings from anon;
grant select on public.profiles to authenticated;
grant select, insert, update, delete on public.clients, public.shipments, public.packages, public.activity to authenticated;
grant select, update on public.settings to authenticated;
revoke execute on function public.approve_client(uuid, text), public.decline_client(uuid) from anon, public;
grant execute on function public.approve_client(uuid, text), public.decline_client(uuid) to authenticated;
grant execute on function public.is_staff(), public.my_client() to authenticated;

-- ============ Package photos (Storage) ============
-- Private bucket. Files are stored as <package id>/<random>.jpg
insert into storage.buckets (id, name, public) values ('photos', 'photos', false)
  on conflict (id) do nothing;

drop policy if exists "photos: read" on storage.objects;
create policy "photos: read" on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (is_staff() or exists (
    select 1 from public.packages pk where pk.id = split_part(name, '/', 1) and pk.client = my_client())));
drop policy if exists "photos: staff upload" on storage.objects;
create policy "photos: staff upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and is_staff());
drop policy if exists "photos: staff delete" on storage.objects;
create policy "photos: staff delete" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and is_staff());

-- ============ Prices per client (same as supabase/prices.sql) ============
-- A client can read only their own row in "clients" (existing security rule), so they never see other clients' prices.

alter table public.clients add column if not exists air_rate      numeric(10,2) check (air_rate >= 0);
alter table public.clients add column if not exists sea_rate      numeric(10,2) check (sea_rate >= 0);
alter table public.clients add column if not exists handling_rate numeric(10,2) check (handling_rate >= 0);

alter table public.shipments add column if not exists rate          numeric(10,2) check (rate >= 0);
alter table public.shipments add column if not exists handling_rate numeric(10,2) check (handling_rate >= 0);

-- Shipments made before this change keep the old price list they were billed with
update public.shipments s set
  rate = coalesce(s.rate, case s.method when 'Air' then (st.pricing->>'air')::numeric else (st.pricing->>'sea')::numeric end),
  handling_rate = coalesce(s.handling_rate, (st.pricing->>'handling')::numeric)
from public.settings st
where st.id = 1 and st.pricing ? 'air' and (s.rate is null or s.handling_rate is null);

-- The old single price list is no longer used: empty it so no one can read it
alter table public.settings alter column pricing set default '{}'::jsonb;
update public.settings set pricing = '{}'::jsonb where pricing <> '{}'::jsonb;

-- ============ Dinar rate per client (same as supabase/iqd.sql) ============

alter table public.clients   add column if not exists iqd_rate numeric(10,2) check (iqd_rate > 0);
alter table public.shipments add column if not exists iqd_rate numeric(10,2) check (iqd_rate > 0);

-- ============ Monthly warehousing fee per client (same as supabase/monthly.sql) ============
alter table public.clients add column if not exists monthly_fee numeric(10,2) check (monthly_fee >= 0);
