# Phase 8 Report — Admin Dashboard

**Status: COMPLETE — built, deployed and live-tested (2026-11-28)**

## What was built

### Admin dashboard app (`apps/admin_dashboard`, Flutter Web)
- **Login + admin gate**: Supabase email/password sign-in; the app then checks for an active `admin_users` row. Non-admins get a clear "not an admin" screen. There is deliberately **no demo mode** — an admin tool must never look real while showing fake data.
- **Overview**: registered-user count, total customer wallet float, successful sales volume, failed-transaction count, live ClubKonnect provider balance (via `ck-check`), and the 10 most recent transactions.
- **Users**: searchable customer list with wallet balances, and a **Credit wallet** action (amount + mandatory reason) that calls the `wallet-admin` Edge Function — engine credit, idempotent reference, audit-log entry. This is the manual bank-transfer funding path.
- **Transactions**: all transactions with status and service filters.
- **Data plans**: full catalogue with cost vs selling price; admins can toggle a plan on/off, edit its selling price, and re-sync from ClubKonnect.
- **Audit log**: read-only view of `admin_activity_logs`.
- **Settings**: view/edit `system_settings` values (e.g. `data_markup_percent`).
- Brand theme reused from the customer app. `flutter analyze` clean, widget test passed, `flutter build web` succeeded.

### Backend changes
- Migration `20261128000005_phase8_admin.sql`: admin UPDATE policies on `data_plans` and `system_settings` (gated by `is_admin()`), plus `grant update on public.data_plans to authenticated` (Phase 4 had granted only SELECT; the policy alone returned 403 until the grant was added — found and fixed during live testing).
- `provider-sync` is now **admin-only**: it checks `admin_users` server-side (service role) and returns 403 NOT_ADMIN for non-admins. Redeployed live, Verify JWT still ON.
- Reads use the Phase 4 admin RLS policies directly from the app — no service-role key in the dashboard, and every privileged action is re-checked on the server.

### First admin
- The **test account** (`zentratest`) was promoted to `super_admin` for testing. Aver's own admin account will be created the same way when he registers his real account (one insert into `admin_users`).

## Live test results (2026-11-28, test admin)
- Admin record read via API: `super_admin`, active. ✅
- Admin reads (profiles, wallets, transactions, plans, audit log) all work under RLS. ✅
- **Manual credit**: ₦100 to the test wallet via `wallet-admin` → credited, balance ₦940 → **₦1,040**, ledger row source `admin_adjustment`, audit-log row written. ✅
- **Duplicate protection**: repeating the same credit reference returned `duplicate`, balance unchanged. ✅
- **Plan price edit**: MTN 110MB plan ₦110 → ₦115 → restored to ₦110 via the new policy + grant. ✅
- **provider-sync as admin**: 200, 138 plans synced. Without auth: 401. ✅

## Notes / follow-ups
- The dashboard is built for web but not yet hosted — hosting is Phase 11 (with the domain). It can be run locally with `flutter run -d web-server --dart-define=...` until then.
- Test wallet now holds ₦1,040 of test money/history (includes the ₦100 admin-credit test).
- Phase 9 next: notifications + referrals go live.
