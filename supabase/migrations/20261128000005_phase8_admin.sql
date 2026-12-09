-- =====================================================================
-- Zentra — Phase 8 migration: admin dashboard write policies
-- =====================================================================
-- Phase 4 gave admins READ access to everything (profiles, wallets,
-- ledger, transactions, payments, plans, audit log). The Phase 8 admin
-- dashboard additionally needs two narrow WRITE abilities:
--
--   1. data_plans: activate/deactivate a plan and adjust its selling
--      price from the dashboard (cost_price stays provider-synced).
--   2. system_settings: adjust platform settings (e.g. the data
--      markup percent, minimum funding amount).
--
-- Both are gated by public.is_admin() (active row in admin_users), so
-- ordinary customers still cannot write either table. Wallet money is
-- NOT touched here: manual credits keep going through the wallet-admin
-- Edge Function + engine, with its audit trail.
-- =====================================================================

-- Phase 4 granted authenticated only SELECT on data_plans, so the
-- table-level UPDATE grant is needed too (RLS above still decides
-- WHICH rows: admins only). system_settings already had the grant.
grant update on public.data_plans to authenticated;

drop policy if exists "Admins can update data plans" on public.data_plans;
create policy "Admins can update data plans"
  on public.data_plans for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "Admins can update system settings" on public.system_settings;
create policy "Admins can update system settings"
  on public.system_settings for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());
