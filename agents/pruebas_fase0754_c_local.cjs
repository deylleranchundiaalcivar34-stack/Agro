// Pruebas locales para FASE-07.5.4.C: exportación pre-migración, postchecks 1..3,
// reversión estructural en orden inverso (3->2->1), protección ante datos nuevos y
// desactivación funcional no destructiva en PostgreSQL 17.
// Uso: powershell -File agents/ejecutar_validacion_pg17_local.ps1 -Suites agents/pruebas_fase0754_c_local.cjs
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla, actor, p, u, s } = require('./pruebas_chat03_local.cjs');
const mensaje = (conv, remitente, txt = 'Mensaje') =>
  `INSERT INTO public.mensajes(id_conversacion, id_remitente, contenido) VALUES ('${conv}', '${u(remitente)}', '${txt}');`;
const { hoy, leer: evaluar, de, bloqueado } = require('./pruebas_fase021_local.cjs');
const { prepararEntorno, claims, leer, consultarOrganico, responder, contexto, ofrecer, fotoComercial } =
  require('./pruebas_fase0753_c_local.cjs');

const mig1 = 'supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql';
const mig2 = 'supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql';
const mig3 = 'supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql';

const expOriginales = 'agents/fase0754_c_exportar_originales.sql';
const post1 = 'agents/fase0754_c_postcheck_1_fase073.sql';
const post2 = 'agents/fase0754_c_postcheck_2_org03.sql';
const post3 = 'agents/fase0754_c_postcheck_3_org04.sql';
const desactivar = 'agents/fase0754_c_desactivar_funcionalidad.sql';
const rev3 = 'agents/fase0754_c_revertir_3_org04.sql';
const rev2 = 'agents/fase0754_c_revertir_2_org03.sql';
const rev1 = 'agents/fase0754_c_revertir_1_fase073.sql';

const parseCheckRows = (raw) => {
  const filas = raw.trim().split('\n').filter(Boolean).map((l) => {
    const [verificacion, estado, detalle] = l.split('|');
    return { verificacion, estado, detalle };
  });
  const resumen = filas.find((f) => f.verificacion === '00_RESUMEN_GLOBAL');
  assert(resumen, `Falta 00_RESUMEN_GLOBAL en:\n${raw}`);
  assert.equal(resumen.estado, 'OK_LISTO', `Postcheck con alerta:\n${raw}`);
  return filas;
};

const fotoChat = () =>
  sql(
    'SELECT jsonb_build_array(' +
      ['public.conversaciones_privadas', 'public.solicitudes_contacto', 'public.mensajes',
        'public.chat04_lecturas', 'public.alertas_notificaciones', 'private.negociaciones_comerciales']
        .map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`)
        .join(',') +
      ');',
  );

const reservaAbierta = () =>
  sql(
    `SELECT cantidad_disponible || '|' || COALESCE((
       SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)::text
       FROM public.movimientos_inventario m WHERE m.id_producto = '${p(6)}' AND m.id_reserva IS NOT NULL
     ), '0') FROM public.productos WHERE id_producto = '${p(6)}';`,
  );

function main() {
  let lineaBaseComercial;
  let lineaBaseChat;
  let lineaBaseReserva;
  let ddlOriginalEvaluar;

  const convHistorica = prepararEntorno((idConv) => {
    // 1. Sembrar controles comerciales activos, cron.job remoto equivalente, referencia y mensajes históricos.
    sql(`
      UPDATE private.agro_operaciones_comerciales SET habilitada = true
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos') AND NOT habilitada;

      CREATE SCHEMA IF NOT EXISTS supabase_migrations;
      CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
        version text PRIMARY KEY,
        statements text[],
        name text
      );
      INSERT INTO supabase_migrations.schema_migrations(version, name) VALUES
        ('20261218000005', 'fase025_notificaciones_avisos')
      ON CONFLICT DO NOTHING;

      CREATE SCHEMA IF NOT EXISTS cron;
      CREATE SEQUENCE IF NOT EXISTS cron.jobid_seq;
      CREATE TABLE IF NOT EXISTS cron.job (
        jobid bigint PRIMARY KEY DEFAULT nextval('cron.jobid_seq'),
        schedule text NOT NULL,
        command text NOT NULL,
        active boolean NOT NULL DEFAULT true,
        jobname text NOT NULL
      );
      INSERT INTO cron.job(jobname, schedule, command, active) VALUES
        ('agro_fase024_evaluacion_periodica', '0 5,11,17,23 * * *', 'SELECT private.fase024_ejecutar_programado();', true),
        ('agro_fase025_despacho_push', '*/2 * * * *', 'SELECT private.fase052_despachar_push_programado();', true);

      INSERT INTO public.productos_referencia(nombre, id_categoria, variedad, fuente, estado)
      VALUES ('Mora', 1, NULL, 'local', 'aprobado');
      UPDATE public.historial_fases_producto SET fecha_transicion = (${hoy} - 1) + time '05:00' WHERE id_producto = '${p(14)}';
      INSERT INTO public.historial_fases_producto(id_producto, id_fase_nueva, fecha_transicion)
      VALUES ('${p(14)}', 1, (${hoy} - 40) + time '06:00');
    `);
    leer(5, `SELECT public.agro_admin_configurar_periodos('${u(600)}', ${hoy}, 120, 60, NULL, 1, NULL, false);`);
    leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}', ${hoy} - 40, '${u(901)}', 0, NULL);`);
    sql(actor(1) + mensaje(idConv, 1));
    sql(actor(2) + `SELECT public.chat04_marcar_lectura('${idConv}', now() + interval '1 second');`);

    lineaBaseComercial = fotoComercial();
    lineaBaseChat = fotoChat();
    lineaBaseReserva = reservaAbierta();

    // 2. Validar exportación READ ONLY previa a las migraciones.
    const exportRaw = archivo(expOriginales).trim();
    const exportFilas = exportRaw.split('\n').filter(Boolean);
    assert(exportFilas.some((l) => l.startsWith('01_funciones|private.fase021_evaluar(')), 'Falta fase021_evaluar en export');
    assert(exportFilas.some((l) => l.startsWith('02_vista|public.chat03_tarjetas_solicitud|')), 'Falta vista en export');
    assert(exportFilas.some((l) => l.startsWith('03_triggers|public.solicitudes_contacto.agro_inventario_validar_solicitud|')), 'Falta trigger en export');
    assert(exportFilas.some((l) => l.startsWith('06_linea_base|resumen|')), 'Falta linea base en export');
    ddlOriginalEvaluar = sql(
      `SELECT encode(sha256(convert_to(replace(pg_get_functiondef(to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)')), E'\\r\\n', E'\\n'), 'UTF8')), 'hex');`,
    );
    console.log('1. Exportación READ ONLY de definiciones originales OK.');

    // 3. Instalación secuencial 1 -> 2 -> 3 con verificación posterior por paso.
    archivo(mig1);
    parseCheckRows(archivo(post1));
    archivo(mig2);
    parseCheckRows(archivo(post2));
    archivo(mig3);
    parseCheckRows(archivo(post3));
    console.log('2. Instalación secuencial 1->2->3 y postchecks 1..3 OK_LISTO.');

    // 4. Orden obligatorio de reversión: impedir 2 antes de 3, y 1 antes de 2.
    falla(readFileSync(rev2, 'utf8'), '55000');
    falla(readFileSync(rev1, 'utf8'), '55000');

    // 5. Reversión estructural limpia (sin datos de usuario posteriores a la instalación): 3 -> 2 -> 1.
    archivo(rev3);
    assert.equal(sql(`SELECT count(*) FROM pg_attribute WHERE attrelid='public.chat03_tarjetas_solicitud'::regclass AND attnum>0 AND NOT attisdropped;`), '13');
    assert.notEqual(sql(`SELECT to_regclass('public.solicitudes_contacto_unica_pendiente_idx');`), '');
    assert.equal(sql(`SELECT to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)') IS NULL;`), 't');

    archivo(rev2);
    assert.equal(sql(`SELECT to_regclass('private.org03_lotes') IS NULL;`), 't');
    assert.notEqual(sql(`SELECT to_regprocedure('public.agro_impedir_venta_organica()');`), '');

    archivo(rev1);
    assert.equal(sql(`SELECT to_regclass('private.fase073_control') IS NULL;`), 't');
    assert.equal(
      sql(`SELECT encode(sha256(convert_to(replace(prosrc, E'\\r\\n', E'\\n'), 'UTF8')), 'hex') FROM pg_proc WHERE oid = to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)');`),
      'c53660ab18b38e88479a644600297f1857ddd9f4ce304c2d098080b9c3317115',
      'private.fase021_evaluar debe restaurar exactamente la huella prosrc de producción (20261218000001)',
    );
    assert.equal(de(evaluar(), 14).dias_umbral, 180);
    assert.equal(fotoComercial(), lineaBaseComercial);
    assert.equal(fotoChat(), lineaBaseChat);
    assert.equal(reservaAbierta(), lineaBaseReserva);
    console.log('3. Reversión estructural limpia en orden inverso (3->2->1) y restauración exacta OK.');
    // prepararEntorno ejecutará ahora mig1 -> mig2 -> mig3 verificando reinstalabilidad limpia.
  });

  // 6. Tras reinstalar limpiamente las 3 migraciones, comprobar postcheck 3.
  parseCheckRows(archivo(post3));

  // 7. Activar controles temporalmente en el clúster local y generar uso real nuevo.
  sql(`
    UPDATE private.fase073_control SET habilitada = true WHERE id IS TRUE;
    UPDATE private.org03_control SET habilitada = true WHERE id IS TRUE;
  `);
  const catMora = sql(`SELECT id FROM public.productos_referencia WHERE nombre='Mora' LIMIT 1;`);
  assert(Number(catMora) > 0);
  sql(actor(5) + `SELECT public.agro_admin_agrupar_referencia('${u(910)}', ${catMora}, ${catMora}, true, 0);`);
  sql(actor(2) + `SELECT public.agro_clasificar_publicacion('${u(911)}', '${p(14)}', ${catMora}, 0);`);
  sql(actor(5) + `SELECT public.agro_admin_configurar_periodos_tipo('${u(912)}', ${catMora}, ${hoy}, 15, 25, NULL, false);`);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}', '${u(913)}', 0, 3.25);`);
  leer(2, ofrecer(41, 914, 1, true));

  const convOrganica = sql(actor(1) + consultarOrganico(801, 41, 2, 'Solicitud orgánica activa'));
  assert.equal(sql(actor(2) + responder(801, true)), convOrganica);
  sql(actor(1) + mensaje(convOrganica, 1));
  // Reserva abierta p(6) sigue bloqueada y operaciones comerciales en sala orgánica fallan.
  bloqueado(evaluar(), 6, 'pedido_abierto', 'reserva_abierta');
  falla(actor(1) + `SELECT public.neg01_operar('crear','${s(801)}','${u(915)}',NULL,NULL,NULL,1,'unidad',2,'venta directa','Prohibida');`, '42501');

  const fotoAntesProteccion = fotoChat();
  const regsAntes = sql(`SELECT count(*) FROM private.fase021_reglas WHERE id_tipo IS NOT NULL;`);
  assert.equal(regsAntes, '1');

  // 8. Nivel 2 DEBE rechazar reversión destructiva cuando existen datos nuevos de usuarios.
  falla(readFileSync(rev3, 'utf8'), '55000');
  falla(readFileSync(rev2, 'utf8'), '55000');
  falla(readFileSync(rev1, 'utf8'), '55000');
  assert.equal(fotoChat(), fotoAntesProteccion, 'La negativa de reversión no debe tocar conversaciones ni mensajes');
  console.log('4. Guardia de protección frente a borrado de datos nuevos y conversaciones OK.');

  // 9. Nivel 1 (desactivación funcional no destructiva): vuelve a modo seguro conservando TODO.
  archivo(desactivar);
  assert.equal(sql('SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;'), 'f|f');
  // Nuevas operaciones FASE-07.3 / ORG-03 / ORG-04 quedan bloqueadas.
  falla(actor(5) + `SELECT public.agro_admin_configurar_periodos_tipo('${u(916)}', ${catMora}, ${hoy}, 10, 20, NULL, false);`, '55000');
  falla(actor(2) + ofrecer(41, 917, 2, false), '55000');
  falla(actor(3) + consultarOrganico(802, 41, 1, 'Bloqueada al apagar'), '55000');
  // Evaluador legado operativo: usa regla categoría id_regla=1 (umbral 120+60=180), NO la de tipo (15+25=40).
  assert.equal(de(evaluar(), 14).dias_umbral, 180);
  // Reserva abierta p(6) protegida, datos y conversaciones previas y nuevas intactos.
  bloqueado(evaluar(), 6, 'pedido_abierto', 'reserva_abierta');
  assert.equal(reservaAbierta(), lineaBaseReserva);
  assert.equal(fotoChat(), fotoAntesProteccion);
  // La conversación orgánica aceptada sigue legible (oferta_disponible=false) y escribible en chat, pero bloqueada comercialmente.
  const ctxPost = leer(1, contexto(801));
  assert.equal(ctxPost.contexto, 'organico');
  assert.equal(ctxPost.oferta_disponible, false);
  assert.equal(ctxPost.puede_escribir, true);
  assert.equal(ctxPost.permite_operaciones_comerciales, false);
  sql(actor(1) + mensaje(convOrganica, 1));
  falla(actor(1) + `SELECT public.neg01_operar('crear','${s(801)}','${u(918)}',NULL,NULL,NULL,1,'unidad',2,'venta directa','Prohibida');`, '42501');
  // Controles comerciales y Cron intactos.
  assert.equal(sql(`SELECT count(*), bool_and(habilitada) FROM private.agro_operaciones_comerciales WHERE operacion IN ('inventario','ventas_externas','confirmar_pedidos');`), '3|t');
  assert.equal(sql(`SELECT count(*) FROM cron.job WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica','agro_fase025_despacho_push');`), '2');
  console.log('5. Nivel 1 (desactivación no destructiva) y preservación integral OK.');
}

main();
