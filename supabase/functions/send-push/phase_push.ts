// Helpers puros para autenticar y clasificar envíos push internos de propuestas de fase (FASE-05.2).

export const PHASE_PUSH_ACTOR = "pg_cron_fase025";
export const PHASE_PUSH_MAX_DRIFT_SECONDS = 300;
const UUID_RE = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value);
}

export function hexToBytes(hex: string): Uint8Array | null {
  if (!/^[0-9a-f]+$/i.test(hex) || hex.length % 2 !== 0) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

export function timingSafeEqualBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

export function internalSigningInput(
  timestamp: string,
  nonce: string,
  eventType: string,
  queueId: string,
  deliveryKey: string,
): string {
  return `${timestamp}.${nonce}.${eventType}.${queueId}.${deliveryKey}`;
}

export async function signInternalPush(
  secret: string,
  timestamp: string,
  nonce: string,
  signingPayload: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`${timestamp}.${nonce}.${signingPayload}`),
  );
  return Array.from(new Uint8Array(sig), (b) => b.toString(16).padStart(2, "0")).join("");
}

export async function verifyInternalPushHeaders(
  headers: Headers,
  payload: { event_type?: unknown; queue_id?: unknown; delivery_key?: unknown },
  secret: string | undefined,
  nowSeconds = Math.floor(Date.now() / 1000),
): Promise<{ ok: true; actor: string; nonce: string } | { ok: false; status: number; error: string }> {
  if (!secret || secret.trim().length < 16) {
    return { ok: false, status: 503, error: "Autenticacion interna no configurada." };
  }
  const actor = headers.get("x-agro-internal-actor")?.trim() ?? "";
  const timestamp = headers.get("x-agro-internal-timestamp")?.trim() ?? "";
  const nonce = headers.get("x-agro-internal-nonce")?.trim() ?? "";
  const signature = headers.get("x-agro-internal-signature")?.trim().toLowerCase() ?? "";

  if (actor !== PHASE_PUSH_ACTOR || !/^\d+$/.test(timestamp) || !isUuid(nonce)) {
    return { ok: false, status: 401, error: "Identidad interna no valida." };
  }

  if (
    payload.event_type !== "phase_proposal" ||
    !isUuid(payload.queue_id) ||
    !isUuid(payload.delivery_key)
  ) {
    return { ok: false, status: 400, error: "Referencia de cola invalida." };
  }

  const ts = Number(timestamp);
  if (!Number.isSafeInteger(ts) || Math.abs(nowSeconds - ts) > PHASE_PUSH_MAX_DRIFT_SECONDS) {
    return { ok: false, status: 401, error: "Solicitud interna expirada." };
  }

  const provided = hexToBytes(signature);
  if (!provided) {
    return { ok: false, status: 401, error: "Firma interna malformada." };
  }

  const signingPayload = `phase_proposal.${payload.queue_id}.${payload.delivery_key}`;
  const expectedHex = await signInternalPush(secret, timestamp, nonce, signingPayload);
  const expected = hexToBytes(expectedHex)!;
  if (!timingSafeEqualBytes(provided, expected)) {
    return { ok: false, status: 403, error: "Firma interna no autorizada." };
  }

  return { ok: true, actor, nonce };
}

export function normalizePushData(raw: unknown): Record<string, string> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const result: Record<string, string> = {};
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (v === null || v === undefined) continue;
    result[k] = typeof v === "string" ? v : String(v);
  }
  return result;
}

export type FcmFailureKind = "retry" | "invalid_token" | "permanent";

export function classifyFcmError(status: number, bodyText: string): FcmFailureKind {
  if (status === 429 || status >= 500) return "retry";
  let fcmErrorCode = "";
  let fcmStatus = "";
  let message = bodyText;
  try {
    const parsed = JSON.parse(bodyText) as {
      error?: {
        status?: unknown;
        message?: unknown;
        details?: Array<{ errorCode?: unknown }>;
      };
    };
    const err = parsed?.error;
    if (typeof err?.status === "string") fcmStatus = err.status.toUpperCase();
    if (typeof err?.message === "string") message = err.message;
    if (Array.isArray(err?.details)) {
      const code = err.details.find((d) => typeof d?.errorCode === "string")?.errorCode;
      if (typeof code === "string") fcmErrorCode = code.toUpperCase();
    }
  } catch {
    // Respuesta no JSON de FCM: clasificar por estado HTTP y texto.
  }

  if (
    fcmErrorCode === "UNREGISTERED" ||
    fcmErrorCode === "SENDER_ID_MISMATCH" ||
    (status === 404 && fcmStatus === "NOT_FOUND")
  ) {
    return "invalid_token";
  }

  if (
    status === 400 &&
    (fcmErrorCode === "INVALID_ARGUMENT" || fcmStatus === "INVALID_ARGUMENT") &&
    /registration token|not a valid fcm/i.test(message)
  ) {
    return "invalid_token";
  }

  return "permanent";
}
