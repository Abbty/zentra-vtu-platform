# MZ DATA API — Zentra integration reference

Source: https://www.mzdata.org/api-docs plus live testing in aver's
own account on 2026-12-09. Base URL for all calls:
`https://api.mzdata.org/api/v1/developer`. Provider code in Zentra:
`mzdata`. Phase 7C scope: **data only** — airtime stays on
ClubKonnect. MZ has **no 9mobile plans**.

## Authentication

- One secret key per environment, sent as the `X-API-Key` header
  (`Authorization: Token <key>` and `Bearer` are also accepted).
- The **Test (Sandbox) Secret Key** selects sandbox mode: virtual
  ₦1,000,000 wallet, responses carry `"livemode": false`,
  `"mode": "test"`, and any standard phone number "delivers" (a
  number ending in `0000` simulates failure).
- The **Live Secret Key** selects production and debits the real
  wallet.
- Zentra stores the LIVE key as the Supabase Edge Function secret
  `MZ_API_KEY` (pasted by the account owner, never via chat or
  files). Sandbox was tested through the `custom.mzdata` connector,
  which held the test key first and the live key after.

## Catalogue — List Data Plans

`GET /data/plans` (key auth). Response:
`{ "status": true, "data": { "plans": [ ... ] } }` — 72 plans when
verified 2026-12-09. Each plan:

| field       | meaning                                            |
|-------------|----------------------------------------------------|
| `plan_id`   | numeric ID — passed as `plan` to Buy Data          |
| `plan_code` | upstream code (MZ resells SMEPlug), not needed     |
| `network`   | `MTN` / `GLO` / `AIRTEL` (no 9mobile)              |
| `plan_name` | size label, e.g. `500MB`, `1GB`                    |
| `data_size` | size label, sometimes with extras (`500MB Share`)  |
| `validity`  | `7 Days`, `30Days`, `Daily`, `365Days`, …          |
| `price`     | reseller price for OUR account — the wallet debit  |

**Plan IDs are unstable**: MZ re-syncs its catalogue and IDs changed
between checks on 2026-12-09 while prices stayed the same. Always
sync fresh; never hardcode an ID.

**Ghost plans exist**: some listed plans cannot be bought. Verified
live 2026-12-09: Airtel 3.2GB at ₦60 failed with "Invalid data plan
selected" (no debit). Zentra's sync skips any plan priced under
₦50/GB as a data error (cheapest legitimate plan seen: ~₦167/GB).

**The ₦259 teaser explained**: the public docs page first renders a
static placeholder catalog (plan IDs 401–444, MTN 1GB ₦259) before
the live catalog loads. That placeholder is what other sites quote.

## Buy Data

`POST /data` (key auth, JSON body):

```json
{
  "phone": "08140706826",
  "plan": 1096,
  "network": "MTN",
  "request-id": "ZTR-..."
}
```

- `phone` is the 11-digit `0…` format (unlike Bilalsada's `234…`).
- `network` accepts `MTN` / `GLO` / `9MOBILE` / `AIRTEL` or 1–4.
- `request-id` is the idempotency key.
- Success: `{ "status": true, "data": { "status": "success", ... } }`
  (₦195 MTN 500MB 7-day purchase verified live 2026-12-09).
- Failure can arrive as HTTP 200 with `"status": false` and
  `data.status: "failed"` — always read `data.status`.

## Transaction status

`GET /data/status?ref=<reference>` → `data.status` is `delivered`
after a successful purchase, `failed` for a failed one. Aliases:
`/airtime/status`, `/transaction/status`.

## Errors (from the docs' table)

- 400 insufficient balance or invalid phone
- 401 invalid or missing API key
- 404 plan ID not found
- 429 rate limited — max 30 requests/minute per IP/account

## Webhooks (not wired in Zentra)

`POST /developer/webhook/config` sets a callback URL and returns a
`webhook_secret`; callbacks arrive as event `transaction.updated`
with an `X-Mele-Signature` HMAC-SHA512 header. Zentra settles MZ
orders by purchase-time polling + admin reconcile instead, same as
Bilalsadasub.
