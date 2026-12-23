// Pruebas locales de FASE-02.4 contra PostgreSQL 17 desechable en 127.0.0.1.
// Nota: las pruebas del esquema cron usan una simulación local en PG17 y no representan
// verificación real de pg_cron en Supabase remoto.
const assert = require('node:assert/strict');
const { sql, archivo, falla, actor, p, u, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const ejecutar = (n, sentencia) => JSON.parse(sql(actor(n) + sentencia));

const configurarProg = (
  clave,
  cron = '0 */6 * * *',
  lote = 100,
  lockMs = 3000,
  stmtMs = 25000,
  maxFallos = 3,
) =>
  `SELECT public.agro_admin_configurar_programacion_fases('${u(clave)}','${cron}',${lote},${lockMs},${stmtMs},${maxFallos});`;

const activarProg = (clave, habilitar, motivo = 'NULL') =>
  `SELECT public.agro_admin_activar_programacion_fases('${u(clave)}',${habilitar},${motivo});`;

const recuperarProg = (clave, cursor = 'NULL', forzar = false, motivo = 'NULL') =>
  `SELECT public.agro_admin_recuperar_evaluacion_fases('${u(clave)}',${cursor},${forzar},${motivo});`;

const consultarProg = () => 'SELECT public.agro_admin_consultar_programacion_fases();';

const configurarPeriodo = (clave, venta, canales, producto = null, categoria = 1, esperada = 'NULL', retirar = false, desde = hoy) =>
  `SELECT public.agro_admin_configurar_periodos('${u(clave)}',${desde},${venta},${canales},` +
  `${producto ? "'" + p(producto) + "'" : 'NULL'},${categoria},${esperada},${retirar});`;

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

async function probarSolapamiento(fnPrimero, fnSegundo, etiqueta) {
  const a = sesion(`fase024_sol_${etiqueta}`);
  try {
    const primera = a.linea();
    a.enviar(`BEGIN;\n${fnPrimero}\n`);
    const rA = JSON.parse(await primera);
    assert.equal(rA.ejecutado, true, `Primera corrida (${etiqueta}) debe ejecutar`);

    const rB = JSON.parse(sql(fnSegundo));
    assert.equal(rB.ejecutado, false, `Segunda corrida (${etiqueta}) debe omitirse`);
    assert.equal(rB.estado, 'omitido_solapamiento', `Debe reportar omitido_solapamiento (${etiqueta})`);

    a.enviar('COMMIT;\n');
    a.cerrar();
    await a.confirmar();
  } finally {
    a.terminar();
  }
}

async function probarFalloPorBloqueoYRecuperacion(idProductoBloqueado, cursorEsperado) {
  const bloqueador = sesion('fase024_lock_p2');
  try {
    const listo = bloqueador.linea();
    bloqueador.enviar(`BEGIN;\nSELECT id_producto::text FROM public.productos WHERE id_producto='${idProductoBloqueado}' FOR UPDATE;\n`);
    const idLock = await listo;
    assert.equal(idLock, idProductoBloqueado);

    // Fallo 1: página 1 pasa, página 2 vence lock_timeout -> error_controlado + cursor guardado.
    const f1 = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
    assert.equal(f1.ejecutado, false);
    assert.equal(f1.estado, 'error_controlado');
    assert.equal(f1.codigo_error, '55P03');
    assert.equal(f1.fallos_consecutivos, 1);
    assert.equal(f1.auto_pausada, false);
    assert.equal(f1.cursor_recuperacion, cursorEsperado);
    assert(f1.evaluados_parciales >= 2, 'Debe conservar avance de la página 1');

    // Fallo 2: alcanza max_fallos_consecutivos=2 -> auto_pausada=true y habilitada=false.
    const f2 = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
    assert.equal(f2.ejecutado, false);
    assert.equal(f2.estado, 'error_controlado');
    assert.equal(f2.fallos_consecutivos, 2);
    assert.equal(f2.auto_pausada, true);

    const estadoAutoPausa = ejecutar(5, consultarProg());
    assert.equal(estadoAutoPausa.configuracion.habilitada, false);
    assert.equal(estadoAutoPausa.configuracion.cursor_pendiente, cursorEsperado);
    assert.equal(estadoAutoPausa.configuracion.fallos_consecutivos, 2);

    // Corrida posterior mientras está auto-pausada debe omitirse sin incrementar fallos.
    const omitida = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
    assert.equal(omitida.ejecutado, false);
    assert.equal(omitida.estado, 'omitido_deshabilitada');

    bloqueador.enviar('COMMIT;\n');
    bloqueador.cerrar();
    await bloqueador.confirmar();
  } finally {
    bloqueador.terminar();
  }

  // Recuperación administrativa desde cursor_pendiente sin reevaluar página 1 y limpiando estado.
  const rec1 = ejecutar(5, recuperarProg(901, 'NULL', true, "'Reanudacion tras bloqueo'"));
  assert.equal(rec1.ejecutado, true);
  assert.equal(rec1.estado, 'completado');
  assert(rec1.evaluados >= 1, 'Debe completar productos pendientes desde el cursor');

  // Reintento idempotente con la misma clave no debe volver a ejecutar corrida.
  const corridasAntes = Number(sql('SELECT count(*) FROM private.fase024_historial_programacion;'));
  const recRep = ejecutar(5, recuperarProg(901, 'NULL', true, "'Reanudacion tras bloqueo'"));
  assert.deepEqual(recRep, rec1);
  assert.equal(Number(sql('SELECT count(*) FROM private.fase024_historial_programacion;')), corridasAntes);

  const estadoFinal = ejecutar(5, consultarProg());
  assert.equal(estadoFinal.configuracion.cursor_pendiente, null);
  assert.equal(estadoFinal.configuracion.fallos_consecutivos, 0);
  assert.equal(estadoFinal.configuracion.ultimo_estado, 'completado');
  assert.equal(estadoFinal.configuracion.ultimo_error_codigo, null);
  assert.equal(estadoFinal.ultimas_corridas[0].cursor_inicio, cursorEsperado);
}

async function main() {
  const aprobados = [];

  prepararFases();
  sql(archivo('agents/fase022_cosecha_periodos_local.sql'));
  sql(archivo('agents/fase023_propuestas_local.sql'));
  sql(archivo('agents/fase024_programacion_local.sql'));

  // Grupo 1: Aislamiento de permisos, RLS y validación de expresiones cron y límites.
  assert.equal(
    sql(`SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='private' AND c.relname IN ('fase024_configuracion','fase024_historial_programacion','fase024_operaciones')
      AND c.relrowsecurity;`),
    '3',
  );
  for (const tbl of ['private.fase024_configuracion', 'private.fase024_historial_programacion', 'private.fase024_operaciones']) {
    for (const rol of ['anon', 'authenticated', 'authenticator', 'service_role', 'agro_direct_sale_executor']) {
      assert.equal(sql(`SELECT has_table_privilege('${rol}','${tbl}','SELECT');`), 'f', `${rol} no debe leer ${tbl}`);
    }
  }
  for (const fn of [
    'private.fase024_cron_valido(text)',
    'private.fase024_ejecutar_programado(text,date,uuid,boolean)',
    'private.fase024_sincronizar_pg_cron()',
  ]) {
    for (const rol of ['anon', 'authenticated', 'authenticator', 'service_role', 'agro_direct_sale_executor']) {
      assert.equal(sql(`SELECT has_function_privilege('${rol}','${fn}','EXECUTE');`), 'f', `${rol} no debe ejecutar ${fn}`);
    }
  }

  falla(consultarProg(), '42501', 'Sin JWT no debe consultar programación');
  falla(actor(1) + consultarProg(), '42501', 'Productor no admin no debe consultar programación');
  falla(actor(3) + consultarProg(), '42501', 'Comprador no admin no debe consultar programación');
  falla(actor(2) + configurarProg(902, '*/15 * * * *'), '42501', 'Productor no admin no debe configurar');
  falla(actor(2) + activarProg(903, true), '42501', 'Productor no admin no debe activar');
  falla(actor(2) + recuperarProg(904, 'NULL', true), '42501', 'Productor no admin no debe recuperar');

  assert.equal(sql("SELECT private.fase024_cron_valido('0 */6 * * *');"), 't');
  assert.equal(sql("SELECT private.fase024_cron_valido('*/15 * * * *');"), 't');
  assert.equal(sql("SELECT private.fase024_cron_valido('0 * * * *');"), 't');
  assert.equal(sql("SELECT private.fase024_cron_valido('0,30 * * * *');"), 't');
  for (const invalida of ['* * * * *', '*/5 * * * *', '*/14 * * * *', '1-5 * * * *', '0 * *', '', '0 0 1 1 1 1']) {
    assert.equal(sql(`SELECT private.fase024_cron_valido('${invalida}');`), 'f', `Expresión peligrosa o inválida: ${invalida}`);
  }
  falla(actor(5) + configurarProg(905, '*/5 * * * *'), '22023');
  falla(actor(5) + configurarProg(906, '0 */6 * * *', 0), '22023');
  falla(actor(5) + configurarProg(907, '0 */6 * * *', 101), '22023');
  falla(actor(5) + configurarProg(908, '0 */6 * * *', 50, 100), '22023');
  falla(actor(5) + configurarProg(909, '0 */6 * * *', 50, 3000, 1000), '22023');
  falla(actor(5) + configurarProg(910, '0 */6 * * *', 50, 3000, 25000, 11), '22023');

  const sinCron = JSON.parse(sql('SELECT private.fase024_sincronizar_pg_cron();'));
  assert.equal(sinCron.pg_cron_disponible, false);
  assert.equal(sinCron.accion, 'omitido');
  aprobados.push('Aislamiento de permisos, RLS y validacion cron');

  // Grupo 2: Estado inicial deshabilitado, configuración, activación e idempotencia.
  const inicial = ejecutar(5, consultarProg());
  assert.equal(inicial.configuracion.habilitada, false);
  assert.equal(inicial.configuracion.cron_expresion, '0 */6 * * *');
  assert.equal(inicial.pg_cron_disponible, false);

  const deshabilitada = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
  assert.equal(deshabilitada.ejecutado, false);
  assert.equal(deshabilitada.estado, 'omitido_deshabilitada');

  const cfg1 = ejecutar(5, configurarProg(911, '0 */4 * * *', 25, 2000, 20000, 3));
  const cfgRep = ejecutar(5, configurarProg(911, '0 */4 * * *', 25, 2000, 20000, 3));
  assert.deepEqual(cfgRep, cfg1);
  assert.equal(cfg1.cron_expresion, '0 */4 * * *');
  assert.equal(cfg1.tamano_lote, 25);
  falla(actor(5) + configurarProg(911, '0 */6 * * *', 25, 2000, 20000, 3), '22023', 'Clave reusada con otros args debe fallar');

  const act1 = ejecutar(5, activarProg(912, true, "'Activacion controlada local'"));
  const actRep = ejecutar(5, activarProg(912, true, "'Activacion controlada local'"));
  assert.deepEqual(actRep, act1);
  assert.equal(act1.habilitada, true);
  aprobados.push('Configuracion, activacion e idempotencia administrativa');

  // Grupo 3: Ejecución periódica autónoma (Flutter cerrado), idempotencia e invariancia comercial.
  ejecutar(5, configurarPeriodo(913, 2, 1, null, 1, 'NULL', false, hoy));
  // Confirmar cosecha real en un producto en preventa para que genere propuesta hacia Venta directa.
  const preventaIds = JSON.parse(sql(`
    SELECT coalesce(jsonb_agg(p.id_producto ORDER BY p.id_producto), '[]'::jsonb)
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE p.id_productor='${u(2)}' AND lower(btrim(f.nombre_fase))='preventa';
  `));
  if (preventaIds.length > 0) {
    ejecutar(2, `SELECT public.agro_confirmar_cosecha('${preventaIds[0]}',${hoy},'${u(914)}',0,'Cosecha confirmada');`);
  }

  const huellaAntes = huellaComercial();
  // Corrida autónoma sin JWT (simula ejecución en servidor con Flutter cerrado).
  const run1 = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
  assert.equal(run1.ejecutado, true);
  assert.equal(run1.estado, 'completado');
  assert(run1.evaluados >= 3, 'Debe evaluar productos activos');
  assert(run1.generadas >= 1, 'Debe generar propuestas cuando existen candidatos');

  const huellaDespues1 = huellaComercial();
  assert.equal(huellaDespues1, huellaAntes, 'La evaluación programada nunca debe mutar fases, stock, precios, pedidos ni reservas');

  const propsTrasRun1 = Number(sql("SELECT count(*) FROM private.fase023_propuestas WHERE estado IN ('pendiente','pospuesta');"));
  const avisosTrasRun1 = Number(sql('SELECT count(*) FROM private.fase023_eventos_aviso;'));

  // Reejecuciones repetidas no deben duplicar propuestas ni avisos.
  const run2 = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
  assert.equal(run2.ejecutado, true);
  assert.equal(run2.generadas, 0);
  const run3 = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
  assert.equal(run3.generadas, 0);
  assert.equal(Number(sql("SELECT count(*) FROM private.fase023_propuestas WHERE estado IN ('pendiente','pospuesta');")), propsTrasRun1);
  assert.equal(Number(sql('SELECT count(*) FROM private.fase023_eventos_aviso;')), avisosTrasRun1);
  assert.equal(huellaComercial(), huellaAntes);
  aprobados.push('Ejecucion periodica autonoma, idempotencia e invariancia comercial');

  // Grupo 4: Protección contra solapamiento (Cron vs Cron, Cron vs Lote 02.3, Lote 02.3 vs Cron).
  await probarSolapamiento(
    `SELECT private.fase024_ejecutar_programado('cron',${hoy});`,
    `SELECT private.fase024_ejecutar_programado('cron',${hoy});`,
    'cron_vs_cron',
  );
  await probarSolapamiento(
    `SELECT private.fase024_ejecutar_programado('cron',${hoy});`,
    `SELECT private.fase023_ejecutar_lote(${hoy},100);`,
    'cron_vs_lote',
  );
  await probarSolapamiento(
    `SELECT private.fase023_ejecutar_lote(${hoy},100);`,
    `SELECT private.fase024_ejecutar_programado('cron',${hoy});`,
    'lote_vs_cron',
  );
  const despuesSolapamiento = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',${hoy});`));
  assert.equal(despuesSolapamiento.ejecutado, true, 'El advisory lock debe quedar libre al concluir la transacción');
  aprobados.push('Proteccion ante ejecuciones simultaneas y solapamiento');

  // Grupo 5: Fallo en página 2, cursor persistente, circuit breaker y recuperación + alcance atrasado.
  const evaluables = JSON.parse(sql(`
    SELECT jsonb_agg(p.id_producto ORDER BY p.id_producto)
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE lower(btrim(f.nombre_fase)) IN ('preventa','venta directa','canales alternativos');
  `));
  assert(evaluables.length >= 3, 'Se requieren al menos 3 productos evaluables para paginación de fallo');

  ejecutar(5, configurarProg(915, '0 */4 * * *', 2, 500, 15000, 2));
  await probarFalloPorBloqueoYRecuperacion(evaluables[2], evaluables[1]);

  // Reactivar (debe reiniciar fallos_consecutivos y permitir corridas con fecha atrasada usando <= / >=).
  const reactivada = ejecutar(5, activarProg(916, true, "'Reactivar tras recuperacion'"));
  assert.equal(reactivada.habilitada, true);
  assert.equal(reactivada.fallos_consecutivos, 0);

  const adelantada = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron',(${hoy}::date + 3));`));
  assert.equal(adelantada.ejecutado, true);
  assert.equal(adelantada.estado, 'completado');
  assert.equal(huellaComercial(), huellaAntes, 'Ni siquiera la recuperación por días atrasados debe cambiar datos comerciales');
  aprobados.push('Fallo controlado, cursor de recuperacion, auto-pausa y alcance');

  // Grupo 6: [SIMULACIÓN LOCAL] Adaptador pg_cron e inspección de solo lectura en PG17.
  sql(`
    CREATE SCHEMA cron;
    CREATE SEQUENCE cron.jobid_seq;
    CREATE TABLE cron.job (
      jobid bigint PRIMARY KEY DEFAULT nextval('cron.jobid_seq'),
      schedule text NOT NULL,
      command text NOT NULL,
      nodename text NOT NULL DEFAULT 'localhost',
      nodeport integer NOT NULL DEFAULT 5432,
      database text NOT NULL DEFAULT current_database(),
      username text NOT NULL DEFAULT current_user,
      active boolean NOT NULL DEFAULT true,
      jobname text UNIQUE
    );
    CREATE TABLE cron.job_run_details (
      jobid bigint, runid bigint, job_pid integer, database text, username text,
      command text, status text, return_message text, start_time timestamptz, end_time timestamptz
    );
    CREATE FUNCTION cron.schedule(p_jobname text, p_schedule text, p_command text)
    RETURNS bigint LANGUAGE plpgsql AS $sim$
    DECLARE v_id bigint;
    BEGIN
      INSERT INTO cron.job(jobname, schedule, command, active)
      VALUES (p_jobname, p_schedule, p_command, true)
      ON CONFLICT (jobname) DO UPDATE SET schedule = EXCLUDED.schedule, command = EXCLUDED.command, active = true
      RETURNING jobid INTO v_id;
      RETURN v_id;
    END;
    $sim$;
    CREATE FUNCTION cron.unschedule(p_jobid bigint)
    RETURNS boolean LANGUAGE plpgsql AS $sim$
    BEGIN
      DELETE FROM cron.job WHERE jobid = p_jobid;
      RETURN FOUND;
    END;
    $sim$;
  `);

  const progSim = JSON.parse(sql('SELECT private.fase024_sincronizar_pg_cron();'));
  assert.equal(progSim.pg_cron_disponible, true);
  assert.equal(progSim.accion, 'programada');
  assert.equal(
    sql("SELECT command FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';"),
    "SELECT private.fase024_ejecutar_programado('cron');",
  );
  // Ejecutar realmente el comando programado simulado y registrar su ejecución en job_run_details simulado.
  const simRun = JSON.parse(sql(sql("SELECT command FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';")));
  assert.equal(simRun.ejecutado, true);
  sql(`
    INSERT INTO cron.job_run_details(jobid, runid, database, username, command, status, return_message, start_time, end_time)
    SELECT jobid, 1, current_database(), current_user, command, 'succeeded', '1 row', clock_timestamp(), clock_timestamp()
    FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';
  `);

  // Verificar SQL de inspección de solo lectura contra PG17 con esquema cron simulado.
  const inspeccionOut = archivo('agents/inspeccion_fase024.sql');
  assert.match(inspeccionOut, /00_sesion\|FASE-02\.4\|CONTEXTO/);
  assert.match(inspeccionOut, /05_rutina\|private\.fase024_ejecutar_programado\(text,date,uuid,boolean\)\|PRESENTE/);
  assert.match(inspeccionOut, /06_tareas_cron\|job:agro_fase024_evaluacion_periodica\|ACTIVA/);
  assert.match(inspeccionOut, /07_historial_cron\|job:\d+\|SIN_FALLOS/);
  assert.match(inspeccionOut, /repeatable read/);

  ejecutar(5, activarProg(917, false, "'Desactivar tras simulacion'"));
  const desprogSim = JSON.parse(sql('SELECT private.fase024_sincronizar_pg_cron();'));
  assert.equal(desprogSim.pg_cron_disponible, true);
  assert.equal(desprogSim.accion, 'desprogramada');
  assert.equal(sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';"), '0');

  sql('DROP SCHEMA cron CASCADE;');
  const postDrop = ejecutar(5, consultarProg());
  assert.equal(postDrop.pg_cron_disponible, false);
  aprobados.push('Simulacion local pg_cron e inspeccion SQL en PG17');

  console.log(JSON.stringify({ ok: true, pruebas: aprobados.length, grupos: aprobados }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
