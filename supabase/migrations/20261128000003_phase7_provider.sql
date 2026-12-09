-- ============================================================================
-- Zentra — Phase 7 migration: VTU provider (ClubKonnect) integration
-- ============================================================================
-- What this does:
--   1. data_plans gains the provider's own plan code + plan type, so a
--      sellable plan maps 1:1 to a ClubKonnect product. A unique index
--      on (provider_id, network, provider_plan_code) makes catalogue
--      syncs idempotent (re-running a sync updates, never duplicates).
--   2. airtime_transactions / data_transactions gain provider order
--      tracking columns (the provider's OrderID + last known status),
--      used by the callback and by reconciliation.
--   3. Seeds the ClubKonnect provider row. config holds NON-SECRET
--      settings only (base URL, network codes, discount factors taken
--      from ClubKonnect's own live network endpoints on 2026-11-28).
--      The API key lives in Edge Function secrets, never here.
--   4. Adds the data_markup_percent setting: the selling price of a
--      data plan = provider cost + this % (rounded to the nearest ₦5
--      by the sync). Airtime sells at face value; profit there is the
--      provider discount. Change the setting and re-run provider-sync
--      to reprice the whole catalogue.
-- ============================================================================

begin;

-- 1. Provider mapping columns on the catalogue ------------------------------
alter table public.data_plans
  add column if not exists provider_plan_code text,
  add column if not exists plan_type text; -- SME | DIRECT | CG | AWOOF ...

-- (Plain unique index, not partial: NULL codes never collide in a
-- unique index, and PostgREST upserts need a plain arbiter index.)
create unique index if not exists uq_data_plans_provider_code
  on public.data_plans (provider_id, network, provider_plan_code);

-- 2. Provider order tracking on purchase detail rows ------------------------
alter table public.airtime_transactions
  add column if not exists provider_order_id text,
  add column if not exists provider_status text;

alter table public.data_transactions
  add column if not exists provider_order_id text,
  add column if not exists provider_status text;

-- 3. ClubKonnect provider row (non-secret config only) ----------------------
insert into public.service_providers (name, code, is_active, config)
values (
  'ClubKonnect',
  'clubkonnect',
  true,
  '{
    "base_url": "https://www.nellobytesystems.com",
    "network_codes": {"MTN": "01", "GLO": "02", "9MOBILE": "03", "AIRTEL": "04"},
    "airtime_discount_factor": {"MTN": 0.970, "GLO": 0.920, "9MOBILE": 0.930, "AIRTEL": 0.970},
    "data_discount_note": "Data cost is the per-plan PRODUCT_AMOUNT from APIDatabundlePlansV3; per-network data discounts (MTN 3%, Glo 4.5%, 9mobile 7%, Airtel 3%) are already reflected in plan pricing."
  }'::jsonb
)
on conflict (code) do update
  set name = excluded.name,
      is_active = excluded.is_active,
      config = excluded.config,
      updated_at = now();

-- 4. Pricing setting ----------------------------------------------------------
insert into public.system_settings (key, value)
values ('data_markup_percent', '10'::jsonb)
on conflict (key) do nothing;

commit;
