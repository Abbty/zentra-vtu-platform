// purchase/index.ts — Zentra Edge Function: buy a service from wallet.
//
// POST /functions/v1/purchase
//   Header: Authorization: Bearer <user JWT>
//   Body (airtime): {
//     service_type: 'airtime', network: 'MTN'|'AIRTEL'|'GLO'|'9MOBILE',
//     amount: number,            // NGN face value, 50..200000
//     beneficiary: string,       // recipient phone number
//     pin: string, idempotency_key: string }
//   Body (data): {
//     service_type: 'data', plan_id: string,   // data_plans.id — the
//                            // SERVER prices it; any client-sent
//                            // amount is ignored for data.
//     beneficiary: string, pin: string, idempotency_key: string }
//
// PHASE 7: delivery is LIVE for airtime + data via ClubKonnect, behind
// the provider layer below. Other services still return
// 503 SERVICE_NOT_YET_LIVE. If the routed provider's secrets are
// missing the function returns 503 PROVIDER_NOT_CONFIGURED — it never
// debits a wallet it cannot deliver for.
//
// PHASE 7B: a second provider, Bilalsadasub, serves DATA plans it owns
// (cheaper on the headline plans); routing is by the plan's provider.
// Airtime still always routes to ClubKonnect.
//
// PHASE 7C: a third provider, MZ DATA, serves DATA plans it owns —
// the cheapest verified weekly prices (MTN 500MB 7d ₦195, MTN 1GB 7d
// ₦375; sandbox + live delivery verified 2026-12-09). MZ has no
// 9mobile plans. Airtime still always routes to ClubKonnect.
//
// Money flow (engine does the atomic parts):
//   1. Verify JWT + transaction PIN.
//   2. engine_purchase_debit -> pending transaction + wallet debit
//      (idempotent by reference; a retry with the same
//      idempotency_key collapses to the original transaction).
//   3. Place the order with the provider, RequestID = our reference
//      (ClubKonnect rejects a duplicate RequestID, so a retry can
//      never double-deliver either).
//   4. Poll the provider's query endpoint briefly:
//        ORDER_COMPLETED -> engine_settle_purchase(success)
//        terminal failure -> engine_settle_purchase(fail) = refund
//        still processing -> leave pending; the provider callback
//        (provider-callback) or a later status reconcile settles it.
//      A transport error on the order call is resolved by querying
//      first — the wallet is only refunded when the provider confirms
//      no order exists or the order failed.
import { createClient } from "jsr:@supabase/supabase-js@2";

// --- Shared helpers ---------------------------------------------------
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

function serviceClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
}

async function deriveReference(userId: string, idempotencyKey: string) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`${userId}:${idempotencyKey}`),
  );
  const hex = [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return `ZTR-${hex.slice(0, 20).toUpperCase()}`;
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// =====================================================================
// VTU PROVIDER LAYER
// =====================================================================
// The purchase flow talks to this small interface only. ClubKonnect is
// the first implementation; a second provider (VTpass, VTU.ng) slots
// in by implementing the same three calls.
// ---------------------------------------------------------------------

type OrderState = "completed" | "processing" | "failed" | "not_found";

interface ProviderOrder {
  state: OrderState;
  orderId: string | null;
  statusCode: string | null;
  statusText: string | null;
  raw: Record<string, unknown> | null;
}

interface VtuProvider {
  code: string;
  buyAirtime(args: {
    network: string;
    amount: number;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder>;
  buyData(args: {
    network: string;
    planCode: string;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder>;
  queryOrder(requestId: string): Promise<ProviderOrder>;
}

// --- ClubKonnect implementation ---------------------------------------
// Legacy GET API on nellobytesystems.com; UserID + APIKey as query
// params (from Edge Function secrets). Status codes per ClubKonnect's
// "API Status Codes & Dispute Resolution Guide":
//   100 received, 200 completed, 201/202 processed/pending,
//   301 cancelled, 302 not delivered (reverted), 401 provider wallet
//   insufficient, 402 invalid credentials, 404 order not found,
//   425 duplicate RequestID, 7xx transaction failed family, 8xx errors.
const CK_BASE = "https://www.nellobytesystems.com";
const CK_NETWORK_CODES: Record<string, string> = {
  MTN: "01",
  GLO: "02",
  "9MOBILE": "03",
  AIRTEL: "04",
};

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
  // Unknown status: NEVER guess "failed" — a wrong guess refunds a
  // customer whose order the provider is still delivering (this exact
  // bug bit on 2026-11-28: ORDER_PROCESSING was unmapped and fell
  // through to "failed"). Treat the unknown as still processing; the
  // provider callback / reconciliation settles it later.
  return "processing";
}

class ClubKonnectProvider implements VtuProvider {
  code = "clubkonnect";
  #userId: string;
  #apiKey: string;

  constructor(userId: string, apiKey: string) {
    this.#userId = userId;
    this.#apiKey = apiKey;
  }

  async #call(
    path: string,
    params: Record<string, string>,
  ): Promise<Record<string, unknown>> {
    const qs = new URLSearchParams({
      UserID: this.#userId,
      APIKey: this.#apiKey,
      ...params,
    });
    const res = await fetch(`${CK_BASE}/${path}?${qs.toString()}`);
    const body = await res.json().catch(() => null);
    if (!res.ok || !body || typeof body !== "object") {
      throw new Error(`ClubKonnect ${path} HTTP ${res.status}`);
    }
    return body as Record<string, unknown>;
  }

  #toOrder(body: Record<string, unknown>): ProviderOrder {
    const statusCode = body.statuscode != null
      ? String(body.statuscode)
      : null;
    const statusText = typeof body.status === "string"
      ? body.status
      : typeof body.orderstatus === "string"
      ? body.orderstatus
      : null;
    return {
      state: classifyCkStatus(statusCode, statusText),
      orderId: body.orderid != null ? String(body.orderid) : null,
      statusCode,
      statusText,
      raw: body,
    };
  }

  async buyAirtime(args: {
    network: string;
    amount: number;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    const body = await this.#call("APIAirtimeV1.asp", {
      MobileNetwork: CK_NETWORK_CODES[args.network],
      Amount: String(args.amount),
      MobileNumber: args.phone,
      RequestID: args.requestId,
      CallBackURL: args.callbackUrl,
    });
    const order = this.#toOrder(body);
    // A duplicate RequestID means this exact order was already placed
    // (a retry) — report it as processing and let query settle it.
    if (order.statusCode === "425") order.state = "processing";
    return order;
  }

  async buyData(args: {
    network: string;
    planCode: string;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    const body = await this.#call("APIDatabundleV1.asp", {
      MobileNetwork: CK_NETWORK_CODES[args.network],
      DataPlan: args.planCode,
      MobileNumber: args.phone,
      RequestID: args.requestId,
      CallBackURL: args.callbackUrl,
    });
    const order = this.#toOrder(body);
    if (order.statusCode === "425") order.state = "processing";
    return order;
  }

  async queryOrder(requestId: string): Promise<ProviderOrder> {
    const body = await this.#call("APIQueryV1.asp", {
      RequestID: requestId,
    });
    return this.#toOrder(body);
  }
}

// --- Bilalsadasub implementation --------------------------------------
// JSON API on bilalsadasub.com; the account's AccessToken (generated
// once from the dashboard) is sent as `Authorization: Token <key>`
// from the BILALSADA_API_KEY secret. Phase 7B scope: DATA ONLY —
// airtime stays on ClubKonnect, so buyAirtime throws and routing never
// sends it here. Statuses (docs.bilalsadasub.com): purchase responses
// carry `status` success / fail / pending; requery returns
// `transaction_status` success / pending / failed, or HTTP 404 when
// the request-id is unknown. Same rule as ClubKonnect (Phase 9 fix):
// an unknown status is "processing", NEVER "failed".
const BS_BASE = "https://bilalsadasub.com";
const BS_NETWORK_IDS: Record<string, number> = {
  MTN: 1,
  AIRTEL: 2,
  GLO: 3,
  "9MOBILE": 4,
};

function classifyBsStatus(status: string | null): OrderState {
  const s = (status ?? "").trim().toLowerCase();
  if (s === "success" || s === "successful" || s === "completed") {
    return "completed";
  }
  if (s === "fail" || s === "failed" || s === "failure") return "failed";
  if (s === "pending" || s === "processing") return "processing";
  return "processing";
}

class BilalsadaProvider implements VtuProvider {
  code = "bilalsadasub";
  #apiKey: string;

  constructor(apiKey: string) {
    this.#apiKey = apiKey;
  }

  async #call(
    path: string,
    init?: RequestInit,
  ): Promise<{ httpStatus: number; body: Record<string, unknown> }> {
    const res = await fetch(`${BS_BASE}/${path}`, {
      ...init,
      headers: {
        Authorization: `Token ${this.#apiKey}`,
        "Content-Type": "application/json",
        ...(init?.headers ?? {}),
      },
    });
    const body = await res.json().catch(() => null);
    if (!body || typeof body !== "object") {
      throw new Error(`Bilalsada ${path} HTTP ${res.status}`);
    }
    return { httpStatus: res.status, body: body as Record<string, unknown> };
  }

  async buyAirtime(_args: {
    network: string;
    amount: number;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    // Data-only provider in Zentra (Phase 7B). Routing sends all
    // airtime to ClubKonnect; reaching this line is a routing bug.
    throw new Error("Bilalsadasub airtime is not enabled in Zentra");
  }

  async buyData(args: {
    network: string;
    planCode: string;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    const networkId = BS_NETWORK_IDS[args.network];
    const planId = Number(args.planCode);
    if (!networkId || !Number.isFinite(planId)) {
      throw new Error(
        `Bilalsada: unmappable network/plan ${args.network}/${args.planCode}`,
      );
    }
    // Zentra stores numbers as 0...; Bilalsada expects 234...
    const phoneIntl = args.phone.startsWith("0")
      ? "234" + args.phone.slice(1)
      : args.phone;
    const { httpStatus, body } = await this.#call("api/data", {
      method: "POST",
      body: JSON.stringify({
        network: networkId,
        phone: phoneIntl,
        data_plan: planId,
        "request-id": args.requestId,
      }),
    });
    const statusText = typeof body.status === "string" ? body.status : null;
    // Bad/revoked token: nothing was delivered and nothing can be —
    // report a clean failure so the customer is refunded, not parked.
    if (httpStatus === 401 || httpStatus === 403) {
      return {
        state: "failed",
        orderId: null,
        statusCode: String(httpStatus),
        statusText: "INVALID_CREDENTIALS",
        raw: body,
      };
    }
    if (httpStatus < 200 || httpStatus >= 300) {
      throw new Error(`Bilalsada api/data HTTP ${httpStatus}`);
    }
    return {
      state: classifyBsStatus(statusText),
      // Bilalsada has no separate order id: the request-id IS the
      // reference (requery is keyed by it).
      orderId: args.requestId,
      statusCode: null,
      statusText,
      raw: body,
    };
  }

  async queryOrder(requestId: string): Promise<ProviderOrder> {
    const { httpStatus, body } = await this.#call(
      `api/requery/${encodeURIComponent(requestId)}`,
    );
    if (httpStatus === 404) {
      return {
        state: "not_found",
        orderId: null,
        statusCode: "404",
        statusText: "TRANSACTION_NOT_FOUND",
        raw: body,
      };
    }
    if (httpStatus < 200 || httpStatus >= 300) {
      throw new Error(`Bilalsada requery HTTP ${httpStatus}`);
    }
    const data = (body.data ?? {}) as Record<string, unknown>;
    const txStatus = typeof data.transaction_status === "string"
      ? data.transaction_status
      : null;
    return {
      state: classifyBsStatus(txStatus),
      orderId: requestId,
      statusCode: null,
      statusText: txStatus,
      raw: body,
    };
  }
}

// --- MZ DATA implementation -------------------------------------------
// JSON API on api.mzdata.org; the account's Live Secret Key is sent
// as the `X-API-Key` header from the MZ_API_KEY secret. Phase 7C
// scope: DATA ONLY — airtime stays on ClubKonnect, so buyAirtime
// throws and routing never sends it here. Buy and status responses
// carry `data.status`: delivered / success / failed; a failure can
// also arrive as HTTP 200 with top-level `status: false`. Same rule
// as the other providers (Phase 9 fix): an unknown status is
// "processing", NEVER "failed". API verified live 2026-12-09.
const MZ_BASE = "https://api.mzdata.org/api/v1/developer";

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

class MzDataProvider implements VtuProvider {
  code = "mzdata";
  #apiKey: string;

  constructor(apiKey: string) {
    this.#apiKey = apiKey;
  }

  async #call(
    path: string,
    init?: RequestInit,
  ): Promise<{ httpStatus: number; body: Record<string, unknown> }> {
    const res = await fetch(`${MZ_BASE}/${path}`, {
      ...init,
      headers: {
        "X-API-Key": this.#apiKey,
        "Content-Type": "application/json",
        ...(init?.headers ?? {}),
      },
    });
    const body = await res.json().catch(() => null);
    if (!body || typeof body !== "object") {
      throw new Error(`MZ ${path} HTTP ${res.status}`);
    }
    return { httpStatus: res.status, body: body as Record<string, unknown> };
  }

  async buyAirtime(_args: {
    network: string;
    amount: number;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    // Data-only provider in Zentra (Phase 7C). Routing sends all
    // airtime to ClubKonnect; reaching this line is a routing bug.
    throw new Error("MZ DATA airtime is not enabled in Zentra");
  }

  async buyData(args: {
    network: string;
    planCode: string;
    phone: string;
    requestId: string;
    callbackUrl: string;
  }): Promise<ProviderOrder> {
    const planId = Number(args.planCode);
    if (!Number.isFinite(planId)) {
      throw new Error(`MZ: unmappable plan ${args.planCode}`);
    }
    // MZ takes the phone in the 0... format Zentra already stores.
    const { httpStatus, body } = await this.#call("data", {
      method: "POST",
      body: JSON.stringify({
        phone: args.phone,
        plan: planId,
        network: args.network,
        "request-id": args.requestId,
      }),
    });
    // Bad/revoked key: nothing was delivered and nothing can be —
    // report a clean failure so the customer is refunded, not parked.
    if (httpStatus === 401 || httpStatus === 403) {
      return {
        state: "failed",
        orderId: null,
        statusCode: String(httpStatus),
        statusText: "INVALID_CREDENTIALS",
        raw: body,
      };
    }
    if (httpStatus < 200 || httpStatus >= 300) {
      throw new Error(`MZ data HTTP ${httpStatus}`);
    }
    const data = (body.data ?? {}) as Record<string, unknown>;
    const statusText = typeof data.status === "string"
      ? data.status
      : null;
    let state = classifyMzStatus(statusText);
    // MZ reports some failures as HTTP 200 + top-level status:false
    // with no clearer status text (seen live 2026-12-09). Only an
    // explicit delivered/success may override that to completed.
    if (state === "processing" && body.status === false) {
      state = "failed";
    }
    return {
      state,
      // MZ has no separate order id: the request-id IS the reference
      // (status queries are keyed by it).
      orderId: args.requestId,
      statusCode: null,
      statusText,
      raw: body,
    };
  }

  async queryOrder(requestId: string): Promise<ProviderOrder> {
    const { httpStatus, body } = await this.#call(
      `data/status?ref=${encodeURIComponent(requestId)}`,
    );
    if (httpStatus === 404) {
      return {
        state: "not_found",
        orderId: null,
        statusCode: "404",
        statusText: "TRANSACTION_NOT_FOUND",
        raw: body,
      };
    }
    if (httpStatus < 200 || httpStatus >= 300) {
      throw new Error(`MZ status HTTP ${httpStatus}`);
    }
    const data = (body.data ?? {}) as Record<string, unknown>;
    const statusText = typeof data.status === "string"
      ? data.status
      : null;
    return {
      state: classifyMzStatus(statusText),
      orderId: requestId,
      statusCode: null,
      statusText,
      raw: body,
    };
  }
}

function getProvider(code: string): VtuProvider | null {
  if (code === "mzdata") {
    const mzKey = Deno.env.get("MZ_API_KEY");
    if (!mzKey) return null;
    return new MzDataProvider(mzKey);
  }
  if (code === "bilalsadasub") {
    const apiKey = Deno.env.get("BILALSADA_API_KEY");
    if (!apiKey) return null;
    return new BilalsadaProvider(apiKey);
  }
  // Default (and airtime): ClubKonnect.
  const userId = Deno.env.get("CLUBKONNECT_USER_ID");
  const apiKey = Deno.env.get("CLUBKONNECT_API_KEY");
  if (!userId || !apiKey) return null;
  return new ClubKonnectProvider(userId, apiKey);
}

// =====================================================================
// Settlement helpers
// =====================================================================

type Db = ReturnType<typeof serviceClient>;

async function walletBalance(db: Db, userId: string) {
  const res = await db
    .from("user_wallets")
    .select("balance")
    .eq("user_id", userId)
    .maybeSingle();
  return res.data?.balance ?? null;
}

/** Settle a pending transaction from a provider outcome. The engine
 *  refunds automatically on failure and is safe to call twice. */
async function settle(
  db: Db,
  reference: string,
  success: boolean,
  providerCode: string,
) {
  const res = await db.rpc("engine_settle_purchase", {
    p_reference: reference,
    p_success: success,
    p_provider: providerCode,
  });
  if (res.error) console.error("engine_settle_purchase failed", res.error);
  return res.data;
}

/** Poll the provider until the order completes, fails, or we run out
 *  of patience (~18s). Returns the final known state. */
async function pollOrder(
  provider: VtuProvider,
  requestId: string,
): Promise<ProviderOrder> {
  const delays = [0, 2500, 5000, 9000];
  let last: ProviderOrder = {
    state: "processing",
    orderId: null,
    statusCode: null,
    statusText: null,
    raw: null,
  };
  for (const delay of delays) {
    if (delay > 0) await sleep(delay);
    try {
      last = await provider.queryOrder(requestId);
    } catch (err) {
      console.error("provider query failed", err);
      continue;
    }
    if (last.state !== "processing") return last;
  }
  return last;
}

// =====================================================================
// Handler
// =====================================================================

const NETWORKS = ["MTN", "AIRTEL", "GLO", "9MOBILE"];

function normalizePhone(raw: string): string | null {
  const p = raw.replace(/[\s-]/g, "");
  if (/^0[789]\d{9}$/.test(p)) return p;
  if (/^234[789]\d{9}$/.test(p)) return "0" + p.slice(3);
  return null;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("METHOD_NOT_ALLOWED", "Use POST.", 405);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return errorResponse("INVALID_JSON", "Request body must be JSON.", 400);
  }

  const serviceType = body.service_type;
  if (serviceType !== "airtime" && serviceType !== "data") {
    return errorResponse(
      "SERVICE_NOT_YET_LIVE",
      "Only airtime and data purchases are live right now.",
      503,
    );
  }

  const user = await getCallerUser(req);
  if (!user) {
    return errorResponse("UNAUTHORIZED", "Missing or invalid session.", 401);
  }

  const pin = body.pin;
  const idempotencyKey = body.idempotency_key;
  if (typeof pin !== "string" || !/^[0-9]{4}$/.test(pin)) {
    return errorResponse("PIN_INVALID", "PIN must be exactly 4 digits.", 403);
  }
  if (typeof idempotencyKey !== "string" || idempotencyKey.trim() === "") {
    return errorResponse(
      "IDEMPOTENCY_KEY_REQUIRED",
      "idempotency_key is required so retries cannot double-charge.",
      400,
    );
  }
  const phone = typeof body.beneficiary === "string"
    ? normalizePhone(body.beneficiary)
    : null;
  if (!phone) {
    return errorResponse(
      "INVALID_BENEFICIARY",
      "Enter a valid Nigerian phone number.",
      400,
    );
  }

  const db = serviceClient();

  // Resolve what is being bought — the SERVER decides the price.
  let amount: number;
  let network: string;
  // Airtime always routes to ClubKonnect; a data purchase routes to
  // the provider that owns the plan (Phase 7B).
  let providerCode = "clubkonnect";
  let plan: {
    id: string;
    name: string;
    provider_plan_code: string;
  } | null = null;

  if (serviceType === "data") {
    const planId = body.plan_id;
    if (typeof planId !== "string" || planId === "") {
      return errorResponse("PLAN_REQUIRED", "plan_id is required.", 400);
    }
    const planRes = await db
      .from("data_plans")
      .select(
        "id, name, network, price, provider_plan_code, is_active, provider_id",
      )
      .eq("id", planId)
      .maybeSingle();
    if (planRes.error || !planRes.data) {
      return errorResponse("PLAN_NOT_FOUND", "That data plan is unavailable.", 404);
    }
    if (!planRes.data.is_active || !planRes.data.provider_plan_code) {
      return errorResponse("PLAN_UNAVAILABLE", "That data plan is not on sale right now.", 400);
    }
    plan = {
      id: planRes.data.id,
      name: planRes.data.name,
      provider_plan_code: planRes.data.provider_plan_code,
    };
    // Route to the provider that owns this plan.
    if (planRes.data.provider_id) {
      const provRes = await db
        .from("service_providers")
        .select("code")
        .eq("id", planRes.data.provider_id)
        .maybeSingle();
      if (!provRes.error && provRes.data?.code) {
        providerCode = provRes.data.code as string;
      }
    }
    amount = Number(planRes.data.price);
    network = planRes.data.network;
  } else {
    const amt = body.amount;
    if (
      typeof amt !== "number" || !Number.isFinite(amt) ||
      amt < 50 || amt > 200000
    ) {
      return errorResponse(
        "INVALID_AMOUNT",
        "Airtime amount must be between ₦50 and ₦200,000.",
        400,
      );
    }
    if (typeof body.network !== "string" || !NETWORKS.includes(body.network)) {
      return errorResponse("INVALID_NETWORK", "Choose a valid network.", 400);
    }
    amount = Math.round(amt * 100) / 100;
    network = body.network;
  }

  // Instantiate the routed provider BEFORE any money moves: if it is
  // not configured, the purchase stops here and no wallet is debited.
  const provider = getProvider(providerCode);
  if (!provider) {
    return errorResponse(
      "PROVIDER_NOT_CONFIGURED",
      "Purchases are temporarily unavailable. No charge was made.",
      503,
    );
  }

  // PIN brute-force lockout (Phase 10): if the last attempts inside
  // 15 minutes are 5+ failures with no success since, refuse before
  // even checking the PIN. A 4-digit PIN must not be guessable online.
  {
    const windowStart = new Date(Date.now() - 15 * 60 * 1000)
      .toISOString();
    const attemptsRes = await db
      .from("pin_attempts")
      .select("success, created_at")
      .eq("user_id", user.id)
      .gte("created_at", windowStart)
      .order("created_at", { ascending: false })
      .limit(20);
    if (!attemptsRes.error && attemptsRes.data) {
      let failures = 0;
      for (const a of attemptsRes.data) {
        if (a.success) break;
        failures++;
      }
      if (failures >= 5) {
        return errorResponse(
          "PIN_LOCKED",
          "Too many incorrect PIN attempts. Try again in 15 minutes.",
          429,
        );
      }
    }
  }
  // PIN: distinguish "no PIN set yet" from "wrong PIN".
  const profileRes = await db
    .from("profiles")
    .select("transaction_pin_hash")
    .eq("id", user.id)
    .maybeSingle();
  if (profileRes.error) {
    console.error("profile read failed", profileRes.error);
    return errorResponse("INTERNAL", "Could not verify PIN. Try again.", 500);
  }
  if (!profileRes.data?.transaction_pin_hash) {
    return errorResponse(
      "PIN_NOT_SET",
      "Set a transaction PIN in your profile before buying.",
      400,
    );
  }
  const pinRes = await db.rpc("verify_transaction_pin", {
    p_user_id: user.id,
    p_pin: pin,
  });
  if (pinRes.error) {
    console.error("PIN verify failed", pinRes.error);
    return errorResponse("INTERNAL", "Could not verify PIN. Try again.", 500);
  }
  if (pinRes.data !== true) {
    // Record the failure for the lockout above (best effort: a failed
    // insert must never change the response).
    await db.from("pin_attempts").insert({
      user_id: user.id,
      success: false,
    });
    return errorResponse("PIN_INVALID", "Incorrect transaction PIN.", 403);
  }
  await db.from("pin_attempts").insert({
    user_id: user.id,
    success: true,
  });

  const reference = await deriveReference(user.id, idempotencyKey);
  const description = serviceType === "data"
    ? `${plan!.name} data for ${phone}`
    : `₦${amount} ${network} airtime for ${phone}`;

  const debitRes = await db.rpc("engine_purchase_debit", {
    p_user_id: user.id,
    p_amount: amount,
    p_reference: reference,
    p_service_type: serviceType,
    p_beneficiary: phone,
    p_network: network,
    p_description: description,
  });
  if (debitRes.error) {
    console.error("engine_purchase_debit failed", debitRes.error);
    return errorResponse("PURCHASE_FAILED", "Purchase could not be started.", 500);
  }
  const debit = debitRes.data as {
    status: string;
    transaction_status?: string;
    balance?: string;
  };

  if (debit.status === "insufficient_funds") {
    return jsonResponse({
      error: "INSUFFICIENT_FUNDS",
      message: "Wallet balance is too low.",
      reference,
      balance: debit.balance,
    }, 402);
  }

  const callbackUrl =
    `${Deno.env.get("SUPABASE_URL")}/functions/v1/provider-callback`;
  const detailTable = serviceType === "data"
    ? "data_transactions"
    : "airtime_transactions";

  // --- Duplicate intent: never order twice; reconcile what exists. ---
  if (debit.status === "duplicate") {
    const txRes = await db
      .from("transactions")
      .select("status")
      .eq("reference", reference)
      .maybeSingle();
    const txStatus = txRes.data?.status ?? "pending";
    if (txStatus !== "pending") {
      return jsonResponse({
        reference,
        status: txStatus,
        balance: await walletBalance(db, user.id),
        duplicate: true,
      });
    }
    const found = await pollOrder(provider, reference);
    if (found.state === "completed") {
      await settle(db, reference, true, provider.code);
      return jsonResponse({
        reference,
        status: "successful",
        balance: await walletBalance(db, user.id),
        duplicate: true,
      });
    }
    if (found.state === "failed" || found.state === "not_found") {
      await settle(db, reference, false, provider.code);
      return jsonResponse({
        reference,
        status: "failed",
        refunded: true,
        balance: await walletBalance(db, user.id),
        duplicate: true,
      });
    }
    return jsonResponse({
      reference,
      status: "processing",
      balance: await walletBalance(db, user.id),
      duplicate: true,
    }, 202);
  }

  // --- New purchase: record the detail row, then order. --------------
  const txRes = await db
    .from("transactions")
    .select("id")
    .eq("reference", reference)
    .maybeSingle();
  const transactionId = txRes.data?.id as string | undefined;

  if (transactionId) {
    const detail = serviceType === "data"
      ? {
        transaction_id: transactionId,
        network,
        phone,
        plan_id: plan!.id,
        plan_name: plan!.name,
        amount,
      }
      : { transaction_id: transactionId, network, phone, amount };
    const ins = await db.from(detailTable).insert(detail);
    if (ins.error) console.error("detail insert failed", ins.error);
  }

  let order: ProviderOrder | null = null;
  let orderError: unknown = null;
  try {
    order = serviceType === "data"
      ? await provider.buyData({
        network,
        planCode: plan!.provider_plan_code,
        phone,
        requestId: reference,
        callbackUrl,
      })
      : await provider.buyAirtime({
        network,
        amount,
        phone,
        requestId: reference,
        callbackUrl,
      });
  } catch (err) {
    orderError = err;
    console.error("provider order call failed", err);
  }

  const recordOrder = async (o: ProviderOrder) => {
    if (!transactionId || !o.orderId) return;
    const upd = await db
      .from(detailTable)
      .update({
        provider_order_id: o.orderId,
        provider_status: o.statusText ?? o.statusCode,
      })
      .eq("transaction_id", transactionId);
    if (upd.error) console.error("detail order update failed", upd.error);
  };

  // Transport error: the order may or may not have landed. Ask the
  // provider before deciding anything about the user's money.
  if (!order) {
    let found: ProviderOrder;
    try {
      found = await provider.queryOrder(reference);
    } catch (err) {
      console.error("provider query after order error failed", err);
      return jsonResponse({
        reference,
        status: "processing",
        message:
          "Your order is being confirmed. Check History shortly — you will not be charged for a failed delivery.",
        balance: await walletBalance(db, user.id),
      }, 202);
    }
    if (found.state === "not_found") {
      await settle(db, reference, false, provider.code);
      return jsonResponse({
        reference,
        status: "failed",
        refunded: true,
        message: "The order could not be placed. Your wallet was refunded.",
        balance: await walletBalance(db, user.id),
      });
    }
    order = found;
  }

  if (order.orderId) await recordOrder(order);

  if (order.state === "completed") {
    await settle(db, reference, true, provider.code);
    return jsonResponse({
      reference,
      status: "successful",
      provider_order_id: order.orderId,
      balance: await walletBalance(db, user.id),
    });
  }

  if (order.state === "failed" || order.state === "not_found") {
    await settle(db, reference, false, provider.code);
    return jsonResponse({
      reference,
      status: "failed",
      refunded: true,
      message: order.statusCode === "401"
        ? "The service is temporarily unavailable. Your wallet was refunded."
        : "Delivery failed. Your wallet was refunded in full.",
      provider_status: order.statusText,
      balance: await walletBalance(db, user.id),
    });
  }

  // Processing: brief poll, then settle or hand over to the callback.
  const final = await pollOrder(provider, reference);
  if (final.orderId) await recordOrder(final);
  if (final.state === "completed") {
    await settle(db, reference, true, provider.code);
    return jsonResponse({
      reference,
      status: "successful",
      provider_order_id: final.orderId,
      balance: await walletBalance(db, user.id),
    });
  }
  if (final.state === "failed" || final.state === "not_found") {
    await settle(db, reference, false, provider.code);
    return jsonResponse({
      reference,
      status: "failed",
      refunded: true,
      message: "Delivery failed. Your wallet was refunded in full.",
      provider_status: final.statusText,
      balance: await walletBalance(db, user.id),
    });
  }
  return jsonResponse({
    reference,
    status: "processing",
    message:
      "Your order is being delivered. Its final status will appear in History.",
    balance: await walletBalance(db, user.id),
  }, 202);
});
