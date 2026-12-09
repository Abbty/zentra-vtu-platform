// wallet-admin/index.ts — Zentra Edge Function: admin wallet credit.
//
// POST /functions/v1/wallet-admin
//   Header: Authorization: Bearer <admin user JWT>
//   Body: {
//     user_id: string,     // whose wallet to credit
//     amount: number,      // NGN, > 0
//     reference: string,   // unique per credit (idempotency)
//     reason: string,      // why — stored in the ledger + audit log
//   }
//
// Who can call this: ONLY users with an ACTIVE row in admin_users.
// The caller's identity comes from their JWT; the admin check itself
// is done with the service-role client against admin_users.
//
// What it does:
//   1. engine_credit_wallet(source 'admin_adjustment') — idempotent
//      on `reference`, so re-sending the same credit never pays twice.
//   2. Writes an admin_activity_logs row (action 'wallet.credit')
//      recording who credited whom, how much, and why.
//
// This is also the MANUAL FUNDING path until Phase 6: when a customer
// pays by bank transfer outside the app, an admin verifies the payment
// and credits the wallet here — with a full audit trail.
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
 *  every call made with it MUST be scoped to verified ids. */
function serviceClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
}

// --- Handler ---------------------------------------------------------
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("METHOD_NOT_ALLOWED", "Use POST.", 405);
  }

  const caller = await getCallerUser(req);
  if (!caller) {
    return errorResponse("UNAUTHORIZED", "Missing or invalid session.", 401);
  }

  const db = serviceClient();

  // Admin gate: caller must be an ACTIVE admin.
  const adminRes = await db
    .from("admin_users")
    .select("user_id, role, is_active")
    .eq("user_id", caller.id)
    .eq("is_active", true)
    .maybeSingle();
  if (adminRes.error) {
    console.error("admin check failed", adminRes.error);
    return errorResponse("INTERNAL", "Could not verify admin status.", 500);
  }
  if (!adminRes.data) {
    return errorResponse("NOT_ADMIN", "This action requires an admin account.", 403);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return errorResponse("INVALID_JSON", "Request body must be JSON.", 400);
  }

  const targetUserId = body.user_id;
  const amount = body.amount;
  const reference = body.reference;
  const reason = body.reason;

  if (typeof targetUserId !== "string" || targetUserId.trim() === "") {
    return errorResponse("INVALID_USER_ID", "user_id is required.", 400);
  }
  if (typeof amount !== "number" || !Number.isFinite(amount) || amount <= 0) {
    return errorResponse("INVALID_AMOUNT", "Amount must be greater than 0.", 400);
  }
  if (typeof reference !== "string" || reference.trim() === "") {
    return errorResponse(
      "REFERENCE_REQUIRED",
      "reference is required so a credit can never be applied twice.",
      400,
    );
  }
  if (typeof reason !== "string" || reason.trim() === "") {
    return errorResponse("REASON_REQUIRED", "A reason is required for audit.", 400);
  }

  // Credit via the engine (idempotent on reference).
  const creditRes = await db.rpc("engine_credit_wallet", {
    p_user_id: targetUserId,
    p_amount: amount,
    p_reference: reference,
    p_source: "admin_adjustment",
    p_description: reason,
  });
  if (creditRes.error) {
    console.error("engine_credit_wallet failed", creditRes.error);
    return errorResponse(
      "CREDIT_FAILED",
      "Credit failed — check that the user and wallet exist.",
      500,
    );
  }

  const result = creditRes.data as {
    status: string;
    balance_before?: string;
    balance_after?: string;
  };

  // Audit trail: who did what, to whom, why, and the engine outcome.
  const logRes = await db.from("admin_activity_logs").insert({
    admin_id: caller.id,
    action: "wallet.credit",
    entity: "user_wallets",
    entity_id: targetUserId,
    details: {
      amount,
      reference,
      reason,
      engine_status: result.status,
      balance_after: result.balance_after ?? null,
    },
  });
  if (logRes.error) {
    // The credit already succeeded; never hide that. Log loudly so
    // the gap in the audit trail is found and fixed.
    console.error("AUDIT LOG WRITE FAILED for wallet.credit", {
      admin: caller.id,
      target: targetUserId,
      reference,
      error: logRes.error,
    });
  }

  return jsonResponse({
    reference,
    status: result.status, // 'credited' or 'duplicate'
    balance_before: result.balance_before,
    balance_after: result.balance_after,
    audit_logged: !logRes.error,
  });
});
