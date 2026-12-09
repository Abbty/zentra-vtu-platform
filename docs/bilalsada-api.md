# Bilalsadasub API — Zentra integration reference

Source: https://docs.bilalsadasub.com (read 2026-11-28). Base URL for
all calls: `https://bilalsadasub.com`. Provider code in Zentra:
`bilalsadasub`. Phase 7B scope: **data only** — airtime stays on
ClubKonnect.

## Authentication

Two-step, but step 1 is done ONCE:

1. `POST /api/user` with the account username + password as HTTP Basic
   Auth returns an `AccessToken` — that token IS the API key. It is the
   same token shown (masked) on the dashboard's Pricing & API page.
2. Every other call sends `Authorization: Token <AccessToken>`
   (`Bearer` also accepted).

Zentra stores the token as the Supabase Edge Function secret
`BILALSADA_API_KEY` (pasted by the account owner, never via chat or
files). The account password is NOT stored anywhere in Zentra.

A sandbox key (`sk_test_…`) exists: sandbox calls return simulated
results and never touch the wallet; `"sandbox_status": "fail"` in a
request simulates a failure. Sandbox proves plumbing only — launch
decisions still require a real live delivery test.

## Catalogue — List Data Plans

`GET /api/v1/plans/data` (Token auth). Optional filters:
`network` (MTN, AIRTEL, GLO, 9MOBILE), `plan_type` (SME, GIFTING,
COOPERATE GIFTING).

Response: `{ "status": "success", "data": [ ... ] }` where each plan is:

| field      | meaning                                             |
|------------|-----------------------------------------------------|
| `plan_id`  | numeric ID — passed as `data_plan` to Buy Data      |
| `network`  | network name                                        |
| `plan_name`| size label, e.g. `500MB`, `1GB`, `1.1GB`            |
| `plan_type`| SME / GIFTING / COOPERATE GIFTING                   |
| `plan_day` | validity label, e.g. `7 days`, `30 days`            |
| `amount`   | price for OUR account tier — the exact wallet debit |

## Buy Data

`POST /api/data` (Token auth, JSON body):

```json
{
  "network": 1,
  "phone": "2348012345678",
  "data_plan": 2,
  "request-id": "ZTR-..."
}
```

- `network` is a numeric ID: 1 MTN, 2 Airtel, 3 Glo, 4 9mobile (T2).
- `phone` is in international format (`234…`) — Zentra stores `0…`
  and converts inside the provider class.
- `request-id` is the idempotency key: a repeat returns the original
  transaction instead of charging again. Zentra sends its own
  transaction reference, exactly like ClubKonnect's RequestID.
- Response: `{ status, message, amount, newbal, "request-id",
  dataplan }`.

## Statuses (branch on `status`, not the HTTP code)

| `status`  | meaning                                                        |
|-----------|----------------------------------------------------------------|
| `success` | delivered, wallet debited                                      |
| `fail`    | did not go through; no charge or automatic refund on their side|
| `pending` | being processed; final outcome via webhook or requery          |

Zentra mapping (same rule as the Phase 9 ClubKonnect fix): success →
completed, fail → failed, pending → processing, **anything unknown →
processing, never failed**. A wrong "failed" guess would refund a
customer whose data is still being delivered.

## Requery Transaction

`GET /api/requery/{reference}` (Token auth), where reference is the
`request-id` sent at purchase. Read-only, never re-charges.

- 200: `{ status: "success", data: { reference, type, amount,
  transaction_status, message, date } }` with `transaction_status` in
  `success` / `pending` / `failed`.
- 404: `{ status: "fail", message: "Transaction not found." }` →
  Zentra `not_found`.

## Account facts (verified live 2026-11-28)

- Account tier: SMART. No cheaper reseller/API price tier is stated
  anywhere on the site; the API token is already active on the
  account at SMART prices. KYC "Tier 1/2/3" is about transaction
  limits, not prices.
- Real tier prices (sample): MTN SME 1GB 7d ₦394.90, 1GB 30d ₦530/₦550,
  500MB 7d ₦270, 3GB ₦1,110, 5GB ₦1,660; Glo SME 1GB ₦340–360;
  Airtel Gifting 1GB 3d ₦290 (Airtel SME 1GB is ₦784 — avoid);
  9mobile SME 1.1GB ₦400.
- Webhooks exist (docs guide) but Phase 7B does not wire them;
  settlement of slow orders relies on the purchase-time poll plus the
  admin reconcile sweep via requery, same as ClubKonnect.
