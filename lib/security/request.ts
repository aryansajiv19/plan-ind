import { timingSafeEqual } from "node:crypto";
import { previewOrigins, resolveAppOrigin } from "@/lib/app-origin";

export class RequestValidationError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export function equalText(left: string, right: string): boolean {
  const a = Buffer.from(left);
  const b = Buffer.from(right);
  return a.length === b.length && timingSafeEqual(a, b);
}

export function validateMutationRequest(request: Request): void {
  const origin = request.headers.get("origin");
  // The same origin the auth flow uses (lib/app-origin.ts), so the app never
  // signs someone in on one origin and then refuses their requests from it.
  // Its dev-only fallback trusts the Host header, which is fine here: a
  // browser cannot choose the Host it sends to this server, so a cross-site
  // page still arrives with a foreign Origin.
  // On a preview, any of this deployment's own hosts (previewOrigins is the
  // single list); elsewhere, exactly the resolved origin.
  const preview = previewOrigins();
  const allowed = preview.length > 0 ? preview : [resolveAppOrigin({
    host: request.headers.get("x-forwarded-host") ?? request.headers.get("host"),
    forwardedProto: request.headers.get("x-forwarded-proto"),
  })];
  if (!origin || !allowed.includes(origin)) {
    throw new RequestValidationError(403, "Request origin was not accepted.");
  }

  const fetchSite = request.headers.get("sec-fetch-site");
  if (fetchSite === "cross-site") {
    throw new RequestValidationError(403, "Cross-site requests are not accepted.");
  }

  const cookieHeader = request.headers.get("cookie") ?? "";
  const cookieName = process.env.NODE_ENV === "production" ? "__Host-csrf" : "csrf";
  const token = cookieHeader
    .split(";")
    .map((part) => part.trim())
    .find((part) => part.startsWith(`${cookieName}=`))
    ?.slice(cookieName.length + 1);
  const supplied = request.headers.get("x-csrf-token");
  if (!token || !supplied || !equalText(token, supplied)) {
    throw new RequestValidationError(403, "Security token is missing or expired.");
  }
}

export async function readJsonBody(request: Request, maxBytes: number): Promise<unknown> {
  const contentType = request.headers.get("content-type")?.split(";", 1)[0]?.trim();
  if (contentType !== "application/json") {
    throw new RequestValidationError(415, "Content-Type must be application/json.");
  }

  const declaredLength = Number(request.headers.get("content-length"));
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    throw new RequestValidationError(413, "Request body is too large.");
  }

  if (!request.body) throw new RequestValidationError(400, "Request body is required.");
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > maxBytes) {
      await reader.cancel();
      throw new RequestValidationError(413, "Request body is too large.");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    throw new RequestValidationError(400, "Request body must contain valid JSON.");
  }
}

export function plainText(value: unknown, maxLength: number): string {
  if (typeof value !== "string") return "";
  return value
    .normalize("NFC")
    .replace(/[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "")
    .trim()
    .slice(0, maxLength);
}

export function requestError(error: unknown, fallback: string): Response {
  if (error instanceof RequestValidationError) {
    return Response.json({ error: error.message }, { status: error.status });
  }
  // Not the caller's fault (e.g. NEXT_PUBLIC_SITE_URL missing in production
  // makes every mutation fail): say nothing to the client, but never silently.
  console.error("Request handling failed", error instanceof Error ? error.message : String(error));
  return Response.json({ error: fallback }, { status: 500 });
}

/**
 * The key a per-IP limit counts on. IPv4 as it is; IPv6 by its /64, since one
 * home or phone holds a whole /64 and could otherwise mint a fresh bucket per
 * address. An IPv4-mapped address counts as its IPv4. Anything unparseable is
 * kept whole (it can only be stricter than the truth, never looser).
 */
export function rateLimitKey(ip: string): string {
  const bare = ip.trim().toLowerCase().replace(/%.*$/, ""); // drop a zone id
  if (!bare.includes(":")) return bare;
  const mapped = bare.match(/^::ffff:(\d{1,3}(?:\.\d{1,3}){3})$/);
  if (mapped) return mapped[1];
  const [head, tail, extra] = bare.split("::");
  if (extra !== undefined) return bare;
  const left = head ? head.split(":") : [];
  const right = tail ? tail.split(":") : [];
  const missing = 8 - left.length - right.length;
  if (bare.includes("::") ? missing < 1 : missing !== 0) return bare;
  const groups = [...left, ...Array(missing).fill("0"), ...right];
  if (!groups.every((g) => /^[0-9a-f]{1,4}$/.test(g))) return bare;
  return `${groups.slice(0, 4).map((g) => g.replace(/^0+(?=.)/, "")).join(":")}::/64`;
}

