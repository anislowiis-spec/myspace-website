-- MySpace Warehouse portal: optional monthly warehousing fee per client. Safe to run again.
-- Shown to staff and to that client only; not added to invoices or the balance.

alter table public.clients add column if not exists monthly_fee numeric(10,2) check (monthly_fee >= 0);
