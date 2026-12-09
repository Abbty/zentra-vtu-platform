# Phase 13 Report — ₦30 First-Purchase Bonus

**Status: COMPLETED LIVE — 2026-12-09**

## What was decided

Aver asked about cashback on every purchase (2026-12-09). The numbers
said no to a perpetual percentage: Zentra's gain is a flat ₦20 per
plan — about 5% on the popular plans (₦395 MTN 1GB weekly), ~3%
average across the 205-plan catalogue, ~0% on the giant bundles.
1% cashback would have returned just ₦4 on the headline plan (too
small to attract anyone) while eating ~20% of profit on every sale
forever, and would have needed a cap anyway (1% of a ₦150,020 bundle
= ₦1,500 against a ₦20 gain).

**Chosen instead: a one-time ₦30 bonus on a customer's first data
purchase.** A real headline ("buy your first data, get ₦30 back"),
paid once per customer, lands in the wallet so it must be spent on
Zentra, and stacks with the ₦100 referral reward.

## What was built

Migration `20261128000010_phase13_first_purchase_bonus.sql`, applied
live via the SQL editor:

- Setting `first_purchase_bonus_amount = 30` in `system_settings`
  (set to 0 to switch the bonus off; editable later).
- Trigger `trg_first_purchase_bonus` on `transactions` — same pattern
  as the Phase 9 referral reward, so it pays on every settlement path
  (purchase, reconcile, provider-callback):
  - fires when a transaction becomes `successful`,
  - **data purchases only** (airtime sells at face value — zero
    margin — so a bonus there would be a straight loss),
  - only when the buyer has no other successful data transaction,
  - pays through `engine_credit_wallet` with the idempotent
    reference `FIRSTBONUS-<user id>` and ledger source
    `first_purchase_bonus` — it can never pay twice.
- `trg_fn_notify_on_ledger` gained a `first_purchase_bonus` case:
  the buyer gets a "First purchase bonus" promo notification.

No Edge Function or app changes were needed.

## Live test (2026-12-09, ~02:00 UTC)

Fresh throwaway test user created in the dashboard (auto-confirmed):
`abdullahiabduljalal90+zentrabonus@gmail.com`
(id `fb485b33-b07e-42e6-8cdc-ef0de6b6cecd`). A fresh user was required
because both older test accounts already had successful data
purchases and so no longer count as "first purchase".

1. Admin-credited ₦200 (ref `ADM-PHASE13-TEST-001`) → balance ₦200.
2. Bought ClubKonnect MTN 110MB Daily (₦110) to 08140706826 via the
   `purchase` function → **successful**, provider order `6722729147`,
   reference `ZTR-7393CDDA6B15A0DA21D6`.
3. Bonus fired automatically: ledger credit **+₦30**, source
   `first_purchase_bonus`, reference `FIRSTBONUS-<user id>`.
4. Final wallet balance **₦120** = 200 − 110 + 30. Exact.
5. Notifications present: Welcome, Wallet credited,
   **First purchase bonus**, Purchase successful.
6. ClubKonnect float ₦197.31 → **₦97.31** (exactly the ₦100 plan
   cost, once).

Exactly-once protection is structural (first-purchase check + unique
ledger reference), the same mechanism Phase 9 proved for referrals
(second purchase paid nothing).

## Notes

- The bonus is a marketing cost: a customer whose first purchase is
  the ₦215 MTN 500MB plan nets Zentra ₦20 gain − ₦30 bonus = −₦10 on
  that first sale, recovered from their later purchases (the ₦30
  sits in their Zentra wallet, spendable only on Zentra).
- Test artefacts left in place: the zentrabonus test account (₦120
  test balance) and its delivered 110MB to 08140706826.
