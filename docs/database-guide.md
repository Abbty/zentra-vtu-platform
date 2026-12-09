# Zentra Database Guide (Phase 4)

A plain-language tour of the Zentra database, for the project owner.
The schema itself lives in
`supabase/migrations/20261128000001_phase4_schema.sql` — paste that file
into the Supabase SQL Editor once to create everything below.

## The big idea

Think of the database as a set of record books. Each **table** is one
book. Each **row** is one entry in the book. Supabase Auth keeps the
list of login accounts (`auth.users`, managed by Supabase itself);
everything Zentra-specific lives in our own tables in the `public`
schema.

## The tables, one by one

### People and access

| Table | What it holds |
|---|---|
| `profiles` | One row per customer: name, phone, email, their unique referral code (`ZTR` + 6 characters), and who referred them (`referred_by`). Created automatically when someone signs up — the app never inserts it directly. |
| `admin_users` | Who may use the admin dashboard and their role: `super_admin`, `admin`, `support`, or `finance`. Rows are added by hand (SQL), never by the app. |
| `admin_activity_logs` | An audit trail: which admin did what, to which record, and when. **Append-only** — see the security section. |

### Money (the heart of Zentra)

| Table | What it holds |
|---|---|
| `user_wallets` | One wallet per user. Just the current `balance` (in naira, `numeric(14,2)`) and currency. A database rule (`check balance >= 0`) makes a negative balance impossible. |
| `wallet_ledger` | The permanent history of **every** wallet movement: credit or debit, amount, the balance **before** and **after**, and a unique `reference`. If the wallet balance and the ledger ever disagree, the ledger is how we prove what happened. |
| `transactions` | One row per thing a customer tried to do: buy airtime, buy data, fund wallet… Each has a unique reference (like `ZTR-20261128-001`), an amount, a beneficiary (phone/meter number), and a `status`: `pending` → `successful` / `failed` / `reversed`. |
| `payment_records` | One row per wallet-funding attempt at Paystack/Flutterwave, including the gateway's verified response. A wallet is credited **only** after the gateway confirms payment to our server (Phase 6) — never because the app said "success". |
| `airtime_transactions` / `data_transactions` | The detail behind a `transactions` row: which network, which phone, which data plan. One detail row per transaction. |

### Catalogue (what we sell)

| Table | What it holds |
|---|---|
| `network_services` | The four networks: MTN, Airtel, Glo, 9mobile. Seeded by the migration. |
| `service_providers` | VTU providers we buy from (Phase 7). `config` holds non-secret settings only — **API keys never live in the database**; they live in server-side secrets. |
| `data_plans` | The data plans customers can buy: network, name, size, our selling `price`, our `cost_price`, validity. **Deliberately empty for now** — real plans and prices arrive from the real VTU provider in Phase 7. Invented prices would mean selling products that don't exist. |

### Growth and support

| Table | What it holds |
|---|---|
| `referrals` | Who referred whom. One row per referred person, created automatically at sign-up when a valid referral code is used. |
| `referral_rewards` | Rewards earned by referrers: amount and `status` (`pending` / `paid` / `cancelled`). When a reward is paid, Phase 9 server code credits the wallet **and** writes the matching ledger entry. |
| `notifications` | In-app notifications (payment received, purchase done, promos, security alerts). Push notifications (Firebase) join in Phase 9. |
| `support_tickets` | Customer support requests and their status (`open` → `in_progress` → `resolved` / `closed`). |
| `system_settings` | Simple on/off and number settings as key/value pairs: platform name, referral reward amount (₦100), minimum funding amount (₦100). **Never store secrets here** — signed-in users are allowed to read this table. |

## How sign-up works (the trigger)

When Supabase Auth creates a new user, a database trigger
(`on_auth_user_created` → `handle_new_user()`) automatically:

1. Creates the `profiles` row from the sign-up details the app sends
   (full name, phone).
2. Generates the user's own unique referral code.
3. If the user signed up with someone's referral code, links
   `referred_by` and records the `referrals` row.
4. Creates an empty wallet (balance ₦0.00).

This runs inside the database, so a profile and wallet can never be
"forgotten" by app code — every account always has both.

## Row Level Security (RLS) — who can see what

RLS is a rulebook attached to every table. With RLS on, **the default
answer is "no"** — a signed-in user can only do exactly what a policy
allows, and every policy here is scoped to `auth.uid()` (the ID of
whoever is signed in):

- **Your data is yours.** You can read your own profile, wallet,
  ledger, transactions, payments, notifications, tickets and rewards.
  There is no way to ask the API for another user's rows — the
  database itself refuses.
- **Admins** (rows in `admin_users`) get read access across
  operational tables so support and finance can do their jobs. The
  check is a database function, `is_admin()`, that looks at who is
  signed in — it cannot be faked from the app.
- **The catalogue is public-safe.** Signed-in users can read *active*
  networks, providers and data plans. Inactive ones stay hidden.

## How the wallet stays safe

This is the most important design decision in Phase 4:

1. **The app cannot touch money.** There are *no* INSERT, UPDATE or
   DELETE policies for customers on `user_wallets`, `wallet_ledger`,
   `transactions` or `payment_records`. The app can only *read* its
   own rows. Even a hacked app cannot raise a balance — the database
   will refuse the write.
2. **Only server code writes money.** In Phase 5, Supabase Edge
   Functions (running with the service-role key, which never leaves
   the server) will perform every credit and debit. Each one writes a
   `wallet_ledger` entry with the balance before and after, in the
   same database transaction as the balance change — so money can
   never move without a record, and a record can never exist without
   the movement.
3. **References are unique.** Every ledger entry, transaction and
   payment has a unique `reference`. If a payment webhook or a
   purchase request is delivered twice (networks retry things!), the
   second insert fails instead of crediting twice.
4. **Balances can't go negative.** The `check (balance >= 0)`
   constraint is enforced by PostgreSQL itself, underneath all code.
5. **Admin actions are audited.** `admin_activity_logs` can be read by
   admins but **cannot be inserted into, edited or deleted through
   the client API by anyone** — entries are written by server code
   only. An admin cannot quietly alter a balance or erase the trace:
   balances change only via the ledger-writing server functions, and
   the log of admin activity cannot be rewritten from the dashboard.

## What is NOT in the database yet (on purpose)

- **Data plans** — arrive from the real VTU provider in Phase 7.
- **VTU provider API keys / Paystack secret keys** — these live in
  Supabase Edge Function secrets (server-side environment variables),
  never in tables, never in the app, never in git.
- **Passwords** — Supabase Auth stores password hashes in its own
  `auth` schema. Zentra tables never see a password.
