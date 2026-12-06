-- MySpace Warehouse portal: dinar (IQD) exchange rate per client. Safe to run again.
-- clients.iqd_rate   = how many IQD for $1, set by staff in Billing (optional)
-- shipments.iqd_rate = the rate kept on an invoice when it is marked paid

alter table public.clients   add column if not exists iqd_rate numeric(10,2) check (iqd_rate > 0);
alter table public.shipments add column if not exists iqd_rate numeric(10,2) check (iqd_rate > 0);
