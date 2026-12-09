# Phase 12 plan — Bills payment (electricity, cable TV, exam PINs)

Status: PLAN ONLY — not started, no code written, no money spent.
Prepared 2026-12-09 after aver asked "And did we offer bills payment..?"
Answer then: no. Airtime and data are live; electricity, cable TV and exam
PINs are "Coming soon" buttons in the customer app.

## What ClubKonnect already gives us

Same account (UserID CK101296709), same API key, same wallet, same GET API
on nellobytesystems.com — no new provider account needed. Verified
2026-12-09 from ClubKonnect API listings (third-party API directories;
our repo doc `docs/clubkonnect-api.md` only covers airtime/data so far):

- **Electricity** — prepaid meter tokens + postpaid bills, all Nigerian
  DisCos (IKEDC, EKEDC, AEDC, BEDC, IBEDC, EEDC, KAEDCO, KEDCO, PHED,
  JED, YEDC, ABEDC). Meter verification before payment.
- **Cable TV** — DStv, GOtv, StarTimes. Smartcard verification, then buy
  or upgrade a bouquet.
- **Exam PINs** — WAEC, NECO, JAMB result-checker / registration PINs.

Caveat: exact endpoint names and live prices are NOT yet verified from
ClubKonnect's own logged-in API docs. That is step 1 of the build, and
prices must be read live (same rule as data — advertised prices lie).

## Scope (same pattern as Phase 7)

1. Read the bills endpoints from ClubKonnect APIDocs; record them in
   `docs/clubkonnect-api.md`.
2. New Edge Function `bills` (or extend `purchase`): JWT + transaction
   PIN check, server-side pricing, wallet debit via engine, provider
   order with `RequestID` = transaction reference, poll/query, settle
   or refund. Unknown statuses = processing, never failed (Phase 9 rule).
3. Electricity: verify meter (returns customer name) → confirm screen →
   buy → return token to the customer in-app + notification.
4. Cable TV: verify smartcard → list bouquets → buy/upgrade.
5. Exam PINs: buy → show PIN + serial in-app, stored on the transaction
   (PINs are sensitive — never in notifications, only in-app after PIN
   unlock if possible).
6. Customer app: replace the three "Coming soon" dialogs with real
   screens. Admin dashboard: bills show in Transactions like airtime/data.
7. `reconcile` learns the bills provider so slow orders settle.
8. Pricing: bills are usually sold at face value or face value + small
   service fee — decide per service from live ClubKonnect prices, with
   aver. Exam PINs have fixed official prices (WAEC/NECO/JAMB).
9. Live test per service with small real money, same as the ₦50 airtime
   test in Phase 7. ClubKonnect float was ₦197.31 after Phase 10; top up
   only what the tests need, with aver's approval.

## What it needs from aver

- A yes on scope: all three at once, or electricity first (the one
  people pay most often).
- Nothing else up front. Test money only when the build reaches testing,
  and only small amounts he approves.

## Order of work if approved

1. Verify endpoints + live prices in ClubKonnect docs (no code yet).
2. Electricity first (verify → buy → token display), test live.
3. Cable TV, test live.
4. Exam PINs, test live.
5. Report + commit, same as Phases 7–10.

## Still waiting on aver (not part of this phase)

- MZ live purchase test through Zentra: MZ wallet has ₦55, needs a
  top-up of at least ₦195.
- Bilalsada activation: paste `BILALSADA_API_KEY` in Supabase secrets +
  fund the Bilalsada wallet, then sync its cheaper 9mobile/Glo plans.
