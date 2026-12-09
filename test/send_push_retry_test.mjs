import { strict as assert } from 'node:assert';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const source = (await readFile(new URL('../supabase/functions/send-push/index.ts', import.meta.url), 'utf8'))
  .replace('import "jsr:@supabase/functions-js/edge-runtime.d.ts";', '')
  .replace('const googleToken = await getGoogleAccessToken(serviceAccount);', 'const googleToken = "mock-token";');
let handler;
globalThis.Deno = {
  env: { get: (name) => ({
    SUPABASE_URL: 'https://supabase.example',
    SUPABASE_ANON_KEY: 'anon',
    SUPABASE_SERVICE_ROLE_KEY: 'server',
    FCM_SERVICE_ACCOUNT_JSON: '{"project_id":"test"}',
  })[name] },
  serve: (callback) => { handler = callback; },
};
await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));

const deliveries = new Map();
const reservations = new Map();
const eventId = '40000000-0000-0000-0000-000000000001';
let firstFailure = true;
globalThis.fetch = async (url, options = {}) => {
  url = String(url);
  const response = (data, status = 200) => new Response(JSON.stringify(data), { status });
  if (url.endsWith('/auth/v1/user')) return response({ id: 'actor' });
  if (url.includes('/rest/v1/dispositivos_fcm')) return response([{ token: 'a' }, { token: 'b' }]);
  if (url.endsWith('/chat05_autorizar_push_v2')) {
    return response({ receptor: 'other', titulo: 'Nuevo mensaje', chat_id: 'chat' });
  }
  if (url.endsWith('/chat05_reservar_dispositivo_v2')) {
    const body = JSON.parse(options.body);
    const prior = reservations.get(body.p_hash);
    if (prior?.accepted) return response({ estado: "aceptado" });
    if (prior?.locked) return response({ estado: "ocupado" });
    reservations.set(body.p_hash, { locked: true, accepted: false });
    return response({ estado: "reservado", intento: body.p_hash });
  }
  if (url.endsWith('/chat05_finalizar_dispositivo_v2')) {
    const body = JSON.parse(options.body);
    reservations.set(body.p_hash, { locked: false, accepted: body.p_aceptado });
    return response(true);
  }
  if (url.includes('fcm.googleapis.com')) {
    const body = JSON.parse(options.body);
    const token = body.message.token;
    deliveries.set(token, (deliveries.get(token) ?? 0) + 1);
    if (token === 'b' && firstFailure) return response({ error: 'rejected' }, 400);
    return response({ name: 'accepted' });
  }
  throw new Error('Unexpected endpoint ' + url);
};
const invoke = () => handler(new Request('https://example.test', {
  method: 'POST',
  headers: { authorization: 'Bearer test', 'content-type': 'application/json' },
  body: JSON.stringify({ event_type: 'message', reference_id: eventId, contract: 'chat05' }),
}));
const first = await invoke();
assert.equal(first.status, 503);
assert.deepEqual(await first.json(), { sent: 1, failed: 1, attempted: 2 });
firstFailure = false;
const second = await invoke();
assert.equal(second.status, 200);
assert.deepEqual(await second.json(), { sent: 1, attempted: 2 });
assert.equal(deliveries.get('a'), 1, 'no reenviar a dispositivo ya aceptado');
assert.equal(deliveries.get('b'), 2, 'reintentar el dispositivo fallido');
console.log('PASS entrega parcial, reintento por dispositivo y deduplicación');
