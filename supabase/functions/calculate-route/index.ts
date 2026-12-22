import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type Coordinates = { latitude: number; longitude: number };

function respond(status: number, body: Record<string, unknown>, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json", ...headers },
  });
}

function validCoordinates(value: unknown): value is Coordinates {
  if (!value || typeof value !== "object") return false;
  const point = value as Record<string, unknown>;
  return typeof point.latitude === "number" && Number.isFinite(point.latitude) &&
    point.latitude >= -90 && point.latitude <= 90 &&
    typeof point.longitude === "number" && Number.isFinite(point.longitude) &&
    point.longitude >= -180 && point.longitude <= 180;
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return respond(405, { error: "Método no permitido." });

  const authorization = request.headers.get("Authorization");
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) {
    return respond(401, { error: "Inicia sesion para consultar una ruta." });
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceKey) return respond(503, { error: "El servicio de rutas no esta disponible." });
  let userId: string;
  try {
    const identity = await fetch(supabaseUrl + "/auth/v1/user", {
      headers: { apikey: anonKey, Authorization: authorization },
      signal: AbortSignal.timeout(5000),
    });
    if ([400,401,403].includes(identity.status)) return respond(401, { error: "Inicia sesion para consultar una ruta." });
    if (!identity.ok) return respond(503, { error: "No se pudo verificar la sesion." });
    const user = await identity.json();
    if (typeof user?.id !== "string" || !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(user.id) || user.is_anonymous === true) {
      return respond(401, { error: "Inicia sesion para consultar una ruta." });
    }
    userId = user.id;
  } catch (_) {
    return respond(503, { error: "No se pudo verificar la sesion." });
  }

  let payload: Record<string, unknown>;
  try {
    payload = await request.json();
  } catch {
    return respond(400, { error: "La solicitud no contiene JSON válido." });
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return respond(400, { error: "Las coordenadas de origen o destino no son válidas." });
  }

  const multi = Object.hasOwn(payload, "waypoints");
  const waypoints: Coordinates[] = multi ? payload.waypoints as Coordinates[] : [payload.origin, payload.destination] as Coordinates[];
  if (!Array.isArray(waypoints) || waypoints.length < 2 || waypoints.length > 12 ||
      waypoints.some(point => !validCoordinates(point))) {
    return respond(400, {error: "Selecciona entre 2 y 12 puntos válidos."});
  }
  // Una ubicación puede tener varias visitas: se compacta solo la consulta vial.
  const routingPoints: Coordinates[] = [];
  const sourceIndices: number[] = [];
  const waypointIndices = waypoints.map((point, index) => {
    const previous = routingPoints.at(-1);
    if (!previous || point.latitude !== previous.latitude || point.longitude !== previous.longitude) {
      routingPoints.push(point);
      sourceIndices.push(index);
    }
    return routingPoints.length - 1;
  });
  if (routingPoints.length < 2) {
    return respond(400, {error: "El recorrido necesita al menos dos ubicaciones distintas."});
  }
  const apiKey = Deno.env.get("ORS_API_KEY");
  if (!apiKey) return respond(503, { error: "El servicio de rutas no está configurado." });

  // Un recorrido consume una reserva, conservando el contrato origen/destino anterior.
  // La cuota usa Auth, nunca identificadores suministrados por el cliente.
  try {
    const reservation = await fetch(supabaseUrl + "/rest/v1/rpc/ors01_reservar_consulta", {
      method: "POST",
      headers: { apikey: serviceKey, Authorization: "Bearer " + serviceKey, "Content-Type": "application/json" },
      body: JSON.stringify({ p_usuario: userId }),
      signal: AbortSignal.timeout(5000),
    });
    if (!reservation.ok) return respond(503, { error: "No se pudo verificar el limite de rutas." });
    const quota = await reservation.json();
    if (quota?.allowed === false) {
      const wait = Number.isInteger(quota.retry_after_seconds) && quota.retry_after_seconds > 0 ? quota.retry_after_seconds : 60;
      return respond(429, { error: "Se alcanzo el limite de consultas de rutas." }, { "Retry-After": String(wait) });
    }
    if (quota?.allowed !== true) return respond(503, { error: "No se pudo verificar el limite de rutas." });
  } catch (_) {
    return respond(503, { error: "No se pudo verificar el limite de rutas." });
  }

  try {
    const response = await fetch(
      "https://api.heigit.org/openrouteservice/v2/directions/driving-car/geojson",
      {
        method: "POST",
        signal: AbortSignal.timeout(15000),
        headers: { Authorization: apiKey, "Content-Type": "application/json" },
        body: JSON.stringify({
          coordinates: routingPoints.map(point => [point.longitude, point.latitude]),
          instructions: multi,
        }),
      },
    );
    if (response.status === 429) {
      return respond(429, { error: "Se alcanzó el límite de consultas de rutas." });
    }
    if (!response.ok) {
      const failure = await response.json().catch(() => ({}));
      const providerCode = Number(failure?.error?.code);
      console.error(JSON.stringify({event:"ors_failure",status:response.status,providerCode:Number.isFinite(providerCode)?providerCode:null,pointCount:waypoints.length}));
      if ([401,403].includes(response.status)) return respond(503,{code:"PROVIDER_AUTH",error:"El proveedor de rutas rechazó la configuración del servicio."});
      if (providerCode === 2010) {
        const match = String(failure?.error?.message ?? "").match(/(?:point|coordinate)\s+(\d+)/i);
        const index = match ? Number(match[1]) : null;
        return respond(422, {code:"WAYPOINT_NOT_ROUTABLE",waypointIndex:index!==null && index>=0 && index<routingPoints.length?sourceIndices[index]:null,error:"Una parada no está cerca de una vía transitable. Corrige su ubicación en el mapa."});
      }
      if (providerCode === 2009) return respond(422,{code:"NO_ROUTE",error:"No hay una conexión transitable entre estas paradas. Revisa accesos y restricciones."});

      return respond(502, { error: "El proveedor de rutas no pudo calcular el recorrido." });
    }

    const result = await response.json();
    const feature = result?.features?.[0];
    const rawCoordinates = feature?.geometry?.coordinates;
    const summary = feature?.properties?.summary;
    if (!Array.isArray(rawCoordinates) || rawCoordinates.length < 2 ||
        typeof summary?.distance !== "number" || !Number.isFinite(summary.distance) || summary.distance <= 0 ||
        typeof summary?.duration !== "number" || !Number.isFinite(summary.duration) || summary.duration <= 0) {
      return respond(502, { error: "El proveedor devolvió una ruta incompleta." });
    }

    // Nunca recortar la cola: conserva destino y trazado completo con límite explícito.
    if (rawCoordinates.length > 100000) return respond(502, {error: "El recorrido es demasiado extenso. Divide el plan."});
    const segments = feature?.properties?.segments;
    if (multi && (!Array.isArray(segments) || segments.length !== routingPoints.length-1 || segments.some((s: any) =>
      typeof s?.distance !== "number" || !Number.isFinite(s.distance) || s.distance < 0 ||
      typeof s?.duration !== "number" || !Number.isFinite(s.duration) || s.duration < 0))) {
      console.error(JSON.stringify({event:"ors_segments_missing",status:response.status,pointCount:waypoints.length}));
      return respond(502, {code:"MISSING_SEGMENTS",error: "El proveedor no devolvió todos los tramos."});
    }
    const points = rawCoordinates.map((pair: unknown) => {
      if (!Array.isArray(pair) || typeof pair[0] !== "number" || typeof pair[1] !== "number") {
        throw new Error("Geometría inválida");
      }
      return { latitude: pair[1], longitude: pair[0] };
    });
    if (points.length < 2 || points.some((point: Coordinates) => !validCoordinates(point))) {
      return respond(502, { error: "El proveedor devolvió una ruta incompleta." });
    }
    const indices = feature?.properties?.way_points;
    let snappedDistancesMeters: number[] | undefined;
    if (multi && Array.isArray(indices) && indices.length === routingPoints.length && indices.every((i: unknown) => Number.isInteger(i) && Number(i)>=0 && Number(i)<points.length)) {
      snappedDistancesMeters = waypointIndices.map((index: number,i: number) => {
        const a=waypoints[i], b=points[indices[index]];
        const rad=Math.PI/180, dLat=(b.latitude-a.latitude)*rad,dLon=(b.longitude-a.longitude)*rad;
        const h=Math.sin(dLat/2)**2+Math.cos(a.latitude*rad)*Math.cos(b.latitude*rad)*Math.sin(dLon/2)**2;
        return Math.round(6371000*2*Math.asin(Math.sqrt(Math.min(1,h))));
      });
    }
    return respond(200, {
      points,
      distanceMeters: summary.distance,
      durationSeconds: summary.duration,
      ...(snappedDistancesMeters ? {snappedDistancesMeters} : {}),
      ...(multi ? {segments: waypointIndices.slice(1).map((index, i) => {
        if (index === waypointIndices[i]) return {distanceMeters: 0, durationSeconds: 0};
        const segment = segments[index - 1];
        return {distanceMeters: segment.distance, durationSeconds: segment.duration};
      })} : {}),
    });
  } catch (error) {
    console.error(JSON.stringify({event:"ors_connection_failure",kind:error instanceof Error?error.name:"UnknownError"}));
    // No registrar coordenadas, tokens ni respuestas del proveedor.
    return respond(502, { error: "No se pudo conectar con el proveedor de rutas." });
  }
});
