# Zentra — Phase 4 Build Report: Authentication + Database (credential-independent parts)

Date: 2026-11-28
Executed by: Naf, on the Linux VM.
Status: **BUILT & VERIFIED LOCALLY** — everything that does not need
aver's real Supabase project is done. The live steps in §6 depend on
the separate account-creation task and are **not** done yet: no
Supabase URL or key exists in this repo, and no live sign-up has been
tested. Nothing about the live backend is claimed working.

## 1. Database schema — `supabase/migrations/20261128000001_phase4_schema.sql`

One migration file (783 lines), written to run cleanly top-to-bottom
in a single paste into the Supabase SQL Editor of a fresh project:
wrapped in a transaction, with `IF NOT EXISTS` / `DROP ... IF EXISTS`
guards. Contents:

- **Extension:** `pgcrypto` (for `gen_random_uuid()`).
- **17 tables** — exactly the Phase 1 list:

| Table | Purpose (one line) |
|---|---|
| `profiles` | One row per user (name, unique phone, email, unique referral code, `referred_by`); PK = the Supabase Auth user id. |
| `user_wallets` | One wallet per user; `balance numeric(14,2)` with `check (balance >= 0)`; currency defaults to NGN. |
| `wallet_ledger` | Every wallet movement: credit/debit, amount, balance before/after, unique reference, source, description. |
| `transactions` | Every purchase/funding attempt: unique reference, service_type check (airtime/data/electricity/cable/exam/funding/other), status check (pending/successful/failed/reversed). |
| `payment_records` | Gateway funding attempts: gateway check (paystack/flutterwave), unique reference, raw `gateway_response` jsonb, `paid_at`. |
| `airtime_transactions` | Detail row per airtime transaction (network, phone, amount); 1-to-1 with `transactions`. |
| `data_transactions` | Detail row per data transaction (network, phone, optional plan FK + plan-name snapshot, amount). |
| `service_providers` | VTU providers (unique name/code, `is_active`, non-secret `config` jsonb — **no keys stored**). |
| `data_plans` | Sellable plans (provider FK, network check, price, cost_price, size_mb, validity_days, is_active). |
| `network_services` | Supported networks; code check MTN/AIRTEL/GLO/9MOBILE. |
| `referrals` | Referrer → referred link; `referred_id` unique (one referrer per person, ever); self-referral blocked by check. |
| `referral_rewards` | Reward amount + status (pending/paid/cancelled) per referral/recipient. |
| `notifications` | In-app notifications (title, body, type, `is_read` default false). |
| `support_tickets` | Tickets with status check (open/in_progress/resolved/closed). |
| `admin_users` | Admin roster: role check (super_admin/admin/support/finance), `is_active`. |
| `admin_activity_logs` | Append-only admin audit trail (action, entity, entity_id, details jsonb). |
| `system_settings` | Key/value jsonb config (key is the PK). |

- **Indexes:** on user+created_at for ledger/transactions/payments/
  notifications/tickets, status columns, plan network/provider, and
  referral links (unique constraints index their own columns).
- **`updated_at` automation:** `set_updated_at()` trigger function +
  triggers on profiles, wallets, transactions, payments, providers,
  plans, networks, tickets, admin_users, system_settings.
- **Seeds (idempotent, `on conflict do nothing`):** the 4 networks;
  settings `platform_name = "Zentra"`, `currency = "NGN"`,
  `referral_reward_amount = 100`, `min_funding_amount = 100`.
  **`data_plans` is deliberately left empty** — real plans/prices come
  from the chosen VTU provider in Phase 7; seeding invented prices
  would put fake products in front of customers.

### Signup automation

Trigger `on_auth_user_created` on `auth.users` →
`handle_new_user()` (security definer, pinned `search_path`):

1. Generates a unique referral code: `ZTR` + 6 characters (retry loop
   against the unique constraint).
2. Inserts the `profiles` row from sign-up metadata (`full_name`,
   `phone`, email from the auth record). If the phone is already used
   by another profile, it retries with phone = null so sign-up never
   fails over a duplicate phone.
3. If metadata carries a `referral_code` that matches an existing
   profile, sets `referred_by` and inserts the `referrals` row.
4. Creates the `user_wallets` row at ₦0.00.

### RLS model (RLS enabled on all 17 tables, 38 policies)

- **Customers are read-only on money.** Policies grant SELECT on the
  caller's own rows only (`auth.uid() = user_id`) for profiles,
  wallets, ledger, transactions, payments, rewards. There are **no**
  client INSERT/UPDATE/DELETE policies on `user_wallets`,
  `wallet_ledger`, `transactions` or `payment_records` — all writes
  are Phase 5 Edge Functions using the service-role key (server-side
  only, bypasses RLS by design).
- **profiles:** select/update own row only (no client insert — the
  trigger creates it; no delete).
- **Detail tables** (airtime/data): select when the caller owns the
  parent transaction, via the `owns_transaction()` security-definer
  helper.
- **Catalogue:** authenticated users select only `is_active = true`
  rows of providers/plans/networks.
- **notifications:** select/update/delete own rows (mark-read, clear).
- **support_tickets:** select/insert/update own; admins select/update
  all.
- **referrals:** select when caller is referrer or referred.
- **admin_users:** a user can select only their own admin row (so the
  admin app can check its own role); admins select all.
- **admin_activity_logs:** SELECT for admins only; **no write policy
  for any client role** — append-only from the API's point of view;
  entries are written by server code.
- **system_settings:** select for any signed-in user (public config
  only — never secrets); update for admins only.
- **Admin access** is decided by `is_admin()` (security definer,
  checks `admin_users` for `auth.uid()` + `is_active`), used by the
  "Admins can view…" policies on operational tables.
- Table-level grants mirror the policies (least privilege for
  `authenticated`; full access for `service_role`).

Beginner explanation: `docs/database-guide.md`.

## 2. Flutter auth wiring — `apps/customer_app`

- **Dependency:** `supabase_flutter: ^2.18.3` (added via
  `flutter pub add`; resolved cleanly against Flutter 3.50.1 /
  Dart 3.14.0).
- **`lib/config/app_config.dart`** (new): reads `SUPABASE_URL` and
  `SUPABASE_ANON_KEY` from `String.fromEnvironment` — nothing is
  hardcoded. `isSupabaseConfigured` is true only when both are set.
- **`lib/main.dart`:** initialises Supabase **only when configured**;
  otherwise the app runs exactly as in Phase 3 (UI demo mode). (The
  current SDK names the parameter `publishableKey`; the env var name
  is unchanged.)
- **`lib/services/auth_service.dart`** (new): singleton wrapper —
  `signUp` (sends `full_name`, `phone`, and `referral_code` metadata
  in exactly the shape the trigger expects), `signIn`, `signOut`,
  `sendPasswordReset`, `currentUser` / `currentSession` /
  `authStateChanges`, and a `friendlyError()` that surfaces
  Supabase's own messages. All accessors are safe when unconfigured.
- **Screens:**
  - `register_screen` — new optional **referral code** field
    (validator added to `utils/validators.dart`). When configured:
    real sign-up; errors shown verbatim from Supabase; if email
    confirmation is on (no session returned), a dialog tells the
    user to verify their email and routes to Login; if a session is
    returned, routes straight to the main shell. Demo behaviour kept
    when unconfigured.
  - `login_screen` — real sign-in when configured (loading state on
    the button, real error messages), demo behaviour otherwise.
    **Forgot password** is now a real flow: dialog asks for the
    email and calls `resetPasswordForEmail`; in demo mode it clearly
    says no email was sent.
  - `splash_screen` — after the 2s brand pause, goes straight to the
    main shell when a saved session exists; otherwise Welcome.
  - `welcome_screen` — guest entry unchanged (demo entry); a small
    "Demo mode" chip is shown only when Supabase is not configured.
  - `profile_screen` — logout now calls `AuthService.signOut()` (ends
    the real session) before returning to Welcome; no-op in demo.
- **Tests:** `test/widget_test.dart` unchanged — it still passes,
  because in tests (no dart-defines) the app runs in demo mode and
  never touches an uninitialised Supabase client.

## 3. How to run it once the keys exist

```bash
cd apps/customer_app
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR-PROJECT-REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-PUBLIC-KEY
```

(For a web build, use the same `--dart-define` flags with
`flutter build web`.) A plain `flutter run` with no flags = demo mode.

## 4. Verification results (this machine)

| Check | Result |
|---|---|
| SQL self-review | ✅ Parenthesis balance 0; 17 tables, 38 policies, RLS enabled 17×; dependency order checked (all FK targets created before use). **Not yet executed against a live database** — no local PostgreSQL and no live project credentials in this task. |
| `flutter analyze` | ✅ **No issues found!** (after switching to the SDK's current `publishableKey` parameter) |
| `flutter test` | ✅ **All tests passed** (splash → welcome smoke test, demo mode) |
| `flutter build web` (no dart-defines) | ✅ **Built build/web** (exit 0) — proves the unconfigured demo fallback works |

## 5. What is NOT done (honest list)

- The migration has **not been run** on any Supabase project.
- No real sign-up/login has been tested end-to-end.
- The app still displays Phase 3 mock data on Home/Wallet/History —
  reading the real `profiles`/`user_wallets`/`transactions` rows into
  those screens is wiring that follows the first live test (and the
  wallet *write* engine is Phase 5 regardless).

## 6. Remaining live steps (depend on aver's Supabase project)

1. Open the project's **SQL Editor**, paste
   `supabase/migrations/20261128000001_phase4_schema.sql`, run it.
   Expect: no errors; 17 new tables under `public`.
2. In **Authentication → Providers → Email**, decide email
   confirmation on/off (the app handles both; ON is recommended).
3. Copy the project URL + anon public key from **Project Settings →
   API** and run the app with the `--dart-define` command in §3.
4. Test the real flow: register a test account → confirm the email
   (if enabled) → in the Supabase **Table Editor**, verify a
   `profiles` row (with a `ZTR…` referral code) and a `user_wallets`
   row at 0.00 were created by the trigger → log in → kill and reopen
   the app and confirm the splash goes straight to the main shell
   (saved session) → log out from Profile.
5. Test referral: register a second account using the first account's
   referral code → verify `profiles.referred_by` and the `referrals`
   row.
6. Test password reset from the Login screen.
