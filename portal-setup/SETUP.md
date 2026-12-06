# MySpace Warehouse portal: setup guide

> **Status (3 Dec 2026):** Steps 1, 2, 3 and 5 are done. Supabase project **myspace-portal** (`ycmibfrhknulmzwrkhxi`, Frankfurt) is created, the tables and rules are installed, `config.js` is filled in, and the Site URL is `https://myspaceapp.com/portal/`. The portal files are copied to the website repo at `website/portal/` and go live at **myspaceapp.com/portal** when pushed.

This turns the demo into the real system: real accounts, passwords, and one shared database.
When you scan a package at the warehouse, the client sees it on their phone in Iraq.

**What's in this folder**

| File | What it is |
|---|---|
| `index.html` | The portal itself (all screens, English and Arabic) |
| `config.js` | Your Supabase address and key (step 3) |
| `supabase/schema.sql` | The database tables and security rules (step 2) |
| `test/` | Test copies used while building. They are not needed online. |

---

## Step 1: Create the Supabase project (about 5 minutes)

1. Go to **supabase.com** and sign up (free plan is enough to start).
2. Click **New project**.
   - Name: `myspace-portal`
   - Database password: choose a strong one and **save it somewhere safe**
   - Region: **Central EU (Frankfurt)**, the closest middle point between the US warehouse and Iraq
3. Wait about 2 minutes until the project is ready.

## Step 2: Create the tables and security rules

1. In Supabase, open **SQL Editor** → **New query**.
2. Open `supabase/schema.sql` from this folder, copy everything, paste it in, and click **Run**.
3. You should see "Success. No rows returned".

## Step 3: Connect the portal to your project

1. In Supabase, open **Project Settings** → **API**.
2. Copy **Project URL** and the **anon public** key.
3. Open `config.js` and paste them between the quotes:
   ```js
   window.MYSPACE_CONFIG = {
     supabaseUrl: 'https://xxxx.supabase.co',
     supabaseAnonKey: 'eyJ...',
   };
   ```
   Never use the `service_role` key here.

## Step 4: Put the portal online at portal.myspaceapp.com

Easiest option, **Netlify** (free):
1. Go to **app.netlify.com/drop** and drag in `index.html` and `config.js` (not the `test` folder).
2. In Netlify: **Domain management** → **Add a domain** → `portal.myspaceapp.com`.
3. Where you manage the domain myspaceapp.com, add the DNS record Netlify shows you (a CNAME for `portal`).

Already have hosting for myspaceapp.com? You can instead upload the two files to a `portal` subdomain there.

## Step 5: Tell Supabase your web address

In Supabase, open **Authentication** → **URL Configuration**:
- **Site URL:** `https://portal.myspaceapp.com`
- **Redirect URLs:** add `https://portal.myspaceapp.com/**`

Confirmation and password-reset emails need this so their links open the portal.

## Step 6: Create your admin account

Your admin email is **anis@myspaceapp.com**. The database makes this email the warehouse admin automatically, but only after the email is confirmed, so nobody else can claim it.

1. Open your portal and click **Create an account**. Use **anis@myspaceapp.com** and fill in your details (company: MySpace).
2. Open the confirmation email Supabase sends to anis@myspaceapp.com and click the link.
3. Sign in. You see the warehouse dashboard with the client approval list.

Keep **Confirm email** turned ON (Authentication → Providers → Email). That is what protects the admin email.

**To add a warehouse worker later:** they create an account, then you run this in the SQL Editor with their email:
```sql
update profiles set role = 'staff', status = 'approved'
where email = 'worker-email@example.com';
```

## Step 7: Invite your clients

Send them: **https://portal.myspaceapp.com/#signup**

Their request appears at the top of your Dashboard. Approve it and give them a suite code.

---

## Good to know

- **Emails:** Supabase's built-in email sender only allows a few emails per hour, which is fine for testing. Before inviting many clients, connect an email service, for example Resend: **Authentication** → **Emails** → **SMTP settings**.
- **Email confirmation:** keep it on. It protects your admin email, and it checks that each client's email is real.
- **Backups:** the free plan has no automatic backups. Upgrade to Pro (about $25/month) once real client data is in.
- **Photos:** stored privately. A client sees only the photos of its own packages.
- **Updates from others:** the page refreshes when you come back to the tab, and every 2 minutes while you aren't typing.

## Not built yet (next steps)

- Email to anis@myspaceapp.com when a new client signs up, and to the client when you approve them
- Real warehouse address and prices (still the sample ones in `index.html`)
- "Delivered to customer" step for clients

## 7. Email notifications (Resend)

`supabase/notifications.sql` is installed (2026-12-06). It sends:
- **To the admin** (`settings.admin_email`): an email each time a new client signs up and confirms their email.
- **To the client**: an English + Arabic email with their suite code when you approve them. Declines send nothing.

To turn it on:
1. Create a free account at https://resend.com.
2. In Resend → **Domains**, add `myspaceapp.com` and add the DNS records it shows in Cloudflare (they use the `send.` and `resend._domainkey` names, so your existing email is not affected). Wait until it shows **Verified**.
3. In Resend → **API Keys**, create a key with **Sending access**.
4. In Supabase → **Project Settings → Vault → Add new secret**: name `resend_api_key`, value = the key. Never put this key in config.js or anywhere on the website.

Settings (Table Editor → `settings`): `notify_from` (sender, default `MySpace Warehouse <portal@myspaceapp.com>`), `portal_url`, and `notify_on` (false turns all emails off).
If the key is missing or Resend fails, sign-ups and approvals still work. Only the email is skipped.

## 8. Sign-up and password emails through Resend (done 2026-12-06)

Supabase → Authentication → Emails → **SMTP Settings**: custom SMTP is on
(host `smtp.resend.com`, port 465, username `resend`, sender `MySpace Warehouse <portal@myspaceapp.com>`,
password = a separate Resend key named `supabase-auth`). Limit: 30 auth emails per hour (Authentication → Rate Limits to change).

The **Confirm sign up** and **Reset password** templates use the MySpace look, in English and Arabic.
Copies are in `supabase/email-templates/` if they ever need to be pasted back.

## 9. Prices per client (done 2026-12-06)

There is no shared price list. Every client has their own prices (air per kg, sea per kg, handling per package),
set on **Billing → Prices by client**. A shipment can't be created for a client until their prices are set.
Each shipment stores the prices it was created with, so changing a client's price never changes old invoices.
Clients see only their own prices, on their invoices. Database change: `supabase/prices.sql` (also at the end of `schema.sql`).

## 10. Dinar (IQD) rate per client

Run `supabase/iqd.sql` once in the SQL Editor (already included at the end of `schema.sql`; already done on the live project).
In Billing → Prices by client, type how many IQD equal $1 for each client. Balances and invoices then also show the amount in IQD.
Unpaid invoices follow the current rate; marking an invoice paid keeps the rate it had.

## 11. Monthly warehousing fee per client

Run `supabase/monthly.sql` once (already at the end of `schema.sql`; already done on the live project).
In Billing → Prices by client, the optional "Monthly warehousing ($)" box records a fixed monthly fee charged on top of shipments.
It is shown to you (Balance by client) and to that client (Invoices page), but it is not added to invoices or the balance.

## 12. Backups you keep yourself

Reports → Backup → **Export all data** (staff only) downloads `myspace-backup-YYYY-MM-DD.json` with every row of clients, profiles, packages, shipments, activity and settings.
Do it about once a month and keep the file in Google Drive or similar. Package photos are not in the file (they stay in Supabase Storage).
Supabase Pro also keeps 7 daily database backups (Dashboard → Database → Backups); those do not include photo files.
