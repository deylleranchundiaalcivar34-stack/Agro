const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, sesion, u, p, s, envio, respuesta } = require('./pruebas_chat03_local.cjs');
const { abrir, permiso, compra, confirmar, resultado, venta, competir, saldo } = require('./pruebas_ped01_local.cjs');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');

const migracion = 'supabase/migrations/20261214000001_autorizacion_comercial_general.sql';
const clave = n => "'00000000-0100-0000-0000-" + String(n).padStart(12, '0') + "'";
const entrada = (n, cantidad, uuid = 'gen_random_uuid()') =>
  `SELECT public.agro_registrar_entrada_inventario('${p(n)}',${cantidad},'Conteo físico',${uuid});`;
const vender = (n, cantidad, uuid = 'gen_random_uuid()') =>
  `SELECT public.agro_registrar_venta_externa('${p(n)}',${cantidad},'unidad','feria',${uuid});`;
const controlar = (op, valor) =>
  `UPDATE private.agro_operaciones_comerciales SET habilitada=${valor} WHERE operacion='${op}';`;
const inventario = (n, cuenta = 2) => resultado(cuenta, `SELECT public.agro_consultar_inventario('${p(n)}');`);
const consultar = (acuerdo, cuenta = 2) => resultado(cuenta,
  `SELECT public.agro_consultar_pedido_acuerdo('${acuerdo.id_negociacion}');`);
const operar = (pedido, cuenta, accion, rev, args = '') => resultado(cuenta,
  `SELECT public.agro_operar_pedido('${pedido}','${accion}',${rev},gen_random_uuid()${args});`);
const rechaza = (sentencia, motivo, codigo = '42501', cuenta = 2) =>
  falla(actor(cuenta) + sentencia, `${codigo}:[\\s\\S]+DETAIL:\\s+${motivo}`);
const pilotos = () => sql(`
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(a ORDER BY id_actor,id_producto,operacion) FROM private.agro_inventario_piloto a),
    (SELECT jsonb_agg(a ORDER BY id_actor,id_producto) FROM private.ped01_confirmacion_piloto a)
  );`);
const contratos = () => sql(`
  SELECT p.oid, p.proname, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
    p.proowner, p.proacl, p.prosecdef, p.provolatile, p.proconfig
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','private') AND p.proname IN (
    'agro_inventario_mover','agro_venta_externa_escribir','agro_registrar_entrada_inventario',
    'agro_ajustar_inventario_libre','agro_registrar_perdida_inventario','agro_registrar_venta_externa',
    'agro_corregir_venta_externa','agro_confirmar_pedido','agro_consultar_pedido_acuerdo',
    'agro_consultar_inventario','agro_operar_pedido','agro_consultar_recibo_pedido')
  ORDER BY p.oid;`);

async function pausarDuranteEscritura() {
  const escritora = sesion('hab022_escritora');
  const pausa = sesion('hab022_pausa');
  try {
    const recibo = escritora.linea();
    escritora.enviar(actor(2) + 'BEGIN;\n' + entrada(7, 1, clave(9)) + '\n');
    const antesDePausa = JSON.parse(await recibo);
    pausa.enviar(controlar('inventario', false) + '\n');
    pausa.cerrar();
    let bloqueada = false;
    for (let intento = 0; intento < 30 && !bloqueada; intento++) {
      bloqueada = sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='hab022_pausa'"
        + ' AND cardinality(pg_blocking_pids(pid)) > 0);') === 't';
      if (!bloqueada) await esperar(100);
    }
    assert(bloqueada, 'La pausa debe esperar a la operación que ya leyó el control');
    escritora.enviar('COMMIT;\n');
    escritora.cerrar();
    await Promise.all([escritora.confirmar(), pausa.confirmar()]);
    assert.deepEqual(resultado(2, entrada(7, 1, clave(9))), antesDePausa);
    rechaza(entrada(7, 1), 'operacion_pausada');
  } finally {
    escritora.terminar();
    pausa.terminar();
  }
}

async function main() {
  prepararHab021();
  abrir(6);
  permiso(6);
  const acuerdoPrevio = compra(6, 4);
  const ordenPrevia = resultado(2, confirmar(acuerdoPrevio, clave(1)));
  falla(`\\i ${migracion}\n`, '55000: HAB-02.2 requiere');
  archivo('supabase/migrations/20261214000000_inventario_automatico.sql');
  sql('ALTER FUNCTION public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid) RENAME TO ajuste_fixture;');
  falla(`\\i ${migracion}\n`, '55000: HAB-02.2 requiere las firmas');
  assert.equal(sql("SELECT to_regclass('private.agro_operaciones_comerciales') IS NULL;"), 't');
  sql('ALTER FUNCTION public.ajuste_fixture(uuid,numeric,text,uuid) RENAME TO agro_ajustar_inventario_libre;');
  const anterior = contratos();
  const pilotosAnteriores = pilotos();
  archivo(migracion);
  assert.equal(contratos(), anterior);
  assert.equal(pilotos(), pilotosAnteriores);
  assert.equal(sql('SELECT count(*) FROM private.agro_operaciones_comerciales WHERE NOT habilitada;'), '3');
  assert.equal(sql(`SELECT count(*) FROM private.agro_inventario_piloto WHERE id_producto IN ('${p(7)}','${p(8)}');
    SELECT count(*) FROM private.ped01_confirmacion_piloto WHERE id_producto IN ('${p(7)}','${p(8)}');`), '0\n0');

  // Se conservan los registros piloto, pero un permiso anterior no abre una operación pausada.
  const acuerdo = compra(8, 17);
  assert.deepEqual(consultar(acuerdo).acciones, []);
  assert.equal(consultar(acuerdo).motivo_confirmacion, 'operacion_pausada');
  assert.equal(inventario(7).operaciones.inventario.motivo, 'operacion_pausada');
  rechaza(confirmar(acuerdo), 'operacion_pausada');
  rechaza(venta(1, 1), 'operacion_pausada');
  assert.deepEqual(resultado(2, confirmar(acuerdoPrevio, clave(1))), ordenPrevia);
  for (const sentencia of [
    controlar('inventario', true), 'SELECT * FROM private.agro_operaciones_comerciales;',
    "SELECT private.agro_operacion_habilitada('inventario');",
    'TRUNCATE public.movimientos_inventario;', 'DELETE FROM private.reservas_pedido;',
  ]) falla(actor(2) + sentencia, '42501');

  // Las capacidades son independientes y no conceden derechos por sí mismas.
  sql(controlar('inventario', true));
  assert.equal(inventario(7).operaciones.inventario.habilitada, true);
  assert.equal(inventario(7).operaciones.ventas_externas.habilitada, false);
  sql(actor(2) + `
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,
      unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES ('${p(10)}','${u(2)}',1,'Alta HAB-02.2','unidad',4,true,3.125);
  `);
  assert.equal(resultado(2, entrada(10, 1)).saldo_posterior, 5);
  for (const cuenta of [1,3,5]) {
    rechaza(entrada(7, 1), 'no_autorizado', '42501', cuenta);
    rechaza(confirmar(acuerdo), 'no_autorizado', '42501', cuenta);
  }
  for (const producto of [11,12]) {
    rechaza(entrada(producto, 1), 'fase_no_elegible', '23514');
    assert.equal(inventario(producto).operaciones.inventario.motivo, 'fase_no_elegible');
  }
  const movimiento = resultado(2, entrada(7, 5, clave(2)));
  assert.equal(movimiento.saldo_posterior, 25);
  resultado(2, `SELECT public.agro_registrar_perdida_inventario('${p(7)}',2,'Daño',gen_random_uuid());`);
  resultado(2, `SELECT public.agro_ajustar_inventario_libre('${p(7)}',-1,'Conteo',gen_random_uuid());`);
  rechaza(`SELECT public.agro_registrar_perdida_inventario('${p(7)}',40,'Daño',gen_random_uuid());`,
    'saldo_insuficiente', '23514');
  assert.equal(saldo(7), '22.00');
  await pausarDuranteEscritura();
  assert.deepEqual(resultado(2, entrada(7, 5, clave(2))), movimiento);
  falla(actor(2) + entrada(7, 1, clave(2)), '23505');

  sql(controlar('ventas_externas', true));
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(7)}';`);
  assert.equal(inventario(7).operaciones.ventas_externas.habilitada, true);
  assert.equal(inventario(7).operaciones.inventario.habilitada, false);
  const externa = resultado(2, vender(7, 3, clave(3)));
  const correccion = (cantidad, uuid) => `SELECT public.agro_corregir_venta_externa('${p(7)}',
    ${externa.id_movimiento},${cantidad},'Recuperación física',true,${uuid});`;
  const corregida = resultado(2, correccion(2, clave(4)));
  falla(actor(2) + correccion(2, clave(5)), '23514');
  rechaza(vender(7, 100), 'saldo_insuficiente', '23514');
  assert.equal(saldo(7), '22.00');

  sql(controlar('confirmar_pedidos', true));
  assert.deepEqual(consultar(acuerdo).acciones, ['confirmar']);
  assert.deepEqual(consultar(acuerdo,3).acciones, []);

  // HAB-06.2 compara el libro completo del lote antes y después de negociar.
  const estadoLote = () => JSON.parse(sql(`SELECT jsonb_build_object(
    'libre',p.cantidad_disponible,
    'libro',(SELECT jsonb_agg(m ORDER BY m.id_movimiento) FROM public.movimientos_inventario m
      WHERE m.id_producto=p.id_producto),
    'reservas',(SELECT count(*) FROM private.reservas_pedido r WHERE r.id_producto=p.id_producto),
    'pedidos',(SELECT count(*) FROM public.pedidos o JOIN private.negociaciones_comerciales n
      USING(id_negociacion) WHERE n.id_producto=p.id_producto))
    FROM public.productos p WHERE p.id_producto='${p(10)}';`));
  const antes = estadoLote();
  assert.equal(antes.libre, 5);
  // El origen negociado conserva la validación del contexto de la solicitud.
  sql(actor(3) + envio(90, 10));
  sql(actor(2) + respuesta(90, true));
  const negociada = resultado(3, `SELECT public.neg01_operar('crear','${s(90)}',gen_random_uuid(),
    p_cantidad=>2,p_unidad=>'unidad',p_precio=>3.125,p_fase=>'venta directa');`);
  assert.deepEqual(estadoLote(), antes, 'Proponer no compromete stock');
  resultado(2, `SELECT public.neg01_operar('aceptar','${s(90)}',gen_random_uuid(),
    '${negociada.id_negociacion}','${negociada.id_propuesta}',${negociada.version},
    p_unidad=>'unidad',p_fase=>'venta directa');`);
  assert.deepEqual(consultar(negociada).acciones, ['confirmar']);
  assert.deepEqual(estadoLote(), antes, 'Aceptar no compromete stock');
  const pedido = resultado(2, confirmar(negociada, clave(10)));
  assert.equal(pedido.resultado, 'confirmado');
  const despues = estadoLote();
  assert.equal(despues.libre, 3);
  assert.equal(despues.pedidos, antes.pedidos + 1);
  assert.equal(despues.reservas, antes.reservas + 1);
  assert.equal(despues.libro.length, antes.libro.length + 1);
  const asiento = despues.libro.at(-1);
  assert.equal(asiento.tipo, 'reserva');
  assert.equal(asiento.cantidad, 2);
  assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido
    WHERE id_pedido='${pedido.id_pedido}' AND id_reserva='${asiento.id_reserva}';`), '1');
  // Ni el mismo UUID ni una segunda confirmación del acuerdo pueden reservar de nuevo.
  assert.deepEqual(resultado(2, confirmar(negociada, clave(10))), pedido);
  assert.equal(resultado(2, confirmar(negociada, clave(11))).resultado, 'existente');
  assert.deepEqual(estadoLote(), despues);
  console.log('HAB-06.2: propuesta y aceptación sin descuento, una reserva de 2 y libre 5 → 3 tras reintentos.');

  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(8)}';`);
  assert.equal(consultar(acuerdo).motivo_confirmacion, 'no_publicado');
  rechaza(confirmar(acuerdo), 'no_publicado', '23514');
  sql(`UPDATE public.productos SET estado_publicacion=true WHERE id_producto='${p(8)}';`);
  rechaza(confirmar({...acuerdo, version: acuerdo.version + 1}), 'acuerdo_no_vigente', '23514');
  const competidor = compra(8, 5, 4);
  await competir('HAB-02.2 venta y reserva', confirmar(acuerdo, clave(6)), venta(8, 4));
  assert.equal(saldo(8), '3.00');
  assert.equal(consultar(competidor).motivo_confirmacion, 'saldo_insuficiente');
  assert.deepEqual(consultar(competidor).acciones, []);
  rechaza(confirmar(competidor), 'saldo_insuficiente', '23514');
  const reservada = consultar(acuerdo);
  assert.equal(reservada.comprometido, 17);
  assert.equal(reservada.estado, 'confirmado');

  sql(controlar('ventas_externas', false) + controlar('confirmar_pedidos', false));
  assert.deepEqual(resultado(2, vender(7, 3, clave(3))), externa);
  assert.deepEqual(resultado(2, correccion(2, clave(4))), corregida);
  rechaza(vender(7, 1), 'operacion_pausada');
  rechaza(correccion(1, clave(7)), 'operacion_pausada');
  assert.equal(resultado(2, confirmar(acuerdo, clave(6))).id_pedido, reservada.id_pedido);
  assert.equal(resultado(2, confirmar(acuerdo, clave(8))).resultado, 'existente');
  assert(consultar(acuerdoPrevio).acciones.includes('preparar'));
  operar(ordenPrevia.id_pedido, 2, 'preparar', 0);
  operar(ordenPrevia.id_pedido, 2, 'despachar', 1);
  assert(consultar(acuerdoPrevio, 3).acciones.includes('confirmar_recepcion'));
  const entrega = operar(ordenPrevia.id_pedido, 3, 'confirmar_recepcion', 2);
  assert.equal(entrega.comprometido, 0);
  assert.equal(saldo(6), '16.00');
  operar(reservada.id_pedido, 3, 'solicitar_cancelacion', 0, ",p_motivo=>'Retorno'");
  const cancelado = operar(reservada.id_pedido, 2, 'conciliar_cancelacion', 1,
    ",p_recuperada=>9,p_perdida=>8,p_motivo=>'Verificación física'");
  assert.equal(cancelado.comprometido, 0);
  assert.equal(saldo(8), '12.00');
  assert.equal(consultar(acuerdo).estado, 'cancelado');
  assert.equal(consultar(acuerdoPrevio).estado, 'entregado');
  assert.equal(pilotos(), pilotosAnteriores);
  console.log('HAB-02.2: ACL, capacidades, pausas independientes, reintentos, concurrencia y resolución aprobados.');
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
