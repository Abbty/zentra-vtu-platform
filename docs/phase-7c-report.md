# Phase 7C Report — MZ DATA provider integration

Date: 2026-12-09 (WAT)
Status: DEPLOYED + SYNCED + PRICED. One live Zentra-side purchase test still pending (see "Pending").

## Why

Zentra's data prices were set by ClubKonnect's costs (MTN 1GB weekly cost ₦410 → sold ₦450).
MZ DATA's verified in-account prices are far cheaper on weekly plans (MTN 500MB 7d ₦195,
MTN 1GB 7d ₦375). Aver approved the integration on 2026-12-09 with "Make it cheap", and set
the MTN 1GB weekly headline price himself: **₦395**.

## What was deployed (Supabase project `zentra`, ref hkonhnevctashtbhhcos)

1. Migration `20261128000009_phase7c_mzdata.sql` — inserts the `mzdata` row into
   `service_providers`. Verified: providers are now bilalsadasub, clubkonnect, mzdata (all active).
2. `provider-sync` — gained `syncMzData()` (MZ catalogue → `data_plans` at cost + 10% markup,
   rounded to nearest ₦5; ghost guard skips any plan under ₦50/GB). Deployed at exactly
   487 lines, Verify JWT ON.
3. `purchase` — gained `MzDataProvider` (data-only; airtime still always ClubKonnect) and
   provider routing by plan owner, with the pre-debit `PROVIDER_NOT_CONFIGURED` guard intact.
   Deployed, Verify JWT ON. Note: the deployed file is 1090 lines vs the original local 1091 —
   anchor-by-anchor verification proved the only difference is one blank line in the
   pre-existing PIN-lockout block (local file aligned to the deployed copy).
4. `reconcile` — gained MZ status queries and added `mzdata` to the mismatch scan.
   Deployed at exactly 425 lines, Verify JWT ON.
5. Secret `MZ_API_KEY` added by aver himself (Supabase secrets list shows it updated
   2026-12-09 00:55:49 UTC). Value never copied to chat/files.

Also during this phase: the Supabase project had been auto-paused (free tier) and was resumed;
the saved Supabase dashboard login was rejected, so aver reset the account password via email
code and set a new one himself.

## Catalogue sync (live, 2026-12-09 ~02:03 WAT)

`provider-sync {"provider":"mzdata"}` returned:
- configured: true
- plans_synced: 69 (MTN 21, GLO 11, AIRTEL 37)
- skipped_ghosts: 2 (the ₦60 Airtel 3.2GB and ₦22 Glo 500MB error listings)

Headline rows verified in `data_plans`:
- MTN 500MB 7 days — cost ₦195 → price ₦215
- MTN 1GB 7 days — cost ₦375 → price ₦415 by formula, **manually set to ₦395** (aver's price)
- MTN 1GB 30 days (CG) — cost ₦370 → price ₦405

## Duplicate cleanup

33 dearer duplicate plans deactivated so each (network, size, validity) shows one cheapest
offer. Size normalisation accounted for ClubKonnect storing 1GB as 1000MB vs MZ's 1024MB.
Examples: CK MTN 1GB weekly ₦450 off (MZ ₦395 on), CK MTN 1GB monthly ₦620 off (MZ ₦405 on),
CK MTN 2GB monthly ₦1,230 off (MZ ₦825 on), CK Glo 1GB 7d ₦450 off (MZ ₦395 on);
MZ Glo 1GB 30d ₦515 off (CK ₦505 is cheaper — kept). Active plans: 207 → 174.

Deliberately untouched: ClubKonnect "Direct Data" rows — several carry wrong `size_mb`
values from the Phase 7 catalogue parser (e.g. a "1GB Weekly" row stored as 800MB,
"3.5GB" stored as 1500MB). Fixing that parser + those rows is its own job.

Known behaviour: re-running provider-sync upserts plans with `is_active = true`, which
reactivates deactivated duplicates and resets the ₦395 override to the formula price.
Re-apply the cleanup after any future sync until sync is changed to preserve `is_active`
and manual prices.

## Addendum — cost + ₦20 repricing (2026-12-09, later the same night)

At aver's instruction ("Change the remaining plans too"), every active plan was repriced
with `price = LEAST(price, round((cost_price + 20) / 5) * 5)` — i.e. each plan now sells at
supplier cost + ₦20 wherever that beats the old +10% formula, and no price went up.
Verified by REST read-back: 174 active plans, 160 now at exactly cost + ₦20, 14 small
plans kept the formula price because it was already cheaper, none priced below cost.
Examples: MTN 1GB monthly ₦405 → ₦390, MTN 2GB monthly ₦825 → ₦770, Glo 1GB weekly
₦395 → ₦380, Airtel 1GB 3-day → ₦315. The ₦395 headline (MTN 1GB weekly) is itself
cost + ₦20, so it is unchanged.

## Addendum 2 — Three-provider cheapest-wins pass (2026-12-09, ~02:35 WAT)

At aver's instruction ("figure out all plans from MZ, ClubKonnect and Bilalsada —
anyone that is cheaper, even with my ₦20 gain, we will use it"), aver pasted
`BILALSADA_API_KEY` into Supabase secrets and the Bilalsada catalogue synced:
172 plans (MTN 44, Airtel 61, Glo 57, 9mobile 10).

The same normalised comparison was then run across all three providers:
- 86 plans deactivated (84 dearer duplicates + 2 Bilalsada ghost listings —
  Glo 15GB 1-day at ₦294 and 25GB 2-day at ₦490, ~₦20/GB, blocked by the same
  ₦50/GB ghost rule as MZ).
- Cheapest-provider wins across contested groups: Bilalsada 36, MZ 13, ClubKonnect 6.
- 99 plans repriced down to cost + ₦20.
- Verified by REST read-back: 260 active plans (Bilalsada 117, ClubKonnect 115,
  MZ 28), 235 at exactly cost + ₦20, none below cost.

Headline results: MTN stays MZ (1GB weekly ₦395, 500MB weekly ₦215). Bilalsada
now supplies 9mobile 1.1GB monthly at ₦420 (was ₦540), Glo 1GB monthly ₦420
(was ₦505), Glo 1GB weekly ₦375, and most Airtel SME plans. One row to watch:
Bilalsada Airtel 500MB 7-day at cost ₦195 (sells ₦215) is far cheaper than any
other Airtel weekly offer — if it proves to be a ghost listing, purchases fail
safe (auto-refund) and it can be deactivated; the Bilalsada live test will tell.

## Addendum 3 — ClubKonnect "Direct Data" duplicates removed (2026-12-09, ~02:45 WAT)

Aver checked the price list and flagged that some plans were still too costly.
They were the ClubKonnect "Direct Data"/"Awoof" rows left untouched in earlier
passes because their stored `size_mb` values are wrong (Phase 7 parser). This
pass matched them by the size in their plan NAME instead: **55 Direct rows that
have a cheaper equivalent were deactivated** (e.g. MTN 1GB weekly Direct ₦820 →
MZ ₦395; 500MB weekly Direct ₦520 → ₦215; 9mobile 1.1GB Direct ₦1,020 →
Bilalsada ₦420). Active plans: 260 → 205 (Bilalsada 117, ClubKonnect 60, MZ 28),
none priced below cost. 44 Direct rows remain active ONLY because no other
supplier sells an equivalent (giant 90–365-day bundles, weekend plans, odd
9mobile sizes, MTN daily Awoof) — they are the sole source for those sizes.

## Pending

- **Zentra-side live purchase test**: buy the MZ MTN 500MB 7d plan (₦215) through Zentra
  itself and verify debit/settlement/delivery end to end. Blocked only on the MZ live
  wallet: balance is ₦55 after the direct API test (₦250 funded, ₦195 delivered) — a
  top-up of at least ₦195 is needed first.
- MZ limits to remember: no 9mobile plans; plan IDs change between syncs (always sync
  fresh); ghost listings exist (guard is in place); MZ transaction PIN still unset
  (their reset flow is broken; not needed for API use).
