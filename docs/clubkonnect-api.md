# ClubKonnect API — Zentra integration reference

Source: ClubKonnect's own API documentation pages (clubkonnect.com/APIDocs
and the per-endpoint parameter pages), transcribed 2026-11-28 from the
logged-in docs, plus live responses from the endpoints themselves.
Zentra account: UserID `CK101296709`. The API key lives ONLY in
Supabase Edge Function secrets (`CLUBKONNECT_API_KEY`,
`CLUBKONNECT_USER_ID`) — never in this repo.

## Shape of the API

- Legacy HTTPS **GET** API on `https://www.nellobytesystems.com`.
- Auth: `UserID` + `APIKey` as query parameters on every call.
- Responses are JSON. No webhooks; delivery confirmation comes from
  the per-order **CallBackURL** (a GET with query params) and from
  polling the query endpoint. The callback is never trusted — Zentra
  re-queries server-side before settling money (see
  `supabase/functions/provider-callback/index.ts`).
- The account's **Server IP whitelist must stay EMPTY**: Supabase Edge
  Functions use dynamic egress IPs. Verified empty 2026-11-28 and
  proven working (balance call from a function returned the account).

## Endpoints used by Zentra

| Purpose | Endpoint |
| --- | --- |
| Wallet balance | `APIWalletBalanceV1.asp?UserID&APIKey` → `{balance, id, phoneno}` |
| Buy airtime | `APIAirtimeV1.asp` + `MobileNetwork, Amount, MobileNumber, RequestID, CallBackURL` |
| Buy data | `APIDatabundleV1.asp` + `MobileNetwork, DataPlan, MobileNumber, RequestID, CallBackURL` |
| Query order | `APIQueryV1.asp` + `RequestID` (or `OrderID`) |
| Data plans (sync) | `APIDatabundlePlansV3.asp?UserID` (no key needed) |
| Networks (data) | `APIDatabundleNetworkV1.asp?UserID` |
| Networks (airtime) | `APIAirtimeNetworkV2.asp?UserID` |

## Networks and discounts (live, 2026-11-28)

| Zentra code | ClubKonnect code | Airtime discount | Data discount |
| --- | --- | --- | --- |
| MTN | 01 | 3% (factor 0.970) | 3% |
| GLO | 02 | 8% (factor 0.920) | 4.5% |
| 9MOBILE ("t2mobile") | 03 | 7% (factor 0.930) | 7% |
| AIRTEL | 04 | 3% (factor 0.970) | 3% |

Airtime limits: ₦50 – ₦200,000 per order.

## Data plans

`APIDatabundlePlansV3` returns `{MOBILE_NETWORK: {<network>: [{ID,
PRODUCT: [...]}]}}` with product fields `PRODUCT_CODE` (the `DataPlan`
value to order), `PRODUCT_ID` (size in MB), `PRODUCT_NAME`
(e.g. "1 GB - 3 days (SME Data)"), `PRODUCT_AMOUNT` (Zentra's cost),
`DATA_TYPE` (SME / DIRECT / ...). 138 products on 2026-11-28
(MTN 37, Glo 41, 9mobile 33, Airtel 27). The docs web page shows
different (stale) prices — the API is the source of truth, which is
why `provider-sync` imports from the API, never from the page.

## Status codes that matter

| Code | Meaning | Zentra handling |
| --- | --- | --- |
| 100 | ORDER_RECEIVED | processing — poll |
| 200 | ORDER_COMPLETED | settle success |
| 201 / 202 | ORDER_PROCESSED / ORDER_PENDING | processing — poll |
| 301 / 302 | ORDER_CANCELLED / ORDER_NOT_DELIVERED | settle fail (refund) |
| 401 | INSUFFICIENT_FUNDS (provider wallet) | settle fail (refund) + generic "temporarily unavailable" to the user |
| 402 | INVALID_CREDENTIALS | settle fail; ops problem — check secrets |
| 404 | ORDER_NOT_FOUND | order never landed — settle fail |
| 425 | DUPLICATE_REQUESTID | same order already placed — query it, never re-order |
| 7xx / 8xx | failed / error families | settle fail |

ClubKonnect's own guidance: always send a unique `RequestID` (Zentra
sends its transaction reference); if an order hasn't completed in
3–5 minutes, query before doing anything else; failed orders are
refunded to the ClubKonnect wallet automatically.
