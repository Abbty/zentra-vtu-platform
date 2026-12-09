// ck-check/index.ts — Zentra Edge Function: ClubKonnect health check.
//
// GET /functions/v1/ck-check   (Authorization: Bearer <user JWT>)
//
// Reads CLUBKONNECT_USER_ID + CLUBKONNECT_API_KEY from the function
// secrets and calls ClubKonnect's wallet-balance endpoint. Returns
// only the provider balance and status — the API key is never
// returned, logged, or echoed. Used to prove, end to end:
//   1. the secrets were saved correctly,
//   2. the API key is valid,
//   3. ClubKonnect accepts calls from Supabase egress IPs (the
//      account's Server IP whitelist is empty by design).
//
// Deploy: Verify JWT stays ON. Since Phase 10 this is ADMIN-ONLY:
// the provider balance is business information, so the caller must
// have an active admin_users row (checked with the service role).
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // Caller must be a signed-in Zentra user.
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return jsonResponse({ error: "UNAUTHORIZED" }, 401);
  }
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );
  const { data, error } = await userClient.auth.getUser();
  if (error || !data.user) {
    return jsonResponse({ error: "UNAUTHORIZED" }, 401);
  }

  // Admin gate (Phase 10): caller must be an ACTIVE admin.
  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const adminRes = await db
    .from("admin_users")
    .select("user_id")
    .eq("user_id", data.user.id)
    .eq("is_active", true)
    .maybeSingle();
  if (adminRes.error) {
    console.error("admin check failed", adminRes.error);
    return jsonResponse({ ok: false, error: "INTERNAL" }, 500);
  }
  if (!adminRes.data) {
    return jsonResponse({
      ok: false,
      error: "NOT_ADMIN",
      message: "This action requires an admin account.",
    }, 403);
  }

  const userId = Deno.env.get("CLUBKONNECT_USER_ID");
  const apiKey = Deno.env.get("CLUBKONNECT_API_KEY");
  if (!userId || !apiKey) {
    return jsonResponse({
      ok: false,
      error: "SERVER_NOT_CONFIGURED",
      message: "ClubKonnect secrets are not set.",
    }, 500);
  }

  const url = "https://www.nellobytesystems.com/APIWalletBalanceV1.asp" +
    `?UserID=${encodeURIComponent(userId)}` +
    `&APIKey=${encodeURIComponent(apiKey)}`;

  let provider: Record<string, unknown> | null = null;
  try {
    const res = await fetch(url);
    provider = await res.json().catch(() => null);
    if (!res.ok || !provider) {
      return jsonResponse({
        ok: false,
        error: "PROVIDER_UNREACHABLE",
        http_status: res.status,
      }, 502);
    }
  } catch (err) {
    console.error("ClubKonnect balance call failed", err);
    return jsonResponse({ ok: false, error: "PROVIDER_UNREACHABLE" }, 502);
  }

  // ClubKonnect error shape: {"statuscode": "...", "status": "..."} or
  // a plain status string; success shape carries "balance".
  if (provider.balance === undefined) {
    return jsonResponse({
      ok: false,
      error: "PROVIDER_REJECTED",
      provider_status: provider.status ?? null,
      provider_statuscode: provider.statuscode ?? null,
    }, 502);
  }

  return jsonResponse({
    ok: true,
    provider: "clubkonnect",
    provider_user_id: provider.id ?? userId,
    provider_balance: provider.balance,
    provider_phone: provider.phoneno ?? null,
  });
});
