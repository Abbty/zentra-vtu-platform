# Phase 10 Report — Security Hardening + Reconciliation

**Status: COMPLETE — live-tested (2026-11-28)**

## What was built

### 1. PIN brute-force lockout
A 4-digit PIN has only 10,000 combinations; unlimited online guessing is now impossible.
- New table `pin_attempts` (migration `20261128000007_phase10_hardening.sql`): RLS on, **no client access at all** — only Edge Functions (service role) read/write it.
- `purchase` now records every PIN attempt (success/failure) and, before checking a PIN, refuses with **429 PIN_LOCKED** when the recent history shows 5+ failures within 15 minutes with no success since.

### 2. PIN hash column lock
Phase 4's table-level SELECT grant on `profiles` exposed `transaction_pin_hash` through the API. A bcrypt hash of a 4-digit PIN is crackable offline in seconds, so the hash must never leave the server. The grant is now a column list (`id, full_name, phone, email, referral_code, referred_by, created_at, updated_at`) that excludes it. The purchase function reads the hash with the service role — unaffected.

### 3. ck-check is admin-only
The ClubKonnect balance is business information; the health-check function now requires an active admin (same gate as provider-sync), and its CORS now allows the POST the admin dashboard uses.

### 4. Reconciliation (`reconcile` function + admin UI)
New admin-only Edge Function, run from the **"Reconcile now"** button on the admin Transactions screen:
- **Pending sweep**: purchases stuck in `pending` for 2+ minutes are re-queried at ClubKonnect and settled from the answer (completed → success; failed/not found → fail + auto-refund; still processing → left for the next sweep).
- **Mismatch scan (report-only)**: the last 7 days of settled ClubKonnect purchases are re-queried; any disagreement between Zentra's settled state and the provider's final state is listed for manual review. Settled money is never rewritten automatically.

## Live tests — all passed
- `profiles?select=transaction_pin_hash` as a normal user → **permission denied**; safe columns still read fine.
- ck-check: non-admin → **403 NOT_ADMIN**; admin → 200 (₦197.31).
- Lockout: 5 wrong-PIN purchases → 403 each; 6th attempt **with the correct PIN** → **429 PIN_LOCKED**. (Test rows for the test account were cleared afterwards.)
- Reconcile: non-admin → 403; admin sweep ran clean.

## First sweep caught a real mismatch
The sweep re-checked 5 settled orders and flagged exactly one — the Phase 9 bug order (ref `ZTR-4CE31582EC8C3CC80B6C`, provider order `6722506521`): ClubKonnect has since marked it **ORDER_COMPLETED**, i.e. the ₦50 airtime was eventually delivered to 08140706826 even though Zentra had refunded the (test) buyer. Net effect: ₦50 of provider float paid for airtime a refunded test account received — a small, fully-explained test loss, and proof the mismatch scan works. On real traffic this is the report an admin reviews before deciding on a manual adjustment.

## Deliberately deferred to Phase 11 (launch)
- **Supabase Site URL fix** — needs the real hosted web URL (hosting is Phase 11); confirmation links still redirect to localhost after confirming.
- **Custom SMTP + branded email templates** — needs an email provider account (Resend/Brevo free tier) in aver's name.
- **Automatic reconciliation schedule** — the sweep is admin-triggered for now; wiring it to a timer (pg_cron + service key) belongs with the Phase 11 deployment work, alongside the provider-callback which already settles most slow orders in practice.
