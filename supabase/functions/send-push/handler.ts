import {
  classifyFcmError,
  isUuid,
  normalizePushData,
  verifyInternalPushHeaders,
} from "./phase_push.ts";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export type EventType =
  | "contact_request"
  | "contact_response"
  | "message"
  | "negotiation"
  | "purchase"
  | "visit_request"
  | "phase_proposal";

type RestRow = Record<string, unknown>;

export interface SendPushDeps {
  getEnv: (name: string) => string | undefined;
  fetchFn?: typeof fetch;
  getGoogleTokenFn?: (serviceAccount: {
    client_email: string;
    private_key: string;
  }) => Promise<string>;
}

function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function encodeJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function pemBytes(pem: string): ArrayBuffer {
  const base64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s/g, "");
  const binary = atob(base64);
  const bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
  return bytes.buffer as ArrayBuffer;
}

async function defaultGetGoogleAccessToken(
  fetchFn: typeof fetch,
  serviceAccount: {
    client_email: string;
    private_key: string;
  },
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encodeJson({ alg: "RS256", typ: "JWT" })}.${encodeJson({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemBytes(serviceAccount.private_key.replace(/\\n/g, "\n")),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const assertion = `${unsigned}.${base64Url(new Uint8Array(signature))}`;
  const response = await fetchFn("https://oauth2.googleapis.com/token", {
    signal: AbortSignal.timeout(15000),
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("No se pudo autorizar el envío a FCM.");
  const result = await response.json();
  return result.access_token as string;
}

function restHeaders(serviceKey: string) {
  return {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
    "Content-Type": "application/json",
  };
}

async function tokenHash(token: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export function createSendPushHandler(deps: SendPushDeps) {
  const fetchFn = deps.fetchFn ?? fetch;
  const getToken = deps.getGoogleTokenFn ??
    ((sa) => defaultGetGoogleAccessToken(fetchFn, sa));

  async function getRows(
    supabaseUrl: string,
    serviceKey: string,
    resource: string,
  ): Promise<RestRow[]> {
    const response = await fetchFn(`${supabaseUrl}/rest/v1/${resource}`, {
      headers: restHeaders(serviceKey),
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error(`Consulta interna fallida: ${response.status}`);
    return await response.json() as RestRow[];
  }

  async function deliver(
    accessToken: string,
    projectId: string,
    token: string,
    _title: string,
    _body: string,
    data: Record<string, string>,
  ): Promise<Response> {
    return await fetchFn(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        signal: AbortSignal.timeout(15000),
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            // El detalle comercial solo se consulta dentro de la sesión autorizada.
            notification: {
              title: "Novedad en AGRO+",
              body: "Abre AGRO+ para consultar tus notificaciones.",
            },
            android: {
              notification: {
                ...(data.event_id ? { tag: data.event_id } : {}),
                channel_id: "agro_updates",
                icon: "ic_stat_agro",
                color: "#2E7D32",
                visibility: "PRIVATE",
              },
            },
            data,
          },
        }),
      },
    );
  }

  async function postRpc(
    supabaseUrl: string,
    serviceKey: string,
    name: string,
    body: Record<string, unknown>,
  ): Promise<Response> {
    return await fetchFn(supabaseUrl + "/rest/v1/rpc/" + name, {
      method: "POST",
      headers: restHeaders(serviceKey),
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
  }

  return async (request: Request): Promise<Response> => {
    if (request.method === "OPTIONS") {
      return new Response("ok", { headers: corsHeaders });
    }
    if (request.method !== "POST") return jsonResponse(405, { error: "Metodo no permitido." });

    const supabaseUrl = deps.getEnv("SUPABASE_URL");
    const anonKey = deps.getEnv("SUPABASE_ANON_KEY") ?? deps.getEnv("SUPABASE_PUBLISHABLE_KEY");
    const serviceKey = deps.getEnv("SUPABASE_SERVICE_ROLE_KEY");
    const serviceAccountJson = deps.getEnv("FCM_SERVICE_ACCOUNT_JSON");
    const internalSecret = deps.getEnv("AGRO_PHASE_PUSH_INTERNAL_SECRET");
    if (!supabaseUrl || !anonKey || !serviceKey || !serviceAccountJson) {
      return jsonResponse(503, { error: "La funcion de avisos aun no esta configurada." });
    }

    let payload: {
      event_type?: EventType;
      reference_id?: string;
      contract?: string;
      queue_id?: string;
      delivery_key?: string;
    };
    try {
      payload = await request.json();
    } catch {
      return jsonResponse(400, { error: "Cuerpo JSON invalido." });
    }
    if (!payload || typeof payload !== "object") return jsonResponse(400, { error: "Evento de aviso no valido." });
    const eventType = payload.event_type;

    // Flujo interno exclusivo y auditable para propuestas de fase (FASE-05.2).
    // Compatible con verify_jwt=true en Gateway (Bearer anon JWT sin sesión de usuario);
    // autentica estrictamente por HMAC-SHA256 interno y no acepta sesiones ni suplantaciones.
    if (eventType === "phase_proposal") {
      const internalAuth = await verifyInternalPushHeaders(request.headers, payload, internalSecret);
      if (!internalAuth.ok) {
        return jsonResponse(internalAuth.status, { error: internalAuth.error });
      }
      const queueId = payload.queue_id!;
      const deliveryKey = payload.delivery_key!;

      try {
        const claim = await postRpc(supabaseUrl, serviceKey, "fase052_autorizar_push", {
          p_id_cola: queueId,
          p_clave_entrega: deliveryKey,
          p_actor_interno: internalAuth.actor,
        });
        const decision = await claim.json();
        if (!claim.ok) {
          if (decision?.code === "PGRST202") return jsonResponse(503, { error: "Contrato fase052 pendiente." });
          throw new Error(`No se pudo autorizar el push de fase: ${claim.status}`);
        }
        if (decision.autorizado !== true) {
          return jsonResponse(200, { sent: 0, state: decision.estado ?? "ignored" });
        }

        const recipientId = String(decision.recipient_id ?? "");
        if (!isUuid(recipientId)) {
          return jsonResponse(200, { sent: 0, state: "invalid_recipient" });
        }

        const title = String(decision.title ?? "Propuesta de cambio de fase");
        const body = String(decision.body ?? "Abre Agro+ para revisar la propuesta de cambio de fase.");
        const data = normalizePushData(decision.data);
        data.recipient_id = recipientId;

        const tokenRows = await getRows(
          supabaseUrl,
          serviceKey,
          `dispositivos_fcm?id_usuario=eq.${encodeURIComponent(recipientId)}&select=token`,
        );
        if (tokenRows.length === 0) {
          await postRpc(supabaseUrl, serviceKey, "fase052_cerrar_envio_push", {
            p_id_cola: queueId,
            p_clave_entrega: deliveryKey,
            p_enviados: 0,
            p_fallos_temporales: 0,
            p_tokens_invalidos: 0,
            p_detalle: "sin_dispositivos",
          });
          return jsonResponse(200, { sent: 0, skipped: "no_devices" });
        }

        const serviceAccount = JSON.parse(serviceAccountJson);
        const projectId = deps.getEnv("FCM_PROJECT_ID") ?? serviceAccount.project_id;
        if (!projectId) return jsonResponse(503, { error: "Falta el ID del proyecto Firebase." });
        const googleToken = await getToken(serviceAccount);
        const tokens = [...new Set(tokenRows.map((row) => String(row.token)).filter(Boolean))];

        const outcomes = await Promise.allSettled(tokens.map(async (token) => {
          const hash = await tokenHash(token);
          const reservation = await postRpc(supabaseUrl, serviceKey, "fase052_reservar_dispositivo_push", {
            p_id_cola: queueId,
            p_hash: hash,
          });
          if (!reservation.ok) throw new Error("No se pudo reservar dispositivo fase052.");
          const resState = await reservation.json();
          if (resState.estado === "aceptado") return "already_sent";
          if (resState.estado === "token_invalido") return "invalid_token";
          if (resState.estado === "agotado") return "permanent_failure";
          if (resState.estado !== "reservado" || typeof resState.intento !== "string") {
            throw new Error("El dispositivo fase052 esta ocupado.");
          }

          const attempt = resState.intento;
          let outcome: "enviado" | "fallo_temporal" | "token_invalido" | "permanente" = "fallo_temporal";
          let detail = "";
          let retryAfterMs = 0;

          try {
            for (let retry = 0; retry < 3; retry++) {
              try {
                const response = await deliver(googleToken, projectId, token, title, body, data);
                if (response.ok) {
                  outcome = "enviado";
                  detail = "";
                  break;
                }
                const errText = await response.text();
                detail = `FCM ${response.status}: ${errText.slice(0, 200)}`;
                const failureKind = classifyFcmError(response.status, errText);
                if (failureKind === "invalid_token") {
                  outcome = "token_invalido";
                  break;
                }
                if (failureKind === "permanent") {
                  outcome = "permanente";
                  break;
                }
                const retryAfter = response.headers.get("Retry-After");
                retryAfterMs = retryAfter === null ? 0 : /^\d+$/.test(retryAfter)
                  ? Number(retryAfter) * 1000 : Math.max(0, Date.parse(retryAfter) - Date.now());
                if (retryAfterMs > 20000) break;
              } catch (err) {
                detail = err instanceof Error ? err.message.slice(0, 200) : "network_error";
              }
              if (retry < 2) {
                await new Promise((resolve) => setTimeout(
                  resolve,
                  Math.max(retryAfterMs || 0, 1000 * (2 ** retry)) + Math.random() * 250,
                ));
              }
            }
          } finally {
            const fin = await postRpc(supabaseUrl, serviceKey, "fase052_finalizar_dispositivo_push", {
              p_id_cola: queueId,
              p_hash: hash,
              p_intento: attempt,
              p_resultado: outcome,
              p_token_invalido: outcome === "token_invalido" ? token : null,
              p_error: detail || null,
            });
            if (!fin.ok || await fin.json() !== true) {
              throw new Error("No se pudo confirmar dispositivo fase052.");
            }
          }
          return outcome;
        }));

        const sent = outcomes.filter((o) =>
          o.status === "fulfilled" && (o.value === "enviado" || o.value === "already_sent")
        ).length;
        const invalid = outcomes.filter((o) =>
          o.status === "fulfilled" && (o.value === "token_invalido" || o.value === "invalid_token")
        ).length;
        const tempFailed = outcomes.filter((o) =>
          o.status === "rejected" || (o.status === "fulfilled" && o.value === "fallo_temporal")
        ).length;

        await postRpc(supabaseUrl, serviceKey, "fase052_cerrar_envio_push", {
          p_id_cola: queueId,
          p_clave_entrega: deliveryKey,
          p_enviados: sent,
          p_fallos_temporales: tempFailed,
          p_tokens_invalidos: invalid,
          p_detalle: tempFailed > 0 ? "fallo_temporal_fcm" : null,
        });

        if (tempFailed > 0 && sent === 0) {
          return jsonResponse(503, { sent, invalid, failed: tempFailed, attempted: tokens.length });
        }
        return jsonResponse(200, { sent, invalid, failed: tempFailed, attempted: tokens.length });
      } catch (error) {
        console.error("Error enviando aviso push de fase:", error);
        return jsonResponse(500, { error: "No se pudo procesar el push de fase." });
      }
    }

    // Bloquear cabeceras internas en eventos de usuario (chat, negociaciones, pedidos y visitas).
    if (request.headers.has("x-agro-internal-actor") || request.headers.has("x-agro-internal-signature")) {
      return jsonResponse(403, { error: "Cabecera interna no permitida en eventos de usuario." });
    }

    const authorization = request.headers.get("Authorization");
    if (!authorization) return jsonResponse(401, { error: "Sesion requerida." });
    const authResponse = await fetchFn(`${supabaseUrl}/auth/v1/user`, {
      signal: AbortSignal.timeout(15000),
      headers: { apikey: anonKey, Authorization: authorization },
    });
    if (!authResponse.ok) return jsonResponse(401, { error: "Sesion no valida." });
    const caller = await authResponse.json();

    const referenceId = payload.reference_id;
    if (typeof referenceId !== "string" || !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(referenceId) ||
        !["contact_request", "contact_response", "message", "negotiation", "purchase", "visit_request"].includes(eventType ?? "")) {
      return jsonResponse(400, { error: "Evento de aviso no valido." });
    }

    try {
      let recipientId = "";
      let deliveryReference = referenceId;
      let title = "";
      let body = "";
      let data: Record<string, string>;
      // El identificador del actor viene de Auth, nunca del cuerpo de la solicitud.
      // Conserva íntegramente el comportamiento remoto v16 (incluido visit_request).
      const commercial = eventType === "negotiation" || eventType === "purchase" || eventType === "visit_request";
      const claim = await postRpc(supabaseUrl, serviceKey,
        eventType === "visit_request" ? "rec06_autorizar_push" : commercial ? "chat06_autorizar_push" : "chat05_autorizar_push_v2",
        { p_actor: caller.id, p_evento: eventType, p_referencia: referenceId });
      const decision = await claim.json();
      if (claim.ok) {
        if (decision.duplicado === true) return jsonResponse(200, { sent: 0 });
        recipientId = String(decision.receptor);
        if (decision.delivery_reference) deliveryReference = String(decision.delivery_reference);
        title = String(decision.titulo);
        body = "Abre Agro+ para consultar la novedad.";
        data = { kind: eventType!, event_id: `${eventType}:${referenceId}` };
        if (decision.chat_id) data.chat_id = String(decision.chat_id);
        data.event_id = eventType + ":" + deliveryReference;
        if (decision.request_id) data.request_id = String(decision.request_id);
        if (decision.purchase_id) data.purchase_id = String(decision.purchase_id);
        if (decision.negotiation_id) data.negotiation_id = String(decision.negotiation_id);
        if (decision.visit_request_id) data.visit_request_id = String(decision.visit_request_id);
      } else if (decision.code !== "PGRST202" || payload.contract === "chat05" || commercial) {
        if (decision.code === "42501") return jsonResponse(403, { error: "Evento no autorizado." });
        if (decision.code === "PGRST202") return jsonResponse(503, { error: "Contrato de avisos pendiente." });
        throw new Error(`No se pudo reclamar el aviso: ${claim.status}`);
      } else if (eventType === "contact_request" || eventType === "contact_response") {
        // Compatibilidad únicamente mientras la firma nueva aún no exista.
        const requests = await getRows(
          supabaseUrl,
          serviceKey,
          `solicitudes_contacto?id_solicitud=eq.${encodeURIComponent(referenceId)}&select=id_comprador,id_producto,estado_solicitud`,
        );
        const contactRequest = requests[0];
        if (!contactRequest) return jsonResponse(404, { error: "Solicitud no encontrada." });
        const products = await getRows(
          supabaseUrl,
          serviceKey,
          `productos?id_producto=eq.${encodeURIComponent(String(contactRequest.id_producto))}&select=id_productor`,
        );
        const product = products[0];
        if (!product) return jsonResponse(404, { error: "Producto no encontrado." });
        const buyerId = String(contactRequest.id_comprador);
        const producerId = String(product.id_productor);
        if (eventType === "contact_request") {
          if (caller.id !== buyerId || contactRequest.estado_solicitud !== "pendiente") {
            return jsonResponse(403, { error: "No puedes emitir este aviso." });
          }
          recipientId = producerId;
          title = "Nueva solicitud de producto";
          body = "Abre Agro+ para consultar la novedad.";
        } else {
          if (caller.id !== producerId || contactRequest.estado_solicitud === "pendiente") {
            return jsonResponse(403, { error: "No puedes emitir este aviso." });
          }
          recipientId = buyerId;
          title = contactRequest.estado_solicitud === "aceptada"
            ? "Aceptaron tu solicitud"
            : "Respondieron tu solicitud";
          body = "Abre Agro+ para consultar la novedad.";
        }
        data = { kind: eventType, request_id: referenceId };
      } else {
        const messages = await getRows(
          supabaseUrl,
          serviceKey,
          `mensajes?id_mensaje=eq.${encodeURIComponent(referenceId)}&select=id_remitente,id_chat`,
        );
        const message = messages[0];
        if (!message) return jsonResponse(404, { error: "Mensaje no encontrado." });
        if (String(message.id_remitente) !== String(caller.id)) {
          return jsonResponse(403, { error: "No puedes emitir este aviso." });
        }
        const chats = await getRows(
          supabaseUrl,
          serviceKey,
          `chats_negociacion?id_chat=eq.${encodeURIComponent(String(message.id_chat))}&select=id_comprador,id_producto`,
        );
        const chat = chats[0];
        if (!chat) return jsonResponse(404, { error: "Chat no encontrado." });
        const products = await getRows(
          supabaseUrl,
          serviceKey,
          `productos?id_producto=eq.${encodeURIComponent(String(chat.id_producto))}&select=id_productor`,
        );
        const product = products[0];
        if (!product) return jsonResponse(404, { error: "Producto no encontrado." });
        const buyerId = String(chat.id_comprador);
        const producerId = String(product.id_productor);
        if (caller.id === buyerId) recipientId = producerId;
        else if (caller.id === producerId) recipientId = buyerId;
        else return jsonResponse(403, { error: "No eres participante de este chat." });
        title = "Nuevo mensaje en Agro+";
        body = "Abre Agro+ para consultar la novedad.";
        data = { kind: "message", chat_id: String(message.id_chat) };
      }

      if (!recipientId || recipientId === String(caller.id)) {
        return jsonResponse(200, { sent: 0 });
      }
      data.recipient_id = recipientId;
      const tokenRows = await getRows(
        supabaseUrl,
        serviceKey,
        `dispositivos_fcm?id_usuario=eq.${encodeURIComponent(recipientId)}&select=token`,
      );
      if (tokenRows.length === 0) return jsonResponse(200, { sent: 0 });

      const serviceAccount = JSON.parse(serviceAccountJson);
      const projectId = deps.getEnv("FCM_PROJECT_ID") ?? serviceAccount.project_id;
      if (!projectId) return jsonResponse(503, { error: "Falta el ID del proyecto Firebase." });
      const googleToken = await getToken(serviceAccount);
      const tokens = [...new Set(tokenRows.map((row) => String(row.token)))];
      const outcomes = await Promise.allSettled(tokens.map(async (token) => {
        const hash = await tokenHash(token);
        const base = { p_evento: eventType, p_referencia: deliveryReference, p_hash: hash };
        const reservation = await postRpc(supabaseUrl, serviceKey, "chat05_reservar_dispositivo_v2", base);
        if (!reservation.ok) throw new Error("No se pudo reservar el envio.");
        const reservationState = await reservation.json();
        if (reservationState.estado === "aceptado") return "already_sent";
        if (reservationState.estado !== "reservado" || typeof reservationState.intento !== "string") {
          throw new Error("El envio esta siendo procesado.");
        }
        const attempt = reservationState.intento;
        let retryAfterMs = 0;
        let accepted = false;
        try {
          for (let retry = 0; retry < 3; retry++) {
            try {
              const response = await deliver(googleToken, projectId, token, title, body, data);
              if (response.ok) {
                accepted = true;
                break;
              }
              if (response.status !== 429 && response.status < 500) break;
              const retryAfter = response.headers.get("Retry-After");
              retryAfterMs = retryAfter === null ? 0 : /^\d+$/.test(retryAfter)
                ? Number(retryAfter) * 1000 : Math.max(0, Date.parse(retryAfter) - Date.now());
              // No prolongar una invocacion mas alla de la reserva por dispositivo.
              // Un Retry-After largo deja la entrega pendiente para otra invocacion.
              if (retryAfterMs > 20000) break;
            } catch (_) {
              // Una desconexion se vuelve a intentar con la misma etiqueta de Android.
            }
            if (retry < 2) await new Promise((resolve) => setTimeout(resolve,
              Math.max(retryAfterMs || 0, 1000 * (2 ** retry)) + Math.random() * 250));
          }
        } finally {
          const confirmation = await postRpc(supabaseUrl, serviceKey, "chat05_finalizar_dispositivo_v2", {
            ...base,
            p_intento: attempt,
            p_aceptado: accepted,
          });
          if (!confirmation.ok || await confirmation.json() !== true) {
            throw new Error("No se pudo confirmar el estado del envio.");
          }
        }
        return accepted ? "accepted" : "failed";
      }));
      const sent = outcomes.filter((outcome) => outcome.status === "fulfilled" && outcome.value === "accepted").length;
      const failed = outcomes.filter((outcome) => outcome.status === "rejected" ||
        (outcome.status === "fulfilled" && outcome.value === "failed")).length;
      if (failed > 0) return jsonResponse(503, { sent, failed, attempted: tokens.length });
      return jsonResponse(200, { sent, attempted: tokens.length });
    } catch (error) {
      console.error("Error enviando aviso push:", error);
      return jsonResponse(500, { error: "No se pudo enviar el aviso." });
    }
  };
}
