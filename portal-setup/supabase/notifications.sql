-- MySpace Warehouse portal: email notifications (sent through Resend, https://resend.com)
-- Run AFTER schema.sql: Dashboard → SQL Editor → New query → paste → Run. Safe to run again.
--
--  1. A new client signs up and confirms their email  → email to the admin (settings.admin_email)
--  2. Staff approve a client                          → email to that client (English + Arabic)
--
-- The Resend API key is NOT in this file. Store it once in Supabase Vault under the name
-- 'resend_api_key' (Dashboard → Project Settings → Vault → Add new secret).
-- If the key is missing, nothing is sent and sign-ups / approvals keep working normally.

create extension if not exists pg_net with schema extensions;

-- Sender address and portal link (change them in Table Editor → settings)
-- Until your domain is verified in Resend, use 'MySpace <onboarding@resend.dev>' here;
-- Resend then only delivers to the email address of the Resend account itself.
alter table public.settings add column if not exists notify_from text not null default 'MySpace Warehouse <portal@myspaceapp.com>';
alter table public.settings add column if not exists portal_url  text not null default 'https://myspaceapp.com/portal/';
alter table public.settings add column if not exists notify_on   boolean not null default true;

-- Make text from sign-up forms safe to put inside an email
create or replace function public.html_esc(t text) returns text
language sql immutable as $$
  select replace(replace(replace(replace(replace(coalesce(t, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;');
$$;

-- Send one email. Never raises: a mail problem must not block a sign-up or an approval.
create or replace function public.send_email(to_addr text, subject text, html text) returns void
language plpgsql security definer set search_path = public as $$
declare k text; s settings;
begin
  select * into s from settings where id = 1;
  if s is null or not s.notify_on or coalesce(to_addr, '') = '' then return; end if;
  select decrypted_secret into k from vault.decrypted_secrets where name = 'resend_api_key' limit 1;
  if coalesce(k, '') = '' then raise notice 'resend_api_key not set in Vault; email not sent'; return; end if;
  perform net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object('from', s.notify_from, 'to', jsonb_build_array(to_addr),
                               'subject', subject, 'html', html, 'reply_to', s.admin_email),
    headers := jsonb_build_object('Authorization', 'Bearer ' || k, 'Content-Type', 'application/json'));
exception when others then
  raise warning 'send_email failed: %', sqlerrm;
end $$;
revoke execute on function public.send_email(text, text, text) from public, anon, authenticated;

-- Shared email look
create or replace function public.email_wrap(body text) returns text
language sql immutable as $$
  select '<div style="font-family:Arial,Helvetica,sans-serif;max-width:560px;margin:0 auto;color:#0b2052">'
      || '<div style="border-top:4px solid #f58200;padding:18px 0 6px;font-size:20px;font-weight:bold;letter-spacing:1px">MYSPACE</div>'
      || body
      || '<p style="color:#8a94a6;font-size:12px;margin-top:28px">MySpace Warehouse · myspaceapp.com</p></div>';
$$;

-- 1. New sign-up confirmed → tell the admin
create or replace function public.notify_new_signup() returns trigger
language plpgsql security definer set search_path = public as $$
declare p profiles; s settings;
begin
  if new.email_confirmed_at is null or (tg_op = 'UPDATE' and old.email_confirmed_at is not null) then return new; end if;
  select * into p from profiles where id = new.id;
  if p is null or p.role <> 'client' or p.status <> 'pending' then return new; end if;
  select * into s from settings where id = 1;
  perform send_email(s.admin_email,
    'New client request: ' || coalesce(nullif(p.company, ''), p.email),
    email_wrap(
      '<p style="font-size:16px">A new client is waiting for your approval.</p>'
      || '<table style="font-size:14px;border-collapse:collapse">'
      || '<tr><td style="padding:4px 14px 4px 0;color:#5b6577">Company</td><td><b>' || html_esc(p.company) || '</b>'
      || case when p.company_ar <> '' then ' · ' || html_esc(p.company_ar) else '' end || '</td></tr>'
      || '<tr><td style="padding:4px 14px 4px 0;color:#5b6577">Contact</td><td>' || html_esc(p.contact) || '</td></tr>'
      || '<tr><td style="padding:4px 14px 4px 0;color:#5b6577">Email</td><td>' || html_esc(p.email) || '</td></tr>'
      || '<tr><td style="padding:4px 14px 4px 0;color:#5b6577">Phone</td><td>' || html_esc(p.phone) || '</td></tr>'
      || '<tr><td style="padding:4px 14px 4px 0;color:#5b6577">City</td><td>' || html_esc(p.city) || '</td></tr></table>'
      || '<p style="margin:22px 0"><a href="' || html_esc(s.portal_url) || '" style="background:#0b2052;color:#fff;'
      || 'padding:11px 20px;border-radius:8px;text-decoration:none;font-weight:bold">Open the portal to approve</a></p>'));
  return new;
end $$;
drop trigger if exists on_auth_user_verified_notify on auth.users;
-- Named so it runs after on_auth_user_verified (the owner is already staff by then and gets no request email)
create trigger on_auth_user_verified_notify after insert or update of email_confirmed_at on auth.users
  for each row execute function public.notify_new_signup();

-- 2. Client approved → tell the client
create or replace function public.notify_approved() returns trigger
language plpgsql security definer set search_path = public as $$
declare s settings; link text;
begin
  if new.role <> 'client' or new.status <> 'approved' or old.status = 'approved' then return new; end if;
  select * into s from settings where id = 1;
  link := html_esc(s.portal_url);
  perform send_email(new.email,
    'Your MySpace account is approved · تمت الموافقة على حسابك',
    email_wrap(
      '<p style="font-size:16px">Hello ' || html_esc(coalesce(nullif(new.contact, ''), new.company)) || ',</p>'
      || '<p>Your MySpace Warehouse account for <b>' || html_esc(new.company) || '</b> is approved. '
      || 'You can now sign in to see the packages we receive for you and the shipments on the way.</p>'
      || '<p>Your suite code: <b style="font-size:18px">' || html_esc(new.client_code) || '</b></p>'
      || '<p>Questions? WhatsApp the warehouse: <a href="https://wa.me/12812531244" style="color:#0b2052">+1 281 253 1244</a></p>'
      || '<div dir="rtl" style="text-align:right;border-top:1px solid #e3e7ee;margin-top:18px;padding-top:12px">'
      || '<p>مرحباً، تمت الموافقة على حساب <b>' || html_esc(coalesce(nullif(new.company_ar, ''), new.company)) || '</b> في مستودع MySpace. '
      || 'يمكنك الآن تسجيل الدخول لمشاهدة الطرود التي استلمناها لك والشحنات القادمة إليك.</p>'
      || '<p>رمز جناحك: <b style="font-size:18px">' || html_esc(new.client_code) || '</b></p>'
      || '<p>لأي سؤال راسلنا على واتساب: <a dir="ltr" href="https://wa.me/12812531244" style="color:#0b2052">+1 281 253 1244</a></p></div>'
      || '<p style="margin:22px 0"><a href="' || link || '" style="background:#0b2052;color:#fff;'
      || 'padding:11px 20px;border-radius:8px;text-decoration:none;font-weight:bold">Sign in · تسجيل الدخول</a></p>'));
  return new;
end $$;
drop trigger if exists profiles_notify_approved on public.profiles;
create trigger profiles_notify_approved after update of status on public.profiles
  for each row execute function public.notify_approved();

revoke execute on function public.notify_new_signup(), public.notify_approved() from public, anon, authenticated;
