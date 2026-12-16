const assert = require('node:assert/strict');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const {
  prepararPedidos, compra, confirmar, saldo, resultado, abrir, permiso, venta, competir,
  verificarHuellaLectura, verificarLecturaPedido,
} = require('./pruebas_ped01_local.cjs');

const operar = (pedido, accion, revision, opciones = '') =>
  `SELECT public.agro_operar_pedido('${pedido}','${accion}',${revision},${opciones || 'gen_random_uuid()'});`;
const transicion = (cuenta, pedido, accion, revision, opciones) =>
  resultado(cuenta, operar(pedido, accion, revision, opciones));
const motivo = "gen_random_uuid(),p_motivo=>'Constancia física'";
const conciliar = (pedido, revision, apta, perdida, clave = 'gen_random_uuid()') =>
  operar(pedido, 'conciliar_cancelacion', revision,
    `${clave},p_motivo=>'Constancia física',p_recuperada=>${apta},p_perdida=>${perdida}`);
const resumen = (pedido) => sql(`
  SELECT string_agg(m.tipo || '=' || m.cantidad,',' ORDER BY id_movimiento)
  FROM private.reservas_pedido r JOIN public.movimientos_inventario m USING(id_reserva)
  WHERE r.id_pedido='${pedido}';`);
const comprometido = (pedido) => sql(`
  SELECT private.ped01_comprometido(id_producto,id_reserva) FROM private.reservas_pedido WHERE id_pedido='${pedido}';`);
const fase = (pedido) => sql(`SELECT estado_pedido || ':' || coalesce(revision_ciclo,0) FROM pedidos WHERE id_pedido='${pedido}';`);
const preparar = (pedido) => transicion(2, pedido, 'preparar', 0);
const despachar = (pedido) => transicion(2, pedido, 'despachar', 1);
const solicitar = (cuenta, pedido, revision) => transicion(cuenta, pedido, 'solicitar_cancelacion', revision, motivo);
const inventario = (n, operacion) => sql(`INSERT INTO private.agro_inventario_piloto
    (id_producto,id_actor,operacion,vence_en) VALUES ('${p(n)}','${u(2)}','${operacion}',now()+interval '1 hour');`);

function crearPedido(n, cantidad = 6) {
  const acuerdo = compra(n, cantidad);
  const pedido = resultado(2, confirmar(acuerdo)).id_pedido;
  assert.equal(fase(pedido), 'confirmado:0');
  return pedido;
}

function verificarEntrega(pedido) {
  falla(actor(4) + operar(pedido, 'preparar', 0), '42501');
  falla(actor(5) + operar(pedido, 'reportar_incidencia', 0, `${motivo},p_categoria=>'otro'`), '42501');
  falla(actor(3) + operar(pedido, 'preparar', 0), '42501');
  falla(actor(2) + operar(pedido, 'despachar', 0), '23514');
  assert.equal(preparar(pedido).estado, 'en_preparacion');
  assert.equal(despachar(pedido).estado, 'en_entrega');
  falla(actor(2) + operar(pedido, 'confirmar_recepcion', 2), '42501');
  const inicial = saldo(6);
  const inicialLibro = resumen(pedido);
  assert.equal(transicion(3, pedido, 'reportar_incidencia', 2, `${motivo},p_categoria=>'via_cerrada'`).estado, 'con_incidencia');
  assert.equal(resumen(pedido), inicialLibro);
  assert.equal(comprometido(pedido), '6.00');
  assert.equal(saldo(6), inicial);
  falla(actor(3) + operar(pedido, 'confirmar_recepcion', 3), '23514');
  assert.equal(transicion(2, pedido, 'reanudar', 3).estado, 'en_entrega');
  const recibir = operar(pedido, 'confirmar_recepcion', 4, `'${u(913)}'`);
  const recibo = resultado(3, recibir);
  assert.equal(recibo.estado, 'entregado');
  assert.deepEqual(resultado(3, recibir), recibo);
  falla(actor(3) + operar(pedido, 'confirmar_recepcion', 4), '40001');
  falla(actor(3) + operar(pedido, 'confirmar_recepcion', 5), '23514');
  falla(actor(3) + operar(pedido, 'confirmar_recepcion', 5, `'${u(913)}'`), '23505');
  assert.equal(saldo(6), inicial);
  assert.equal(resumen(pedido), 'reserva=6.00,entrega_reserva=6.00');
  assert.equal(comprometido(pedido), '0.00');
  assert.equal(sql(`SELECT estado_anterior || ':' || categoria_incidencia || ':' || (ocurrido_en IS NOT NULL)
    FROM private.eventos_pedido WHERE id_pedido='${pedido}' AND accion='reportar_incidencia';`), 'en_entrega:via_cerrada:true');
}

function verificarCancelaciones(antes, despachado, perdido) {
  solicitar(2, antes, 0);
  assert.equal(saldo(7), '14.00');
  assert.equal(resultado(2, conciliar(antes, 1, 6, 0)).estado, 'cancelado');
  assert.equal(saldo(7), '20.00');
  assert.equal(resumen(antes), 'reserva=6.00,liberacion_reserva=6.00');

  preparar(despachado);
  despachar(despachado);
  transicion(3, despachado, 'reportar_incidencia', 2, `${motivo},p_categoria=>'dano_producto'`);
  solicitar(2, despachado, 3);
  falla(actor(2) + conciliar(despachado, 4, 6, 0), '23514');
  assert.equal(comprometido(despachado), '6.00');
  transicion(3, despachado, 'autorizar_cancelacion', 4);
  falla(actor(3) + conciliar(despachado, 5, 1, 0), '42501');
  falla(actor(2) + conciliar(despachado, 5, 6, 1), '23514');
  falla(actor(2) + conciliar(despachado, 5, 1.5, 0), '23514');
  const parcial = conciliar(despachado, 5, 2, 1, `'${u(914)}'`);
  const recibo = resultado(2, parcial);
  assert.equal(recibo.comprometido, 3);
  assert.deepEqual(resultado(2, parcial), recibo);
  falla(actor(2) + conciliar(despachado, 5, 2, 1), '40001');
  assert.equal(saldo(8), '16.00');
  assert.equal(fase(despachado), 'cancelacion_solicitada:6');
  falla(`UPDATE productos SET unidad_medida='lb' WHERE id_producto='${p(8)}';`, '23514');
  falla(`UPDATE productos SET id_productor='${u(1)}' WHERE id_producto='${p(8)}';`, '23514');
  falla(`UPDATE productos SET id_fase_actual=2 WHERE id_producto='${p(8)}';`, '23514');
  falla(`DELETE FROM productos WHERE id_producto='${p(8)}';`, '23514');
  assert.equal(resultado(2, conciliar(despachado, 6, 0, 3)).estado, 'cancelado');
  assert.equal(resumen(despachado), 'reserva=6.00,perdida_reservada=1.00,liberacion_reserva=2.00,perdida_reservada=3.00');

  preparar(perdido);
  despachar(perdido);
  solicitar(3, perdido, 2);
  assert.equal(resultado(2, conciliar(perdido, 3, 0, 6)).estado, 'cancelado');
  assert.equal(saldo(9), '14.00');
  assert.equal(comprometido(perdido), '0.00');
}

async function main() {
  prepararPedidos();
  abrir(6);
  permiso(6);
  const previo = resultado(2, confirmar(compra(6, 6))).id_pedido;
  verificarHuellaLectura();
  archivo('supabase/migrations/20261209000002_resolucion_reservas.sql');
  verificarHuellaLectura();
  assert.equal(sql('SELECT count(*) FROM pedidos WHERE id_negociacion IS NULL AND revision_ciclo IS NULL;'), '1');
  assert.equal(fase(previo), 'confirmado:0');
  archivo('agents/pruebas_neg01_local.sql');
  archivo('agents/pruebas_comp01_local.sql');
  sql(`INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    SELECT ('20000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,'${u(2)}',1,
      'Producto '||n,'unidad',20,true,3.125 FROM generate_series(10,14) n;`);
  const pedidos = { 6: previo };
  for (let n = 7; n <= 14; n++) {
    abrir(n);
    permiso(n);
    pedidos[n] = crearPedido(n);
  }
  sql("UPDATE private.ped01_confirmacion_piloto SET vence_en=now()-interval '1 second';");
  assert.equal(sql('SELECT count(*) FROM private.ped01_confirmacion_piloto WHERE vence_en>now();'), '0');
  const nuevo = compra(6, 1);
  falla(actor(2) + confirmar(nuevo), '42501');
  verificarLecturaPedido(pedidos[6]);
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(6)}';`);
  assert.equal(sql(`SELECT estado_publicacion FROM public.productos WHERE id_producto='${p(6)}';`), 'f');
  verificarLecturaPedido(pedidos[6]);
  verificarEntrega(pedidos[6]);
  verificarLecturaPedido(pedidos[6]);
  verificarCancelaciones(pedidos[7], pedidos[8], pedidos[9]);

  // El cliente solo recibe la parte pública del evento de inventario.
  const v2 = resultado(2, `SELECT public.agro_listar_movimientos_inventario_v2('${p(8)}',
    ARRAY['liberacion_reserva','perdida_reservada']);`);
  assert.deepEqual(v2.movimientos.map((m) => m.tipo), ['perdida_reservada','liberacion_reserva','perdida_reservada']);
  assert(v2.movimientos.every((m) => m.id_evento_pedido === undefined && m.id_reserva === undefined));
  falla(actor(2) + "UPDATE pedidos SET estado_pedido='entregado';", '42501');
  falla(actor(2) + 'SELECT * FROM private.eventos_pedido;', '42501');
  falla(actor(2) + 'INSERT INTO movimientos_inventario DEFAULT VALUES;', '42501');

  solicitar(2, pedidos[10], 0);
  await competir('Dos conciliaciones de una revisión', conciliar(pedidos[10], 1, 2, 1),
    conciliar(pedidos[10], 1, 1, 1), '40001');
  assert.equal(comprometido(pedidos[10]), '3.00');
  for (const [n, operacion, llamada] of [
    [11, 'entrada', `SELECT public.agro_registrar_entrada_inventario('${p(11)}',99999980,'Capacidad',gen_random_uuid());`],
    [12, 'ajuste', `SELECT public.agro_ajustar_inventario_libre('${p(12)}',99999980,'Capacidad',gen_random_uuid());`],
    [13, 'venta_externa', venta(13, 19)],
  ]) {
    inventario(n, operacion);
    solicitar(2, pedidos[n], 0);
    await competir('Conciliación frente a ' + operacion, conciliar(pedidos[n], 1, 2, 0), llamada);
    assert.equal(saldo(n), '16.00');
    assert.equal(comprometido(pedidos[n]), '4.00');
  }
  inventario(13, 'correccion_venta_externa');
  inventario(13, 'entrada');
  const movimiento = resultado(2, venta(13, 2)).id_movimiento;
  resultado(2, `SELECT public.agro_registrar_entrada_inventario('${p(13)}',99999981,'Capacidad',gen_random_uuid());`);
  falla(actor(2) + `SELECT public.agro_corregir_venta_externa('${p(13)}',${movimiento},2,
    'Recuperación externa',true,gen_random_uuid());`, '23514');
  assert.equal(resultado(2, conciliar(pedidos[13], 2, 4, 0)).estado, 'cancelado');
  assert.equal(saldo(13), '99999999.00');

  solicitar(3, pedidos[14], 0);
  const foto = () => sql(`SELECT jsonb_build_array((SELECT count(*) FROM private.eventos_pedido),
    (SELECT count(*) FROM private.recibos_pedido),(SELECT count(*) FROM movimientos_inventario),
    (SELECT sum(revision) FROM neg01_actualizaciones));`);
  const anterior = foto();
  sql(`CREATE FUNCTION private.ped013_fallo_prueba() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'Fallo tardío de prueba' USING ERRCODE='P9013'; END $$;
    CREATE TRIGGER ped013_fallo_prueba BEFORE UPDATE OF revision ON public.neg01_actualizaciones
      FOR EACH ROW EXECUTE FUNCTION private.ped013_fallo_prueba();`);
  const cierre = conciliar(pedidos[14], 1, 3, 3);
  falla(actor(2) + cierre, 'P9013');
  assert.equal(foto(), anterior);
  assert.equal(fase(pedidos[14]), 'cancelacion_solicitada:1');
  assert.equal(comprometido(pedidos[14]), '6.00');
  assert.equal(saldo(14), '14.00');
  sql('DROP TRIGGER ped013_fallo_prueba ON public.neg01_actualizaciones;');
  assert.equal(resultado(2, cierre).estado, 'cancelado');
  assert.equal(saldo(14), '17.00');
  assert.equal(sql(`SELECT count(*) FROM (
    SELECT r.id_reserva FROM private.reservas_pedido r
    JOIN movimientos_inventario m USING(id_reserva,id_producto)
    JOIN pedidos o USING(id_pedido)
    GROUP BY r.id_reserva,r.id_producto,o.estado_pedido
    HAVING sum(m.cantidad) FILTER (WHERE m.tipo='reserva') <>
      coalesce(sum(m.cantidad) FILTER (WHERE m.tipo<>'reserva'),0)
        + private.ped01_comprometido(r.id_producto,r.id_reserva)
      OR (o.estado_pedido IN ('entregado','cancelado')
        AND private.ped01_comprometido(r.id_producto,r.id_reserva) <> 0)
  ) diferencias;`), '0');
  console.log('PED-01.3: entrega, cancelación, incidencias, permisos, capacidad, concurrencia y reversión aprobadas.');
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
