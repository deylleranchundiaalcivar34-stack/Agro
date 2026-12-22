import { strict as assert } from 'node:assert';
import { createSendPushHandler } from '../supabase/functions/send-push/handler.ts';
const handler = createSendPushHandler({
 fetchFn: (...args) => globalThis.fetch(...args),
 getGoogleTokenFn: async () => 'mock-token',
 getEnv: name => ({SUPABASE_URL:'https://supabase.example',SUPABASE_ANON_KEY:'anon',SUPABASE_SERVICE_ROLE_KEY:'server',FCM_SERVICE_ACCOUNT_JSON:'{"project_id":"test"}'})[name],
});
const deliveries = new Map();
const reservations = new Map();
const eventId = '40000000-0000-0000-0000-000000000001';
let firstFailure = true;
let lastNotification;
let lastAndroid;
let lastVisible;
globalThis.fetch = async (url, options = {}) => {
  url = String(url);
  const response = (data, status = 200) => new Response(JSON.stringify(data), { status });
  if (url.endsWith('/auth/v1/user')) return response({ id: 'actor' });
  if (url.includes('/rest/v1/dispositivos_fcm')) return response([{ token: 'a' }, { token: 'b' }]);
  if (url.endsWith('/chat06_autorizar_push')) {
    const body = JSON.parse(options.body);
    return response({
      receptor: 'other', titulo: 'Operación', chat_id: 'chat',
      purchase_id: body.p_evento === 'purchase' ? 'compra-1' : null,
      request_id: body.p_evento === 'negotiation' ? 'solicitud-1' : null,
      negotiation_id: body.p_evento === 'negotiation' ? 'negociacion-1' : null,
      delivery_reference: '60000000-0000-0000-0000-000000000001',
    });
  }
  if (url.endsWith('/rec06_autorizar_push')) {
    return response({receptor: 'other', titulo: 'Visita', visit_request_id: '00000000-0000-0000-0000-000000000070',
      delivery_reference: '60000000-0000-0000-0000-000000000001'});
  }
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
    lastNotification = body.message.data;
    lastAndroid = body.message.android;
    lastVisible = body.message.notification;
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

for (const kind of ['purchase','negotiation','visit_request']) {
  reservations.clear();
  const response = await handler(new Request('https://example.test', {
    method: 'POST',
    headers: { authorization: 'Bearer test', 'content-type': 'application/json' },
    body: JSON.stringify({ event_type: kind, reference_id: eventId, contract: 'chat05', recipient_id: 'intruso' }),
  }));
  assert.equal(response.status,200);
  assert.equal(lastNotification.kind,kind);
  assert.equal(lastNotification.recipient_id,'other','el servidor fija el receptor autorizado');
  assert.equal(lastAndroid.notification.channel_id,'agro_updates');
  assert.equal(lastAndroid.notification.icon,'ic_stat_agro');
  assert.equal(lastAndroid.notification.visibility,'PRIVATE');
  assert.deepEqual(lastVisible,{title:'Novedad en AGRO+',body:'Abre AGRO+ para consultar tus notificaciones.'});
  if (kind !== 'visit_request') assert.equal(lastNotification.chat_id,'chat');
  else { assert.equal(lastNotification.chat_id,undefined); assert.equal(lastNotification.visit_request_id,'00000000-0000-0000-0000-000000000070'); }
  assert.equal(lastNotification.event_id,kind + ':60000000-0000-0000-0000-000000000001');
  if (kind==='purchase') assert.equal(lastNotification.purchase_id,'compra-1');
  else if (kind==='negotiation') {
    assert.equal(lastNotification.request_id,'solicitud-1');
    assert.equal(lastNotification.negotiation_id,'negociacion-1');
  }
}
console.log('PASS payloads de compra y negociación con identificadores de destino');
// Fallos transitorios, limites y autenticacion, sin llamar a FCM real.
const baseFetch = globalThis.fetch;
const realTimer = globalThis.setTimeout;
const waits = [];
globalThis.setTimeout = (callback,delay) => { waits.push(delay); queueMicrotask(callback); return 0; };
try {
  for (const status of [503,429]) {
    reservations.clear();
    const counts = new Map();
    globalThis.fetch = async (url,options) => {
      if (String(url).includes('fcm.googleapis.com')) {
        const token = JSON.parse(options.body).message.token;
        const n = (counts.get(token) ?? 0) + 1; counts.set(token,n);
        return new Response(JSON.stringify(n === 1 ? {error:'transitorio'} : {name:'aceptado'}),
          {status:n === 1 ? status : 200,headers:{'Retry-After':'2'}});
      }
      return baseFetch(url,options);
    };
    assert.equal((await invoke()).status,200);
    assert.deepEqual([...counts.values()],[2,2]);
  }
  assert.ok(waits.every(delay => delay >= 2000 && delay < 2250));
  reservations.clear();
  let sentCalls = 0;
  globalThis.fetch = async (url,options) => {
    if (String(url).includes('fcm.googleapis.com')) {
      sentCalls++;
      return new Response('{}',{status:429,headers:{'Retry-After':'120'}});
    }
    return baseFetch(url,options);
  };
  assert.equal((await invoke()).status,503);
  assert.equal(sentCalls,2,'no ignorar Retry-After largo ni mantener reservas ocupadas');
  assert.ok([...reservations.values()].every(r=>!r.locked && !r.accepted));
  globalThis.fetch = async (url,options) => String(url).endsWith('/chat05_autorizar_push_v2')
    ? new Response(JSON.stringify({code:'42501'}),{status:403}) : baseFetch(url,options);
  assert.equal((await invoke()).status,403);
  assert.equal((await handler(new Request('https://example.test',{method:'POST',body:JSON.stringify({event_type:'message',reference_id:eventId})}))).status,401);
  assert.equal((await handler(new Request('https://example.test',{method:'POST'}))).status,400);
  assert.equal((await handler(new Request('https://example.test',{method:'POST',headers:{authorization:'Bearer test'},body:'{}'}))).status,400);
  console.log('PASS reintentos 429/503, Retry-After, liberacion de reservas y autorizacion');
} finally { globalThis.setTimeout=realTimer; globalThis.fetch=baseFetch; }
