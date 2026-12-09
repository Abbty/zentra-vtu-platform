-- Phase 7B: register Bilalsadasub as a second VTU provider.
--
-- Data only: Bilalsadasub's SMART-tier data prices beat ClubKonnect's
-- cost on the headline plans (verified live in aver's own account on
-- 2026-11-28 — MTN SME 1GB 7d ₦394.90 vs ClubKonnect ₦410). Airtime
-- stays on ClubKonnect, whose airtime discounts are known.
--
-- This migration adds ONLY the provider row. Catalogue rows arrive via
-- provider-sync (priced at cost + data_markup_percent, same rule as
-- ClubKonnect), and every API call happens in Edge Functions using the
-- BILALSADA_API_KEY secret. No credentials live in the database —
-- config holds non-secret settings only, same as Phase 4/7.

insert into public.service_providers (name, code, is_active, config)
values (
  'Bilalsada Sub',
  'bilalsadasub',
  true,
  '{
    "base_url": "https://bilalsadasub.com",
    "network_ids": {"MTN": 1, "AIRTEL": 2, "GLO": 3, "9MOBILE": 4},
    "note": "Data provider (Phase 7B). Auth: Authorization: Token <AccessToken>. Airtime stays on ClubKonnect."
  }'::jsonb
)
on conflict (code) do nothing;
