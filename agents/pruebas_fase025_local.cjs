// Pruebas locales de FASE-02.5 contra PostgreSQL 17 desechable en 127.0.0.1.
// Nota: la entrega real hacia FCM / pg_net / Flutter no está activada en esta etapa;
// se prueban localmente la lógica de outbox, bandeja, lectura, deep-link, cola push y triggers.
const assert = require('node:assert/strict');
const { sql, archivo, falla, actor, p, u, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const ejecutar = (n, sentencia) => JSON.parse(sql(actor(n) + sentencia));
const claims = (n) => actor(n) + `SET request.jwt.claims = '{"sub":"${u(n)}"}';\n`;

const contar = () => 'SELECT public.agro_contar_notificaciones_fase();';
const listar = (estado = 'activas', soloNoLeidas = false, limite = 50) =>
  `SELECT public.agro_listar_notificaciones_fase('${estado}',${soloNoLeidas},NULL,NULL,${limite});`;
const marcarLeidas = (ids, todas = false) => {
  const arr = ids ? `ARRAY[${ids.map((id) => `'${id}'::uuid`).join(',')}]::uuid[]` : 'NULL::uuid[]';
  return `SELECT public.agro_marcar_notificaciones_fase_leidas(${arr},${todas});`;
};
const resolver = (ref) => `SELECT public.agro_resolver_notificacion_fase('${ref}');`;

const configurarPeriodo = (clave, venta, canales, producto = null, categoria = 1, esperada = 'NULL', retirar = false, desde = hoy) =>
  `SELECT public.agro_admin_configurar_periodos('${u(clave)}',${desde},${venta},${canales},` +
  `${producto ? "'" + p(producto) + "'" : 'NULL'},${categoria},${esperada},${retirar});`;

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

function prepararProductoEnFase(n, productor, faseDestinoNombre, precio = 4.5, cantidad = 10, fechaCosecha = hoy) {
  const fases = JSON.parse(sql(`
    SELECT jsonb_object_agg(lower(btrim(nombre_fase)), id_fase)
    FROM public.fases_comercializacion;
  `));
  const fasePrev = fases['preventa'];
  const faseVd = fases['venta directa'];
  assert(fasePrev && faseVd, 'Fases preventa y venta directa requeridas');

  sql(`
    INSERT INTO public.productos (
      id_producto, id_productor, id_fase_actual, nombre_producto,
      unidad_medida, cantidad_disponible, estado_publicacion, precio_unitario
    ) VALUES (
      '${p(n)}', '${u(productor)}', ${fasePrev}, 'Producto F025 ${n}',
      'unidad', ${cantidad}, true, ${precio}
    );
    INSERT INTO public.historial_fases_producto (id_producto, id_fase_nueva, fecha_transicion)
    VALUES ('${p(n)}', ${fasePrev}, now() - interval '7 days');
  `);
  ejecutar(productor, `SELECT public.agro_confirmar_cosecha('${p(n)}',${fechaCosecha},'${u(9000 + n)}',0,'Cosecha F025');`);
  if (faseDestinoNombre === 'venta directa' || faseDestinoNombre === 'canales alternativos') {
    sql(claims(productor) + `SELECT public.agro_pasar_a_venta_directa(
      '${p(n)}', ${cantidad}, ${precio}, 'unidad', ${fasePrev}, true
    );`);
  }
  if (faseDestinoNombre === 'canales alternativos') {
    sql(claims(productor) + `SELECT public.agro_pasar_a_canales_alternativos(
      '${p(n)}', ${cantidad}, ${precio}, 'unidad', ${faseVd}, true
    );`);
  }
}

async function probarSincronizacionConcurrenteAvisos(idPropuesta) {
  const a = sesion('fase025_sync_a'), b = sesion('fase025_sync_b');
  try {
    sql(`UPDATE private.fase023_eventos_aviso SET procesado_en = NULL WHERE id_propuesta='${idPropuesta}';`);
    const pA = a.linea(), pB = b.linea();
    a.enviar(`BEGIN;\nSELECT private.fase025_sincronizar_avisos('${idPropuesta}', 10);\n`);
    b.enviar(`BEGIN;\nSELECT private.fase025_sincronizar_avisos('${idPropuesta}', 10);\n`);
    const rA = JSON.parse(await pA);
    const rB = JSON.parse(await pB);
    a.enviar('COMMIT;\n'); a.cerrar();
    b.enviar('COMMIT;\n'); b.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert.equal(rA.procesados + rB.procesados, 1);
    assert.equal(
      sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_propuesta='${idPropuesta}';`),
      '1',
    );
  } finally {
    a.terminar(); b.terminar();
  }
}

async function main() {
  const aprobados = [];

  prepararFases();
  sql(archivo('agents/fase022_cosecha_periodos_local.sql'));
  sql(archivo('agents/fase023_propuestas_local.sql'));
  sql(archivo('agents/fase024_programacion_local.sql'));

  // Crear producto en Preventa (p(80)) y generar su propuesta ANTES de instalar FASE-02.5
  // para validar el backfill del outbox private.fase023_eventos_aviso.
  prepararProductoEnFase(80, 2, 'preventa', 4.5, 10);
  ejecutar(5, configurarPeriodo(950, 2, 1, null, 1, 'NULL', false, hoy));
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}, 100);`);
  assert(Number(sql('SELECT count(*) FROM private.fase023_eventos_aviso WHERE procesado_en IS NULL;')) >= 1);

  // Simular en public.alertas_notificaciones la columna leida y RLS reales de Supabase remoto.
  sql(`
    ALTER TABLE public.alertas_notificaciones ADD COLUMN IF NOT EXISTS leida boolean NOT NULL DEFAULT false;
    REVOKE ALL ON public.alertas_notificaciones FROM PUBLIC, anon, authenticated;
    GRANT SELECT ON public.alertas_notificaciones TO authenticated;
    GRANT UPDATE (leida) ON public.alertas_notificaciones TO authenticated;
    ALTER TABLE public.alertas_notificaciones ENABLE ROW LEVEL SECURITY;
    DROP POLICY IF EXISTS alertas_select_self ON public.alertas_notificaciones;
    DROP POLICY IF EXISTS alertas_update_self ON public.alertas_notificaciones;
    CREATE POLICY alertas_select_self ON public.alertas_notificaciones FOR SELECT TO authenticated
      USING (id_usuario_receptor = auth.uid());
    CREATE POLICY alertas_update_self ON public.alertas_notificaciones FOR UPDATE TO authenticated
      USING (id_usuario_receptor = auth.uid()) WITH CHECK (id_usuario_receptor = auth.uid());
  `);

  sql(archivo('agents/fase025_notificaciones_local.sql'));

  // Grupo 1: Seguridad, RLS, privilegios mínimos y aislamiento estricto por propietario.
  assert.equal(
    sql(`SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='private' AND c.relname IN ('fase025_notificaciones','fase025_cola_push')
      AND c.relrowsecurity;`),
    '2',
  );
  for (const tbl of ['private.fase025_notificaciones', 'private.fase025_cola_push']) {
    for (const rol of ['anon', 'authenticated', 'authenticator', 'service_role', 'agro_direct_sale_executor']) {
      assert.equal(sql(`SELECT has_table_privilege('${rol}','${tbl}','SELECT');`), 'f', `${rol} no debe leer ${tbl}`);
    }
  }
  for (const fn of [
    'private.fase025_sincronizar_avisos(uuid,integer)',
    'private.fase025_reclamar_lote_push(integer)',
    'private.fase025_confirmar_entrega_push(uuid,text,text)',
  ]) {
    for (const rol of ['anon', 'authenticated', 'authenticator', 'service_role', 'agro_direct_sale_executor']) {
      assert.equal(sql(`SELECT has_function_privilege('${rol}','${fn}','EXECUTE');`), 'f');
    }
  }
  falla(contar(), '42501', 'Sin JWT no debe contar avisos');
  falla(actor(3) + contar(), '42501', 'Comprador no debe contar avisos de productor');
  falla(actor(5) + contar(), '42501', 'Admin sin rol productor no debe contar avisos');
  falla(actor(3) + listar(), '42501');
  falla(actor(5) + resolver(u(1)), '42501');
  falla(actor(2) + listar('invalido'), '22023');
  falla(actor(2) + listar('activas', false, 101), '22023');
  falla(actor(2) + marcarLeidas(null, false), '22023');

  const listaU2Inicial = ejecutar(2, listar('activas'));
  assert(listaU2Inicial.length >= 1, 'Backfill de outbox debe generar aviso inicial para u(2)');
  const idNotifU2 = listaU2Inicial[0].id_notificacion;
  const idPropU2 = listaU2Inicial[0].id_propuesta;

  assert.equal(ejecutar(1, contar()).no_leidas, 0);
  assert.equal(ejecutar(1, listar('todas')).length, 0);
  falla(actor(1) + resolver(idNotifU2), '42501', 'Otro productor no debe resolver aviso ajeno');
  falla(actor(1) + resolver(idPropU2), '42501', 'Otro productor no debe resolver propuesta ajena');
  const intentoAjeno = ejecutar(1, marcarLeidas([idNotifU2], false));
  assert.equal(intentoAjeno.marcadas, 0);
  assert(ejecutar(2, contar()).no_leidas >= 1, 'Intento ajeno no debe marcar aviso de u(2)');
  aprobados.push('Seguridad, RLS, aislamiento y validaciones');

  // Grupo 2: Las tres transiciones, backfill outbox, cola push segura y deep-link.
  const fechaHoyReal = `greatest(${hoy}::date, (now() AT TIME ZONE 'America/Guayaquil')::date)`;
  prepararProductoEnFase(81, 2, 'venta directa', 5.0, 10, `(${fechaHoyReal} - 6)`);
  prepararProductoEnFase(82, 2, 'canales alternativos', 3.0, 8, `(${fechaHoyReal} - 6)`);
  sql(`
    UPDATE public.historial_fases_producto h
    SET fecha_transicion = CASE
      WHEN h.id_fase_nueva = p.id_fase_actual THEN (${fechaHoyReal} - 5)::timestamptz
      ELSE (${fechaHoyReal} - 6)::timestamptz
    END
    FROM public.productos p
    WHERE p.id_producto = h.id_producto
      AND h.id_producto IN ('${p(81)}','${p(82)}')
      AND h.id_fase_nueva <> (
        SELECT id_fase FROM public.fases_comercializacion WHERE lower(btrim(nombre_fase))='preventa'
      );
  `);
  ejecutar(5, configurarPeriodo(952, 2, 1, 81, null, 'NULL', false, `(${fechaHoyReal} - 5)`));
  ejecutar(5, configurarPeriodo(953, 2, 1, 82, null, 'NULL', false, `(${fechaHoyReal} - 5)`));
  ejecutar(5, `SELECT public.agro_admin_activar_programacion_fases('${u(954)}', true, 'Prueba F025');`);

  const fechaEval = fechaHoyReal;
  const cronRes = JSON.parse(sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaEval});`));
  assert.equal(cronRes.ejecutado, true);

  assert.equal(sql('SELECT count(*) FROM private.fase023_eventos_aviso WHERE procesado_en IS NULL;'), '0');
  const avisosU2TrasCron = ejecutar(2, listar('activas'));
  const diagnosticoEval = () => sql(`SELECT jsonb_agg(e) FROM private.fase021_evaluar(${fechaEval}, '${u(2)}') e;`);
  const tiposActuales = new Set(avisosU2TrasCron.map((a) => a.tipo_transicion));
  assert(tiposActuales.has('preventa_a_venta_directa'), 'Debe incluir aviso Preventa -> Venta directa');
  assert(tiposActuales.has('venta_directa_a_canales_alternativos'), 'Debe incluir aviso Venta directa -> Canales alternativos: ' + diagnosticoEval());
  assert(tiposActuales.has('canales_alternativos_a_aprovechamiento_organico'), 'Debe incluir aviso Canales alternativos -> Aprovechamiento orgánico: ' + diagnosticoEval());

  const filasPush = JSON.parse(sql(`
    SELECT jsonb_agg(jsonb_build_object(
      'estado', estado, 'titulo', titulo, 'cuerpo', cuerpo_seguro, 'payload', payload
    )) FROM private.fase025_cola_push WHERE id_productor='${u(2)}';
  `));
  for (const fp of filasPush) {
    assert.equal(fp.estado, 'pendiente_configuracion_remota');
    assert.equal(fp.cuerpo, 'Abre Agro+ para revisar la propuesta de cambio de fase.');
    assert.equal(fp.payload.kind, 'phase_proposal');
    assert.match(fp.payload.route, /^\/products\/[0-9a-f-]+\?propuesta=[0-9a-f-]+$/);
    assert(!('stock_disponible' in fp.payload));
    assert(!('precio' in fp.payload));
  }

  const avisoPreventa = avisosU2TrasCron.find((a) => a.id_producto === p(80));
  const avisoVd = avisosU2TrasCron.find((a) => a.id_producto === p(81));
  const avisoCa = avisosU2TrasCron.find((a) => a.id_producto === p(82));
  assert(avisoPreventa && avisoVd && avisoCa, 'Deben existir avisos activos para p(80), p(81) y p(82)');

  const deepPorNotif = ejecutar(2, resolver(avisoPreventa.id_notificacion));
  const deepPorProp = ejecutar(2, resolver(avisoPreventa.id_propuesta));
  assert.deepEqual(deepPorNotif, deepPorProp);
  assert.equal(deepPorNotif.autorizado, true);
  assert.equal(deepPorNotif.accion_disponible, true);
  assert.equal(deepPorNotif.ruta_flutter, `/products/${p(80)}?propuesta=${avisoPreventa.id_propuesta}`);
  assert.equal(deepPorNotif.leida, false);
  aprobados.push('Tres transiciones, backfill de outbox, cola push y deep-link');

  // Grupo 3: Deduplicación ante cron repetido, concurrencia e invariancia comercial.
  const huellaAntes = huellaComercial();
  const totalNotifsAntes = Number(sql('SELECT count(*) FROM private.fase025_notificaciones;'));
  const totalPushAntes = Number(sql('SELECT count(*) FROM private.fase025_cola_push;'));
  const totalAlertasAntes = Number(sql("SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_tipo='propuesta_fase';"));

  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaEval});`);
  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaEval});`);
  sql(`SELECT private.fase025_sincronizar_avisos(NULL, 100);`);

  assert.equal(Number(sql('SELECT count(*) FROM private.fase025_notificaciones;')), totalNotifsAntes);
  assert.equal(Number(sql('SELECT count(*) FROM private.fase025_cola_push;')), totalPushAntes);
  assert.equal(Number(sql("SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_tipo='propuesta_fase';")), totalAlertasAntes);

  await probarSincronizacionConcurrenteAvisos(avisoPreventa.id_propuesta);
  assert.equal(huellaComercial(), huellaAntes, 'Sincronizar, contar, resolver y listar no deben mutar comercio');
  aprobados.push('Deduplicacion ante cron, concurrencia e invariancia comercial');

  // Grupo 4: Lectura persistente, bidireccional con alertas_notificaciones, posposición,
  // reactivación (nuevo ciclo sin duplicado), aceptación, rechazo e invalidación obsoleta.
  const noLeidasAntes = ejecutar(2, contar()).no_leidas;
  const mark1 = ejecutar(2, marcarLeidas([avisoVd.id_notificacion], false));
  assert.equal(mark1.marcadas, 1);
  assert.equal(mark1.no_leidas_restantes, noLeidasAntes - 1);
  const markRep = ejecutar(2, marcarLeidas([avisoVd.id_notificacion], false));
  assert.equal(markRep.marcadas, 0);
  assert.equal(ejecutar(2, resolver(avisoVd.id_notificacion)).leida, true);
  assert.equal(
    sql(`SELECT a.leida FROM public.alertas_notificaciones a
      JOIN private.fase025_notificaciones n ON n.id_alerta_publica = a.id_notificacion
      WHERE n.id_notificacion='${avisoVd.id_notificacion}';`),
    't',
    'Marcar leída debe sincronizarse en alertas_notificaciones',
  );
  assert.equal(huellaComercial(), huellaAntes, 'Marcar leída no debe modificar fases ni inventario');

  // Sincronización inversa: marcar leída directamente desde public.alertas_notificaciones.
  sql(actor(2) + `UPDATE public.alertas_notificaciones SET leida = true
    WHERE referencia_tipo='propuesta_fase' AND referencia_id='${avisoCa.id_propuesta}';`);
  assert.equal(ejecutar(2, resolver(avisoCa.id_notificacion)).leida, true);

  // Posponer avisoCa hasta fechaHoyReal+5 -> archivado y push cancelado -> reactivar -> ciclo 2.
  const fechaReact = `(${fechaHoyReal} + 5)`;
  ejecutar(2, `SELECT public.agro_posponer_propuesta_fase('${avisoCa.id_propuesta}','${u(955)}',${fechaReact},'Revisar después');`);
  const resPost = ejecutar(2, resolver(avisoCa.id_propuesta));
  assert.equal(resPost.estado_propuesta, 'pospuesta');
  assert.equal(resPost.estado_notificacion, 'archivado');
  assert.equal(resPost.accion_disponible, false);
  assert.equal(
    sql(`SELECT estado FROM private.fase025_cola_push WHERE id_notificacion='${avisoCa.id_notificacion}';`),
    'cancelado',
  );

  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaReact});`);
  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaReact});`);
  const resReact = ejecutar(2, resolver(avisoCa.id_propuesta));
  assert.equal(resReact.ciclo_aviso, 2);
  assert.equal(resReact.leida, false);
  assert.equal(resReact.estado_propuesta, 'pendiente');
  assert.equal(resReact.accion_disponible, true);
  assert.equal(
    sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_propuesta='${avisoCa.id_propuesta}' AND estado_aviso='activo';`),
    '1',
  );
  assert.equal(
    sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_propuesta='${avisoCa.id_propuesta}';`),
    '2',
  );

  // Aceptar avisoPreventa -> debe resolverse su notificación y cancelar push.
  sql(claims(2) + `SELECT public.agro_aceptar_propuesta_fase(
    '${avisoPreventa.id_propuesta}','${u(956)}',10,4.5,'unidad',true,NULL
  );`);
  const resAceptada = ejecutar(2, resolver(avisoPreventa.id_propuesta));
  assert.equal(resAceptada.estado_propuesta, 'aceptada');
  assert.equal(resAceptada.estado_notificacion, 'resuelto');
  assert.equal(resAceptada.accion_disponible, false);
  assert.equal(resAceptada.leida, true);
  assert.equal(
    sql(`SELECT estado FROM private.fase025_cola_push WHERE id_notificacion='${avisoPreventa.id_notificacion}';`),
    'cancelado',
  );

  // Posponer y luego rechazar avisoCa estando pospuesta -> debe actualizar el ciclo 2 a rechazada/resuelto.
  ejecutar(2, `SELECT public.agro_posponer_propuesta_fase('${avisoCa.id_propuesta}','${u(957)}',(${fechaHoyReal} + 7),'Esperar');`);
  ejecutar(2, `SELECT public.agro_rechazar_propuesta_fase('${avisoCa.id_propuesta}','${u(958)}','Seguir vendiendo',NULL);`);
  const resRechazada = ejecutar(2, resolver(avisoCa.id_propuesta));
  assert.equal(resRechazada.estado_propuesta, 'rechazada');
  assert.equal(resRechazada.estado_notificacion, 'resuelto');
  assert.equal(resRechazada.leida, true);
  assert.equal(
    sql(`SELECT estado FROM private.fase025_cola_push WHERE id_notificacion='${resRechazada.id_notificacion}';`),
    'cancelado',
  );

  // Invalidación obsoleta de avisoVd tras transición manual directa del producto p(81).
  const faseVdId = Number(sql("SELECT id_fase FROM public.fases_comercializacion WHERE lower(btrim(nombre_fase))='venta directa';"));
  sql(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(81)}',10,5,'unidad',${faseVdId},true);`);
  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaReact});`);
  const resObsoleta = ejecutar(2, resolver(avisoVd.id_propuesta));
  assert.equal(resObsoleta.estado_propuesta, 'obsoleta');
  assert.equal(resObsoleta.estado_notificacion, 'archivado');
  assert.equal(resObsoleta.accion_disponible, false);
  assert.equal(
    sql(`SELECT estado FROM private.fase025_cola_push WHERE id_notificacion='${avisoVd.id_notificacion}';`),
    'cancelado',
  );
  aprobados.push('Ciclo completo: lectura, posposicion, reactivacion, aceptacion, rechazo y obsoleta');

  // Grupo 5: [SIMULACIÓN LOCAL] Cola push desacoplada (reclamo, fallo temporal, reintento y envío único).
  prepararProductoEnFase(83, 2, 'venta directa', 6.0, 12, `(${fechaHoyReal} - 6)`);
  sql(`
    UPDATE public.historial_fases_producto h
    SET fecha_transicion = (${fechaHoyReal} - 5)::timestamptz
    FROM public.productos p
    WHERE p.id_producto = h.id_producto
      AND h.id_producto = '${p(83)}'
      AND h.id_fase_nueva = p.id_fase_actual;
  `);
  ejecutar(5, configurarPeriodo(959, 2, 1, 83, null, 'NULL', false, `(${fechaHoyReal} - 5)`));
  sql(`SELECT private.fase024_ejecutar_programado('cron', ${fechaReact});`);

  const avisoPush = ejecutar(2, listar('activas')).find((a) => a.id_producto === p(83));
  assert(avisoPush, 'Debe existir aviso activo para producto 83');

  sql(`UPDATE private.fase025_cola_push SET estado='pendiente_envio' WHERE id_notificacion='${avisoPush.id_notificacion}';`);
  const lote1 = JSON.parse(sql('SELECT private.fase025_reclamar_lote_push(10);'));
  assert.equal(lote1.length, 1);
  const clave1 = lote1[0].clave_entrega;
  assert.equal(JSON.parse(sql('SELECT private.fase025_reclamar_lote_push(10);')).length, 0);

  assert.equal(sql(`SELECT private.fase025_confirmar_entrega_push('${lote1[0].id_cola}','fallo_temporal','FCM 503');`), 't');
  const lote2 = JSON.parse(sql('SELECT private.fase025_reclamar_lote_push(10);'));
  assert.equal(lote2.length, 1);
  assert.equal(lote2[0].clave_entrega, clave1);
  assert.equal(sql(`SELECT private.fase025_confirmar_entrega_push('${lote2[0].id_cola}','enviado',NULL);`), 't');
  assert.equal(sql(`SELECT estado FROM private.fase025_cola_push WHERE id_cola='${lote2[0].id_cola}';`), 'enviado');

  const preTodas = ejecutar(2, contar()).no_leidas;
  assert(preTodas >= 1);
  const resTodas = ejecutar(2, marcarLeidas(null, true));
  assert.equal(resTodas.marcadas, preTodas);
  assert.equal(resTodas.no_leidas_restantes, 0);
  assert.equal(ejecutar(2, contar()).no_leidas, 0);
  aprobados.push('Cola push simulada, reintentos y cierre masivo de lectura');

  console.log(JSON.stringify({ ok: true, pruebas: aprobados.length, grupos: aprobados }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
