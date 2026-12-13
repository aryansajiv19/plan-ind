import { createHash } from "node:crypto";
import { createClient } from "@supabase/supabase-js";
import { resolveAppOrigin } from "@/lib/app-origin";
import { planEmail, type OutboxRow } from "@/lib/notify/email";
import { equalText } from "@/lib/security/request";
import { getSupabaseConfig } from "@/lib/supabase/config";

export const runtime = "nodejs";

// The plan-email drain (migration 104). Called each minute by pg_cron via
// pg_net (migration 105) only when rows are due; never by a browser. Proves
// itself with its own drain secret (not the server-control one: this one
// unlocks member emails, so the two must not share a blast radius), then leases up to 20 rows, sends
// each through Resend and closes it. Unconfigured email answers 503 WITHOUT
// claiming, so rows wait rather than burning their attempts.
const RESEND = "https://api.resend.com/emails/batch";
const BATCH = 100; // Resend's batch cap

async function send(row: OutboxRow, origin: string, apiKey: string, from: string): Promise<string | null> {
  const email = planEmail(row, origin);
  for (let start = 0; start < row.recipients.length; start += BATCH) {
    const to = row.recipients.slice(start, start + BATCH);
    const body = JSON.stringify(to.map((address) => ({ from, to: [address], subject: email.subject, text: email.text, html: email.html })));
    const response = await fetch(RESEND, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
        // An identical retry reuses the key, so Resend sends it once. A chunk
        // whose people or wording changed between tries (someone joined, the
        // close moved) gets a new key instead of a 409 forever.
        "Idempotency-Key": `plan-email-${row.id}-${start}-${createHash("sha256").update(body).digest("hex").slice(0, 16)}`,
      },
      body, // one message per person: nobody sees the others' addresses
      signal: AbortSignal.timeout(8000),
    }).catch((error: unknown) => error);
    if (!(response instanceof Response)) return response instanceof Error ? response.name : "network";
    if (!response.ok) return `resend ${response.status}`;
  }
  return null;
}

export async function POST(request: Request) {
  const headers = { "Cache-Control": "no-store" };
  const secret = process.env.NOTIFY_DRAIN_SECRET;
  const given = request.headers.get("x-drain-secret") ?? "";
  if (!secret || !equalText(given, secret)) return Response.json({ status: "forbidden" }, { status: 403, headers });

  const apiKey = process.env.RESEND_API_KEY;
  const from = process.env.EMAIL_FROM;
  if (!apiKey || !from) return Response.json({ status: "email not configured" }, { status: 503, headers });
  // Before the claim: a misconfigured origin must not burn rows' attempts.
  let origin: string;
  try {
    origin = resolveAppOrigin({ host: request.headers.get("host"), forwardedProto: request.headers.get("x-forwarded-proto") });
  } catch {
    console.error("Plan email drain: no app origin (NEXT_PUBLIC_SITE_URL)");
    return Response.json({ status: "email not configured" }, { status: 503, headers });
  }

  const { url, key } = getSupabaseConfig();
  const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await db.rpc("claim_plan_notifications", { p_secret: secret, p_limit: 20 });
  if (error) {
    console.error("Plan email claim failed", JSON.stringify({ code: error.code }));
    return Response.json({ status: "unavailable" }, { status: 503, headers });
  }

  let sent = 0;
  let failed = 0;
  for (const row of (data ?? []) as OutboxRow[]) {
    const problem = row.recipients.length ? await send(row, origin, apiKey, from) : null;
    const { error: finishError } = await db.rpc("finish_plan_notification", { p_secret: secret, p_id: row.id, p_error: problem });
    if (finishError) console.error("Plan email finish failed", JSON.stringify({ id: row.id, code: finishError.code }));
    if (problem) {
      failed++;
      console.error("Plan email send failed", JSON.stringify({ id: row.id, kind: row.kind, problem }));
    } else sent++;
  }
  return Response.json({ status: "ok", sent, failed }, { headers });
}
