// reconcile/index.ts — Zentra Edge Function: purchase reconciliation.
//
// POST /functions/v1/reconcile   (Authorization: Bearer <admin JWT>)
//
// Why this exists: a purchase can be left unsettled when the provider
// is slow (the purchase call returns "processing") and the provider
// callback never arrives or is missed. Money must never sit in that
// limbo forever, so an admin runs this to sweep up:
//
//   1. PENDING transactions older than 2 minutes (max 50): each is
//      re-queried at ITS provider and settled from the answer —
//      completed -> success, failed/not found -> fail (auto-refund),
//      still processing -> left for the next sweep.
//   2. MISMATCH scan (report only, NO money moves): recent settled
//      transactions whose provider order exists are re-queried; if
//      the provider's final state disagrees with Zentra's settled
//      state (e.g. Zentra says failed/refunded but the provider
//      delivered), the transaction is listed for manual review.
//      Settled money is never rewritten automatically.
//
// Providers (Phase 7B/7C): ClubKonnect (airtime + its data plans),
// Bilalsadasub (its data plans) and MZ DATA (its data plans).
// A transaction's provider is resolved
// from its plan for data, and is always ClubKonnect for airtime; the
// settled `provider` column names it directly for the mismatch scan.
//
// Admin-only: the caller must have an active admin_users row
// (checked with the service role, same pattern as wallet-admin).
// Deploy: Verify JWT ON.
import { createClient } from "jsr:@supabase/supabase-js@2";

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

// --- Status classification ---------------------------------------------
// Kept in step with purchase/index.ts (Phase 9 fix): unknown statuses
// are "processing", never "failed".
type OrderState = "completed" | "processing" | "failed" | "not_found";

function classifyCkStatus(
  statusCode: string | null,
  statusText: string | null,
): OrderState {
  const code = (statusCode ?? "").trim();
  const text = (statusText ?? "").toUpperCase();
  if (code === "200" || text === "ORDER_COMPLETED") return "completed";
  if (
    code === "100" || code === "201" || code === "202" ||
    text === "ORDER_RECEIVED" || text === "ORDER_PROCESSED" ||
    text === "ORDER_PENDING" || text === "ORDER_PROCESSING" ||
    text === "ORDER_IN_PROGRESS"
  ) return "processing";
  if (code === "404" || text === "ORDER_NOT_FOUND") return "not_found";
  if (
    code === "301" || code === "302" || code === "401" ||
    code === "402" ||
    text === "ORDER_CANCELLED" || text === "ORDER_NOT_DELIVERED" ||
    text === "INSUFFICIENT_BALANCE" || text === "INSUFFICIENT_APIBALANCE" ||
    text === "INVALID_CREDENTIALS"
  ) return "failed";
  return "processing";
}

function classifyBsStatus(status: string | null): OrderState {
  const s = (status ?? "").trim().toLowerCase();
  if (s === "success" || s === "successful" || s === "completed") {
    return "completed";
  }
  if (s === "fail" || s === "failed" || s === "failure") return "failed";
  return "processing";
}

function classifyMzStatus(status: string | null): OrderState {
  const s = (status ?? "").trim().toLowerCase();
  if (
    s === "delivered" || s === "success" || s === "successful" ||
    s === "completed"
  ) {
    return "completed";
  }
  if (s === "failed" || s === "fail" || s === "failure") return "failed";
  return "processing";
}

interface ProviderOrder {
  state: OrderState;
  statusText: string | null;
}

async function queryClubKonnect(
  userId: string,
  apiKey: string,
  requestId: string,
): Promise<ProviderOrder> {
  const qs = new URLSearchParams({
    UserID: userId,
    APIKey: apiKey,
    RequestID: requestId,
  });
  const res = await fetch(
    `https://www.nellobytesystems.com/APIQueryV1.asp?${qs.toString()}`,
  );
  const body = await res.json().catch(() => null);
  if (!res.ok || !body || typeof body !== "object") {
    throw new Error(`ClubKonnect query HTTP ${res.status}`);
  }
  const b = body as Record<string, unknown>;
  const statusCode = b.statuscode != null ? String(b.statuscode) : null;
  const statusText = typeof b.status === "string"
    ? b.status
    : typeof b.orderstatus === "string"
    ? b.orderstatus
    : null;
  return { state: classifyCkStatus(statusCode, statusText), statusText };
}

async function queryBilalsada(
  apiKey: string,
  requestId: string,
): Promise<ProviderOrder> {
  const res = await fetch(
    `https://bilalsadasub.com/api/requery/${
      encodeURIComponent(requestId)
    }`,
    { headers: { Authorization: `Token ${apiKey}` } },
  );
  const body = await res.json().catch(() => null);
  if (res.status === 404) {
    return { state: "not_found", statusText: "TRANSACTION_NOT_FOUND" };
  }
  if (!res.ok || !body || typeof body !== "object") {
    throw new Error(`Bilalsada requery HTTP ${res.status}`);
  }
  const data = ((body as Record<string, unknown>).data ?? {}) as Record<
    string,
    unknown
  >;
  const txStatus = typeof data.transaction_status === "string"
    ? data.transaction_status
    : null;
  return { state: classifyBsStatus(txStatus), statusText: txStatus };
}

async function queryMzData(
  apiKey: string,
  requestId: string,
): Promise<ProviderOrder> {
  const res = await fetch(
    `https://api.mzdata.org/api/v1/developer/data/status?ref=${
      encodeURIComponent(requestId)
    }`,
    { headers: { "X-API-Key": apiKey } },
  );
  const body = await res.json().catch(() => null);
  if (res.status === 404) {
    return { state: "not_found", statusText: "TRANSACTION_NOT_FOUND" };
  }
  if (!res.ok || !body || typeof body !== "object") {
    throw new Error(`MZ status HTTP ${res.status}`);
  }
  const data = ((body as Record<string, unknown>).data ?? {}) as Record<
    string,
    unknown
  >;
  const txStatus = typeof data.status === "string" ? data.status : null;
  return { state: classifyMzStatus(txStatus), statusText: txStatus };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ ok: false, error: "METHOD_NOT_ALLOWED" }, 405);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return jsonResponse({ ok: false, error: "UNAUTHORIZED" }, 401);
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );
  const { data: userData, error: userError } =
    await userClient.auth.getUser();
  if (userError || !userData.user) {
    return jsonResponse({ ok: false, error: "UNAUTHORIZED" }, 401);
  }

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // Admin gate.
  const adminRes = await db
    .from("admin_users")
    .select("user_id")
    .eq("user_id", userData.user.id)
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

  const ckUser = Deno.env.get("CLUBKONNECT_USER_ID");
  const ckKey = Deno.env.get("CLUBKONNECT_API_KEY");
  const bsKey = Deno.env.get("BILALSADA_API_KEY");
  const mzKey = Deno.env.get("MZ_API_KEY");
  if ((!ckUser || !ckKey) && !bsKey && !mzKey) {
    return jsonResponse({ ok: false, error: "PROVIDER_NOT_CONFIGURED" }, 503);
  }

  /** Query the right provider for a transaction. Throws when that
   *  provider is not configured or the call itself fails. */
  async function queryProvider(
    code: string,
    reference: string,
  ): Promise<ProviderOrder> {
    if (code === "bilalsadasub") {
      if (!bsKey) throw new Error("bilalsadasub not configured");
      return queryBilalsada(bsKey, reference);
    }
    if (code === "mzdata") {
      if (!mzKey) throw new Error("mzdata not configured");
      return queryMzData(mzKey, reference);
    }
    if (!ckUser || !ckKey) throw new Error("clubkonnect not configured");
    return queryClubKonnect(ckUser, ckKey, reference);
  }

  const detailTableFor = (serviceType: string) =>
    serviceType === "data" ? "data_transactions" : "airtime_transactions";

  async function detailFor(tx: { id: string; service_type: string }) {
    const res = await db
      .from(detailTableFor(tx.service_type))
      .select("provider_order_id, provider_status")
      .eq("transaction_id", tx.id)
      .maybeSingle();
    return res.data as
      | { provider_order_id: string | null; provider_status: string | null }
      | null;
  }

  async function recordProviderStatus(
    tx: { id: string; service_type: string },
    statusText: string | null,
  ) {
    if (!statusText) return;
    await db
      .from(detailTableFor(tx.service_type))
      .update({ provider_status: statusText })
      .eq("transaction_id", tx.id);
  }

  // Resolve which provider owns a (possibly unsettled) transaction:
  // settled rows carry it in transactions.provider; pending data rows
  // resolve through their plan; airtime is always ClubKonnect.
  const providerCodeCache = new Map<string, string>();
  async function providerCodeFor(tx: {
    id: string;
    service_type: string;
    provider?: string | null;
  }): Promise<string> {
    if (tx.provider) return tx.provider;
    if (tx.service_type !== "data") return "clubkonnect";
    const detailRes = await db
      .from("data_transactions")
      .select("plan_id")
      .eq("transaction_id", tx.id)
      .maybeSingle();
    const planId = detailRes.data?.plan_id as string | undefined;
    if (!planId) return "clubkonnect";
    if (providerCodeCache.has(planId)) {
      return providerCodeCache.get(planId)!;
    }
    let code = "clubkonnect";
    const planRes = await db
      .from("data_plans")
      .select("provider_id")
      .eq("id", planId)
      .maybeSingle();
    if (planRes.data?.provider_id) {
      const provRes = await db
        .from("service_providers")
        .select("code")
        .eq("id", planRes.data.provider_id)
        .maybeSingle();
      if (provRes.data?.code) code = provRes.data.code as string;
    }
    providerCodeCache.set(planId, code);
    return code;
  }

  // --- 1. Settle pending transactions ---------------------------------
  const cutoff = new Date(Date.now() - 2 * 60 * 1000).toISOString();
  const pendingRes = await db
    .from("transactions")
    .select("id, reference, service_type, status, created_at, provider")
    .eq("status", "pending")
    .lt("created_at", cutoff)
    .order("created_at", { ascending: true })
    .limit(50);
  if (pendingRes.error) {
    console.error("pending fetch failed", pendingRes.error);
    return jsonResponse({ ok: false, error: "INTERNAL" }, 500);
  }

  let settledSuccess = 0;
  let settledFailed = 0;
  let stillProcessing = 0;
  let queryErrors = 0;

  for (const tx of pendingRes.data ?? []) {
    const code = await providerCodeFor(tx);
    let order: ProviderOrder;
    try {
      order = await queryProvider(code, tx.reference);
    } catch (err) {
      console.error("reconcile query failed", tx.reference, err);
      queryErrors++;
      continue;
    }
    await recordProviderStatus(tx, order.statusText);
    if (order.state === "completed") {
      await db.rpc("engine_settle_purchase", {
        p_reference: tx.reference,
        p_success: true,
        p_provider: code,
      });
      settledSuccess++;
    } else if (order.state === "failed" || order.state === "not_found") {
      await db.rpc("engine_settle_purchase", {
        p_reference: tx.reference,
        p_success: false,
        p_provider: code,
      });
      settledFailed++;
    } else {
      stillProcessing++;
    }
  }

  // --- 2. Mismatch scan (report only), per provider -------------------
  const weekAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000)
    .toISOString();

  const mismatches: Array<Record<string, unknown>> = [];
  let mismatchesChecked = 0;

  for (const code of ["clubkonnect", "bilalsadasub", "mzdata"]) {
    const settledRes = await db
      .from("transactions")
      .select("id, reference, service_type, status, created_at")
      .in("status", ["successful", "failed"])
      .eq("provider", code)
      .gte("created_at", weekAgo)
      .order("created_at", { ascending: false })
      .limit(50);

    for (const tx of settledRes.data ?? []) {
      const detail = await detailFor(tx);
      if (!detail?.provider_order_id) continue; // never reached provider
      let order: ProviderOrder;
      try {
        order = await queryProvider(code, tx.reference);
      } catch {
        continue;
      }
      mismatchesChecked++;
      await recordProviderStatus(tx, order.statusText);
      const providerDelivered = order.state === "completed";
      const providerFailed =
        order.state === "failed" || order.state === "not_found";
      if (tx.status === "failed" && providerDelivered) {
        mismatches.push({
          reference: tx.reference,
          zentra_status: tx.status,
          provider_status: order.statusText,
          issue:
            "Zentra refunded this purchase but the provider delivered it.",
        });
      } else if (tx.status === "successful" && providerFailed) {
        mismatches.push({
          reference: tx.reference,
          zentra_status: tx.status,
          provider_status: order.statusText,
          issue:
            "Zentra marked this successful but the provider says it failed.",
        });
      }
    }
  }

  return jsonResponse({
    ok: true,
    checked_pending: (pendingRes.data ?? []).length,
    settled_success: settledSuccess,
    settled_failed: settledFailed,
    still_processing: stillProcessing,
    query_errors: queryErrors,
    mismatches_checked: mismatchesChecked,
    mismatches,
  });
});
