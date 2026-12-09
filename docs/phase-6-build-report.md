# Zentra — Phase 6 Build Report: Paystack Payments (Sandbox)

Date: 2026-11-28
Status: **BUILT — not yet live.** No Paystack key exists yet, so nothing
in this phase has touched Paystack's servers. The live sandbox test
runs only after aver creates the Paystack account and the deploy
checklist in §5 is followed. Nothing about payments is faked: until
then, `paystack-init` returns 500 SERVER_NOT_CONFIGURED.

## 1. What was built

### Edge Functions (supabase/functions/, Phase 5 style: self-contained)

**paystack-init** (POST, JWT-verified caller, Verify JWT stays ON)
- Body `{amount}` in naira. Validates: finite number, ≥ the minimum
  read live from `system_settings.min_funding_amount` (default ₦100),
  ≤ ₦1,000,000.
- Reference: `ZTR-FUND-<YYYYMMDD>-<10 random uppercase alphanumerics>`
  (crypto random). Inserts the `payment_records` row FIRST (status
  'pending'), so every gateway transaction has a row to reconcile.
- Calls `POST https://api.paystack.co/transaction/initialize` with
  the secret key, amount in kobo (×100), the caller's JWT email, our
  reference, `callback_url` from `ZENTRA_PAYMENT_CALLBACK_URL`
  (fallback `https://zentra.app/payment/callback`), and metadata
  `{user_id, purpose: 'wallet_funding'}`.
- Gateway failure (HTTP error or `status != true`): record marked
  'failed' with the gateway answer kept for audit → 502
  PAYSTACK_INIT_FAILED. No checkout URL is ever invented locally.
- Success: access_code stored on the record; returns
  `{authorization_url, access_code, reference}`.
- Missing `PAYSTACK_SECRET_KEY` secret → 500 SERVER_NOT_CONFIGURED,
  before any record is created.

**paystack-webhook** (POST, **must be deployed with Verify JWT OFF**)
- Paystack sends no Supabase JWT; security is the signature: the
  `x-paystack-signature` header must equal the hex HMAC-SHA512 of the
  RAW request body keyed with `PAYSTACK_SECRET_KEY` (crypto.subtle,
  constant-time comparison). Mismatch → 401 INVALID_SIGNATURE, zero
  processing. The raw body is read before any JSON parsing, because
  the signature covers the exact bytes.
- Validly-signed events we don't act on → 200 immediately.
- `charge.success`:
  - Unknown reference → 200 `{note: 'unknown reference'}` (could be a
    transaction created directly in the Paystack dashboard).
  - Record already 'successful' → 200 duplicate-safe no-op.
  - Record not 'pending' (e.g. already 'failed') → 200, never
    resurrected into a credit.
  - Amount check: `data.amount` must equal `round(record.amount × 100)`
    kobo AND `data.currency` must be 'NGN'. Mismatch → record marked
    'failed' with the mismatch stored, 200 returned, **no credit**.
  - Match → credit (see §2), then mark record 'successful' with
    `paid_at` and the Paystack id/channel stored for audit.
- `charge.failed` (and any `*.failed` event) with a matching
  'pending' record → record marked 'failed'. Everything else → 200.

### Customer app (apps/customer_app)
- New dependency: `url_launcher` (6.3.3).
- `lib/services/payment_service.dart`:
  - `fundWallet(amount)` → invokes `paystack-init`, returns
    `FundingInit{authorizationUrl, accessCode, reference}`.
  - `paymentStatus(reference)` → reads the user's own payment record
    under RLS.
  - `watchFunding(reference)` → polls the record (8 × 3s) and returns
    `credited | failed | stillProcessing | notFound`. It only READS:
    the app cannot credit anything.
  - `friendlyError` surfaces the Edge Functions' own messages.
- Wallet screen (live mode): Fund Wallet opens an amount sheet
  (numeric input, ₦100 minimum note, quick chips ₦500/₦1,000/₦2,000/
  ₦5,000) → Continue → `fundWallet` → Paystack checkout opens via
  `launchUrl(..., externalApplication)` → "I've completed payment"
  dialog → `watchFunding` → wallet refresh + honest snackbar:
  credited / did-not-complete / "Still processing — pull to refresh".
  An app-resume lifecycle hook also refreshes the wallet silently, so
  a landed credit appears when the user returns from the browser.
- Demo mode: the Fund button shows a dialog clearly labelled as demo
  ("funding is disabled here… credited only after Paystack confirms")
  — no fake credit, as before.

### Config
- `.env.example`: added `ZENTRA_PAYMENT_CALLBACK_URL=` (names only).
  `PAYSTACK_SECRET_KEY=` was already listed there from Phase 2.

## 2. Credit ordering & idempotency (the important part)

On `charge.success` the webhook **credits first, marks second**:

1. `engine_credit_wallet(user, record.amount, record.reference,
   'funding', 'Wallet funding via Paystack')`.
2. Only on success: `payment_records.status = 'successful'`.

Why this order is safe in every failure window:
- Credit fails → webhook returns 500 → Paystack retries → record is
  still 'pending', so the retry re-runs cleanly.
- Credit succeeds, marking fails → 500 → retry calls the engine with
  the SAME reference → engine answers 'duplicate' and does NOT credit
  again (Phase 5 idempotency) → marking is retried and lands.
- Webhook delivered twice (Paystack does this) → second delivery sees
  status 'successful' and no-ops; even if it raced the first, the
  engine's unique reference collapses it.
- The credited amount is OUR `payment_records.amount`, never the
  amount in the webhook body; the body's numbers are only a check.

Reverse order (mark first, credit second) was rejected: a crash
between the steps would strand a 'successful' record whose wallet was
never credited — the one outcome a funding system must never produce.

## 3. Schema adaptations (Phase 4 reality vs first sketch)

The Phase 4 `payment_records` table differs from early naming, and
the code follows the REAL schema:
- Gateway column is **`gateway`** ('paystack' | 'flutterwave'), not
  `provider`.
- Settled status is **'successful'**, not 'success' (check constraint:
  pending | successful | failed | abandoned).
- There is **no `metadata` or `currency` column**; the jsonb audit
  column is **`gateway_response`** (holds access_code, mismatch
  details, Paystack id/channel). Amounts are NGN by platform design.
- `paid_at` exists and is set from the webhook payload.
- `system_settings.value` is jsonb; `min_funding_amount` is seeded as
  the JSON number 100 and read as such.

## 4. Verification (local, this build)

- `flutter analyze` — clean, no issues.
- `flutter test` — passed (splash → welcome smoke test).
- `flutter build web` (no defines) — succeeded.
- Edge Functions follow the deployed Phase 5 functions' exact helper
  patterns; there is no Deno runtime on this VM, so they are
  syntax-reviewed but not locally executed — same as Phase 5, which
  then deployed and smoke-tested cleanly. They will be smoke-tested
  the same way at deploy time (init without a key → 500; webhook with
  a bad signature → 401).

## 5. Deploy checklist (live step — needs aver's Paystack account)

1. Aver creates a Paystack account, stays in **Test Mode**, copies
   the **test secret key** (`sk_test_...`) from Settings → API Keys.
2. Supabase dashboard → project `zentra` → Edge Functions → Secrets:
   add `PAYSTACK_SECRET_KEY` = the test secret key. (Optional:
   `ZENTRA_PAYMENT_CALLBACK_URL` once a real callback page exists.)
3. Deploy the two functions (dashboard editor paste, like Phase 5):
   - `paystack-init` — Verify JWT **ON** (default).
   - `paystack-webhook` — Verify JWT **OFF** (Function details →
     uncheck "Verify JWT"). This is required and safe: the HMAC
     signature is the authentication.
4. Paystack dashboard (test mode) → Settings → API Keys & Webhooks:
   set the webhook URL to
   `https://hkonhnevctashtbhhcos.supabase.co/functions/v1/paystack-webhook`
5. Sandbox test plan (no real money):
   - Sign in to the app (built with live defines) as a CONFIRMED test
     user → Wallet → Fund ₦500 → Paystack test page.
   - Pay with test card **4084 0840 8408 4081**, any future expiry,
     any CVV (Paystack's documented success card).
   - Expect: webhook fires → `payment_records` row 'successful' with
     `paid_at` set → wallet ledger gains exactly ONE 'funding' credit
     of ₦500 with reference = the payment reference → balance +₦500.
   - Replay check: resend the same webhook from the Paystack
     dashboard → balance must NOT move again (record already
     'successful'; engine duplicate protection behind it).
   - Negative checks: webhook with a tampered body → 401; funding
     ₦50 → refused by the ₦100 minimum; abandon checkout → record
     stays 'pending', balance unchanged.
6. Only after all of that passes: write the Phase 6 live completion
   report. Live (real-money) keys are a Phase 11 decision, not this
   phase.

## 6. Known follow-ups

- No callback page exists yet at the callback URL — harmless in
  sandbox (the webhook, not the redirect, settles funding; the app
  watches the record). A real "payment complete, return to the app"
  page belongs with the Phase 11 web deployment.
- Abandoned checkouts leave 'pending' records forever; a periodic
  reconciliation sweep (mark stale pendings 'abandoned' after
  verifying with Paystack's GET /transaction/verify) is a Phase 10
  hardening item.
- Flutterwave remains the secondary gateway for a later phase; the
  `gateway` column and record flow already accommodate it.
