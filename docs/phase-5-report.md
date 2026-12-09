# Zentra — Phase 5 Completion Report: Wallet & Transaction Engine

Date: 2026-11-28
Status: **COMPLETE — live-tested**

Build commit: c715dc3. Design details: docs/phase-5-build-report.md.

## 1. Engine (database level) — applied live and proven

Migration `20261128000002_phase5_wallet_engine.sql` applied successfully to the live project. Engine functions (SECURITY DEFINER, execute granted to service_role ONLY):

- engine_credit_wallet / engine_debit_wallet — idempotent on ledger reference, wallet row locked FOR UPDATE, debits return insufficient_funds with zero changes.
- engine_purchase_debit — creates the transaction (pending) + debit atomically; insufficient funds marks the transaction failed with NO ledger entry.
- engine_settle_purchase — success → successful; failure → failed + automatic full refund (derived reference `<ref>-RF`).
- engine_reverse_purchase — successful → reversed + refund (`<ref>-RV`); repeats are safe no-ops.
- Transaction PIN: profiles.transaction_pin_hash (bcrypt via pgcrypto); set_transaction_pin / has_transaction_pin for the signed-in user; verify_transaction_pin is service-role only (brute-force protection).

### Live test — ALL PASSED (tests/wallet_engine_test.sql, run once)

Against the Phase 4 test user (fresh ₦0 wallet; a dedicated engine test signup was blocked by Supabase's default email rate limit, so the existing test account was used):

- Credit ₦1,000 → 1000.00; same credit repeated → duplicate, still 1000.00
- Debit ₦400 → 600.00
- Debit ₦9,999 → insufficient_funds; NO ledger row for TEST-DB-002; balance unchanged
- Purchase ₦200 → 400.00 (pending); settled FAILED → refunded to 600.00; settled again → already_settled, no second refund
- Purchase ₦100 → 500.00; settled successful; reversed → 600.00
- FINAL: balance exactly **600.00 NGN**; ledger exactly 6 rows with the perfect chain 0 → 1000 → 600 → 400 → 600 → 500 → 600; transactions TEST-PUR-001 = failed, TEST-PUR-002 = reversed.

Note: the test account's wallet now carries this test history (balance ₦600 test money, clearly referenced TEST-*). It is a test account, not a customer.

## 2. Edge Functions — deployed live (3)

Deployed via the dashboard editor, code identical to supabase/functions/ in this repo:

- `wallet` (GET) — caller's balance + last 20 ledger + last 20 transactions, JWT-scoped.
- `wallet-admin` (POST) — admin-only wallet credit (active admin_users row required) + admin_activity_logs audit row; doubles as the manual bank-transfer funding path until Phase 6.
- `purchase` (POST) — PIN-verified, idempotent purchase debit; **gated**: returns 503 SERVICE_NOT_YET_LIVE before any debit unless secret ZENTRA_PURCHASES_LIVE='true' (Phase 7 lifts it when VTU delivery exists).

### Smoke tests (live, 2026-11-28)
- POST /functions/v1/purchase without auth → `503 {"error":"SERVICE_NOT_YET_LIVE","message":"Purchases are not live yet. No charge was made."}` — gate works.
- GET /functions/v1/wallet without auth → `401 {"error":"UNAUTHORIZED",...}` — auth works.

## 3. App wiring

WalletService reads the signed-in user's real wallet/ledger/transactions (RLS) when configured; Home + Wallet screens show live data with loading/error/retry; Profile has a working "Set transaction PIN" dialog (RPC). Demo mode unchanged when unconfigured. Purchase flows remain demo until Phase 7 (the purchase endpoint is gated anyway).

## 4. Known follow-ups (not Phase 5 blockers)

- Supabase default email sender has a low rate limit (one engine-test signup was rate-limited). Custom SMTP + branded templates: Phase 10/11.
- No admin user exists yet, so wallet-admin can't be exercised end-to-end until Phase 8 creates the first admin.
- Column-level lock on profiles.transaction_pin_hash (users can technically read their own hash via RLS select): Phase 10 hardening.

## 5. Next — Phase 6: Payments Integration (Paystack sandbox)

Requires aver to create a Paystack account (test mode). Then: funding initialisation from the app, webhook Edge Function (signature-verified) that credits wallets via engine_credit_wallet with the Paystack reference as the idempotency key, and payment_records reconciliation — all in sandbox, no real money.
