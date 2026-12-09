# Phase 9 Report — Notifications + Referrals

**Status: COMPLETE — live-tested end-to-end (2026-11-28)**
**Also: a real money bug was found by this phase's test and fixed (see below).**

## What was built

### Backend — migration `20261128000006_phase9_notifications_referrals.sql` (applied live)
Everything is driven by database triggers, so no event can be missed by a caller:
- **`notify_user()`** helper (security definer, service-role execute only).
- **Ledger trigger** → notification on wallet credits: `funding` → "Wallet funded", `admin_adjustment` → "Wallet credited", `referral_reward` → "Referral reward". Refund credits deliberately skip (the failed-purchase notification covers them).
- **Transaction trigger** → "Purchase successful" / "Purchase failed … Your wallet was refunded" on status change.
- **Welcome trigger** → "Welcome to Zentra" on profile creation.
- **Referral reward trigger** → on a referred user's **first successful purchase**: inserts a `referral_rewards` row (status `paid`) and credits the referrer through `engine_credit_wallet` with the idempotent reference `REFREWARD-<referred user id>`. Amount comes from `system_settings.referral_reward_amount` (₦100). Paying on first *purchase* rather than signup makes fake-signup farming worthless.

### Customer app
- `NotificationService`: fetch own notifications, unread count, mark read / mark all read (RLS-scoped).
- Notifications screen wired to live data when signed in (demo list retained when unconfigured); tap marks read.
- Home bell now shows an **unread-count badge** in live mode and refreshes after visiting the notifications screen.
- Profile gains an **"Invite & earn"** card: own referral code with a copy-invite button, friends joined, total earned (`ReferralService`).
- `flutter analyze` clean, widget test passed, `flutter build web` succeeded.

## Live test (2026-11-28)
New referred test account (`+zentraref`, own code ZTR9A6426) signed up with the first test account's code **ZTR25B4FC**; aver confirmed the email.
- Referral row + `referred_by` recorded at signup ✅; **Welcome** notification created ✅
- Admin credit ₦200 → **Wallet credited** notification, balance ₦200 ✅
- First purchase attempt exposed the bug below; after the fix, the retry succeeded (₦50 MTN airtime → 08140706826, order 6722507217) → **Purchase successful** notification ✅
- **Referral reward fired exactly once**: referrer ₦1,040 → **₦1,140**, ledger source `referral_reward`, `referral_rewards` row ₦100 `paid`, referrer got the **Referral reward** notification ✅
- Buyer's **second** purchase (₦50, order 6722507340, successful) → referrer unchanged, still exactly 1 reward row ✅

## BUG FOUND & FIXED — unknown provider status was treated as failure
The referred user's first purchase (ref ZTR-4CE31582EC8C3CC80B6C, provider order 6722506521) returned ClubKonnect status **`ORDER_PROCESSING`**. `classifyCkStatus` in the `purchase` function did not map that text, and its catch-all returned `"failed"` — so Zentra settled the transaction as failed and refunded the buyer **while the provider had accepted and charged the order** (₦50 left the ClubKonnect wallet: ₦347.31 → ₦297.31).

Fix (deployed live 2026-11-28, verified by the successful retry):
- `ORDER_PROCESSING` / `ORDER_IN_PROGRESS` now map to `processing`.
- Terminal failures are an explicit list (codes 301/302/401/402; ORDER_CANCELLED, ORDER_NOT_DELIVERED, INSUFFICIENT_*).
- **Any unknown status now defaults to `processing`, never `failed`** — the callback/reconciliation settles it later instead of refunding on a guess.

Open item: order **6722506521** was still `ORDER_PROCESSING` at ClubKonnect at the end of testing, with ₦50 held from the float. If it completes, 08140706826 receives ₦50 airtime the (test) buyer was refunded for; if it fails provider-side, ClubKonnect should return the ₦50. Either way it is a ₦50 test-account matter, and it proves the Phase 10 reconciliation job is a necessity, not a nicety: Zentra-side, that transaction is settled `failed` and the engine's double-settle protection means a late callback cannot rewrite it.

## Balances after Phase 9 testing
- First test account (referrer): ₦1,140 test money.
- Referred test account: ₦100 test money.
- ClubKonnect float: ₦197.31 (plus the ₦50 held in the stuck order above).

## Notes / follow-ups for Phase 10
- Reconciliation job for `processing` transactions (and for provider orders settled differently on each side, like 6722506521).
- Notifications have no admin read policy (private per user) — intentional.
- Push notifications (FCM) remain out of scope until the Firebase account exists; in-app notifications are fully live.
