# Phase 6 Report — Paystack Payments (Sandbox) — COMPLETE (live-tested)

Date: 2026-11-28
Build commit: `c59c6b3` "Phase 6: Paystack payments (sandbox)"
Build detail: `docs/phase-6-build-report.md`

## What went live

- **Paystack account** (test mode): business "Zentra", Starter Business,
  owner Abdullahiabduljalal90@gmail.com. Account created and email-verified.
  Note: Paystack's dashboard refuses sign-ins from the automation browser
  (generic "Could not sign in" banner, 5 attempts, plus Cloudflare blocks
  on paystack.com and checkout.paystack.com). The owner operates the
  Paystack dashboard from his own phone; this is an environment limit,
  not an account problem — the same credentials sign in fine for him.
- **Test webhook URL** set by the owner in Paystack (Settings → API Keys
  & Webhooks, test mode):
  `https://hkonhnevctashtbhhcos.supabase.co/functions/v1/paystack-webhook`
- **Supabase secret** `PAYSTACK_SECRET_KEY` (test `sk_test_...`) set by
  the owner himself in the Supabase dashboard. The value was never
  copied into chat, files, or this report.
- **Edge Functions deployed** (dashboard editor, code identical to repo):
  - `paystack-init` — Verify JWT **ON**.
  - `paystack-webhook` — Verify JWT **OFF** (Paystack signature is the
    security), confirmed in the function's settings after deploy.

## Smoke tests (before/after secret)

- `POST paystack-webhook` (no secret set): 500 `SERVER_NOT_CONFIGURED` —
  proves the endpoint is reachable without a JWT (JWT off works).
- `POST paystack-init` without auth header: 401 from the gateway —
  JWT protection on.
- `POST paystack-webhook` with a junk signature (after secret set):
  401 `INVALID_SIGNATURE` — proves the secret is live and signature
  verification runs before any processing.

## Sandbox end-to-end test — PASSED

Test user: `abdullahiabduljalal90+zentratest@gmail.com` (Phase 4 test
account; email confirmed 2026-11-28 14:29 UTC — the confirmation link
redirects to the default `localhost:3000` site URL, which errors in the
browser, but the confirmation itself succeeds server-side; see
follow-ups).

1. Signed in via the Auth API → JWT issued.
2. `POST /functions/v1/paystack-init` `{amount: 500}` → real Paystack
   checkout: `authorization_url https://checkout.paystack.com/s86ap0cm8l0bk2a`,
   reference **`ZTR-FUND-20261128-G842Q215D8`**, payment record created
   as `pending` before the gateway call.
3. Owner paid on his phone with Paystack's public test card
   (4084 0840 8408 4081) — the automation browser is Cloudflare-blocked
   on checkout.paystack.com, so the owner tapped through the test
   checkout himself. Test mode: no real money moved.
4. Paystack fired `charge.success` → webhook verified the signature,
   checked amount/currency against the record, credited via
   `engine_credit_wallet`, then marked the record settled.

Verified results (read back via the `wallet` function + REST):

- Wallet balance: **600.00 → 1100.00 NGN** (exactly one ₦500 credit).
- Ledger: one new `credit` row — reference
  `ZTR-FUND-20261128-G842Q215D8`, source `funding`, description
  "Wallet funding via Paystack", balance_before 600 → balance_after
  1100, at 2026-11-28T14:36:22Z.
- `payment_records`: the reference shows status **`successful`**,
  gateway `paystack`, amount 500.00, `paid_at` 2026-11-28T14:36:20Z.

Exactly-once crediting rests on the design proven here plus Phase 5:
the engine is idempotent on the payment reference, the webhook credits
before marking, and a record already `successful` short-circuits as a
duplicate — a replayed webhook cannot credit twice.

## Follow-ups (not blockers)

- Supabase **Site URL** is still the default `http://localhost:3000`, so
  email confirmation links land on a dead page after confirming. Fix in
  Phase 10/11 once the app has a real hosted URL (Authentication → URL
  Configuration).
- LIVE mode untouched: live keys, live webhook URL, and compliance/KYC
  (the dashboard's compliance/profile section) are launch work
  (Phase 11), not sandbox work.
- Paystack dashboard access for automation remains blocked; any future
  dashboard changes (e.g. live webhook) are owner-on-phone steps or
  support-assisted.

## Next

Phase 7 — VTU provider integration: pick one real Nigerian VTU provider
(shortlist with real pricing to be presented to the owner), wire the
provider-abstraction layer, load real `data_plans`, and lift the
`purchase` gate (`ZENTRA_PURCHASES_LIVE`) for live airtime/data tests.
