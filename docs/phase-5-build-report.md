# Zentra — Phase 5 Build Report: Wallet & Transaction Engine

Date: 2026-11-28
Status: **BUILT + locally verified — live run still to do (see §7)**

## 1. Design

The transactional core lives in **PostgreSQL functions** (atomic, row-locked, testable in the SQL Editor). **Edge Functions** are only the authenticated API layer: they verify the caller's JWT, then call the engine with the service-role key. App clients **never** call engine functions directly — EXECUTE is revoked from `public`/`anon`/`authenticated` and granted only to `service_role`. Clients read their own money rows via Phase 4 RLS and manage their PIN via two narrow RPCs.

### Safety rules enforced by the engine
- **Idempotency** — `wallet_ledger.reference` and `transactions.reference` are UNIQUE. Repeating any call with the same reference returns the original outcome (`duplicate` / `already_settled` / `already_reversed`) and changes nothing. Retries can never double-credit or double-debit.
- **Locking** — every movement locks the wallet row (`SELECT ... FOR UPDATE`) before computing `balance_before`/`balance_after`, so concurrent operations on one wallet serialise and the ledger chain always reconciles: wallet balance = latest ledger entry's `balance_after`.
- **No negative balances** — debits check the locked balance first and return `{status:'insufficient_funds'}` with **zero** changes (for purchases, the transaction row is recorded as `failed` but no ledger entry is written — the customer was never charged).
- **Error model** — business outcomes return jsonb `{status: ...}`; `RAISE` is reserved for invalid input (amount ≤ 0, empty reference, missing wallet, unknown transaction reference).
- **Refunds** — automatic and idempotent via derived references: settle-failure credits `<ref>-RF`, reversal credits `<ref>-RV`, both source `refund` through `engine_credit_wallet`.
- **Atomicity** — each engine function is one SQL function call = one database transaction. No partial states.

## 2. Database (migration `20261128000002_phase5_wallet_engine.sql`)

Builds on the live Phase 4 schema exactly. Single transaction, guarded/idempotent style.

- `profiles.transaction_pin_hash` (new column, nullable) — bcrypt hash only, via pgcrypto `crypt()`.
- PIN functions:
  - `set_transaction_pin(p_pin text) returns jsonb` — validates `^[0-9]{4}$`, stores `crypt(p_pin, gen_salt('bf'))` on **auth.uid()'s** row. Granted to `authenticated`.
  - `has_transaction_pin() returns boolean` — for auth.uid(). Granted to `authenticated`.
  - `verify_transaction_pin(p_user_id uuid, p_pin text) returns boolean` — **service_role only**. NOTE: it takes an explicit `p_user_id` (the brief's draft signature had only `p_pin`) because service-role calls have no `auth.uid()`; the Edge Function passes the id it verified from the JWT. Keeping this off `authenticated` prevents PIN brute-forcing through the client API.

### Engine function inventory (all SECURITY DEFINER, `search_path=public`, service_role only)
| Function | Returns (jsonb `status`) |
|---|---|
| `engine_credit_wallet(p_user_id uuid, p_amount numeric, p_reference text, p_source text, p_description text)` | `credited` / `duplicate` (+ `balance_before`, `balance_after`) |
| `engine_debit_wallet(p_user_id uuid, p_amount numeric, p_reference text, p_source text, p_description text)` | `debited` / `duplicate` / `insufficient_funds` |
| `engine_purchase_debit(p_user_id uuid, p_amount numeric, p_reference text, p_service_type text, p_beneficiary text, p_network text, p_description text)` | `debited` (transaction `pending`) / `duplicate` (+ `transaction_status`) / `insufficient_funds` (transaction `failed`, no ledger row) |
| `engine_settle_purchase(p_reference text, p_success boolean, p_provider text)` | `successful` / `refunded` (+ `balance_after`) / `already_settled` |
| `engine_reverse_purchase(p_reference text, p_reason text)` | `reversed` (+ `balance_after`) / `already_reversed` / `not_reversible` |

Purchase ledger sources follow Phase 4 naming: airtime → `airtime_purchase`, data → `data_purchase`, others use the service_type.

## 3. Edge Functions (code only — deployment is a later step)

All three are self-contained Deno/TypeScript (CORS + JSON helpers inlined for dashboard pasting), verify the caller via an anon client + `Authorization` header, and use the service-role client only with ids taken from the verified JWT.

- **`supabase/functions/wallet/index.ts`** — `GET`: caller's wallet + last 20 ledger entries + last 20 transactions, strictly scoped to the JWT user id.
- **`supabase/functions/purchase/index.ts`** — `POST {service_type, amount, beneficiary, network, pin, idempotency_key}`:
  - **GATE:** unless the server secret `ZENTRA_PURCHASES_LIVE` is exactly `'true'`, returns **503 `SERVICE_NOT_YET_LIVE` before any auth/PIN/debit work**. No real user can be charged for an undeliverable service before Phase 7 wires VTU delivery.
  - PIN flow: `PIN_NOT_SET` (400) if no hash on the profile; `verify_transaction_pin` RPC → `PIN_INVALID` (403).
  - Reference is **deterministic**: `'ZTR-' + SHA-256(user_id || ':' || idempotency_key)[0..20] uppercased hex`, so a client retry of the same purchase intent reuses the same reference and collapses into the engine's duplicate path.
  - On `debited`, the transaction stays `pending`; the Phase 7 integration point (provider call + `engine_settle_purchase`) is marked in comments.
  - `INSUFFICIENT_FUNDS` → HTTP 402 with current balance.
- **`supabase/functions/wallet-admin/index.ts`** — `POST {user_id, amount, reference, reason}`: requires the caller to be an **active** `admin_users` row (else 403 `NOT_ADMIN`); credits via `engine_credit_wallet` with source `admin_adjustment`; writes an `admin_activity_logs` row (`action 'wallet.credit'`, entity `user_wallets`, details include amount/reference/reason/engine outcome). This doubles as the manual funding path before Phase 6 webhooks exist.

`.env.example` gained `ZENTRA_PURCHASES_LIVE=` (name only).

## 4. Flutter app wiring (`apps/customer_app`)

- **`lib/services/wallet_service.dart`** (new): `WalletService` singleton + `WalletData` (balance, currency, ledgerEntries, transactions). Reads own rows via the RLS-scoped client; maps ledger rows (sign from `type`, status `successful`, title from description/source) and transaction rows (sign: funding +, purchases −; status parsed) onto the existing `AppTransaction` model. `setTransactionPin()` → `set_transaction_pin` RPC; `hasTransactionPin()` → `has_transaction_pin` RPC; `canUseLiveData` = configured **and** signed in.
- **Home screen**: in live mode the wallet card shows the real balance and Recent Transactions shows real transactions (loading card / error card with Retry / empty state included). Demo mode unchanged.
- **Wallet screen**: in live mode shows real balance + real ledger history (loading spinner / error EmptyState with Retry / empty-ledger card). Demo mode unchanged.
- **Profile screen**: "Transaction PIN" tile opens a real PIN setup dialog in configured mode (4 digits + confirm, calls `set_transaction_pin`, success SnackBar, inline errors); in demo mode it shows an explanatory dialog. Purchase flows (Airtime/Data) remain demo until Phase 7, as planned — the purchase Edge Function is gated anyway.

## 5. Test script (`tests/wallet_engine_test.sql`)

SQL-Editor script (run as postgres, NOT wrapped in a transaction) against the test user `abdullahiabduljalal90+zentraengine@gmail.com` (looked up from `auth.users` per step). Walks the full lifecycle with expected jsonb at each step:

credit ₦1,000 `TEST-CR-001` → `credited` (1000) → same credit again → `duplicate` (1000) → debit ₦400 `TEST-DB-001` → 600 → debit ₦9,999 `TEST-DB-002` → `insufficient_funds`, 600, **no ledger row** (count check) → purchase debit ₦200 `TEST-PUR-001` → 400, `pending` → settle failed → `refunded`, 600, transaction `failed`, ledger has `TEST-PUR-001-RF` → settle again → `already_settled`, 600 → purchase ₦100 `TEST-PUR-002` + settle success → 500, `successful` → reverse → 600, `reversed`. Final SELECTs: wallet balance (expected **600.00**), all 6 ledger rows in order with the balance chain, both transactions with final statuses.

## 6. Local verification (2026-11-28)

- `flutter analyze` — **clean** (no issues).
- `flutter test` — **passed** (widget test: splash → welcome).
- `flutter build web` (no defines, demo mode) — **succeeded**.
- SQL/TS self-review: function signatures and parameter names are consistent across the migration, the three Edge Functions, the Dart service, and the test script (incl. the `verify_transaction_pin(p_user_id, p_pin)` deviation noted in §2). No local Postgres/Deno on this machine, so the SQL and Edge Functions have **not** been executed yet — the live run below is their first execution. Nothing in this phase has touched the live project yet.

## 7. Live-run steps still to do

1. Apply `supabase/migrations/20261128000002_phase5_wallet_engine.sql` to the live project via the SQL Editor (split into 2 parts for pasting, like Phase 4; run once, report exact result).
2. Create the engine test user via the Auth API: `abdullahiabduljalal90+zentraengine@gmail.com` (plus-address of the owner's inbox; trigger creates profile + ₦0 wallet).
3. Run `tests/wallet_engine_test.sql` in the SQL Editor; verify every step's jsonb and the final balance of **₦600.00**.
4. Deploy the three Edge Functions (dashboard paste or CLI) and set secrets; leave `ZENTRA_PURCHASES_LIVE` unset/false.
5. Smoke-test: build the app with live `--dart-define`s, sign in as a test user, confirm Home/Wallet show the real balance and Profile PIN setup succeeds.
6. Only then mark Phase 5 COMPLETE (live-tested) and move to Phase 6 (Paystack sandbox).
