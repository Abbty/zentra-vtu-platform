// provider-callback/index.ts — Zentra Edge Function: ClubKonnect
// delivery callback receiver.
//
// GET /functions/v1/provider-callback?orderid=..&requestid=..
//   &statuscode=..&orderstatus=..&orderremark=..
// Deploy with Verify JWT OFF — ClubKonnect calls this URL (it is the
// CallBackURL sent with every order).
//
// TRUST MODEL: the callback parameters are NEVER trusted for money
// decisions — anyone could call this URL. The callback is only a
// wake-up: we take the request/order id, re-query ClubKonnect
// server-side with our own credentials, and settle from THAT answer.
// Settling is idempotent in the engine, so duplicate callbacks and
// races with the purchase function's own polling are harmless.
import { createClient } from "jsr:@supabase/supabase-js@2";

const CK_BASE = "https://www.nellobytesystems.com";

function classify(statusCode: string | null, statusText: string | null) {
  const code = (statusCode ?? "").trim();
  const text = (statusText ?? "").toUpperCase();
  if (code === "200" || text === "ORDER_COMPLETED") return "completed";
  if (
    code === "100" || code === "201" || code === "202" ||
    text === "ORDER_RECEIVED" || text === "ORDER_PROCESSED" ||
    text === "ORDER_PENDING"
  ) return "processing";
  if (code === "404" || text === "ORDER_NOT_FOUND") return "not_found";
  return "failed";
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  const requestId = url.searchParams.get("requestid");
  const orderId = url.searchParams.get("orderid");

  if (!requestId && !orderId) {
    return new Response("missing order id", { status: 400 });
  }

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // Find the transaction: by our reference (the RequestID we sent),
  // else via the detail rows' provider_order_id.
  let reference: string | null = null;
  let transactionId: string | null = null;

  if (requestId) {
    const tx = await db
      .from("transactions")
      .select("id, reference, status")
      .eq("reference", requestId)
      .maybeSingle();
    if (tx.data) {
      if (tx.data.status !== "pending") {
        return Response.json({ ok: true, note: "already settled" });
      }
      reference = tx.data.reference;
      transactionId = tx.data.id;
    }
  }
  if (!reference && orderId) {
    for (const table of ["airtime_transactions", "data_transactions"]) {
      const detail = await db
        .from(table)
        .select("transaction_id")
        .eq("provider_order_id", orderId)
        .maybeSingle();
      if (detail.data?.transaction_id) {
        const tx = await db
          .from("transactions")
          .select("id, reference, status")
          .eq("id", detail.data.transaction_id)
          .maybeSingle();
        if (tx.data) {
          if (tx.data.status !== "pending") {
            return Response.json({ ok: true, note: "already settled" });
          }
          reference = tx.data.reference;
          transactionId = tx.data.id;
        }
        break;
      }
    }
  }
  if (!reference || !transactionId) {
    return new Response("unknown order", { status: 404 });
  }

  // Re-query the provider with OUR credentials — the source of truth.
  const userId = Deno.env.get("CLUBKONNECT_USER_ID");
  const apiKey = Deno.env.get("CLUBKONNECT_API_KEY");
  if (!userId || !apiKey) {
    return new Response("provider not configured", { status: 500 });
  }
  const qs = new URLSearchParams({
    UserID: userId,
    APIKey: apiKey,
    RequestID: reference,
  });
  let state: string;
  let statusText: string | null = null;
  try {
    const res = await fetch(`${CK_BASE}/APIQueryV1.asp?${qs.toString()}`);
    const body = await res.json().catch(() => null);
    if (!res.ok || !body) throw new Error(`HTTP ${res.status}`);
    statusText = typeof body.orderstatus === "string"
      ? body.orderstatus
      : typeof body.status === "string"
      ? body.status
      : null;
    state = classify(
      body.statuscode != null ? String(body.statuscode) : null,
      statusText,
    );
  } catch (err) {
    console.error("callback re-query failed", err);
    // Leave the transaction pending; a later callback/retry can settle.
    return new Response("query failed", { status: 502 });
  }

  if (state === "processing") {
    return Response.json({ ok: true, note: "still processing" });
  }

  const success = state === "completed";
  const settleRes = await db.rpc("engine_settle_purchase", {
    p_reference: reference,
    p_success: success,
    p_provider: "clubkonnect",
  });
  if (settleRes.error) {
    console.error("callback settle failed", settleRes.error);
    return new Response("settle failed", { status: 500 });
  }

  // Keep the detail row's provider status current.
  for (const table of ["airtime_transactions", "data_transactions"]) {
    await db
      .from(table)
      .update({ provider_status: statusText })
      .eq("transaction_id", transactionId);
  }

  return Response.json({ ok: true, settled: success ? "successful" : "failed" });
});
