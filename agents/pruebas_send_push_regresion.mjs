// Pruebas de regresión locales para supabase/functions/send-push (handler.ts + phase_push.ts).
// Valida TODOS los eventos remotos vigentes (v16: contact_request, contact_response, message,
// negotiation, purchase, visit_request) y compatibilidad con Gateway verify_jwt=true + HMAC (phase_proposal).
// Se ejecuta en Node sin conexión externa ni secretos reales.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import module from 'node:module';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '../supabase/functions/send-push');

function loadTsModule(filePath, injected = {}) {
  let code = fs.readFileSync(filePath, 'utf8');
  code = module.stripTypeScriptTypes(code, { mode: 'strip' });
  const dataUrl = `data:text/javascript;base64,${Buffer.from(
    code.replace(/from\s+["']\.\/phase_push\.ts["']/g, `from "${injected.phasePushUrl ?? ''}"`),
    'utf8',
  ).toString('base64')}`;
  return dataUrl;
}

const phasePushUrl = loadTsModule(path.join(rootDir, 'phase_push.ts'));
const handlerUrl = loadTsModule(path.join(rootDir, 'handler.ts'), { phasePushUrl });

const { signInternalPush } = await import(phasePushUrl);
const { createSendPushHandler } = await import(handlerUrl);

const U_BUYER = '10000000-0000-0000-0000-000000000001';
const U_PRODUCER = '10000000-0000-0000-0000-000000000002';
const REF_1 = '20000000-0000-0000-0000-000000000011';
const CHAT_1 = '30000000-0000-0000-0000-000000000022';
const QUEUE_1 = '40000000-0000-0000-0000-000000000033';
const KEY_1 = '50000000-0000-0000-0000-000000000044';
const PROP_1 = '60000000-0000-0000-0000-000000000055';
const PROD_1 = '70000000-0000-0000-0000-000000000066';
const NOTIF_1 = '80000000-0000-0000-0000-000000000077';
const NONCE_1 = '90000000-0000-0000-0000-000000000088';

const INTERNAL_SECRET = 'secreto_hmac_prueba_regresion_32bytes_ok';
const ANON_JWT = 'Bearer eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.anon';
const USER_JWT = 'Bearer eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYXV0aGVudGljYXRlZCJ9.user';

const env = {
  SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_ANON_KEY: 'anon-key',
  SUPABASE_SERVICE_ROLE_KEY: 'service-key',
  FCM_SERVICE_ACCOUNT_JSON: JSON.stringify({
    project_id: 'agro-test',
    client_email: 'fcm@agro-test.iam.gserviceaccount.com',
    private_key: 'dummy',
  }),
  AGRO_PHASE_PUSH_INTERNAL_SECRET: INTERNAL_SECRET,
};

function createHarness({ includeInvalidToken = false } = {}) {
  const rpcCalls = [];
  const fcmCalls = [];
  const authCalls = [];

  const handler = createSendPushHandler({
    getEnv: (k) => env[k],
    getGoogleTokenFn: async () => 'google-access-token',
    fetchFn: async (input, init = {}) => {
      const url = String(input);
      if (url === `${env.SUPABASE_URL}/auth/v1/user`) {
        const auth = init.headers?.Authorization ?? init.headers?.authorization;
        authCalls.push(auth);
        if (auth === USER_JWT) {
          return new Response(JSON.stringify({ id: U_BUYER }), { status: 200 });
        }
        return new Response(JSON.stringify({ error: 'invalid' }), { status: 401 });
      }

      if (url.startsWith(`${env.SUPABASE_URL}/rest/v1/dispositivos_fcm`)) {
        const tokens = includeInvalidToken
          ? [{ token: 'tok-valid-1' }, { token: 'tok-unregistered-2' }]
          : [{ token: 'tok-valid-1' }];
        return new Response(JSON.stringify(tokens), { status: 200 });
      }

      if (url.startsWith(`${env.SUPABASE_URL}/rest/v1/rpc/`)) {
        const rpc = url.split('/rest/v1/rpc/')[1];
        const body = JSON.parse(String(init.body ?? '{}'));
        rpcCalls.push({ rpc, body });

        if (rpc === 'chat05_autorizar_push_v2' || rpc === 'chat06_autorizar_push' || rpc === 'rec06_autorizar_push') {
          const ev = body.p_evento;
          return new Response(JSON.stringify({
            receptor: U_PRODUCER,
            titulo: `Aviso ${ev}`,
            chat_id: ev === 'visit_request' ? undefined : CHAT_1,
            request_id: ev === 'contact_request' || ev === 'contact_response' ? REF_1 : undefined,
            purchase_id: ev === 'purchase' ? REF_1 : undefined,
            negotiation_id: ev === 'negotiation' ? REF_1 : undefined,
            visit_request_id: ev === 'visit_request' ? REF_1 : undefined,
          }), { status: 200 });
        }
        if (rpc === 'chat05_reservar_dispositivo_v2') {
          return new Response(JSON.stringify({ estado: 'reservado', intento: REF_1 }), { status: 200 });
        }
        if (rpc === 'chat05_finalizar_dispositivo_v2') {
          return new Response('true', { status: 200 });
        }
        if (rpc === 'fase052_autorizar_push') {
          return new Response(JSON.stringify({
            autorizado: true,
            id_cola: QUEUE_1,
            clave_entrega: KEY_1,
            recipient_id: U_PRODUCER,
            title: 'Propuesta: pasar a Venta directa',
            body: 'Abre Agro+ para revisar la propuesta de cambio de fase.',
            data: {
              kind: 'phase_proposal',
              event_id: `phase_proposal:${KEY_1}`,
              proposal_id: PROP_1,
              product_id: PROD_1,
              notification_id: NOTIF_1,
              transition: 'preventa_a_venta_directa',
              route: `/products/${PROD_1}?propuesta=${PROP_1}`,
            },
          }), { status: 200 });
        }
        if (rpc === 'fase052_reservar_dispositivo_push') {
          return new Response(JSON.stringify({ estado: 'reservado', intento: KEY_1 }), { status: 200 });
        }
        if (rpc === 'fase052_finalizar_dispositivo_push') {
          return new Response('true', { status: 200 });
        }
        if (rpc === 'fase052_cerrar_envio_push') {
          return new Response(JSON.stringify('enviado'), { status: 200 });
        }
        throw new Error(`RPC inesperado: ${rpc}`);
      }

      if (url === 'https://fcm.googleapis.com/v1/projects/agro-test/messages:send') {
        const msg = JSON.parse(String(init.body ?? '{}')).message;
        fcmCalls.push(msg);
        if (msg.token === 'tok-unregistered-2') {
          return new Response(JSON.stringify({
            error: {
              code: 404,
              status: 'NOT_FOUND',
              details: [{ errorCode: 'UNREGISTERED' }],
            },
          }), { status: 404 });
        }
        return new Response(JSON.stringify({ name: 'projects/agro-test/messages/1' }), { status: 200 });
      }

      throw new Error(`Fetch inesperado: ${url}`);
    },
  });

  return { handler, rpcCalls, fcmCalls, authCalls };
}

const aprobados = [];

// 1. Regresión completa de los 6 eventos de usuario vigentes (v16).
for (const [ev, rpcEsp, campoData] of [
  ['contact_request', 'chat05_autorizar_push_v2', 'request_id'],
  ['contact_response', 'chat05_autorizar_push_v2', 'request_id'],
  ['message', 'chat05_autorizar_push_v2', 'chat_id'],
  ['negotiation', 'chat06_autorizar_push', 'negotiation_id'],
  ['purchase', 'chat06_autorizar_push', 'purchase_id'],
  ['visit_request', 'rec06_autorizar_push', 'visit_request_id'],
]) {
  const { handler, rpcCalls, fcmCalls } = createHarness();
  const res = await handler(new Request('https://edge.local/send-push', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: USER_JWT },
    body: JSON.stringify({ event_type: ev, reference_id: REF_1 }),
  }));
  assert.equal(res.status, 200, `${ev} debe retornar 200`);
  assert.equal(rpcCalls[0].rpc, rpcEsp, `${ev} debe llamar ${rpcEsp}`);
  assert(fcmCalls.length >= 1, `${ev} debe enviar FCM`);
  assert.equal(fcmCalls[0].data.kind, ev);
  assert(fcmCalls[0].data[campoData], `${ev} debe incluir ${campoData}`);
  aprobados.push(`Regresión evento v16: ${ev}`);
}

// 2. Aislamiento: anon JWT NO puede emitir eventos de usuario/chat; cabeceras internas bloqueadas en eventos de usuario.
{
  const { handler, rpcCalls } = createHarness();
  const resAnon = await handler(new Request('https://edge.local/send-push', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: ANON_JWT },
    body: JSON.stringify({ event_type: 'message', reference_id: REF_1 }),
  }));
  assert.equal(resAnon.status, 401);
  assert.equal(rpcCalls.length, 0);

  const resHdr = await handler(new Request('https://edge.local/send-push', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: USER_JWT,
      'x-agro-internal-actor': 'pg_cron_fase025',
    },
    body: JSON.stringify({ event_type: 'visit_request', reference_id: REF_1 }),
  }));
  assert.equal(resHdr.status, 403);
  assert.equal(rpcCalls.length, 0);
  aprobados.push('Bloqueo de anon JWT y cabeceras internas en eventos v16');
}

// 3. phase_proposal con Gateway anon JWT + HMAC interno: no llama auth/v1/user, limpia token UNREGISTERED y confirma cierre.
{
  const { handler, rpcCalls, fcmCalls, authCalls } = createHarness({ includeInvalidToken: true });
  const ts = String(Math.floor(Date.now() / 1000));
  const sig = await signInternalPush(
    INTERNAL_SECRET,
    ts,
    NONCE_1,
    `phase_proposal.${QUEUE_1}.${KEY_1}`,
  );
  const res = await handler(new Request('https://edge.local/send-push', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: ANON_JWT,
      'x-agro-internal-actor': 'pg_cron_fase025',
      'x-agro-internal-timestamp': ts,
      'x-agro-internal-nonce': NONCE_1,
      'x-agro-internal-signature': sig,
    },
    body: JSON.stringify({ event_type: 'phase_proposal', queue_id: QUEUE_1, delivery_key: KEY_1 }),
  }));
  assert.equal(res.status, 200);
  const json = await res.json();
  assert.equal(json.sent, 1);
  assert.equal(json.invalid, 1);
  assert.equal(authCalls.length, 0, 'phase_proposal no debe consultar /auth/v1/user');
  const finMalo = rpcCalls.find(
    (c) => c.rpc === 'fase052_finalizar_dispositivo_push' && c.body.p_resultado === 'token_invalido',
  );
  assert(finMalo && finMalo.body.p_token_invalido === 'tok-unregistered-2');
  assert(rpcCalls.some((c) => c.rpc === 'fase052_cerrar_envio_push' && c.body.p_enviados === 1));
  assert.equal(fcmCalls[0].android.notification.tag, `phase_proposal:${KEY_1}`);
  aprobados.push('phase_proposal con Bearer anon + HMAC interno y limpieza de token UNREGISTERED');
}

// 4. phase_proposal sin HMAC válido (incluso con sesión de usuario real) es rechazado.
{
  const { handler, rpcCalls } = createHarness();
  const resNoHmac = await handler(new Request('https://edge.local/send-push', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: USER_JWT },
    body: JSON.stringify({ event_type: 'phase_proposal', queue_id: QUEUE_1, delivery_key: KEY_1 }),
  }));
  assert.equal(resNoHmac.status, 401);
  assert.equal(rpcCalls.length, 0);
  aprobados.push('Rechazo de phase_proposal desde cliente autenticado sin HMAC');
}

console.log(JSON.stringify({ ok: true, pruebas: aprobados.length, casos: aprobados }, null, 2));
