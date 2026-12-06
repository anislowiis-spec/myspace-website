# MySpace portal: setup files (backup)

The portal page itself is `website/portal/index.html` (published at https://myspaceapp.com/portal/).
This folder holds what is needed to rebuild the Supabase side from scratch:

- `SETUP.md`: step-by-step setup guide
- `supabase/schema.sql`: tables, security rules, sign-up approval (includes prices, dinar rate, monthly fee)
- `supabase/notifications.sql`: emails through Resend
- `supabase/prices.sql`, `iqd.sql`, `monthly.sql`: the individual upgrades (already inside schema.sql)
- `supabase/email-templates/`: sign-up and password emails used in Supabase Auth

No passwords or API keys are stored here. The Resend key lives in Supabase Vault.
This folder is outside `website/`, so it is not published on the website.
