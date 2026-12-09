// paystack-webhook/index.ts — Zentra Edge Function: Paystack webhook.
//
// POST /functions/v1/paystack-webhook
//   Called by Paystack's servers. NO user JWT is involved.
//
// *** DEPLOY WITH "VERIFY JWT" TURNED OFF ***
// Paystack cannot present a Supabase JWT, so this function must be
// deployed with JWT verification disabled (Supabase dashboard:
// Edge Functions -> paystack-webhook -> Function details -> uncheck
// "Verify JWT"; CLI: supabase functions deploy paystack-webhook
// --no-verify-jwt). Security does NOT come from a token here — it
// comes from the Paystack signature: every request must carry an
// 'x-paystack-signature' header equal to the hex HMAC-SHA512 of the
// RAW request body, keyed with PAYSTACK_SECRET_KEY. Anything else is
// rejected with 401 before any processing.
//
// This is the ONLY place a funding credit is triggered:
//   charge.success (signature valid, amount + currency match our
//   payment_records row) -> engine_credit_wallet(...) -> the wallet
//   engine writes the ledger entry and moves the balance.
//
// CREDIT ORDERING (deliberate):
//   1. Credit the wallet FIRST, via the engine.
//   2. Only then mark the payment record 'successful'.
// If the credit call fails we return 500 and Paystack retries the
// webhook; the record is still 'pending', so the retry re-runs the
// whole step. If the credit succeeded but marking the record failed,
// we also return 500 — the retry calls the engine again with the same
// reference and the engine answers 'duplicate' WITHOUT crediting
// twice, then the record update is retried. Either way the customer
// is credited exactly once. (The reverse order — mark first, credit
// second — could strand a 'successful' record whose credit never
// happened if the function died between the two steps.)
//
// Amount safety: the credited amount is OUR recorded amount from
// payment_records, never the amount in the webhook body. The body's
// amount/currency are only CHECKED against the record; a mismatch
// marks the record 'failed' and credits nothing.
//
// Schema note (Phase 4): the settled status spelling in
// payment_records is 'successful' (not 'success'), the gateway column
// is `gateway`, and audit payloads live in `gateway_response`.
//
// Required secrets: PAYSTACK_SECRET_KEY. Auto-provided by Supabase:
// SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from "jsr:@supabase/supabase-js@2";

// --- Shared helpers (inlined so this file is self-contained) --------
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-paystack-signature",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function errorResponse(code: string, message: string, status: number) {
  return jsonResponse({ error: code, message }, status);
}

/** Service-role client: trusted server code only. Bypasses RLS, so
 *  every query made with it MUST be scoped to verified ids. */
function serviceClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
}

/** Hex HMAC-SHA512 of the raw body, keyed with the Paystack secret. */
async function paystackSignature(
  rawBody: string,
  secret: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-512" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody),
  );
  return [...new Uint8Array(mac)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Constant-time string comparison (no early exit on mismatch). */
function signaturesMatch(a: string, b: string): boolean {
  const len = Math.max(a.length, b.length);
  let diff = a.length ^ b.length;
  for (let i = 0; i < len; i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  }
  return diff === 0;
}

// --- Event handlers ---------------------------------------------------

type PaymentRecord = {
  id: string;
  user_id: string;
  reference: string;
  amount: number | string; // numeric column; tolerate string form
  status: string;
  gateway_response: Record<string, unknown> | null;
};

async function loadRecord(
  db: ReturnType<typeof serviceClient>,
  reference: string,
): Promise<PaymentRecord | null> {
  const res = await db
    .from("payment_records")
    .select("id, user_id, reference, amount, status, gateway_response")
    .eq("reference", reference)
    .maybeSingle();
  if (res.error) {
    console.error("payment_records load failed", res.error);
    return null;
  }
  return res.data as PaymentRecord | null;
}

/** charge.success: verify amount/currency, credit, then mark. */
async function handleChargeSuccess(
  db: ReturnType<typeof serviceClient>,
  data: Record<string, unknown>,
): Promise<Response> {
  const reference = data.reference;
  if (typeof reference !== "string" || reference === "") {
    return jsonResponse({ received: true, note: "no reference" });
  }

  const record = await loadRecord(db, reference);
  if (!record) {
    // Validly signed, but not one of ours (e.g. a transaction created
    // directly in the Paystack dashboard). Acknowledge and move on.
    return jsonResponse({ received: true, note: "unknown reference" });
  }

  if (record.status === "successful") {
    // Paystack retries webhooks; the credit already happened.
    return jsonResponse({ received: true, duplicate: true });
  }
  if (record.status !== "pending") {
    // e.g. a record we already marked 'failed' (init failure or an
    // earlier mismatch). Never resurrect it into a credit.
    return jsonResponse({
      received: true,
      note: `record status is ${record.status}`,
    });
  }

  // Check the gateway's numbers against OUR record before crediting.
  const expectedKobo = Math.round(Number(record.amount) * 100);
  const paidKobo = typeof data.amount === "number" ? data.amount : NaN;
  const currency = typeof data.currency === "string" ? data.currency : "";
  if (paidKobo !== expectedKobo || currency !== "NGN") {
    await db.from("payment_records").update({
      status: "failed",
      gateway_response: {
        ...(record.gateway_response ?? {}),
        mismatch: {
          event: "charge.success",
          expected_kobo: expectedKobo,
          received_kobo: Number.isNaN(paidKobo) ? null : paidKobo,
          expected_currency: "NGN",
          received_currency: currency || null,
        },
      },
    }).eq("id", record.id);
    console.error("charge.success amount/currency mismatch", {
      reference,
      expectedKobo,
      paidKobo,
      currency,
    });
    // 200, not an error: the signature was valid and we have recorded
    // the outcome. Retrying this event would never change the numbers.
    return jsonResponse({ received: true, note: "amount_mismatch" });
  }

  // Step 1: credit the wallet through the engine (idempotent on the
  // payment reference — a replayed webhook can never credit twice).
  const creditRes = await db.rpc("engine_credit_wallet", {
    p_user_id: record.user_id,
    p_amount: Number(record.amount),
    p_reference: record.reference,
    p_source: "funding",
    p_description: "Wallet funding via Paystack",
  });
  if (creditRes.error) {
    console.error("engine_credit_wallet failed", creditRes.error);
    // 500 -> Paystack retries. Record stays 'pending' (see header).
    return errorResponse(
      "CREDIT_FAILED",
      "Wallet credit failed; awaiting webhook retry.",
      500,
    );
  }

  // Step 2: mark the record settled, with the gateway's proof stored.
  const paidAt = typeof data.paid_at === "string"
    ? data.paid_at
    : new Date().toISOString();
  const markRes = await db.from("payment_records").update({
    status: "successful",
    paid_at: paidAt,
    gateway_response: {
      ...(record.gateway_response ?? {}),
      webhook_event: "charge.success",
      paystack_id: typeof data.id === "number" ? data.id : null,
      channel: typeof data.channel === "string" ? data.channel : null,
      paid_at: paidAt,
    },
  }).eq("id", record.id);
  if (markRes.error) {
    console.error("payment_records settle update failed", markRes.error);
    // 500 -> retry is safe: engine answers 'duplicate' for the credit.
    return errorResponse(
      "SETTLE_FAILED",
      "Record update failed; awaiting webhook retry.",
      500,
    );
  }

  return jsonResponse({ received: true, credited: true });
}

/** *.failed events: close out a still-pending record as failed. */
async function handleFailed(
  db: ReturnType<typeof serviceClient>,
  event: string,
  data: Record<string, unknown>,
): Promise<Response> {
  const reference = data.reference;
  if (typeof reference !== "string" || reference === "") {
    return jsonResponse({ received: true, note: "no reference" });
  }
  const record = await loadRecord(db, reference);
  if (!record || record.status !== "pending") {
    return jsonResponse({ received: true });
  }
  await db.from("payment_records").update({
    status: "failed",
    gateway_response: {
      ...(record.gateway_response ?? {}),
      webhook_event: event,
    },
  }).eq("id", record.id);
  return jsonResponse({ received: true, marked_failed: true });
}

// --- Handler ---------------------------------------------------------
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("METHOD_NOT_ALLOWED", "Use POST.", 405);
  }

  const paystackSecret = Deno.env.get("PAYSTACK_SECRET_KEY");
  if (!paystackSecret) {
    console.error("PAYSTACK_SECRET_KEY is not set");
    return errorResponse(
      "SERVER_NOT_CONFIGURED",
      "Payments are not configured on the server yet.",
      500,
    );
  }

  // Read the RAW body first: the signature covers the exact bytes
  // Paystack sent, so nothing may parse/re-serialise it beforehand.
  const rawBody = await req.text();
  const signature = req.headers.get("x-paystack-signature") ?? "";
  const expected = await paystackSignature(rawBody, paystackSecret);
  if (!signaturesMatch(signature, expected)) {
    return errorResponse(
      "INVALID_SIGNATURE",
      "Webhook signature verification failed.",
      401,
    );
  }

  // Signature is valid from here on: this request really is Paystack.
  let payload: { event?: unknown; data?: unknown };
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return jsonResponse({ received: true, note: "unparseable body" });
  }
  const event = typeof payload.event === "string" ? payload.event : "";
  const data = (payload.data ?? {}) as Record<string, unknown>;

  const db = serviceClient();
  try {
    if (event === "charge.success") {
      return await handleChargeSuccess(db, data);
    }
    if (event === "charge.failed" || event.endsWith(".failed")) {
      return await handleFailed(db, event, data);
    }
    // Any other validly-signed event (charge.dispute, refunds, ...)
    // is acknowledged so Paystack stops retrying it; Phase 10 can add
    // handlers if they ever become relevant to funding.
    return jsonResponse({ received: true, ignored: event || null });
  } catch (err) {
    console.error("webhook processing failed", { event, err });
    return errorResponse("INTERNAL", "Webhook processing failed.", 500);
  }
});
