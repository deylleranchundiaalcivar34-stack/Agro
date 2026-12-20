const assert = require('node:assert/strict');
const { execFileSync, spawn, spawnSync } = require('node:child_process');
const { once } = require('node:events');
const { createInterface } = require('node:readline');
const { setTimeout: esperar } = require('node:timers/promises');
const path = require('node:path');

// Usar exclusivamente un clúster desechable. Cada ejecución crea su propia base.
const [psql, puerto, instalador] = process.argv.slice(2);
assert(psql && /^\d+$/.test(puerto) && /^[a-z_][a-z_0-9]*$/.test(instalador),
  'Uso: node agents/pruebas_chat03_local.cjs RUTA_PSQL PUERTO ROL_INSTALADOR');
const entorno = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^PG/i.test(k)));
Object.assign(entorno, {
  PGCLIENTENCODING: 'UTF8',
  PGPASSFILE: process.platform === 'win32' ? 'NUL' : '/dev/null',
  PGOPTIONS: '-c statement_timeout=12000 -c lock_timeout=9000',
});
const cwd = path.resolve(__dirname, '..');
const conexion = ['-X', '-w', '-h', '127.0.0.1', '-p', puerto, '-U', instalador,
  '-qAt', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose'];
const basePrueba = 'chat03_' + Date.now();
const base = [...conexion, '-d', basePrueba];
const opciones = { cwd, env: entorno, encoding: 'utf8' };
const sql = (texto) => execFileSync(psql, base, { ...opciones, input: texto }).replace(/\r\n/g, '\n').trim();
const archivo = (nombre) => execFileSync(psql, [...base, '-f', nombre], opciones);
const falla = (texto, codigo) => {
  const r = spawnSync(psql, base, { ...opciones, input: texto });
  assert.notEqual(r.status, 0, r.stdout);
  assert.match(r.stderr, new RegExp(codigo));
};
const u = (n) => '10000000-0000-0000-0000-' + String(n).padStart(12, '0');
const p = (n) => '20000000-0000-0000-0000-' + String(n).padStart(12, '0');
const h = (n) => '30000000-0000-0000-0000-' + String(n).padStart(12, '0');
const s = (n) => '40000000-0000-0000-0000-' + String(n).padStart(12, '0');
const actor = (n) => "SET ROLE authenticated; SET request.jwt.claim.sub = '" + u(n) + "';\n";
const envio = (solicitud, producto, cantidad = 2) =>
  "SELECT public.chat03_enviar_solicitud('" + s(solicitud) + "','" + p(producto)
    + "'," + cantidad + ",'Consulta');\n";
const respuesta = (solicitud, decision) =>
  "SELECT public.chat03_responder_solicitud('" + s(solicitud) + "'," + decision + ");\n";
const mensaje = (conversacion, remitente) =>
  "INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES ('"
    + conversacion + "','" + u(remitente) + "','Mensaje nuevo');\n";
const migration = 'supabase/migrations/20261208000002_chat_conversaciones_unificadas.sql';
const migraciones = [
  '20261107161259_chat_unique_realtime.sql',
  '20261118032308_contact_requests_and_notifications.sql',
  '20261118033120_show_contact_request_message_in_chat.sql',
  '20261118041109_chat_read_receipts_and_images.sql',
  '20261122040126_fcm_device_tokens_and_message_notifications.sql',
  '20261204000000_base_inventario.sql',
  '20261204000001_historial_inventario.sql',
  '20261204000002_recibo_inventario.sql',
  '20261208000000_piloto_inventario_basico.sql',
  '20261205000001_ventas_externas.sql',
  '20261208000001_piloto_ventas_externas.sql',
];

function preparar() {
  execFileSync(psql, [...conexion, '-d', 'postgres'], { ...opciones, input: [
    'CREATE DATABASE ' + basePrueba + ' TEMPLATE template0;',
    'DO $$ DECLARE nombre text; BEGIN',
    "FOREACH nombre IN ARRAY ARRAY['anon','authenticated','service_role','authenticator','agro_direct_sale_executor'] LOOP",
    " IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname=nombre) THEN EXECUTE format('CREATE ROLE %I',nombre); END IF;",
    'END LOOP; END $$;',
  ].join('\n') });
  // Base mínima previa a las migraciones, con las políticas de chat de la captura.
  sql([
    'CREATE SCHEMA auth; CREATE SCHEMA private; CREATE SCHEMA agro_direct_sale_private; CREATE SCHEMA storage;',
    'CREATE PUBLICATION supabase_realtime;',
    'GRANT USAGE ON SCHEMA auth, private, storage TO authenticated;',
    'GRANT USAGE ON SCHEMA agro_direct_sale_private TO agro_direct_sale_executor;',
    'CREATE TABLE auth.users(id uuid PRIMARY KEY);',
    'CREATE TABLE public.usuarios(id_usuario uuid PRIMARY KEY, rol text NOT NULL);',
    'CREATE TABLE public.fases_comercializacion(id_fase integer PRIMARY KEY, nombre_fase text NOT NULL);',
    "INSERT INTO public.fases_comercializacion VALUES (1,'Venta directa');",
    'CREATE TABLE public.productos(id_producto uuid PRIMARY KEY, id_productor uuid NOT NULL REFERENCES public.usuarios,',
    ' id_fase_actual integer NOT NULL REFERENCES public.fases_comercializacion, nombre_producto text NOT NULL,',
    ' unidad_medida text, cantidad_disponible numeric(10,2) NOT NULL, estado_publicacion boolean,',
    ' CONSTRAINT productos_cantidad_disponible_positiva CHECK (cantidad_disponible > 0));',
    'CREATE TABLE public.chats_negociacion(id_chat uuid PRIMARY KEY DEFAULT gen_random_uuid(),',
    ' id_producto uuid NOT NULL REFERENCES public.productos ON DELETE CASCADE,',
    ' id_comprador uuid NOT NULL REFERENCES public.usuarios, fecha_inicio timestamptz NOT NULL DEFAULT now());',
    'CREATE TABLE public.mensajes(id_mensaje uuid PRIMARY KEY DEFAULT gen_random_uuid(),',
    ' id_chat uuid NOT NULL REFERENCES public.chats_negociacion ON DELETE CASCADE,',
    ' id_remitente uuid NOT NULL REFERENCES public.usuarios, contenido text, fecha_hora_envio timestamptz DEFAULT now());',
    'CREATE TABLE public.alertas_notificaciones(id_notificacion uuid PRIMARY KEY DEFAULT gen_random_uuid(),',
    ' id_usuario_receptor uuid NOT NULL REFERENCES public.usuarios, titulo text, mensaje_cuerpo text);',
    'CREATE TABLE storage.buckets(id text PRIMARY KEY, name text, public boolean, file_size_limit integer, allowed_mime_types text[]);',
    'CREATE TABLE storage.objects(bucket_id text, name text, PRIMARY KEY(bucket_id,name));',
    "CREATE FUNCTION storage.foldername(text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$ SELECT string_to_array($1, '/') $$;",
    "CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;",
    'CREATE FUNCTION private.has_role(text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$',
    ' SELECT EXISTS(SELECT FROM public.usuarios WHERE id_usuario=auth.uid() AND rol=$1) $$;',
    'CREATE FUNCTION private.can_access_chat(chat_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $$',
    ' SELECT EXISTS(SELECT FROM public.chats_negociacion c JOIN public.productos p USING (id_producto)',
    '  WHERE c.id_chat=chat_id AND auth.uid() IN (c.id_comprador,p.id_productor)) $$;',
    'GRANT SELECT ON public.productos TO authenticated;',
    'GRANT SELECT, INSERT ON public.chats_negociacion, public.mensajes, storage.objects TO authenticated;',
    'ALTER TABLE public.chats_negociacion ENABLE ROW LEVEL SECURITY;',
    'ALTER TABLE public.mensajes ENABLE ROW LEVEL SECURITY;',
    'ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;',
    'CREATE POLICY chats_select_participants ON public.chats_negociacion FOR SELECT TO authenticated USING (private.can_access_chat(id_chat));',
    'CREATE POLICY chats_insert_legacy ON public.chats_negociacion FOR INSERT TO authenticated WITH CHECK (id_comprador=auth.uid());',
    'CREATE POLICY mensajes_select_participants ON public.mensajes FOR SELECT TO authenticated USING (private.can_access_chat(id_chat));',
    'CREATE POLICY mensajes_insert_sender_participant ON public.mensajes FOR INSERT TO authenticated',
    ' WITH CHECK (id_remitente=auth.uid() AND private.can_access_chat(id_chat));',
  ].join('\n'));
  // El fixture necesita el DDL de inventario, cuyos archivos activos son marcadores.
  for (const nombre of migraciones) {
    const ruta = nombre.startsWith('202612')
      ? 'supabase/historico_no_ejecutar/int-04.1/'
      : 'supabase/migrations/';
    archivo(ruta + nombre);
  }

  const historico = h(1) + '/' + u(3) + '/foto.webp';
  sql([
    "INSERT INTO public.usuarios VALUES ('" + u(1) + "','producer'),('" + u(2) + "','producer'),",
    " ('" + u(3) + "','buyer'),('" + u(4) + "','producer');",
    'INSERT INTO public.productos VALUES ' + [2, 2, 1, 1, 2].map((titular, i) =>
      "('" + p(i + 1) + "','" + u(titular) + "',1,'Producto " + (i + 1) + "','unidad',20,true)").join(',') + ';',
    "INSERT INTO public.chats_negociacion(id_chat,id_producto,id_comprador) VALUES ('" + h(1) + "','" + p(1) + "','" + u(3) + "'),",
    " ('" + h(2) + "','" + p(2) + "','" + u(3) + "');",
    "INSERT INTO public.solicitudes_contacto(id_solicitud,id_producto,id_comprador,cantidad_solicitada,mensaje_inicial,estado_solicitud,id_chat)",
    " VALUES ('" + s(10) + "','" + p(1) + "','" + u(3) + "',2,'Solicitud histórica','aceptada','" + h(1) + "');",
    "INSERT INTO public.mensajes(id_chat,id_remitente,contenido,tipo_contenido,adjunto_ruta) VALUES",
    " ('" + h(1) + "','" + u(3) + "','Foto','imagen','" + historico + "');",
    "INSERT INTO storage.objects VALUES ('chat-attachments','" + historico + "');",
    "INSERT INTO public.chats_lecturas(id_chat,id_usuario,leido_hasta) VALUES ('" + h(1) + "','" + u(3) + "',now());",
    "SELECT private.agro_inventario_abrir('" + p(1) + "','" + u(2) + "','Saldo de prueba',gen_random_uuid());",
    "INSERT INTO private.agro_inventario_piloto (id_producto,id_actor,operacion,vence_en) VALUES",
    " ('" + p(1) + "','" + u(2) + "','venta_externa',now() + interval '1 day');",
    actor(2),
    "SELECT public.agro_registrar_venta_externa('" + p(1) + "',1,'unidad','feria',gen_random_uuid());",
    'RESET ROLE;',
    'CREATE FUNCTION public.agro_crear_contraoferta() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;',
  ].join('\n'));
}

const estadoInventario = () => sql([
  'SELECT jsonb_build_array(',
  ' (SELECT jsonb_agg(p ORDER BY id_producto) FROM public.productos p),',
  ' (SELECT jsonb_agg(m ORDER BY id_movimiento) FROM public.movimientos_inventario m),',
  ' (SELECT jsonb_agg(v ORDER BY id_movimiento) FROM private.ventas_externas v),',
  ' (SELECT jsonb_agg(a ORDER BY id_producto,operacion) FROM private.agro_inventario_piloto a),',
  ' (SELECT count(*) FROM private.agro_inventario_corte),',
  ' (SELECT last_value FROM public.movimientos_inventario_id_movimiento_seq),',
  " pg_get_functiondef('public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)'::regprocedure),",
  " has_function_privilege('authenticated','public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)','EXECUTE'));",
].join('\n'));

function sesion(nombre) {
  const proceso = spawn(psql, base, { ...opciones, env: { ...entorno, PGAPPNAME: nombre } });
  const salida = createInterface({ input: proceso.stdout });
  let errores = '';
  proceso.stderr.setEncoding('utf8').on('data', (parte) => { errores += parte; });
  const fin = once(proceso, 'close');
  return {
    enviar: (texto) => proceso.stdin.write(texto),
    cerrar: () => proceso.stdin.end(),
    terminar: () => { if (proceso.exitCode === null) proceso.kill(); },
    async linea() {
      return Promise.race([
        once(salida, 'line').then(([linea]) => linea),
        fin.then(() => { throw new Error(errores || 'Sesión cerrada antes de responder'); }),
      ]);
    },
    async confirmar() {
      const [codigo] = await fin;
      assert.equal(codigo, 0, errores);
    },
  };
}

async function concurrencia() {
  const a = sesion('chat03_a');
  const b = sesion('chat03_b');
  try {
    const primera = a.linea();
    a.enviar(actor(1) + 'BEGIN;\n' + envio(30, 5));
    const ganadora = await primera;
    const segunda = b.linea();
    // Evitar un rechazo sin manejar si la sesión falla antes de medir el bloqueo.
    segunda.catch(() => {});
    b.enviar(actor(2) + 'BEGIN;\n' + envio(31, 3));
    let bloqueo = false;
    for (let intento = 0; intento < 25 && !bloqueo; intento++) {
      bloqueo = sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='chat03_b'"
        + " AND cardinality(pg_blocking_pids(pid)) > 0);") === 't';
      if (!bloqueo) await esperar(100);
    }
    assert(bloqueo, 'Se esperaba una colisión concurrente en la pareja');
    a.enviar('COMMIT;\n');
    assert.equal(await segunda, ganadora);
    b.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert.equal(sql("SELECT count(DISTINCT id_conversacion) || ':' || count(*) FROM public.solicitudes_contacto"
      + " WHERE id_solicitud IN ('" + s(30) + "','" + s(31) + "');"), '1:2');
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  preparar();
  const antes = estadoInventario();
  // La incoherencia aborta sin incorporar parcialmente el historial.
  sql("INSERT INTO public.mensajes(id_chat,id_remitente,contenido) VALUES ('" + h(2) + "','" + u(4) + "','inválido');");
  falla('\\i ' + migration + '\n', 'requiere revisión histórica');
  assert.equal(sql("SELECT to_regclass('public.conversaciones_privadas') IS NULL;"), 't');
  sql("DELETE FROM public.mensajes WHERE contenido='inválido';");
  archivo(migration);
  const historico = sql('SELECT id_conversacion FROM public.conversaciones_privadas WHERE habilitada_en IS NOT NULL;');
  assert.equal(sql("SELECT count(*) FROM public.conversaciones_chats_historicos WHERE id_conversacion='" + historico + "';"), '2');
  assert.equal(sql(actor(3) + 'SELECT count(*) FROM public.mensajes; SELECT count(*) FROM public.chats_lecturas;'
    + " SELECT count(*) FROM storage.objects WHERE bucket_id='chat-attachments';"), '1\n1\n1');
  assert.equal(sql(actor(4) + 'SELECT count(*) FROM public.chats_negociacion; SELECT count(*) FROM public.mensajes;'
    + ' SELECT count(*) FROM public.chats_lecturas; SELECT count(*) FROM storage.objects;'), '0\n0\n0\n0');
  assert.equal(sql(actor(3) + envio(14, 2)), historico);
  sql(actor(3) + mensaje(historico, 3));

  await concurrencia();
  const conversacion = sql(actor(1) + envio(30, 5));
  assert.equal(sql(actor(2) + envio(31, 3)), conversacion);
  assert.equal(sql(actor(1) + envio(32, 1)), conversacion);
  falla(actor(1) + envio(32, 1, 3), '22023');
  falla(actor(1) + envio(33, 1, 99), '23514');
  falla(actor(1) + mensaje(conversacion, 1), '42501');
  const ruta = conversacion + '/' + u(1) + '/nueva.webp';
  falla(actor(1) + "INSERT INTO storage.objects VALUES ('chat-attachments','" + ruta + "');", '42501');
  falla(actor(4) + respuesta(30, true), '42501');
  falla(actor(1) + respuesta(30, true), '42501');
  falla(actor(1) + "UPDATE public.solicitudes_contacto SET estado_solicitud='aceptada';", '42501');
  falla(actor(1) + "INSERT INTO public.chats_negociacion(id_producto,id_comprador) VALUES ('" + p(5) + "','" + u(1) + "');", '42501');
  falla(actor(2) + "SELECT public.respond_to_contact_request('" + s(30) + "',true);", '42501');
  falla(actor(2) + 'SELECT public.agro_crear_contraoferta();', '42501');
  assert.equal(sql(actor(4) + 'SELECT count(*) FROM public.chat03_tarjetas_solicitud;'
    + ' SELECT count(*) FROM public.conversaciones_privadas;'), '0\n0');
  assert.equal(sql(actor(2) + respuesta(30, false) + respuesta(30, false)), conversacion + '\n' + conversacion);
  falla(actor(1) + mensaje(conversacion, 1), '42501');
  assert.equal(sql(actor(1) + respuesta(31, true) + respuesta(31, true)), conversacion + '\n' + conversacion);
  falla(actor(1) + respuesta(31, false), 'P0001');
  assert.equal(sql(actor(2) + "SELECT string_agg(estado_solicitud,',' ORDER BY id_solicitud)"
    + " FROM public.chat03_tarjetas_solicitud WHERE id_conversacion='" + conversacion + "';"),
  'rechazada,aceptada,pendiente');
  sql(actor(1) + mensaje(conversacion, 1));
  falla(actor(4) + mensaje(conversacion, 4), '42501');
  falla(actor(1) + mensaje(conversacion, 2), '42501');
  assert.equal(sql(actor(1) + "SELECT private.can_access_chat('" + conversacion + "');"), 'f');
  sql(actor(1) + "INSERT INTO storage.objects VALUES ('chat-attachments','" + ruta + "');"
    + ' INSERT INTO public.mensajes(id_conversacion,id_remitente,tipo_contenido,adjunto_ruta)'
    + " VALUES ('" + conversacion + "','" + u(1) + "','imagen','" + ruta + "');");
  falla(actor(1) + "INSERT INTO public.mensajes(id_conversacion,id_remitente,tipo_contenido)"
    + " VALUES ('" + conversacion + "','" + u(1) + "','imagen');", '23514');
  assert.equal(sql(actor(2) + "SELECT count(*) FROM storage.objects WHERE name='" + ruta + "';"), '1');
  assert.equal(sql(actor(4) + "SELECT count(*) FROM storage.objects WHERE name='" + ruta + "';"), '0');
  falla("DELETE FROM public.productos WHERE id_producto='" + p(5) + "';", 'AGRO_ACTIVIDAD_COMERCIAL');
  assert.equal(sql("SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='" + s(30) + "';"), '2');
  assert.equal(sql("SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='" + conversacion + "';"), '2');
  assert.equal(sql("SELECT count(*) FROM pg_publication_tables WHERE pubname='supabase_realtime'"
    + " AND tablename IN ('solicitudes_contacto','mensajes','chats_lecturas','alertas_notificaciones');"), '4');
  assert.equal(estadoInventario(), antes);
  console.log('CHAT-03: incorporación, concurrencia, reintentos, estados, RLS, adjuntos, alertas e inventario aprobados.');
}

// El ensayo de pedidos comparte esta base sintética y sus conexiones locales.
module.exports = { preparar, sql, archivo, falla, actor, sesion, u, p, s, envio, respuesta, migration };
if (require.main === module) {
  main().catch((e) => { console.error(e); process.exitCode = 1; });
}
