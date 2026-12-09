// paystack-init/index.ts — Zentra Edge Function: start a wallet funding.
//
// POST /functions/v1/paystack-init
//   Header: Authorization: Bearer <user JWT>
//   Body: { amount: number }   // NGN, e.g. 500
//
// What it does:
//   1. Verifies the caller's JWT (identity comes only from the token).
//   2. Validates the amount against system_settings.min_funding_amount
//      (default ₦100) and a ₦1,000,000 sanity ceiling.
//   3. Creates a payment_records row (status 'pending') with a unique
//      reference: ZTR-FUND-<YYYYMMDD>-<10 random chars>.
//   4. Asks Paystack to initialise a transaction for that reference
//      and returns Paystack's authorization_url for the app to open.
//
// The wallet is NOT credited here. Crediting happens ONLY in
// paystack-webhook after Paystack's signed charge.success event is
// verified server-side. A customer who abandons the Paystack page
// simply leaves a 'pending' record behind — no money moves.
//
// If Paystack refuses the initialisation, the record is marked
// 'failed' and the caller gets 502 — this function never invents a
// checkout URL of its own.
//
// Schema note (Phase 4): payment_records stores the gateway in the
// `gateway` column ('paystack' | 'flutterwave'), the settled status
// spelling is 'successful', and the only jsonb column is
// `gateway_response` — the Paystack access_code is kept there.
//
// Deploy: paste into the Supabase dashboard (Edge Functions) or use
// the Supabase CLI. Verify JWT stays ON for this function.
// Required secrets:
//   PAYSTACK_SECRET_KEY        (test mode: sk_test_...)
//   ZENTRA_PAYMENT_CALLBACK_URL (optional; where Paystack returns the
//                                customer after checkout)
// Auto-provided by Supabase: SUPABASE_URL, SUPABASE_ANON_KEY,
// SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from "jsr:@supabase/supabase-js@2";

// --- Shared helpers (inlined so this file is self-contained) --------
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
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

/** Verify the caller's JWT; returns the user or null. */
async function getCallerUser(req: Request) {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return null;
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );
  const { data, error } = await userClient.auth.getUser();
  if (error || !data.user) return null;
  return data.user;
}

/** Service-role client: trusted server code only. Bypasses RLS, so
 *  every query made with it MUST be scoped to verified ids. */
function serviceClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
}

// --- Funding helpers --------------------------------------------------

const MAX_FUNDING_AMOUNT = 1_000_000; // NGN sanity ceiling per funding
const DEFAULT_MIN_FUNDING_AMOUNT = 100; // NGN, when no setting exists
const REFERENCE_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";

/** Our unique funding reference: ZTR-FUND-20261128-X7K2P9QW4Z. */
function makeFundingReference(): string {
  const now = new Date();
  const date = [
    now.getUTCFullYear(),
    String(now.getUTCMonth() + 1).padStart(2, "0"),
    String(now.getUTCDate()).padStart(2, "0"),
  ].join("");
  const bytes = new Uint8Array(10);
  crypto.getRandomValues(bytes);
  const suffix = [...bytes]
    .map((b) => REFERENCE_ALPHABET[b % REFERENCE_ALPHABET.length])
    .join("");
  return `ZTR-FUND-${date}-${suffix}`;
}

/** Minimum funding amount from system_settings (jsonb value), with a
 *  safe default when the row is missing or malformed. */
async function readMinFundingAmount(
  db: ReturnType<typeof serviceClient>,
): Promise<number> {
  const res = await db
    .from("system_settings")
    .select("value")
    .eq("key", "min_funding_amount")
    .maybeSingle();
  const value: unknown = res.data?.value;
  const parsed = typeof value === "number"
    ? value
    : typeof value === "string"
    ? Number(value)
    : NaN;
  return Number.isFinite(parsed) && parsed > 0
    ? parsed
    : DEFAULT_MIN_FUNDING_AMOUNT;
}

// --- Handler ---------------------------------------------------------
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("METHOD_NOT_ALLOWED", "Use POST.", 405);
  }

  // Fail closed when the gateway is not configured: better a clear
  // 500 than a half-created payment record nobody can settle.
  const paystackSecret = Deno.env.get("PAYSTACK_SECRET_KEY");
  if (!paystackSecret) {
    console.error("PAYSTACK_SECRET_KEY is not set");
    return errorResponse(
      "SERVER_NOT_CONFIGURED",
      "Payments are not configured on the server yet.",
      500,
    );
  }

  const user = await getCallerUser(req);
  if (!user) {
    return errorResponse("UNAUTHORIZED", "Missing or invalid session.", 401);
  }
  if (!user.email) {
    return errorResponse(
      "EMAIL_REQUIRED",
      "Your account has no email address for payment receipts.",
      400,
    );
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return errorResponse("INVALID_JSON", "Request body must be JSON.", 400);
  }

  const amount = body.amount;
  if (typeof amount !== "number" || !Number.isFinite(amount)) {
    return errorResponse("INVALID_AMOUNT", "Amount must be a number.", 400);
  }

  const db = serviceClient();
  const minAmount = await readMinFundingAmount(db);
  if (amount < minAmount) {
    return errorResponse(
      "AMOUNT_TOO_SMALL",
      `Minimum funding amount is ₦${minAmount}.`,
      400,
    );
  }
  if (amount > MAX_FUNDING_AMOUNT) {
    return errorResponse(
      "AMOUNT_TOO_LARGE",
      `You can fund at most ₦${MAX_FUNDING_AMOUNT} at a time.`,
      400,
    );
  }

  // 1) Record the intent BEFORE talking to Paystack, so every gateway
  //    transaction has a matching row the webhook can reconcile.
  const reference = makeFundingReference();
  const insertRes = await db.from("payment_records").insert({
    user_id: user.id,
    reference,
    gateway: "paystack",
    amount,
    status: "pending",
  });
  if (insertRes.error) {
    console.error("payment_records insert failed", insertRes.error);
    return errorResponse(
      "INTERNAL",
      "Could not start the payment. Please try again.",
      500,
    );
  }

  // 2) Initialise the transaction at Paystack. Amount goes in kobo.
  const callbackUrl = Deno.env.get("ZENTRA_PAYMENT_CALLBACK_URL") ??
    "https://zentra.app/payment/callback";
  let paystackData: {
    status?: boolean;
    message?: string;
    data?: { authorization_url?: string; access_code?: string };
  } | null = null;
  let paystackHttpOk = false;
  try {
    const res = await fetch("https://api.paystack.co/transaction/initialize", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${paystackSecret}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        email: user.email,
        amount: Math.round(amount * 100), // naira -> kobo
        reference,
        callback_url: callbackUrl,
        metadata: { user_id: user.id, purpose: "wallet_funding" },
      }),
    });
    paystackHttpOk = res.ok;
    paystackData = await res.json().catch(() => null);
  } catch (err) {
    console.error("Paystack initialize request failed", err);
  }

  // 3) Any failure at the gateway: mark the record failed, keep the
  //    gateway's answer for audit, and tell the caller honestly.
  if (!paystackHttpOk || paystackData?.status !== true ||
    !paystackData?.data?.authorization_url ||
    !paystackData?.data?.access_code) {
    await db.from("payment_records").update({
      status: "failed",
      gateway_response: {
        stage: "initialize",
        http_ok: paystackHttpOk,
        paystack: paystackData,
      },
    }).eq("reference", reference);
    return errorResponse(
      "PAYSTACK_INIT_FAILED",
      "Paystack could not start this payment. No charge was made.",
      502,
    );
  }

  // 4) Success: stash the access_code on the record (audit + support)
  //    and hand the app the real Paystack checkout URL.
  const accessCode = paystackData.data.access_code;
  const updateRes = await db.from("payment_records").update({
    gateway_response: { access_code: accessCode },
  }).eq("reference", reference);
  if (updateRes.error) {
    // The checkout URL is real and usable; only our audit note failed.
    // Log it, but do not fail the customer's funding over bookkeeping.
    console.error("access_code store failed", updateRes.error);
  }

  return jsonResponse({
    authorization_url: paystackData.data.authorization_url,
    access_code: accessCode,
    reference,
  });
});
