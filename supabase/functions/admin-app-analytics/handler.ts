const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const googleTokenUrl = "https://oauth2.googleapis.com/token";
const googleScope = "https://www.googleapis.com/auth/analytics.readonly";
const cacheLifetime = 5 * 60 * 1000;
const screenNames = ["inicio", "catalogo", "detalle_producto", "mapa", "publicar"];
const eventNames = [
  "catalog_search", "product_view", "map_open", "publication_created",
  "autocomplete_selected", "map_filter_used",
];
const summaryMetrics = [
  "activeUsers", "sessions", "screenPageViews", "userEngagementDuration", "eventCount",
];

type Days = 7 | 30 | 90;
type ReportRow = {
  dimensionValues?: { value?: string }[];
  metricValues?: { value?: string }[];
};
type ProviderReport = { rows?: ReportRow[] };
type Count = { name: string; count: number };
type Config = { property: string; streamIds: string[]; email: string; key: string };
type Snapshot = {
  start: string;
  end: string;
  fetchedAt: string;
  hasData: boolean;
  totals: {
    activeUsers: number;
    sessions: number;
    screenViews: number;
    engagementSeconds: number;
    eventCount: number;
  };
  screens: Count[];
  events: Count[];
};

class QueryFailure extends Error {
  readonly status: number;
  readonly code: string;

  constructor(status: number, code: string) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

function json(status: number, body: object): Response {
  return Response.json(body, { status, headers: cors });
}

function dates(days: Days, now: number) {
  // Solo días cerrados de Ecuador continental. GA4 debe usar esta zona.
  const end = new Date(now - 5 * 60 * 60 * 1000);
  end.setUTCDate(end.getUTCDate() - 1);
  const start = new Date(end);
  start.setUTCDate(start.getUTCDate() - days + 1);
  return { start: start.toISOString().slice(0, 10), end: end.toISOString().slice(0, 10) };
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-")
    .replaceAll("/", "_").replace(/=+$/, "");
}

async function googleAssertion(config: Config, now: number): Promise<string> {
  const pem = config.key.replaceAll("\\n", "\n")
    .replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const pkcs8 = Uint8Array.from(atob(pem), (char) => char.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", pkcs8, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const encode = (value: object) => base64Url(new TextEncoder().encode(JSON.stringify(value)));
  const iat = Math.floor(now / 1000);
  const claims = {
    iss: config.email, scope: googleScope, aud: googleTokenUrl, iat, exp: iat + 3600,
  };
  const body = encode({ alg: "RS256", typ: "JWT" }) + "." + encode(claims);
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(body),
  );
  return body + "." + base64Url(new Uint8Array(signature));
}

function inList(fieldName: string, values: string[]) {
  return { filter: { fieldName, inListFilter: { values, caseSensitive: true } } };
}

function reportQuery(start: string, end: string, streamIds: string[]) {
  const dateRanges = [{ startDate: start, endDate: end }];
  const mobile = inList("platform", ["Android", "iOS"]);
  const streams = inList("streamId", streamIds);
  function breakdown(dimension: string, metric: string, allowed: string[]) {
    return {
      dateRanges,
      dimensions: [{ name: dimension }],
      metrics: [{ name: metric }],
      dimensionFilter: { andGroup: { expressions: [mobile, streams, inList(dimension, allowed)] } },
      orderBys: [{ metric: { metricName: metric }, desc: true }],
      limit: allowed.length,
    };
  }
  return {
    requests: [
      { dateRanges, metrics: summaryMetrics.map((name) => ({ name })),
        dimensionFilter: { andGroup: { expressions: [mobile, streams] } } },
      breakdown("unifiedScreenName", "screenPageViews", screenNames),
      breakdown("eventName", "eventCount", eventNames),
    ],
  };
}

function metric(row: ReportRow, index: number, whole = true): number {
  const raw = row.metricValues?.[index]?.value;
  const value = raw === undefined || raw === "" ? NaN : Number(raw);
  if (!Number.isFinite(value) || value < 0 || (whole && !Number.isSafeInteger(value))) {
    throw new QueryFailure(502, "provider_error");
  }
  return value;
}

function readReport(report: ProviderReport | undefined): ReportRow[] {
  if (!report || (report.rows !== undefined && !Array.isArray(report.rows))) {
    throw new QueryFailure(502, "provider_error");
  }
  return report.rows ?? [];
}

function breakdownRows(report: ProviderReport, allowed: string[]): Count[] {
  return readReport(report).flatMap((row) => {
    const name = row.dimensionValues?.[0]?.value;
    return name && allowed.includes(name) ? [{ name, count: metric(row, 0) }] : [];
  });
}

function sanitize(
  payload: { reports?: ProviderReport[] },
  period: { start: string; end: string },
  finishedAt: number,
): Snapshot {
  if (!Array.isArray(payload.reports) || payload.reports.length !== 3) {
    throw new QueryFailure(502, "provider_error");
  }
  const [summary, screenReport, eventReport] = payload.reports;
  const [row] = readReport(summary);
  const totals = row
    ? {
      activeUsers: metric(row, 0),
      sessions: metric(row, 1),
      screenViews: metric(row, 2),
      engagementSeconds: metric(row, 3, false),
      eventCount: metric(row, 4),
    }
    : { activeUsers: 0, sessions: 0, screenViews: 0, engagementSeconds: 0, eventCount: 0 };
  const screens = breakdownRows(screenReport, screenNames);
  const events = breakdownRows(eventReport, eventNames);
  return {
    ...period,
    fetchedAt: new Date(finishedAt).toISOString(),
    hasData: [...Object.values(totals), ...screens.map((r) => r.count),
      ...events.map((r) => r.count)].some((value) => value > 0),
    totals,
    screens,
    events,
  };
}

export function createAnalyticsHandler({
  getEnv,
  fetcher = fetch,
  now = Date.now,
}: {
  getEnv: (key: string) => string | undefined;
  fetcher?: typeof fetch;
  now?: () => number;
}) {
  const cache = new Map<Days, { key: string; expires: number; data: Snapshot }>();
  const pending = new Map<string, Promise<Snapshot>>();
  let token: { email: string; value: string; expires: number } | undefined;
  let pendingToken: Promise<string> | undefined;

  async function request(url: URL | string, init: RequestInit) {
    try {
      return await fetcher(url, { ...init, signal: AbortSignal.timeout(5_000) });
    } catch {
      throw new QueryFailure(503, "provider_unavailable");
    }
  }

  async function authorize(req: Request) {
    const authorization = req.headers.get("Authorization");
    if (!authorization || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/i.test(authorization)) {
      throw new QueryFailure(401, "unauthenticated");
    }
    const supabase = getEnv("SUPABASE_URL");
    const key = getEnv("SUPABASE_ANON_KEY");
    if (!supabase || !key) throw new QueryFailure(503, "not_configured");
    const headers = { Authorization: authorization, apikey: key };
    const identity = await request(new URL("/auth/v1/user", supabase), { headers });
    if (identity.status === 400 || identity.status === 401 || identity.status === 403) {
      throw new QueryFailure(401, "unauthenticated");
    }
    if (!identity.ok) throw new QueryFailure(503, "provider_unavailable");
    const { id } = await identity.json();
    if (typeof id !== "string" || !/^[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(id)) {
      throw new QueryFailure(401, "unauthenticated");
    }
    const profile = new URL("/rest/v1/usuarios", supabase);
    profile.searchParams.set("select", "tipos_usuario!inner(nombre_tipo)");
    profile.searchParams.set("id_usuario", "eq." + id);
    profile.searchParams.set("limit", "1");
    const result = await request(profile, { headers });
    if (result.status === 401 || result.status === 403) throw new QueryFailure(403, "forbidden");
    if (!result.ok) throw new QueryFailure(503, "provider_unavailable");
    const rows = await result.json();
    if (!Array.isArray(rows) || rows[0]?.tipos_usuario?.nombre_tipo !== "admin") {
      throw new QueryFailure(403, "forbidden");
    }
  }

  function readConfig(): Config {
    const property = getEnv("GOOGLE_ANALYTICS_PROPERTY_ID");
    const streamIds = [...new Set((getEnv("GOOGLE_ANALYTICS_STREAM_IDS") ?? "")
      .split(",").map((id) => id.trim()).filter(Boolean))];
    const email = getEnv("GOOGLE_ANALYTICS_CLIENT_EMAIL");
    const key = getEnv("GOOGLE_ANALYTICS_PRIVATE_KEY");
    if (getEnv("GOOGLE_ANALYTICS_REPORTING_ENABLED") !== "true" ||
        !property || !/^[1-9]\d{0,19}$/.test(property) || !email || !key ||
        streamIds.length < 1 || streamIds.length > 2 ||
        !streamIds.every((id) => /^[1-9]\d{0,19}$/.test(id))) {
      throw new QueryFailure(503, "not_configured");
    }
    return { property, streamIds, email, key };
  }

  function checkProvider(response: Response) {
    if (response.status === 429) throw new QueryFailure(429, "quota_exhausted");
    if (response.status >= 500) throw new QueryFailure(503, "provider_unavailable");
    if (!response.ok) throw new QueryFailure(502, "provider_error");
  }

  async function accessToken(config: Config): Promise<string> {
    if (token?.email === config.email && token.expires > now()) return token.value;
    if (pendingToken) return pendingToken;
    pendingToken = (async () => {
      const assertion = await googleAssertion(config, now());
      const auth = await request(googleTokenUrl, {
        method: "POST",
        body: new URLSearchParams({
          grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
          assertion,
        }),
        // No seguir redirecciones que puedan reenviar la aserción.
        redirect: "error",
      });
      checkProvider(auth);
      const { access_token, expires_in } = await auth.json();
      if (typeof access_token !== "string" || !access_token ||
          typeof expires_in !== "number" || !Number.isFinite(expires_in) || expires_in <= 0) {
        throw new QueryFailure(502, "provider_error");
      }
      token = { email: config.email, value: access_token,
        expires: now() + Math.max(0, Math.min(expires_in, 3600) - 60) * 1000 };
      return access_token;
    })();
    try {
      return await pendingToken;
    } finally {
      pendingToken = undefined;
    }
  }

  async function snapshot(days: Days, config: Config): Promise<Snapshot> {
    const period = dates(days, now());
    const cacheKey = [config.property, ...config.streamIds, days, period.start, period.end].join(":");
    const cached = cache.get(days);
    if (cached?.key === cacheKey && cached.expires > now()) return cached.data;
    const inProgress = pending.get(cacheKey);
    if (inProgress) return inProgress;

    const query = (async () => {
      const access = await accessToken(config);
      const response = await request(
        "https://analyticsdata.googleapis.com/v1beta/properties/" + config.property + ":batchRunReports",
        {
          method: "POST",
          headers: { Authorization: "Bearer " + access, "Content-Type": "application/json" },
          body: JSON.stringify(reportQuery(period.start, period.end, config.streamIds)),
          redirect: "error",
        },
      );
      if (response.status === 401 && token?.value === access) token = undefined;
      checkProvider(response);
      const data = sanitize(await response.json(), period, now());
      cache.set(days, { key: cacheKey, expires: now() + cacheLifetime, data });
      return data;
    })();

    pending.set(cacheKey, query);
    try {
      return await query;
    } finally {
      pending.delete(cacheKey);
    }
  }

  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (req.method !== "POST") return json(405, { code: "method_not_allowed" });
    try {
      await authorize(req);
      let body: { days?: unknown } | null;
      try {
        body = await req.json();
      } catch {
        throw new QueryFailure(400, "invalid_period");
      }
      const days = body?.days;
      if (days !== 7 && days !== 30 && days !== 90) {
        throw new QueryFailure(400, "invalid_period");
      }
      const config = readConfig();
      return json(200, await snapshot(days, config));
    } catch (error) {
      return error instanceof QueryFailure
        ? json(error.status, { code: error.code })
        : json(502, { code: "provider_error" });
    }
  };
}
