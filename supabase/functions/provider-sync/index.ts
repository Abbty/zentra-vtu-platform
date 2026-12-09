// provider-sync/index.ts — Zentra Edge Function: sync the data-plan
// catalogue from our VTU providers into public.data_plans.
//
// POST /functions/v1/provider-sync   (Authorization: Bearer <admin JWT>)
//   Body (optional JSON): { "provider": "clubkonnect" | "bilalsadasub" | "mzdata" }
//   No body (or no provider field) syncs every CONFIGURED provider —
//   that is what the admin dashboard's Sync button does.
//
// What it does, per provider:
//   1. Fetches the provider's live plan list.
//   2. Upserts one data_plans row per product: cost_price = what the
//      provider charges Zentra, price = cost + data_markup_percent
//      from system_settings, rounded to the nearest ₦5. Re-running is
//      safe: rows match on (provider_id, network, provider_plan_code).
//   3. Returns per-network counts. Nothing is invented: if a provider
//      call fails, that provider's catalogue is left untouched and the
//      failure is reported in its result entry.
//
// Providers:
//   - clubkonnect (Phase 7): APIDatabundlePlansV3 on
//     nellobytesystems.com, keyed by our UserID, no secret needed.
//   - bilalsadasub (Phase 7B): GET /api/v1/plans/data on
//     bilalsadasub.com with the BILALSADA_API_KEY token; the `amount`
//     returned is the price for OUR account tier.
//   - mzdata (Phase 7C): GET /api/v1/developer/data/plans on
//     api.mzdata.org with the MZ_API_KEY secret in the X-API-Key
//     header; the `price` returned is our reseller price. MZ's
//     catalogue contains ghost rows (listed but not purchasable —
//     an Airtel 3.2GB at ₦60 failed live on 2026-12-09), so plans
//     priced under ₦50/GB are skipped as data errors.
//
// Deploy: Verify JWT ON. ADMIN-ONLY (Phase 8): the caller must have an
// active row in admin_users (checked with the service-role client).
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

type Db = ReturnType<typeof createClient>;

interface SyncResult {
  configured: boolean;
  plans_synced?: number;
  by_network?: Record<string, number>;
  skipped_ghosts?: number;
  error?: string;
}

/** Selling price: cost + markup %, rounded to the nearest ₦5. */
function sellingPrice(cost: number, markupPercent: number): number {
  const raw = cost * (1 + markupPercent / 100);
  return Math.max(5, Math.round(raw / 5) * 5);
}

async function providerIdFor(db: Db, code: string): Promise<string | null> {
  const res = await db
    .from("service_providers")
    .select("id")
    .eq("code", code)
    .maybeSingle();
  if (res.error || !res.data) return null;
  return res.data.id as string;
}

async function upsertPlans(
  db: Db,
  rows: Array<Record<string, unknown>>,
): Promise<boolean> {
  const res = await db
    .from("data_plans")
    .upsert(rows, { onConflict: "provider_id,network,provider_plan_code" });
  if (res.error) {
    console.error("data_plans upsert failed", res.error);
    return false;
  }
  return true;
}

// --- ClubKonnect -------------------------------------------------------
// Plan-list keys -> Zentra network codes.
const CK_NETWORK_MAP: Record<string, string> = {
  "MTN": "MTN",
  "Glo": "GLO",
  "m_9mobile": "9MOBILE",
  "t2mobile": "9MOBILE",
  "Airtel": "AIRTEL",
};

/** "1 GB - 3 days (SME Data)" -> 3 ; "500MB - Weekly" -> 7 ;
 *  "1GB - Monthly" -> 30 ; otherwise null. */
function parseValidityDays(name: string): number | null {
  const days = name.match(/(\d+)\s*days?\b/i);
  if (days) return parseInt(days[1], 10);
  if (/weekly/i.test(name)) return 7;
  if (/monthly/i.test(name)) return 30;
  if (/daily|1\s*day/i.test(name)) return 1;
  return null;
}

async function syncClubKonnect(
  db: Db,
  markupPercent: number,
): Promise<SyncResult> {
  const userId = Deno.env.get("CLUBKONNECT_USER_ID");
  if (!userId) return { configured: false };

  const providerId = await providerIdFor(db, "clubkonnect");
  if (!providerId) return { configured: true, error: "PROVIDER_ROW_MISSING" };

  let payload: Record<string, unknown> | null = null;
  try {
    const res = await fetch(
      "https://www.nellobytesystems.com/APIDatabundlePlansV3.asp" +
        `?UserID=${encodeURIComponent(userId)}`,
    );
    payload = await res.json().catch(() => null);
    if (!res.ok || !payload) throw new Error(`HTTP ${res.status}`);
  } catch (err) {
    console.error("ClubKonnect plan fetch failed", err);
    return { configured: true, error: "PROVIDER_UNREACHABLE" };
  }

  const networks = (payload.MOBILE_NETWORK ?? {}) as Record<
    string,
    Array<{ ID?: string; PRODUCT?: Array<Record<string, string>> }>
  >;

  const rows: Array<Record<string, unknown>> = [];
  const counts: Record<string, number> = {};
  for (const [rawNetwork, groups] of Object.entries(networks)) {
    const network = CK_NETWORK_MAP[rawNetwork];
    if (!network || !Array.isArray(groups)) continue;
    for (const group of groups) {
      for (const p of group.PRODUCT ?? []) {
        const cost = Number(p.PRODUCT_AMOUNT);
        const code = p.PRODUCT_CODE;
        const name = (p.PRODUCT_NAME ?? "").replace(/\s+/g, " ").trim();
        if (!code || !name || !Number.isFinite(cost) || cost <= 0) continue;
        const sizeMb = Math.round(Number(p.PRODUCT_ID) || 0) || null;
        rows.push({
          provider_id: providerId,
          provider_plan_code: code,
          network,
          name,
          plan_type: p.DATA_TYPE ?? null,
          size_mb: sizeMb,
          cost_price: cost,
          price: sellingPrice(cost, markupPercent),
          validity_days: parseValidityDays(name),
          is_active: true,
        });
        counts[network] = (counts[network] ?? 0) + 1;
      }
    }
  }

  if (rows.length === 0) {
    return { configured: true, error: "NO_PLANS_RETURNED" };
  }
  if (!(await upsertPlans(db, rows))) {
    return { configured: true, error: "SYNC_FAILED" };
  }
  return { configured: true, plans_synced: rows.length, by_network: counts };
}

// --- Bilalsadasub ------------------------------------------------------
// Catalogue names -> Zentra network codes (their API uses 9MOBILE;
// the dashboard calls the same network T2).
const BS_NETWORK_MAP: Record<string, string> = {
  "MTN": "MTN",
  "AIRTEL": "AIRTEL",
  "GLO": "GLO",
  "9MOBILE": "9MOBILE",
  "T2": "9MOBILE",
};

/** "500MB" -> 500 ; "1GB" -> 1024 ; "1.1GB" -> 1126 ; else null. */
function parseSizeMb(planName: string): number | null {
  const m = planName.trim().match(/^([\d.]+)\s*(MB|GB)$/i);
  if (!m) return null;
  const n = Number(m[1]);
  if (!Number.isFinite(n) || n <= 0) return null;
  return m[2].toUpperCase() === "GB" ? Math.round(n * 1024) : Math.round(n);
}

/** "7 days" -> 7 ; "30 days" -> 30 ; "Monthly" -> 30 ; else null. */
function parseBsValidityDays(planDay: string): number | null {
  const days = planDay.match(/(\d+)\s*days?\b/i);
  if (days) return parseInt(days[1], 10);
  if (/monthly/i.test(planDay)) return 30;
  if (/weekly/i.test(planDay)) return 7;
  return null;
}

async function syncBilalsada(
  db: Db,
  markupPercent: number,
): Promise<SyncResult> {
  const apiKey = Deno.env.get("BILALSADA_API_KEY");
  if (!apiKey) return { configured: false };

  const providerId = await providerIdFor(db, "bilalsadasub");
  if (!providerId) return { configured: true, error: "PROVIDER_ROW_MISSING" };

  let payload: Record<string, unknown> | null = null;
  try {
    const res = await fetch("https://bilalsadasub.com/api/v1/plans/data", {
      headers: { Authorization: `Token ${apiKey}` },
    });
    payload = await res.json().catch(() => null);
    if (!res.ok || !payload) throw new Error(`HTTP ${res.status}`);
  } catch (err) {
    console.error("Bilalsada plan fetch failed", err);
    return { configured: true, error: "PROVIDER_UNREACHABLE" };
  }

  const plans = Array.isArray(payload.data)
    ? (payload.data as Array<Record<string, unknown>>)
    : [];
  if (payload.status !== "success" || plans.length === 0) {
    return { configured: true, error: "NO_PLANS_RETURNED" };
  }

  const rows: Array<Record<string, unknown>> = [];
  const counts: Record<string, number> = {};
  for (const p of plans) {
    const network = BS_NETWORK_MAP[
      String(p.network ?? "").trim().toUpperCase()
    ];
    const planId = p.plan_id;
    const sizeLabel = String(p.plan_name ?? "").replace(/\s+/g, " ").trim();
    const planType = String(p.plan_type ?? "").replace(/\s+/g, " ").trim();
    const planDay = String(p.plan_day ?? "").replace(/\s+/g, " ").trim();
    const cost = Number(p.amount);
    if (
      !network || planId == null || !sizeLabel ||
      !Number.isFinite(cost) || cost <= 0
    ) {
      continue;
    }
    const name = planDay
      ? `${sizeLabel} ${planType} - ${planDay}`.replace(/\s+/g, " ").trim()
      : `${sizeLabel} ${planType}`.replace(/\s+/g, " ").trim();
    rows.push({
      provider_id: providerId,
      provider_plan_code: String(planId),
      network,
      name,
      plan_type: planType || null,
      size_mb: parseSizeMb(sizeLabel),
      cost_price: cost,
      price: sellingPrice(cost, markupPercent),
      validity_days: parseBsValidityDays(planDay),
      is_active: true,
    });
    counts[network] = (counts[network] ?? 0) + 1;
  }

  if (rows.length === 0) {
    return { configured: true, error: "NO_PLANS_RETURNED" };
  }
  if (!(await upsertPlans(db, rows))) {
    return { configured: true, error: "SYNC_FAILED" };
  }
  return { configured: true, plans_synced: rows.length, by_network: counts };
}

// --- MZ DATA -----------------------------------------------------------
// Catalogue networks -> Zentra network codes (MZ lists no 9mobile).
const MZ_NETWORK_MAP: Record<string, string> = {
  "MTN": "MTN",
  "GLO": "GLO",
  "AIRTEL": "AIRTEL",
  "9MOBILE": "9MOBILE",
};

/** First size token in a label: "3.2 GB 3Days" -> { label: "3.2GB",
 *  sizeMb: 3277 } ; "500MB Share" -> { label: "500MB", sizeMb: 500 }. */
function parseMzSize(label: string): { label: string; sizeMb: number } | null {
  const m = label.match(/([\d.]+)\s*(MB|GB)/i);
  if (!m) return null;
  const n = Number(m[1]);
  if (!Number.isFinite(n) || n <= 0) return null;
  const unit = m[2].toUpperCase();
  return {
    label: `${m[1]}${unit}`,
    sizeMb: unit === "GB" ? Math.round(n * 1024) : Math.round(n),
  };
}

async function syncMzData(
  db: Db,
  markupPercent: number,
): Promise<SyncResult> {
  const apiKey = Deno.env.get("MZ_API_KEY");
  if (!apiKey) return { configured: false };

  const providerId = await providerIdFor(db, "mzdata");
  if (!providerId) return { configured: true, error: "PROVIDER_ROW_MISSING" };

  let payload: Record<string, unknown> | null = null;
  try {
    const res = await fetch(
      "https://api.mzdata.org/api/v1/developer/data/plans",
      { headers: { "X-API-Key": apiKey } },
    );
    payload = await res.json().catch(() => null);
    if (!res.ok || !payload) throw new Error(`HTTP ${res.status}`);
  } catch (err) {
    console.error("MZ plan fetch failed", err);
    return { configured: true, error: "PROVIDER_UNREACHABLE" };
  }

  const data = (payload.data ?? {}) as Record<string, unknown>;
  const plans = Array.isArray(data.plans)
    ? (data.plans as Array<Record<string, unknown>>)
    : [];
  if (payload.status !== true || plans.length === 0) {
    return { configured: true, error: "NO_PLANS_RETURNED" };
  }

  const rows: Array<Record<string, unknown>> = [];
  const counts: Record<string, number> = {};
  let skippedGhosts = 0;
  for (const p of plans) {
    const network = MZ_NETWORK_MAP[
      String(p.network ?? "").trim().toUpperCase()
    ];
    const planId = p.plan_id;
    const cost = Number(p.price);
    const size = parseMzSize(
      String(p.data_size ?? p.plan_name ?? "").replace(/\s+/g, " ").trim(),
    );
    const validityLabel = String(p.validity ?? "").replace(/\s+/g, " ")
      .trim();
    if (
      !network || planId == null || !size ||
      !Number.isFinite(cost) || cost <= 0
    ) {
      continue;
    }
    // Ghost guard: a real GB costs far more than ₦50. Rows under
    // ₦50/GB are catalogue errors that fail at purchase time
    // (verified live 2026-12-09), so they never reach the shelf.
    if (cost / (size.sizeMb / 1024) < 50) {
      skippedGhosts++;
      continue;
    }
    rows.push({
      provider_id: providerId,
      provider_plan_code: String(planId),
      network,
      name: validityLabel
        ? `${size.label} - ${validityLabel}`
        : size.label,
      plan_type: null,
      size_mb: size.sizeMb,
      cost_price: cost,
      price: sellingPrice(cost, markupPercent),
      validity_days: parseValidityDays(validityLabel),
      is_active: true,
    });
    counts[network] = (counts[network] ?? 0) + 1;
  }

  if (rows.length === 0) {
    return { configured: true, error: "NO_PLANS_RETURNED" };
  }
  if (!(await upsertPlans(db, rows))) {
    return { configured: true, error: "SYNC_FAILED" };
  }
  return {
    configured: true,
    plans_synced: rows.length,
    by_network: counts,
    skipped_ghosts: skippedGhosts,
  };
}

// --- Handler -----------------------------------------------------------

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "METHOD_NOT_ALLOWED" }, 405);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return jsonResponse({ error: "UNAUTHORIZED" }, 401);
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) {
    return jsonResponse({ error: "UNAUTHORIZED" }, 401);
  }

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // Admin gate (Phase 8): caller must be an ACTIVE admin.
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

  // Which provider(s)? An explicit body picks one; no body syncs all.
  let requested: string | null = null;
  try {
    const body = await req.json();
    if (body && typeof body.provider === "string") {
      requested = body.provider;
    }
  } catch {
    // Empty/non-JSON body: sync everything configured.
  }
  if (
    requested !== null && requested !== "clubkonnect" &&
    requested !== "bilalsadasub" && requested !== "mzdata"
  ) {
    return jsonResponse({ ok: false, error: "UNKNOWN_PROVIDER" }, 400);
  }

  // Markup setting (default 10%).
  let markupPercent = 10;
  const setting = await db
    .from("system_settings")
    .select("value")
    .eq("key", "data_markup_percent")
    .maybeSingle();
  if (!setting.error && setting.data?.value != null) {
    const parsed = Number(setting.data.value);
    if (Number.isFinite(parsed) && parsed >= 0) markupPercent = parsed;
  }

  const byProvider: Record<string, SyncResult> = {};
  if (requested === null || requested === "clubkonnect") {
    byProvider.clubkonnect = await syncClubKonnect(db, markupPercent);
  }
  if (requested === null || requested === "bilalsadasub") {
    byProvider.bilalsadasub = await syncBilalsada(db, markupPercent);
  }
  if (requested === null || requested === "mzdata") {
    byProvider.mzdata = await syncMzData(db, markupPercent);
  }

  const results = Object.values(byProvider);
  const anySynced = results.some((r) => (r.plans_synced ?? 0) > 0);
  const total = results.reduce((sum, r) => sum + (r.plans_synced ?? 0), 0);

  return jsonResponse({
    ok: anySynced,
    markup_percent: markupPercent,
    plans_synced: total,
    by_provider: byProvider,
  }, anySynced ? 200 : 502);
});
