import assert from "node:assert/strict";
import { test } from "node:test";

import { createAnalyticsHandler } from "./handler.ts";

const id = "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa";
const today = Date.parse("2026-12-06T17:00:00Z");
const oauthUrl = "https://oauth2.googleapis.com/token";
const propertyUrl = "https://analyticsdata.googleapis.com/v1beta/properties/1234567:batchRunReports";
const keys = await crypto.subtle.generateKey(
  { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048,
    publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
  true, ["sign", "verify"],
);
const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", keys.privateKey));
const testKey = "-----BEGIN PRIVATE KEY-----\n" +
  btoa(String.fromCharCode(...pkcs8)) + "\n-----END PRIVATE KEY-----";

function dataRow(values, name) {
  return {
    ...(name ? { dimensionValues: [{ value: name }] } : {}),
    metricValues: values.map((value) => ({ value: String(value) })),
  };
}

const googleReports = {
  reports: [
    { rows: [dataRow([4, 7, 12, 150.5, 30])] },
    { rows: [dataRow([6], "catalogo"), dataRow([44], "ruta/no-autorizada")] },
    { rows: [dataRow([3], "map_open"), dataRow([2], "map_filter_used"), dataRow([99], "evento_no_autorizado")] },
  ],
};

function harness({ enabled = true, upstream } = {}) {
  let role = "admin";
  let validUser = true;
  let clock = today;
  const calls = { identity: 0, roles: 0, oauth: 0, reports: 0 };
  const env = {
    SUPABASE_URL: "https://supabase.invalid",
    SUPABASE_ANON_KEY: "test-publishable-value",
    GOOGLE_ANALYTICS_REPORTING_ENABLED: String(enabled),
    GOOGLE_ANALYTICS_PROPERTY_ID: "1234567",
    GOOGLE_ANALYTICS_STREAM_IDS: "34567890",
    GOOGLE_ANALYTICS_CLIENT_EMAIL: "qa@example.invalid",
    GOOGLE_ANALYTICS_PRIVATE_KEY: testKey,
  };
  const snapshots = [];
  const handler = createAnalyticsHandler({
    getEnv: (key) => env[key],
    now: () => clock,
    fetcher: async (input, init) => {
      const url = new URL(input);
      if (url.pathname === "/auth/v1/user") {
        calls.identity++;
        assert.equal(init.headers.Authorization, "Bearer header.payload.signature");
        assert.equal(init.headers.apikey, env.SUPABASE_ANON_KEY);
        return Response.json(validUser ? { id, user_metadata: { role: "admin" } } : {},
          { status: validUser ? 200 : 401 });
      }
      if (url.pathname === "/rest/v1/usuarios") {
        calls.roles++;
        assert.equal(init.headers.Authorization, "Bearer header.payload.signature");
        assert.equal(url.searchParams.get("id_usuario"), "eq." + id);
        return Response.json([{ tipos_usuario: { nombre_tipo: role } }]);
      }
      if (url.href === oauthUrl) {
        calls.oauth++;
        const assertion = init.body.get("assertion");
        const [header, body, signature] = assertion.split(".");
        const claims = JSON.parse(Buffer.from(body, "base64url").toString());
        assert.equal(claims.scope, "https://www.googleapis.com/auth/analytics.readonly");
        assert.equal(claims.aud, oauthUrl);
        const matches = await crypto.subtle.verify(
          "RSASSA-PKCS1-v1_5", keys.publicKey, Buffer.from(signature, "base64url"),
          new TextEncoder().encode(header + "." + body),
        );
        assert.equal(matches, true);
        return Response.json({ access_token: "test-access", expires_in: 3600 });
      }
      assert.equal(url.href, propertyUrl);
      calls.reports++;
      assert.equal(init.headers.Authorization, "Bearer test-access");
      assert.equal(init.redirect, "error");
      snapshots.push(JSON.parse(init.body));
      return upstream ? upstream(calls.reports) : Response.json(googleReports);
    },
  });
  return {
    handler, calls, snapshots,
    setNow: (date) => clock = Date.parse(date),
    setRole: (value) => role = value,
    invalidateUser: () => validUser = false,
  };
}

function post(days, authorized = true) {
  return new Request("http://local.invalid", {
    method: "POST",
    headers: authorized ? { Authorization: "Bearer header.payload.signature" } : {},
    body: JSON.stringify({ days }),
  });
}

test("verifica la sesión y el rol real antes de todas las consultas, incluida la caché", async () => {
  const h = harness();
  assert.equal((await h.handler(post(7, false))).status, 401);
  h.setRole("producer");
  assert.equal((await h.handler(post(7))).status, 403);
  h.setRole("buyer");
  assert.equal((await h.handler(post(7))).status, 403);
  assert.equal(h.calls.reports, 0);
  h.setRole("admin");
  assert.equal((await h.handler(post(7))).status, 200);
  h.setRole("producer");
  assert.equal((await h.handler(post(7))).status, 403);
  h.invalidateUser();
  assert.equal((await h.handler(post(7))).status, 401);
  assert.equal(h.calls.reports, 1);
});

test("rechaza períodos fuera de catálogo y mantiene apagado el proveedor por defecto", async () => {
  const h = harness({ enabled: false });
  for (const days of [0, 365, "7", null]) {
    assert.equal((await h.handler(post(days))).status, 400);
  }
  const result = await h.handler(post(30));
  assert.equal(result.status, 503);
  assert.deepEqual(await result.json(), { code: "not_configured" });
  assert.equal(h.calls.oauth, 0);
});

test("agrupa tres reportes, protege dimensiones y reutiliza consultas y credenciales", async () => {
  const h = harness();
  const [first, duplicate] = await Promise.all([h.handler(post(7)), h.handler(post(7))]);
  assert.equal(first.status, 200);
  const body = await first.json();
  assert.deepEqual(await duplicate.json(), body);
  assert.deepEqual(body, {
    start: "2026-11-29", end: "2026-12-05", fetchedAt: "2026-12-06T17:00:00.000Z",
    hasData: true, totals: {
      activeUsers: 4, sessions: 7, screenViews: 12, engagementSeconds: 150.5, eventCount: 30,
    },
    screens: [{ name: "catalogo", count: 6 }], events: [{ name: "map_open", count: 3 }, { name: "map_filter_used", count: 2 }],
  });
  assert.equal(h.snapshots[0].requests.length, 3);
  const [platform, stream] = h.snapshots[0].requests[0].dimensionFilter.andGroup.expressions;
  assert.deepEqual(platform.filter.inListFilter.values, ["Android", "iOS"]);
  assert.equal(stream.filter.fieldName, "streamId");
  assert.deepEqual(stream.filter.inListFilter.values, ["34567890"]);
  assert.equal(h.snapshots[0].requests[1].dimensions[0].name, "unifiedScreenName");
  assert.equal(h.snapshots[0].requests[2].dimensions[0].name, "eventName");
  const selectedEvents = h.snapshots[0].requests[2].dimensionFilter.andGroup.expressions[2];
  assert.equal(selectedEvents.filter.inListFilter.values.includes("map_filter_used"), true);
  assert.equal(selectedEvents.filter.inListFilter.values.includes("evento_no_autorizado"), false);
  assert.equal(h.calls.reports, 1);
  assert.equal((await h.handler(post(90))).status, 200);
  assert.equal(h.calls.reports, 2);
  assert.equal(h.calls.oauth, 1);
  h.setNow("2026-12-06T17:06:00Z");
  assert.equal((await h.handler(post(7))).status, 200);
  assert.equal(h.calls.reports, 3);
  assert.equal(h.calls.oauth, 1);
});

test("distingue un período vacío, cuota, proveedor caído y respuesta incorrecta", async () => {
  const h = harness({ upstream: (n) => {
    if (n === 1) return Response.json({}, { status: 429 });
    if (n === 2) return Response.json({}, { status: 503 });
    if (n === 3) return Response.json({ reports: [{}, {}] });
    return Response.json({ reports: [{}, {}, {}] });
  } });
  for (const [status, code] of [
    [429, "quota_exhausted"], [503, "provider_unavailable"], [502, "provider_error"],
  ]) {
    const result = await h.handler(post(30));
    assert.equal(result.status, status);
    assert.deepEqual(await result.json(), { code });
  }
  const result = await h.handler(post(30));
  assert.equal(result.status, 200);
  const snapshot = await result.json();
  assert.equal(snapshot.hasData, false);
  assert.deepEqual(snapshot.screens, []);
  assert.deepEqual(snapshot.events, []);
});
