// wallet/index.ts — Zentra Edge Function: read the caller's wallet.
//
// GET /functions/v1/wallet
//   Header: Authorization: Bearer <user JWT>
//
// Returns the signed-in user's wallet balance, their last 20 ledger
// entries and their last 20 transactions.
//
// Security: the caller's identity comes ONLY from their JWT (verified
// via the anon client + Authorization header). All reads then use the
// service-role client but are strictly filtered to that verified user
// id — a caller can never read another user's wallet by passing a
// different id, because no id is accepted from the request at all.
//
// Deploy: paste into the Supabase dashboard (Edge Functions) or use
// the Supabase CLI. Required secrets (auto-provided by Supabase):
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY
import { createClient } from "jsr:@supabase/supabase-js@2";

// --- Shared helpers (inlined so this file is self-contained) --------
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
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
 *  every query made with it MUST be scoped to a verified user id. */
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
  if (req.method !== "GET") {
    return errorResponse("METHOD_NOT_ALLOWED", "Use GET.", 405);
  }

  const user = await getCallerUser(req);
  if (!user) {
    return errorResponse("UNAUTHORIZED", "Missing or invalid session.", 401);
  }

  const db = serviceClient();

  const [walletRes, ledgerRes, txRes] = await Promise.all([
    db.from("user_wallets")
      .select("user_id, balance, currency, updated_at")
      .eq("user_id", user.id)
      .maybeSingle(),
    db.from("wallet_ledger")
      .select(
        "id, type, amount, balance_before, balance_after, reference, source, description, created_at",
      )
      .eq("user_id", user.id)
      .order("created_at", { ascending: false })
      .limit(20),
    db.from("transactions")
      .select(
        "id, reference, service_type, amount, status, beneficiary, network, provider, description, created_at, updated_at",
      )
      .eq("user_id", user.id)
      .order("created_at", { ascending: false })
      .limit(20),
  ]);

  if (walletRes.error || ledgerRes.error || txRes.error) {
    console.error("wallet read failed", {
      wallet: walletRes.error,
      ledger: ledgerRes.error,
      transactions: txRes.error,
    });
    return errorResponse(
      "WALLET_READ_FAILED",
      "Could not load your wallet. Please try again.",
      500,
    );
  }

  return jsonResponse({
    wallet: walletRes.data, // null only if the signup trigger never ran
    ledger: ledgerRes.data ?? [],
    transactions: txRes.data ?? [],
  });
});
