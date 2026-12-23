// Pruebas locales FASE-05.2 contra PostgreSQL 17 desechable (sin Docker) y helpers reales de send-push.
// Valida:
//   1. Instalación pasiva, RLS y privilegios exclusivos de service_role en RPCs fase052_*.
//   2. Activación segura (Vault + pg_net/pg_cron simulados), limpieza de obsoletas/pospuestas y promoción selectiva.
//   3. Firma HMAC-SHA256 real (pgcrypto -> verifyInternalPushHeaders en send-push/phase_push.ts),
//      sin suplantación de usuarios y persistencia de avisos internos aunque falle HTTP.
//   4. Reintentos limitados con backoff, deduplicación por dispositivo, limpieza de tokens inválidos FCM
//      y cancelación si cambió dueño o estado de propuesta.
//   5. Verificación READ ONLY, preservación de contratos chat/pedidos e invariancia comercial de 9 tablas.
//   6. Pausa segura no destructiva de push sin afectar evaluación cron ni avisos internos.
//
// NOTA: pg_net (net.http_post, net._http_response), vault.decrypted_secrets y esquema cron se simulan
// localmente en PG17; el envío HTTPS real a Firebase FCM y Edge Function en vivo requieren despliegue autorizado.

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');
const { abrir, permiso, compra, confirmar, resultado, venta } = require('./pruebas_ped01_local.cjs');

const [psql, puerto, instalador] = process.argv.slice(2);
assert(psql && /^\d+$/.test(puerto) && instalador, 'Uso: node agents/pruebas_fase052_local.cjs PSQL PUERTO INSTALADOR');

const hoy = "(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";
const sha256Hex = (txt) => createHash('sha256').update(txt).digest('hex');

// Cargar helpers de send-push/phase_push.ts evaluándolos en Node con WebCrypto nativo.
function cargarHelpersEdge() {
  const ruta = path.resolve(__dirname, '../supabase/functions/send-push/phase_push.ts');
  let src = fs.readFileSync(ruta, 'utf8');
  const nodeModule = require('node:module');
  if (typeof nodeModule.stripTypeScriptTypes === 'function') {
    src = nodeModule.stripTypeScriptTypes(src, { mode: 'strip' });
  } else {
    src = src
      .replace(/export type [^;]+;\r?\n/g, '')
      .replace(/:\s*\{[\s\S]*?delivery_key\?: unknown\s*\}/g, '')
      .replace(/:\s*\{[\s\S]*?\}\s*(?==|;|\))/g, '')
      .replace(/:\s*Record<[^>]+>/g, '')
      .replace(/:\s*Headers\b/g, '')
      .replace(/:\s*Uint8Array\s*\|\s*null/g, '')
      .replace(/:\s*Uint8Array\b/g, '')
      .replace(/:\s*string\s*\|\s*undefined/g, '')
      .replace(/:\s*string\b/g, '')
      .replace(/:\s*number\b/g, '')
      .replace(/:\s*unknown\b/g, '')
      .replace(/:\s*value is string\b/g, '')
      .replace(/\):\s*Promise<[^>]+>/g, ')')
      .replace(/\):\s*(boolean|string|FcmFailureKind|Uint8Array \| null)/g, ')')
      .replace(/ as Record<string, unknown>/g, '')
      .replace(/!\)/g, ')')
      .replace(/const expected = hexToBytes\(expectedHex\)!;/g, 'const expected = hexToBytes(expectedHex);');
  }
  src = src
    .replace(/^export async function /gm, 'async function ')
    .replace(/^export function /gm, 'function ')
    .replace(/^export const /gm, 'const ')
    .replace(/^export type .*$/gm, '');

  const sandbox = {
    Headers,
    TextEncoder,
    Uint8Array,
    crypto: globalThis.crypto,
    Math,
    Number,
    Array,
    Object,
    String,
    JSON,
    parseInt,
    moduleExports: {},
  };
  vm.runInNewContext(
    `${src}\nmoduleExports = { verifyInternalPushHeaders, classifyFcmError, normalizePushData };`,
    sandbox,
  );
  return sandbox.moduleExports;
}

const MIGRACIONES_FASE02 = [
  'supabase/migrations/20261218000001_fase021_motor_evaluacion.sql',
  'supabase/migrations/20261218000002_fase022_cosecha_periodos.sql',
  'supabase/migrations/20261218000003_fase023_propuestas_asistidas.sql',
  'supabase/migrations/20261218000004_fase024_programacion_control.sql',
  'supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql',
];

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

function prepararEntorno() {
  prepararHab021();
  function pedido(n, cantidad) {
    abrir(n);
    permiso(n);
    return resultado(2, confirmar(compra(n, cantidad))).id_pedido;
  }
  pedido(6, 4);
  pedido(7, 20);
  abrir(8);
  sql(`INSERT INTO private.agro_inventario_piloto(id_producto,id_actor,operacion,vence_en)
    VALUES ('${p(8)}','${u(2)}','venta_externa',now()+interval '1 hour');`);
  resultado(2, venta(8, 3));

  sql(`
    CREATE EXTENSION IF NOT EXISTS pgcrypto;
    ALTER TABLE public.historial_fases_producto RENAME COLUMN fecha_cambio TO fecha_transicion;
    ALTER TABLE public.historial_fases_producto ALTER COLUMN fecha_transicion TYPE timestamp
      USING fecha_transicion AT TIME ZONE 'UTC',
      ALTER COLUMN fecha_transicion SET DEFAULT (now() AT TIME ZONE 'UTC');
    CREATE TABLE public.categorias_agricolas (id_categoria integer PRIMARY KEY, nombre_categoria text NOT NULL);
    INSERT INTO public.categorias_agricolas VALUES (1, 'Hortalizas'), (2, 'Tubérculos');
    ALTER TABLE public.productos ADD COLUMN id_categoria integer DEFAULT 1 REFERENCES public.categorias_agricolas,
      ADD COLUMN fecha_estimada_cosecha date;
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,
      unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario,id_categoria)
    SELECT ('20000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,'${u(2)}',3,
      'Lote '||n,'unidad',5,n<>31,4,CASE WHEN n=32 THEN 2 ELSE 1 END FROM generate_series(30,37) n;
    UPDATE public.productos SET fecha_estimada_cosecha=${hoy} WHERE id_producto IN ('${p(30)}','${p(32)}');
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      SELECT id_producto,id_fase_actual,(now() AT TIME ZONE 'UTC')-interval '1 day' FROM public.productos;
    ALTER TABLE public.alertas_notificaciones
      ADD COLUMN IF NOT EXISTS leida boolean NOT NULL DEFAULT false,
      ADD COLUMN IF NOT EXISTS referencia_tipo text,
      ADD COLUMN IF NOT EXISTS referencia_id uuid;
  `);

  for (const nombre of [
    '20261214000000_inventario_automatico',
    '20261214000001_autorizacion_comercial_general',
    '20261215000000_hab031_resumen_publicaciones',
  ]) {
    archivo('supabase/migrations/' + nombre + '.sql');
  }
  for (const ruta of MIGRACIONES_FASE02) {
    archivo(ruta);
  }
  sql(`
    UPDATE private.agro_operaciones_comerciales
    SET habilitada = (operacion IN ('inventario', 'ventas_externas'));
    UPDATE private.fase024_configuracion SET habilitada = true, cron_expresion = '0 5,11,17,23 * * *';
  `);
}

function crearEntornoSimuladoTransportes(hmacSecret) {
  sql(`
    CREATE SCHEMA IF NOT EXISTS vault;
    CREATE TABLE vault.secrets (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      name text UNIQUE NOT NULL,
      secret text NOT NULL
    );
    CREATE VIEW vault.decrypted_secrets AS
      SELECT id, name, secret AS decrypted_secret FROM vault.secrets;
    INSERT INTO vault.secrets(name, secret) VALUES
      ('agro_fase052_edge_url', 'https://tatxjpawpldvlfsxozxd.supabase.co/functions/v1/send-push'),
      ('agro_fase052_push_hmac_secret', '${hmacSecret}'),
      ('agro_fase052_gateway_jwt', 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiJ9.firma_simulada_local');

    CREATE SCHEMA IF NOT EXISTS net;
    CREATE TABLE net.http_requests (
      id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      url text NOT NULL,
      body jsonb NOT NULL,
      params jsonb NOT NULL,
      headers jsonb NOT NULL,
      timeout_milliseconds integer NOT NULL,
      creado_en timestamptz NOT NULL DEFAULT clock_timestamp()
    );
    CREATE TABLE net._http_response (
      id bigint PRIMARY KEY,
      status_code integer,
      content text,
      headers jsonb,
      error_msg text,
      created timestamptz NOT NULL DEFAULT clock_timestamp()
    );
    CREATE FUNCTION net.http_post(
      url text, body jsonb DEFAULT '{}'::jsonb, params jsonb DEFAULT '{}'::jsonb,
      headers jsonb DEFAULT '{}'::jsonb, timeout_milliseconds integer DEFAULT 5000
    ) RETURNS bigint LANGUAGE plpgsql AS $net$
    DECLARE v_id bigint;
    BEGIN
      INSERT INTO net.http_requests(url, body, params, headers, timeout_milliseconds)
      VALUES (url, body, params, headers, timeout_milliseconds)
      RETURNING id INTO v_id;
      RETURN v_id;
    END;
    $net$;

    CREATE SCHEMA IF NOT EXISTS cron;
    CREATE TABLE cron.job (
      jobid bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      schedule text NOT NULL,
      command text NOT NULL,
      active boolean NOT NULL DEFAULT true,
      jobname text UNIQUE
    );
    CREATE FUNCTION cron.schedule(p_jobname text, p_schedule text, p_command text)
    RETURNS bigint LANGUAGE plpgsql AS $c$
    DECLARE v_id bigint;
    BEGIN
      INSERT INTO cron.job(jobname, schedule, command, active)
      VALUES (p_jobname, p_schedule, p_command, true)
      ON CONFLICT (jobname) DO UPDATE SET schedule = EXCLUDED.schedule, command = EXCLUDED.command, active = true
      RETURNING jobid INTO v_id;
      RETURN v_id;
    END;
    $c$;
    CREATE FUNCTION cron.unschedule(p_jobid bigint)
    RETURNS boolean LANGUAGE plpgsql AS $c$
    BEGIN
      DELETE FROM cron.job WHERE jobid = p_jobid;
      RETURN FOUND;
    END;
    $c$;
    SELECT cron.schedule('agro_fase024_evaluacion_periodica', '0 5,11,17,23 * * *',
      'SELECT private.fase024_ejecutar_programado(''cron'');');
  `);
}

async function main() {
  const aprobados = [];
  const { verifyInternalPushHeaders, classifyFcmError, normalizePushData } = cargarHelpersEdge();
  const secretPrueba = 'secreto_interno_fase052_prueba_segura_32bytes';

  prepararEntorno();
  crearEntornoSimuladoTransportes(secretPrueba);

  // Grupo 1: Instalación pasiva, RLS, aislamiento y privilegios exclusivos de service_role.
  archivo('agents/fase052_instalar_despacho_push.sql');
  assert.equal(sql('SELECT habilitado FROM private.fase025_push_config WHERE id IS TRUE;'), 'f');
  assert.equal(sql(`
    SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname='private'
      AND c.relname IN ('fase025_push_config','fase025_entregas_push','fase025_push_envios_http')
      AND c.relrowsecurity IS TRUE;
  `), '3');
  assert.equal(sql(`
    SELECT has_function_privilege('anon','public.fase052_autorizar_push(uuid,uuid,text)','EXECUTE')::text
      || '|' || has_function_privilege('authenticated','public.fase052_autorizar_push(uuid,uuid,text)','EXECUTE')::text
      || '|' || has_function_privilege('service_role','public.fase052_autorizar_push(uuid,uuid,text)','EXECUTE')::text;
  `), 'false|false|true');
  falla(actor(2) + `SELECT public.fase052_autorizar_push('${u(1)}','${u(2)}','pg_cron_fase025');`, '42501');
  aprobados.push('Instalación pasiva, RLS y privilegios exclusivos de service_role');

  // Grupo 2: Activación segura, cancelación previa de pospuestas/resueltas y promoción selectiva.
  const huellaAntes = huellaComercial();
  // Evaluar con push apagado: p(32) y p(30) generan propuestas y colas en pendiente_configuracion_remota.
  sql(`SELECT private.fase024_ejecutar_programado('cron');`);
  const prop11 = sql(`SELECT id_propuesta FROM private.fase023_propuestas WHERE id_producto='${p(32)}' AND estado='pendiente';`);
  const prop30 = sql(`SELECT id_propuesta FROM private.fase023_propuestas WHERE id_producto='${p(30)}' AND estado='pendiente';`);
  assert(prop11 && prop30, 'Deben existir propuestas pendientes para p(32) y p(30)');
  // Posponer prop30 antes de activar push -> no debe promoverse a pendiente_envio.
  sql(actor(2) + `SELECT public.agro_posponer_propuesta_fase('${prop30}','${u(990)}',${hoy}+3,'Luego');`);

  const actOut = archivo('agents/fase052_activar_push.sql');
  assert.match(actOut, /^t\|\*\/2 \* \* \* \*\|/m);
  assert.equal(sql(`SELECT estado FROM private.fase025_cola_push WHERE id_propuesta='${prop30}';`), 'cancelado');
  assert.equal(sql(`SELECT estado FROM private.fase025_cola_push WHERE id_propuesta='${prop11}';`), 'pendiente_envio');
  assert.equal(sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase025_despacho_push' AND active IS TRUE;"), '1');
  aprobados.push('Activación segura, limpieza de propuestas pospuestas y promoción selectiva');

  // Grupo 3: Despacho real pg_net + firma HMAC verificada byte a byte por phase_push.ts + fallo HTTP preserva aviso in-app.
  const desp1 = JSON.parse(sql('SELECT private.fase052_despachar_push_programado(false);'));
  assert.equal(desp1.ejecutado, true);
  assert.equal(desp1.enviados_http, 1);

  const reqJson = JSON.parse(sql('SELECT to_jsonb(r) FROM net.http_requests r ORDER BY id DESC LIMIT 1;'));
  assert.equal(
    reqJson.headers.Authorization,
    'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiJ9.firma_simulada_local',
    'Debe enviar Bearer anon JWT para compatibilidad con verify_jwt=true en Gateway',
  );
  const headersObj = new Headers(reqJson.headers);
  const verificacionOk = await verifyInternalPushHeaders(headersObj, reqJson.body, secretPrueba);
  assert.equal(verificacionOk.ok, true, 'La firma pgcrypto.hmac debe pasar verifyInternalPushHeaders');
  assert.equal(verificacionOk.actor, 'pg_cron_fase025');

  // Rechazo sin suplantación / secreto errado / timestamp expirado / cuerpo alterado.
  const verificacionMalSecreto = await verifyInternalPushHeaders(headersObj, reqJson.body, 'otro_secreto_distinto_123456');
  assert.equal(verificacionMalSecreto.ok, false);
  assert.equal(verificacionMalSecreto.status, 403);
  const verificacionExpirada = await verifyInternalPushHeaders(
    headersObj, reqJson.body, secretPrueba, Number(reqJson.headers['x-agro-internal-timestamp']) + 400,
  );
  assert.equal(verificacionExpirada.ok, false);
  assert.equal(verificacionExpirada.status, 401);
  const verificacionAlterada = await verifyInternalPushHeaders(
    headersObj, { ...reqJson.body, queue_id: u(9) }, secretPrueba,
  );
  assert.equal(verificacionAlterada.ok, false);
  assert.equal(verificacionAlterada.status, 403);

  // Aunque falle pg_net (p.ej. status 503), las notificaciones internas en fase025_notificaciones permanecen activas y no leídas.
  sql(`INSERT INTO net._http_response(id, status_code, error_msg) VALUES (${reqJson.id}, 503, 'upstream_down');`);
  sql(`UPDATE private.fase025_push_envios_http SET creado_en = clock_timestamp() - interval '4 minutes' WHERE id_solicitud_http = ${reqJson.id};`);
  const concil = JSON.parse(sql('SELECT private.fase052_conciliar_http_push();'));
  assert.equal(concil.reintentos, 1);
  assert.equal(sql(`SELECT estado FROM private.fase025_cola_push WHERE id_propuesta='${prop11}';`), 'fallo_temporal');
  assert.equal(sql(`SELECT estado_aviso FROM private.fase025_notificaciones WHERE id_propuesta='${prop11}';`), 'activo');
  assert.equal(sql(`SELECT leida_en IS NULL FROM private.fase025_notificaciones WHERE id_propuesta='${prop11}';`), 't');
  aprobados.push('Firma HMAC PostgreSQL -> Edge Function verificada y avisos internos intactos ante fallo HTTP');

  // Grupo 4: Autorización server-side, deduplicación por dispositivo, limpieza de tokens inválidos FCM y reintentos acotados.
  const tokenBueno = 'fcm-token-valido-owner-111';
  const tokenMalo = 'fcm-token-caducado-owner-222';
  const tokenAjeno = 'fcm-token-comprador-333';
  sql(`
    INSERT INTO auth.users(id) VALUES ('${u(2)}'), ('${u(3)}') ON CONFLICT DO NOTHING;
    INSERT INTO public.dispositivos_fcm(id_usuario, token) VALUES
      ('${u(2)}', '${tokenBueno}'), ('${u(2)}', '${tokenMalo}'), ('${u(3)}', '${tokenAjeno}');
  `);

  const qId = reqJson.body.queue_id;
  const dKey = reqJson.body.delivery_key;
  const svc = (q) => sql(`BEGIN;\nSET LOCAL ROLE service_role;\n${q}\nCOMMIT;`);
  const authOk = JSON.parse(svc(`SELECT public.fase052_autorizar_push('${qId}','${dKey}','pg_cron_fase025');`));
  assert.equal(authOk.autorizado, true);
  assert.equal(authOk.recipient_id, u(2), 'Solo el propietario recibe el push');
  const normData = normalizePushData(authOk.data);
  assert.equal(normData.kind, 'phase_proposal');
  assert.match(normData.route, /^\/products\/[0-9a-f-]+\?propuesta=[0-9a-f-]+$/);

  // Dispositivo 1 acepta; dispositivo 2 devuelve UNREGISTERED -> limpiar solo tokenMalo de u(2).
  assert.equal(classifyFcmError(404, '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}'), 'invalid_token');
  assert.equal(classifyFcmError(400, '{"error":{"status":"INVALID_ARGUMENT","message":"The registration token is not a valid FCM registration token"}}'), 'invalid_token');
  assert.equal(classifyFcmError(429, '{}'), 'retry');

  const hBueno = sha256Hex(tokenBueno);
  const hMalo = sha256Hex(tokenMalo);
  const rB = JSON.parse(svc(`SELECT public.fase052_reservar_dispositivo_push('${qId}','${hBueno}');`));
  const rM = JSON.parse(svc(`SELECT public.fase052_reservar_dispositivo_push('${qId}','${hMalo}');`));
  assert.equal(rB.estado, 'reservado');
  assert.equal(rM.estado, 'reservado');
  assert.equal(svc(`SELECT public.fase052_finalizar_dispositivo_push('${qId}','${hBueno}','${rB.intento}','enviado',NULL,NULL);`), 't');
  assert.equal(svc(`SELECT public.fase052_finalizar_dispositivo_push('${qId}','${hMalo}','${rM.intento}','token_invalido','${tokenMalo}','UNREGISTERED');`), 't');

  // Re-reservar dispositivo bueno -> 'aceptado' (no reenvía duplicado). Token malo eliminado; token ajeno preservado.
  assert.equal(JSON.parse(svc(`SELECT public.fase052_reservar_dispositivo_push('${qId}','${hBueno}');`)).estado, 'aceptado');
  assert.equal(sql(`SELECT count(*) FROM public.dispositivos_fcm WHERE id_usuario='${u(2)}' AND token='${tokenMalo}';`), '0');
  assert.equal(sql(`SELECT count(*) FROM public.dispositivos_fcm WHERE id_usuario='${u(3)}' AND token='${tokenAjeno}';`), '1');

  const cierreOk = svc(`SELECT public.fase052_cerrar_envio_push('${qId}','${dKey}',1,0,1,NULL);`);
  assert.equal(cierreOk, 'enviado');
  // Segundo intento sobre la misma cola devuelve duplicado=true.
  const authDup = JSON.parse(svc(`SELECT public.fase052_autorizar_push('${qId}','${dKey}','pg_cron_fase025');`));
  assert.equal(authDup.autorizado, false);
  assert.equal(authDup.duplicado, true);

  // Reactivar prop30 (evaluando en fecha +3) genera ciclo 2 y dispara el despacho inmediato ('reservado');
  // si luego se rechaza antes de enviar, fase052_autorizar_push cancela inmediatamente sin emitir push.
  sql(`SELECT private.fase024_ejecutar_programado('cron', ${hoy} + 3);`);
  const q30c2 = sql(`SELECT jsonb_build_object('q', id_cola, 'd', clave_entrega, 'e', estado)
    FROM private.fase025_cola_push WHERE id_propuesta='${prop30}' ORDER BY creado_en DESC LIMIT 1;`);
  const c2 = JSON.parse(q30c2);
  assert(c2.q && c2.d && c2.e === 'reservado', 'Reactivación debe encolar ciclo 2 y despacharlo inmediatamente');
  sql(actor(2) + `SELECT public.agro_rechazar_propuesta_fase('${prop30}','${u(991)}','No aplica',${hoy}+10);`);
  const authCancel = JSON.parse(svc(`SELECT public.fase052_autorizar_push('${c2.q}','${c2.d}','pg_cron_fase025');`));
  assert.equal(authCancel.autorizado, false);
  assert.equal(authCancel.estado, 'cancelado');
  aprobados.push('Deduplicación por dispositivo, limpieza de tokens inválidos, reactivación y cancelación tras cierre');

  // Grupo 5: Verificación READ ONLY, contratos chat intactos e invariancia comercial.
  const verOut = archivo('agents/fase052_verificar_push.sql');
  assert.match(verOut, /01_config_y_cron_push\|ACTIVO_UNICO\|/);
  assert.match(verOut, /03_seguridad_y_controles\|INTEGRO\|/);
  assert.equal(huellaComercial(), huellaAntes, 'El módulo push nunca debe alterar las 9 tablas comerciales');
  assert(sql("SELECT to_regprocedure('private.can_access_chat(uuid)');"), 'Contratos de chat intactos');
  assert.equal(sql("SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='dispositivos_fcm';"), '4');
  aprobados.push('Verificación READ ONLY, chat intacto e invariancia comercial');

  // Grupo 6: Pausa segura no destructiva del despacho push.
  const pausaOut = archivo('agents/fase052_pausar_push.sql');
  assert.match(pausaOut, /^f\|/m);
  assert.equal(sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase025_despacho_push';"), '0');
  assert.equal(sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica' AND active IS TRUE;"), '1');
  const verPost = archivo('agents/fase052_verificar_push.sql');
  assert.match(verPost, /01_config_y_cron_push\|PAUSADO_LIMPIO\|/);
  assert.equal(huellaComercial(), huellaAntes);
  aprobados.push('Pausa segura no destructiva conservando evaluación cron y datos internos');

  console.log(JSON.stringify({
    ok: true,
    entorno: 'PostgreSQL 17 local + Edge helpers Node/WebCrypto (pg_net/Vault/cron simulados)',
    pruebas: aprobados.length,
    grupos: aprobados,
  }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
