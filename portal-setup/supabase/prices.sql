-- MySpace portal: every client has their own prices (run once; safe to run again)
-- Prices live on the client. Each shipment keeps the prices it was created with,
-- so changing a client's price later never changes an old invoice.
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
