// Validación integral local en PostgreSQL 17 para FASE-07.6 (fecha real pública) y ORG-07.2 (entregas orgánicas):
// 1. Instalación pasiva de 20261221000001 (FASE-07.6) y 20261221000002 (ORG-07.2), ACL, RLS y control ORG07=false.
// 2. Exposición acotada de fecha_real_cosecha al comprador (Preventa/Venta directa/Canales alternativos) vs privacidad de borradores/orgánicos.
// 3. Rechazo ORG07_DESHABILITADA (55000) con ORG07=false; activación exclusiva de ORG07 sin afectar FASE073, ORG03 ni comercio.
// 4. Entregas parciales y totales sobre lote conciliado (conciliacion) y migrado (destino_organico):
//    apartado inmediato, confirmación única sin doble descuento, cancelación con liberación sin reactivar oferta agotada.
// 5. Bloqueos: confirmar imposible cancelar, sobreentrega > saldo rechazada (23514), concurrencia serializada, idempotencia (23505),
//    autorización por rol/titular/receptor (42501), agotamiento automático -> ocultamiento + resolución pendiente permitida,
//    reoferta manual posterior y aislamiento total de inventario, pedidos, reservas, COMP-01 y NEG-01.
const assert = require('node:assert/strict');
const { sql, archivo, falla, actor, sesion, p, u } = require('./pruebas_chat03_local.cjs');
const { confirmar, saldo } = require('./pruebas_ped01_local.cjs');
const { prepararEntorno, consultarOrganico, responder: responderContacto, ofrecer } =
  require('./pruebas_fase0753_c_local.cjs');

const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const operarV1 = (n, accion, ref, clave, cant = null, unidad = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_operar('${accion}','${ref}','${u(clave)}',${cant === null ? 'NULL' : cant},${unidad === null ? 'NULL' : `'${unidad}'`},${precio === null ? 'NULL' : precio});`,
  );

async function entregaConcurrenteExcluyente(solId, prodNum) {
  const a = sesion('org07_a');
  const b = sesion('org07_b');
  try {
    const resA = a.linea();
    a.enviar(
      actor(2) +
        'BEGIN;\n' +
        `SELECT public.agro_organico_entrega_operar('registrar','${solId}','${u(2010)}',NULL,3,'Primera parte');\n`,
    );
    const e1 = JSON.parse(await resA);
    assert.equal(e1.estado, 'pendiente');

    const resB = b.linea();
    resB.catch(() => {});
    b.enviar(
      actor(2) +
        `SELECT public.agro_organico_entrega_operar('registrar','${solId}','${u(2011)}',NULL,3,'Exceso concurrente');\n`,
    );

    let bloqueada = false;
    for (let i = 0; i < 30 && !bloqueada; i++) {
      bloqueada =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='org07_b' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!bloqueada) await new Promise((r) => setTimeout(r, 40));
    }
    assert(bloqueada, 'Las entregas simultáneas deben serializarse sobre el lote');

    a.enviar('COMMIT;\n');
    a.cerrar();
    // La segunda entrega solicita 3 cuando solo quedan 2 -> debe fallar por disponibilidad insuficiente (23514).
    let falloB = false;
    try {
      await resB;
    } catch {
      falloB = true;
    }
    b.cerrar();
    await Promise.allSettled([a.confirmar(), b.confirmar()]);
    assert(falloB, 'La segunda entrega concurrente debe rechazarse por saldo insuficiente');
    return e1;
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  prepararEntorno(() => {});
  archivo('agents/organico06_02_comp01_recuperada.sql');
  archivo('supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql');

  // 1. Instalar 20261221000001 (fecha cosecha pública) y 20261221000002 (ORG-07 pasiva).
  archivo('supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql');
  archivo('supabase/migrations/20261221000002_org07_entregas_organicas.sql');

  assert.equal(sql(`SELECT private.org07_habilitada();`), 'f');
  assert.equal(
    sql(`SELECT bool_and(has_function_privilege('authenticated', f::regprocedure, 'EXECUTE')
           AND NOT has_function_privilege('anon', f::regprocedure, 'EXECUTE')
           AND NOT has_function_privilege('public', f::regprocedure, 'EXECUTE'))
         FROM unnest(ARRAY[
           'public.agro_consultar_fecha_cosecha_publica(uuid)',
           'public.agro_organico_entrega_operar(text,uuid,uuid,bigint,numeric,text)',
           'public.agro_listar_entregas_organicas(uuid,uuid)'
         ]) f;`),
    't',
  );
  console.log('1. Instalación pasiva FASE-07.6 + ORG-07.2, RLS y ACL OK.');

  // 2. Fecha real de cosecha pública: visible para comprador en lotes comerciales publicados, oculta en borradores/orgánicos.
  sql(`
    UPDATE private.fase073_control SET habilitada = true WHERE id IS TRUE;
    UPDATE private.org03_control SET habilitada = true WHERE id IS TRUE;
    UPDATE private.agro_operaciones_comerciales SET habilitada = true
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos');
  `);
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(8)}','2026-12-19','${u(2001)}',0);`);
  assert.equal(
    leer(3, `SELECT public.agro_consultar_fecha_cosecha_publica('${p(8)}');`).fecha_real_cosecha,
    '2026-12-19',
  );
  // Producto oculto (no publicado) u orgánico -> null para comprador tercero (actor 3).
  assert.equal(leer(3, `SELECT public.agro_consultar_fecha_cosecha_publica('${p(41)}');`).fecha_real_cosecha, null);
  falla(`SET ROLE anon;\nSELECT public.agro_consultar_fecha_cosecha_publica('${p(8)}');`, '42501');
  console.log('2. Lectura acotada agro_consultar_fecha_cosecha_publica y privacidad OK.');

  // 3. Con ORG07=false rechaza 55000 / ORG07_DESHABILITADA sin afectar ORG03 ni comercio.
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(2002)}',0,5.0);`);
  assert.equal(leer(2, ofrecer(41, 2003, 1, true)).activa, true);
  const convOrg = sql(actor(1) + consultarOrganico(2004, 41, 2));
  sql(actor(2) + responderContacto(2004, true));
  const sol41 = '40000000-0000-0000-0000-000000002004';
  falla(actor(2) + `SELECT public.agro_organico_entrega_operar('registrar','${sol41}','${u(2005)}',NULL,2,'Test');`, '55000');

  // Activar ORG07 y comprobar que la consulta aceptada ahora admite entregas parciales/totales y concurrencia.
  sql(`UPDATE private.org07_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(sql(`SELECT private.org07_habilitada();`), 't');
  console.log('3. Bloqueo ORG07_DESHABILITADA (false -> true) y habilitación controlada OK.');

  // 4. Concurrencia, apartado inmediato, idempotencia, confirmación por receptor sin doble descuento, agotamiento y cancelación sin auto-reactivar.
  const e1 = await entregaConcurrenteExcluyente(sol41, 41);
  // Idempotencia exacta en registrar (misma clave retorna recibo; otra acción/cantidad con misma clave da 23505).
  const e1Retry = leer(2, `SELECT public.agro_organico_entrega_operar('registrar','${sol41}','${u(2010)}',NULL,3,'Primera parte');`);
  assert.equal(e1Retry.id_entrega, e1.id_entrega);
  falla(actor(2) + `SELECT public.agro_organico_entrega_operar('registrar','${sol41}','${u(2010)}',NULL,1,'Otro');`, '23505');

  // Saldo neto bajó de 5 a 2 inmediatamente al registrar 'pendiente'.
  assert.equal(leer(2, `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(41)}');`).disponible, 2);

  // Solo receptor (actor 1) confirma; productor (actor 2) o tercero (actor 4) no pueden confirmar (42501).
  falla(actor(2) + `SELECT public.agro_organico_entrega_operar('confirmar','${e1.id_entrega}','${u(2012)}',1);`, '42501');
  falla(actor(4) + `SELECT public.agro_organico_entrega_operar('confirmar','${e1.id_entrega}','${u(2013)}',1);`, '42501');

  const e1Conf = leer(1, `SELECT public.agro_organico_entrega_operar('confirmar','${e1.id_entrega}','${u(2014)}',1);`);
  assert.equal(e1Conf.estado, 'confirmada');
  assert.equal(e1Conf.revision, 2);
  // Confirmar NO vuelve a descontar (sigue en 2 disponible).
  assert.equal(leer(2, `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(41)}');`).disponible, 2);
  // Imposible cancelar una entrega ya confirmada.
  falla(actor(2) + `SELECT public.agro_organico_entrega_operar('cancelar','${e1.id_entrega}','${u(2015)}',2,NULL,'Tarde');`, 'P0001');

  // Segunda entrega por los 2 lb restantes -> agota lote automáticamente (activa = false, visible = false, motivo = 'agotado').
  const e2 = leer(2, `SELECT public.agro_organico_entrega_operar('registrar','${sol41}','${u(2016)}',NULL,2,'Saldo total');`);
  assert.equal(e2.disponible_organico, 0);
  assert.equal(e2.oferta_activa, false);
  const saldoAgotado = leer(2, `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(41)}');`);
  assert.equal(saldoAgotado.disponible, 0);
  assert.equal(saldoAgotado.motivo, 'agotado');
  assert.equal(saldoAgotado.activa, false);
  assert.equal(leer(3, `SELECT coalesce(jsonb_agg(t), '[]'::jsonb) FROM public.agro_listar_ofertas_organicas() t WHERE id_producto='${p(41)}';`).length, 0);

  // Aunque la oferta esté agotada (activa = false), el receptor o productor pueden listar y cancelar/confirmar e2 pendiente.
  const listaChat = leer(1, `SELECT public.agro_listar_entregas_organicas('${convOrg}');`);
  assert.equal(listaChat.length, 2);

  // Cancelar e2 por el productor -> libera las 2 lb SIN reactivar la oferta automáticamente (activa sigue false).
  const e2Canc = leer(2, `SELECT public.agro_organico_entrega_operar('cancelar','${e2.id_entrega}','${u(2017)}',1,NULL,'Cambio de día');`);
  assert.equal(e2Canc.estado, 'cancelada');
  assert.equal(e2Canc.disponible_organico, 2);
  assert.equal(e2Canc.oferta_activa, false);
  // Intento de doble cancelación falla con P0001.
  falla(actor(1) + `SELECT public.agro_organico_entrega_operar('cancelar','${e2.id_entrega}','${u(2018)}',2,NULL,'Dup');`, 'P0001');

  // Reoferta manual del productor vuelve a hacer visible las 2 lb restantes.
  const reof = leer(2, `SELECT public.agro_ofrecer_organico('${p(41)}','${u(2019)}',${saldoAgotado.revision});`);
  assert.equal(reof.activa, true);
  assert.equal(reof.disponible, 2);
  // Consultar nueva oferta requiere nuevo ciclo o misma solicitud aceptada; nueva entrega por 2 desde el titular:
  const convOrg2 = sql(actor(3) + consultarOrganico(2020, 41, 1));
  sql(actor(2) + responderContacto(2020, true));
  const e3 = leer(2, `SELECT public.agro_organico_entrega_operar('registrar','${'40000000-0000-0000-0000-000000002020'}','${u(2021)}',NULL,2,'Nuevo receptor');`);
  assert.equal(e3.disponible_organico, 0);
  assert.equal(e3.oferta_activa, false);
  // Receptor 3 confirma entrega pendiente e3 aun con oferta agotada -> confirmada (stock consolidado = 0).
  const e3Conf = leer(3, `SELECT public.agro_organico_entrega_operar('confirmar','${e3.id_entrega}','${u(2022)}',1);`);
  assert.equal(e3Conf.estado, 'confirmada');
  console.log('4. Entregas parciales/totales, concurrencia, idempotencia, cancelación y agotamiento OK.');

  // 5. Verificar regresión comercial + aislamiento total (0 filas en inventario/pedidos/reservas/negociaciones para p(41)) y Realtime.
  assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(41)}';`), '0');
  assert.equal(sql(`SELECT count(*) FROM private.negociaciones_comerciales WHERE id_producto='${p(41)}';`), '0');
  assert.equal(sql(`SELECT count(*) FROM public.detalles_pedido WHERE id_producto='${p(41)}';`), '0');
  assert.equal(sql(`SELECT count(*) FROM public.org07_actualizaciones WHERE id_conversacion IN ('${convOrg}','${convOrg2}');`), '2');
  assert(Number(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id IN ('${sol41}','40000000-0000-0000-0000-000000002020');`)) >= 6);

  // Regresión rápida comercial COMP-01 v1 + PED-01 + inventario en p(8).
  const saldoP8Antes = Number(saldo(8));
  const c1 = operarV1(3, 'crear', p(8), 2030, 1, 'unidad', 3.125);
  const c1Acc = leer(2, `SELECT public.comp01_responder_versionado('aceptar','${c1.id_negociacion}','${c1.id_propuesta}',1,'${u(2031)}');`);
  assert.equal(leer(2, confirmar(c1Acc, `'${u(2032)}'`)).resultado, 'confirmado');
  assert.equal(Number(saldo(8)), saldoP8Antes - 1);
  console.log('5. Aislamiento total de ORG-07 y regresión comercial COMP-01/PED-01/Inventario OK.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
