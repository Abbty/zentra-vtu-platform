-- Phase 7C: register MZ DATA as a third VTU provider.
--
-- Data only: MZ's verified in-account prices beat ClubKonnect and
-- Bilalsadasub on the weekly plans Zentra sells most (verified live
-- in aver's own account on 2026-12-09 — MTN SME 500MB 7d ₦195 and
-- MTN SME 1GB 7d ₦375 vs ClubKonnect ₦297/₦410; sandbox API test and
-- one real ₦195 live delivery both passed the same day). Airtime
-- stays on ClubKonnect. MZ has NO 9mobile plans, so 9mobile keeps
-- routing to ClubKonnect/Bilalsadasub plans.
--
-- This migration adds ONLY the provider row. Catalogue rows arrive via
-- provider-sync (priced at cost + data_markup_percent, same rule as
-- the other providers), and every API call happens in Edge Functions
-- using the MZ_API_KEY secret. No credentials live in the database —
-- config holds non-secret settings only, same as Phase 4/7/7B.

insert into public.service_providers (name, code, is_active, config)
values (
  'MZ Data',
  'mzdata',
  true,
  '{
    "base_url": "https://api.mzdata.org/api/v1/developer",
    "note": "Data provider (Phase 7C). Auth: X-API-Key header from the MZ_API_KEY secret. No 9mobile plans. Catalogue contains ghost rows, so provider-sync skips plans priced under 50 NGN/GB."
  }'::jsonb
)
on conflict (code) do nothing;
