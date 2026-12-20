const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { stripTypeScriptTypes } = require('node:module');
const vm = require('node:vm');

// Ejecuta la Edge Function con Auth, PostgREST y FCM simulados.
const requestId = '10000000-0000-0000-0000-000000000001';
const source = fs.readFileSync(path.join(__dirname, '../supabase/functions/send-push/index.ts'), 'utf8')
  .replace(/^import .*;\r?\n/, '');
const sent = [];
let handler;
let decision = 'ok';
const simulatedSettings = {
  SUPABASE_URL: 'https://supabase.test',
  SUPABASE_ANON_KEY: 'anon-simulada',
  SUPABASE_SERVICE_ROLE_KEY: 'service-simulada',
  FCM_SERVICE_ACCOUNT_JSON: '{"client_email":"simulado@example.test","private_key":"AA==","project_id":"simulado"}',
};
const reply = (data, status = 200) => new Response(JSON.stringify(data), { status });
vm.runInNewContext(stripTypeScriptTypes(source), {
  Deno: {
    serve: (callback) => { handler = callback; },
    env: { get: (key) => simulatedSettings[key] },
  },
  Response, URLSearchParams, TextEncoder, atob, btoa, console,
  crypto: { subtle: { importKey: async () => ({}), sign: async () => new Uint8Array([0]).buffer } },
  fetch: async (url, options) => {
    if (url.endsWith('/auth/v1/user')) return reply({ id: 'actor-validado' });
    if (url.endsWith('/rpc/chat05_reclamar_push')) {
      const body = JSON.parse(options.body);
      assert.equal(body.p_actor, 'actor-validado');
      assert.equal(body.p_referencia, requestId);
      if (decision === 'deny') return reply({ code: '42501' }, 403);
      if (decision === 'missing') return reply({ code: 'PGRST202' }, 404);
      if (decision === 'duplicate') return reply({ duplicado: true });
      return reply({ receptor: 'destinatario', titulo: 'Nueva consulta',
        chat_id: 'conversacion', request_id: requestId });
    }
    if (url.includes('dispositivos_fcm?id_usuario=eq.destinatario')) {
      return reply([{ token: 'dispositivo' }, { token: 'dispositivo' }]);
    }
    if (url.startsWith('https://oauth2.googleapis.com/')) return reply({ access_token: 'simulado' });
    if (url.startsWith('https://fcm.googleapis.com/')) {
      sent.push(JSON.parse(options.body).message);
      return reply({});
    }
    assert.fail('Consulta inesperada: ' + url);
  },
});

const trigger = () => handler(new Request('https://edge.test/send-push', {
  method: 'POST',
  headers: { Authorization: 'Bearer simulado' },
  body: JSON.stringify({ contract: 'chat05', event_type: 'contact_request',
    reference_id: requestId, actor: 'intento-de-suplantacion' }),
}));

async function main() {
  assert.deepEqual(await (await trigger()).json(), { sent: 1, attempted: 1 });
  assert.deepEqual(sent[0].data, {
    kind: 'contact_request', chat_id: 'conversacion',
    event_id: 'contact_request:' + requestId, request_id: requestId,
  });
  assert.equal(sent[0].android.notification.tag, 'contact_request:' + requestId);
  decision = 'duplicate';
  assert.deepEqual(await (await trigger()).json(), { sent: 0 });
  decision = 'deny';
  assert.equal((await trigger()).status, 403);
  decision = 'missing';
  assert.equal((await trigger()).status, 503);
  assert.equal(sent.length, 1);
  console.log('CHAT-05 Edge: destinatario, payload, deduplicación y rechazo aprobados.');
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
