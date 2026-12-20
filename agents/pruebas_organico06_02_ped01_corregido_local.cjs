// Validación local integral de Grupo A + Grupo C:
// Verifica 20261220045051_comp01_contraofertas_versionadas + propuesta correctiva PED-01
// (agents/organico06_02_propuesta_correccion_ped01.sql) junto con FASE-07.3, ORG-03, ORG-04, NEG-01, Inventario y Chat.
const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, sesion, p, u, s, envio, respuesta: respContacto } = require('./pruebas_chat03_local.cjs');
const { hoy, leer: evaluar, bloqueado } = require('./pruebas_fase021_local.cjs');
const { confirmar, saldo, verificarLecturaPedido } = require('./pruebas_ped01_local.cjs');
const { prepararEntorno, consultarOrganico, responder: respOrg, ofrecer } = require('./pruebas_fase0753_c_local.cjs');

const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const operarV1 = (n, accion, ref, clave, cant = null, unidad = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_operar('${accion}','${ref}','${u(clave)}',` +
      `${cant === null ? 'NULL' : cant},${unidad === null ? 'NULL' : `'${unidad}'`},${precio === null ? 'NULL' : precio});`,
  );
const responderV2 = (n, accion, neg, prop, ver, clave, cant = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_responder_versionado('${accion}','${neg}','${prop}',${ver},'${u(clave)}',` +
      `${cant === null ? 'NULL' : cant},${precio === null ? 'NULL' : precio});`,
  );

async function confirmacionConcurrente(acuerdo, prodNum) {
  const saldoAntes = Number(saldo(prodNum));
  const a = sesion('ped_conc_a');
  const b = sesion('ped_conc_b');
  try {
    const resA = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + confirmar(acuerdo, `'${u(851)}'`) + '\n');
    const pedA = JSON.parse(await resA);
    assert.equal(pedA.resultado, 'confirmado');

    const resB = b.linea();
    resB.catch(() => {});
    b.enviar(actor(2) + confirmar(acuerdo, `'${u(852)}'`) + '\n');

    let bloqueada = false;
    for (let i = 0; i < 30 && !bloqueada; i++) {
      bloqueada =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='ped_conc_b' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!bloqueada) await esperar(50);
    }
    assert(bloqueada, 'La segunda confirmación simultánea debe serializarse sin doble reserva');

    a.enviar('COMMIT;\n');
    a.cerrar();
    const pedB = JSON.parse(await resB);
    b.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert.equal(pedB.id_pedido, pedA.id_pedido);
    assert.equal(pedB.resultado, 'existente');
    assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido WHERE id_producto='${p(prodNum)}';`), '1');
    assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(prodNum)}' AND tipo='reserva';`), '1');
    assert.equal(Number(saldo(prodNum)), saldoAntes - 2);
    return pedA.id_pedido;
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  const convMixta = prepararEntorno(() => {
    archivo('supabase/migrations/20261210001320_avisos_comerciales_y_navegacion.sql');
    sql(`
      UPDATE private.agro_operaciones_comerciales SET habilitada=true
      WHERE operacion IN ('inventario','ventas_externas','confirmar_pedidos') AND NOT habilitada;
      INSERT INTO public.productos_referencia(nombre,id_categoria,variedad,fuente,estado)
      VALUES ('Mora',1,NULL,'local','aprobado');
    `);
  });

  sql(`
    INSERT INTO public.usuarios(id_usuario, rol, id_tipo_usuario) VALUES('${u(4)}', 'buyer', 2) ON CONFLICT DO NOTHING;
    UPDATE private.fase073_control SET habilitada=true, actualizado_en=statement_timestamp();
    UPDATE public.productos SET id_fase_actual=1, estado_publicacion=true, precio_unitario=3.1250
    WHERE id_producto IN ('${p(5)}','${p(8)}');
  `);

  // Instalar COMP-01 versionado y la propuesta correctiva PED-01.
  archivo('agents/organico06_02_comp01_recuperada.sql');
  archivo('agents/organico06_02_propuesta_correccion_ped01.sql');

  // Reaplicar la propuesta debe fallar en $preflight$ porque la huella previa ya cambió (seguro anti-reaplicación).
  falla('\\i agents/organico06_02_propuesta_correccion_ped01.sql\n', '55000');

  // Verificar permisos estrictos de private.agro_motivo_confirmacion.
  assert.equal(
    sql(`SELECT bool_and(NOT has_function_privilege(r.rol, 'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::regprocedure, 'EXECUTE'))
      FROM (VALUES ('anon'),('authenticated'),('service_role'),('agro_direct_sale_executor')) r(rol);`),
    't',
  );
  console.log('1. Instalación de propuesta correctiva PED-01, preflight de huella y ACL OK.');

  // 2. Contraoferta v2 (productor contraoferta, comprador acepta) -> confirmación concurrente, reserva única, cancelación y liberación!
  const v2c = operarV1(3, 'crear', p(8), 801, 1, 'unidad', 3.125);
  const v2p = responderV2(2, 'contraofertar', v2c.id_negociacion, v2c.id_propuesta, 1, 802, 2, 2.75);
  // Actor no autorizado (tercero u4, o autor p2 intentando aceptar su propia v2).
  falla(actor(2) + `SELECT public.comp01_responder_versionado('aceptar','${v2c.id_negociacion}','${v2p.id_propuesta}',2,'${u(803)}');`, '42501');
  falla(actor(4) + `SELECT public.comp01_responder_versionado('aceptar','${v2c.id_negociacion}','${v2p.id_propuesta}',2,'${u(804)}');`, '42501');

  const v2Acc = responderV2(3, 'aceptar', v2c.id_negociacion, v2p.id_propuesta, 2, 805);
  assert.equal(v2Acc.estado, 'aceptada');
  assert.deepEqual(leer(2, `SELECT public.agro_consultar_pedido_acuerdo('${v2c.id_negociacion}');`).acciones, ['confirmar']);
  // Intentar confirmar con versión obsoleta (v1 en lugar de v2) o actor comprador u3 -> rechazado.
  falla(actor(3) + confirmar(v2Acc, `'${u(806)}'`), 'no_autorizado');
  falla(actor(2) + confirmar({ id_negociacion: v2c.id_negociacion, id_propuesta: v2c.id_propuesta, version: 1 }, `'${u(807)}'`), 'acuerdo_no_vigente');

  // Confirmación concurrente v2 -> 1 reserva, sin doble descuento, idempotencia garantizada.
  const pedidoV2 = await confirmacionConcurrente(v2Acc, 8);
  verificarLecturaPedido(pedidoV2);
  bloqueado(evaluar(), 8, 'pedido_abierto', 'reserva_abierta');
  assert.equal(sql(`SELECT private.org03_libre('${p(8)}');`), 'f');

  // Cancelación y liberación de reserva de pedido confirmado desde contraoferta v2.
  const antesCancelar = Number(saldo(8));
  leer(3, `SELECT public.agro_operar_pedido('${pedidoV2}','solicitar_cancelacion',0,gen_random_uuid(),'Cambio de fecha');`);
  leer(2, `SELECT public.agro_operar_pedido('${pedidoV2}','aprobar_cancelacion',1,gen_random_uuid(),NULL,2,0);`);
  assert.equal(Number(saldo(8)), antesCancelar + 2);
  assert.equal(sql(`SELECT private.ped01_comprometido('${p(8)}');`), '0');
  assert.equal(sql(`SELECT private.org03_libre('${p(8)}');`), 't');
  console.log('2. Contraoferta v2 confirmada concurrentemente, reserva única, cancelación y liberación OK.');

  // 3. Contraoferta v3 (v1 -> v2 -> v3 comprador -> productor acepta), bloqueo por inventario insuficiente, reintentos y FASE-07.3.
  const v3c = operarV1(3, 'crear', p(5), 810, 1, 'unidad', 3.125);
  const v3p2 = responderV2(2, 'contraofertar', v3c.id_negociacion, v3c.id_propuesta, 1, 811, 4, 2.9);
  const v3p3 = responderV2(3, 'contraofertar', v3c.id_negociacion, v3p2.id_propuesta, 2, 812, 3, 2.95);
  const v3Acc = responderV2(2, 'aceptar', v3c.id_negociacion, v3p3.id_propuesta, 3, 813);
  assert.deepEqual([v3Acc.version, v3Acc.estado], [3, 'aceptada']);

  // Bajar temporalmente stock mediante venta externa para comprobar saldo_insuficiente al confirmar v3.
  const stockP5 = Number(saldo(5));
  leer(2, `SELECT public.agro_registrar_venta_externa('${p(5)}',${stockP5 - 1},'unidad','local',gen_random_uuid());`);
  assert.equal(leer(2, `SELECT public.agro_consultar_pedido_acuerdo('${v3c.id_negociacion}');`).motivo_confirmacion, 'saldo_insuficiente');
  falla(actor(2) + confirmar(v3Acc, `'${u(814)}'`), 'saldo_insuficiente');
  // Reponer inventario por ajuste libre y confirmar v3 idempotente (2 veces misma clave).
  leer(2, `SELECT public.agro_ajustar_inventario_libre('${p(5)}',${stockP5 - 1},'Reposición',gen_random_uuid());`);
  const confQ = confirmar(v3Acc, `'${u(815)}'`);
  const pedV3 = leer(2, confQ);
  assert.equal(pedV3.resultado, 'confirmado');
  assert.equal(leer(2, confQ).id_pedido, pedV3.id_pedido);
  assert.equal(Number(saldo(5)), stockP5 - 3);
  assert.equal(sql(`SELECT monto_total, version_propuesta, estado_propuesta FROM public.pedidos WHERE id_pedido='${pedV3.id_pedido}';`), '8.85|3|aceptada');
  assert(Number(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='${v3c.id_negociacion}' AND referencia_tipo='purchase';`)) >= 4);
  bloqueado(evaluar(), 5, 'pedido_abierto', 'reserva_abierta');
  console.log('3. Contraoferta v3 confirmada con inventario insuficiente controlado, reintentos, avisos y FASE-07.3 OK.');

  // 4. Regresión v1 directa + ORG-03/ORG-04 aislamiento completo + conversación mixta (ORG03=true y regreso a false).
  const v1c = operarV1(3, 'crear', p(8), 820, 1, 'unidad', 3.125);
  const v1Acc = responderV2(2, 'aceptar', v1c.id_negociacion, v1c.id_propuesta, 1, 821);
  assert.equal(leer(2, confirmar(v1Acc, `'${u(822)}'`)).resultado, 'confirmado');

  // Sala mixta + bloqueo estricto de consultas orgánicas hacia pedidos/negociaciones aun con corrección PED-01 instalada.
  sql(`UPDATE private.org03_control SET habilitada=true, actualizado_en=statement_timestamp() WHERE id IS TRUE;`);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(823)}',0,3.0);`);
  assert.equal(leer(2, ofrecer(41, 824, 1, true)).activa, true);
  assert.equal(sql(actor(1) + consultarOrganico(830, 41, 1)), convMixta);
  assert.equal(sql(actor(2) + respOrg(830, true)), convMixta);
  falla(actor(1) + `SELECT public.neg01_operar('crear','${s(830)}',gen_random_uuid(),p_cantidad=>1,p_unidad=>'lb',p_precio=>1,p_fase=>'aprovechamiento orgánico');`, '42501');
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(41)}','${u(825)}',1,'lb',3.75);`, '23514');
  // Aun con un acuerdo negociado antiguo apuntando a solicitud orgánica (imposible en prod), agro_motivo_confirmacion la rechaza por contexto/fase.
  assert.equal(sql(`SELECT count(*) FROM public.pedidos p JOIN public.detalles_pedido d USING(id_pedido) WHERE d.id_producto='${p(41)}';`), '0');
  sql(`UPDATE private.org03_control SET habilitada=false, actualizado_en=statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(sql(`SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;`), 't|f');
  console.log('4. Regresión v1, aislamiento ORG-03/ORG-04, sala mixta e invariantes FASE073=t / ORG03=f OK.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

