// Ejecutar únicamente contra un PostgreSQL 17 desechable en 127.0.0.1.
const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, p, u, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, leer, de, bloqueado, hoy } = require('./pruebas_fase021_local.cjs');
const { compra, confirmar, resultado, permiso } = require('./pruebas_ped01_local.cjs');

const ejecutar = (n, sentencia) => JSON.parse(sql(actor(n) + sentencia));
const claims = (n) => actor(n) + `SET request.jwt.claims = '{"sub":"${u(n)}"}';\n`;

const sincronizarMias = () => 'SELECT public.agro_sincronizar_mis_propuestas_fase();';
const listarMias = (estado = 'activas', producto = 'NULL') =>
  `SELECT public.agro_listar_mis_propuestas_fase('${estado}',${producto});`;
const consultar = (id) => `SELECT public.agro_consultar_propuesta_fase('${id}');`;
const aceptar = (id, clave, { cantidad = 'NULL', precio = 'NULL', unidad = 'NULL', confirmado = true, fecha = 'NULL' } = {}) =>
  `SELECT public.agro_aceptar_propuesta_fase('${id}','${u(clave)}',${cantidad},${precio},${unidad},${confirmado},${fecha});`;
const posponer = (id, clave, fecha, motivo = 'NULL') =>
  `SELECT public.agro_posponer_propuesta_fase('${id}','${u(clave)}',${fecha},${motivo});`;
const rechazar = (id, clave, motivo = 'NULL', reevaluar = 'NULL') =>
  `SELECT public.agro_rechazar_propuesta_fase('${id}','${u(clave)}',${motivo},${reevaluar});`;
const lote = (fecha = hoy, limite = 100) =>
  JSON.parse(sql(`SELECT private.fase023_ejecutar_lote(${fecha},${limite});`));

const propsDe = (n, estado = 'activas') =>
  ejecutar(2, listarMias(estado, `'${p(n)}'`));

const confirmarCosecha = (n, fecha, clave, rev = 0, motivo = 'NULL') =>
  `SELECT public.agro_confirmar_cosecha('${p(n)}',${fecha},'${u(clave)}',${rev},${motivo});`;

const configurarPeriodo = (clave, venta, canales, producto = null, categoria = 1, esperada = 'NULL', retirar = false, desde = hoy) =>
  `SELECT public.agro_admin_configurar_periodos('${u(clave)}',${desde},${venta},${canales},` +
  `${producto ? "'" + p(producto) + "'" : 'NULL'},${categoria},${esperada},${retirar});`;

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

async function probarLoteConcurrente() {
  const a = sesion('fase023_lote_a'), b = sesion('fase023_lote_b');
  try {
    const resA = a.linea();
    a.enviar('BEGIN;\nSELECT private.fase023_ejecutar_lote(' + hoy + ',100);\n');
    const rA = JSON.parse(await resA);
    assert.equal(rA.ejecutado, true);
    const rB = JSON.parse(sql(`SELECT private.fase023_ejecutar_lote(${hoy},100);`));
    assert.equal(rB.ejecutado, false);
    assert.equal(rB.estado, 'omitido_solapamiento');
    a.enviar('COMMIT;\n');
    a.cerrar();
    await a.confirmar();
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function probarSincronizacionConcurrente(claveBase) {
  const a = sesion('fase023_sync_a'), b = sesion('fase023_sync_b');
  try {
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + sincronizarMias() + '\n');
    await primera;
    const segunda = b.linea();
    b.enviar(actor(2) + sincronizarMias() + '\n');
    let espera = false;
    for (let i = 0; i < 20 && !espera; i++) {
      espera = sql(`SELECT EXISTS (SELECT FROM pg_stat_activity WHERE application_name='fase023_sync_b'
        AND cardinality(pg_blocking_pids(pid))>0);`) === 't';
      if (!espera) await esperar(50);
    }
    a.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    const resB = JSON.parse(await segunda);
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert(espera, 'La segunda sincronización concurrente debe serializarse');
    assert.equal(resB.generadas, 0);
  } finally {
    a.terminar();
    b.terminar();
  }
  // Verificar un único registro activo y un único evento de aviso para el producto de prueba.
  assert.equal(sql(`SELECT count(*) FROM private.fase023_propuestas WHERE id_producto='${p(32)}' AND estado IN ('pendiente','pospuesta');`), '1');
  assert.equal(sql(`SELECT count(*) FROM private.fase023_eventos_aviso WHERE id_producto='${p(32)}';`), '1');
}

async function probarReintentoAceptacionConcurrente(propId, clave) {
  const a = sesion('fase023_acc_a'), b = sesion('fase023_acc_b');
  const sentencia = aceptar(propId, clave, { cantidad: 5, precio: 4.5, unidad: "'unidad'", confirmado: true });
  try {
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + sentencia + '\n');
    const rA = JSON.parse(await primera);
    const segunda = b.linea();
    b.enviar(actor(2) + sentencia + '\n');
    let espera = false;
    for (let i = 0; i < 20 && !espera; i++) {
      espera = sql(`SELECT EXISTS (SELECT FROM pg_stat_activity WHERE application_name='fase023_acc_b'
        AND cardinality(pg_blocking_pids(pid))>0);`) === 't';
      if (!espera) await esperar(50);
    }
    a.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    const rB = JSON.parse(await segunda);
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert(espera, 'El reintento concurrente debe esperar a la primera transacción');
    assert.deepEqual(rB, rA);
    assert.equal(sql(`SELECT count(*) FROM private.fase023_operaciones WHERE clave_operacion='${u(clave)}';`), '1');
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  prepararFases();
  archivo('agents/fase022_cosecha_periodos_local.sql');
  archivo('agents/fase023_propuestas_local.sql');

  // 1. Sin reglas configuradas ni cosechas: el lote no falla ni genera propuestas para Venta directa / Canales.
  const sinReglas = lote(hoy);
  assert.equal(sinReglas.ejecutado, true);
  // Producto 11 está en Preventa con estimada = hoy -> genera propuesta Preventa -> Venta directa.
  assert.equal(sinReglas.generadas, 1);
  assert.equal(propsDe(30, 'todas').length, 0);
  bloqueado(leer(), 30, 'sin_cosecha_confirmada', 'sin_regla_vigente');
  console.log('1. Ausencia de periodos comerciales configurados y primer barrido sin errores.');

  // 2. Corrección FASE-02.2: confirmar cosecha real en Preventa sin generar libro hasta transicionar.
  const huellaAntesPreventa = huellaComercial();
  const cosechaPreventa = ejecutar(2, confirmarCosecha(13, hoy, 901));
  assert.equal(cosechaPreventa.revision, 1);
  assert.equal(huellaComercial(), huellaAntesPreventa);
  const sincPrev = ejecutar(2, sincronizarMias());
  assert.equal(sincPrev.generadas, 1);
  const prop13 = propsDe(13)[0];
  assert.equal(prop13.fase_origen, 'preventa');
  assert.equal(prop13.fase_destino, 'venta directa');
  assert.equal(prop13.motivo, 'cosecha_real_confirmada');
  assert.equal(prop13.fecha_real_cosecha, sql('SELECT ' + hoy + ';'));
  console.log('2. Confirmación de cosecha real desde Preventa y generación de propuesta.');

  // 3. Configurar periodos sintéticos y confirmar cosechas para generar las tres transiciones.
  ejecutar(5, configurarPeriodo(902, 3, 4)); // Cat 1: 3d Venta directa, +4d = 7d Orgánico
  ejecutar(2, confirmarCosecha(30, hoy + '-4', 903)); // Venta directa -> Canales alternativos
  ejecutar(2, confirmarCosecha(14, hoy + '-7', 904)); // Canales alternativos -> Aprovechamiento orgánico
  ejecutar(2, confirmarCosecha(35, hoy + '-5', 905)); // Venta directa -> Canales alternativos (para reserva posterior)
  ejecutar(2, confirmarCosecha(36, hoy + '-3', 906)); // Venta directa -> Canales alternativos (para rechazo/posposición)

  const huellaAntesLote = huellaComercial();
  const barrido = lote(hoy);
  assert.equal(barrido.ejecutado, true);
  assert.equal(barrido.generadas, 4); // 30, 14, 35, 36
  // El evaluador en modalidad asistida no cambia fases, stock ni controles.
  assert.equal(huellaComercial(), huellaAntesLote);
  assert.equal(sql('SELECT count(*) FROM private.agro_operaciones_comerciales WHERE NOT habilitada;'), '3');

  const prop11 = propsDe(11)[0];
  const prop30 = propsDe(30)[0];
  const prop14 = propsDe(14)[0];
  assert.equal(prop11.fase_destino, 'venta directa');
  assert.equal(prop30.fase_destino, 'canales alternativos');
  assert.equal(prop14.fase_destino, 'aprovechamiento orgánico');
  assert.equal(propsDe(11)[0].requiere_datos.campos.includes('fecha_real_cosecha'), true);
  assert.equal(propsDe(13)[0].requiere_datos.campos.includes('fecha_real_cosecha'), false);
  console.log('3. Generación para las tres transiciones sin mutar el inventario ni controles.');

  // 4. Evaluaciones repetidas, solapamiento de lote y sincronización concurrente.
  const repetido = lote(hoy);
  assert.equal(repetido.generadas, 0);
  assert.equal(repetido.invalidadas, 0);
  await probarLoteConcurrente();

  // Preparar producto 32 (categoría 2) para probar sincronización concurrente de productor.
  ejecutar(5, configurarPeriodo(907, 1, 2, null, 2));
  ejecutar(2, confirmarCosecha(32, hoy + '-2', 908));
  await probarSincronizacionConcurrente(909);
  console.log('4. Evaluaciones repetidas, lote solapado y sincronización concurrente sin duplicados.');

  // 5. Permisos, aislamiento por propietario y prohibición de acceso directo o por terceros.
  for (const rol of ['anon', 'authenticated', 'authenticator', 'service_role', 'agro_direct_sale_executor']) {
    for (const q of [sincronizarMias(), listarMias(), consultar(prop30.id_propuesta),
      aceptar(prop30.id_propuesta, 910, { cantidad: 5, precio: 4, unidad: "'unidad'" }),
      posponer(prop30.id_propuesta, 911, hoy + '+2'),
      rechazar(prop30.id_propuesta, 912)]) {
      falla('SET ROLE ' + rol + ';' + q, '42501');
    }
  }
  for (const n of [1, 3, 5]) { // otro productor, comprador, admin
    falla(actor(n) + consultar(prop30.id_propuesta), '42501');
    falla(actor(n) + aceptar(prop30.id_propuesta, 910, { cantidad: 5, precio: 4, unidad: "'unidad'" }), '42501');
    falla(actor(n) + posponer(prop30.id_propuesta, 911, hoy + '+2'), '42501');
    falla(actor(n) + rechazar(prop30.id_propuesta, 912), '42501');
  }
  for (const q of [
    'SELECT * FROM private.fase023_propuestas;',
    'SELECT * FROM private.fase023_operaciones;',
    'SELECT * FROM private.fase023_eventos_aviso;',
    'SELECT * FROM private.fase023_ejecuciones_lote;',
    `SELECT private.fase023_ejecutar_lote(${hoy},100);`,
  ]) {
    falla(actor(2) + q, '42501');
  }
  assert.equal(ejecutar(1, listarMias('activas')).some(x => x.id_productor === u(2)), false);
  console.log('5. Aislamiento, permisos de terceros y tablas privadas protegidas.');

  // 6. Posposición, reactivación al vencer y rechazo con supresión bajo mismas condiciones.
  const prop36 = propsDe(36)[0];
  falla(actor(2) + posponer(prop36.id_propuesta, 913, hoy), '22023');
  const posp = ejecutar(2, posponer(prop36.id_propuesta, 913, hoy + '+2', "'Esperando cliente'"));
  assert.equal(posp.estado, 'pospuesta');
  assert.equal(posp.veces_pospuesta, 1);
  // Reintento idempotente de posposición.
  assert.deepEqual(ejecutar(2, posponer(prop36.id_propuesta, 913, hoy + '+2', "'Esperando cliente'")), posp);
  assert.equal(lote(hoy + '+1').omitidas_pospuestas, 1);
  assert.equal(propsDe(36)[0].estado, 'pospuesta');
  // Al llegar la fecha programada vuelve a pendiente sin crear segunda fila ni segundo aviso.
  assert.equal(lote(hoy + '+2').reactivadas, 1);
  assert.equal(propsDe(36)[0].estado, 'pendiente');
  assert.equal(sql(`SELECT count(*) FROM private.fase023_propuestas WHERE id_producto='${p(36)}';`), '1');
  assert.equal(sql(`SELECT count(*) FROM private.fase023_eventos_aviso WHERE id_producto='${p(36)}';`), '1');

  // Rechazar propuesta 36: no debe reaparecer bajo las mismas condiciones.
  const rech36 = ejecutar(2, rechazar(prop36.id_propuesta, 914, "'Aún tiene demanda directa'"));
  assert.equal(rech36.estado, 'rechazada');
  assert.deepEqual(ejecutar(2, rechazar(prop36.id_propuesta, 914, "'Aún tiene demanda directa'")), rech36);
  const trasRechazo = lote(hoy + '+10');
  assert.equal(trasRechazo.omitidas_rechazo >= 1, true);
  assert.equal(propsDe(36, 'activas').length, 0);
  // Si cambian las condiciones (por ejemplo se corrige la cosecha real), sí se evalúa nueva propuesta.
  ejecutar(2, confirmarCosecha(36, hoy + '-4', 915, 1, "'Corrección de campo'"));
  assert.equal(ejecutar(2, sincronizarMias()).generadas, 1);
  assert.equal(propsDe(36, 'activas').length, 1);
  console.log('6. Posposición, reactivación, rechazo y reevaluación solo al cambiar condiciones.');

  // 7. Fallos en transición y datos requeridos: rollback atómico, sin inventar valores.
  const huellaPreFallo = huellaComercial();
  // Sin confirmación explícita -> 22023
  falla(actor(2) + aceptar(prop11.id_propuesta, 920, { cantidad: 6, precio: 4, unidad: "'unidad'", confirmado: false, fecha: hoy }), '22023');
  // Preventa sin cantidad/precio/unidad o sin fecha_real -> 22023
  falla(actor(2) + aceptar(prop11.id_propuesta, 920, { cantidad: 'NULL', precio: 4, unidad: "'unidad'", confirmado: true, fecha: hoy }), '22023');
  falla(actor(2) + aceptar(prop11.id_propuesta, 920, { cantidad: 6, precio: 4, unidad: "'unidad'", confirmado: true, fecha: 'NULL' }), '22023');
  // Venta directa -> Canales con fracción distinta del saldo libre (5) -> agro_inventario_integrar_fase revierte todo (23514)
  falla(actor(2) + aceptar(prop30.id_propuesta, 920, { cantidad: 3, precio: 4, unidad: "'unidad'", confirmado: true }), '23514');
  // Unidad distinta -> agro_pasar_a_canales_alternativos rechaza (P0001)
  falla(actor(2) + aceptar(prop30.id_propuesta, 920, { cantidad: 5, precio: 4, unidad: "'kg'", confirmado: true }), 'P0001');
  // Confirmar que ninguna fallida dejó recibo ni alteró propuesta ni libro.
  assert.equal(sql(`SELECT count(*) FROM private.fase023_operaciones WHERE clave_operacion='${u(920)}';`), '0');
  assert.equal(propsDe(11)[0].estado, 'pendiente');
  assert.equal(propsDe(30)[0].estado, 'pendiente');
  assert.equal(huellaComercial(), huellaPreFallo);
  console.log('7. Validación de datos explícitos y rollback transaccional ante fallos de transición.');

  // 8. Aceptación exitosa de las 3 transiciones y reintentos idempotentes + concurrentes.
  // 8a. Preventa -> Venta directa (producto 11 sin cosecha previa: confirma cosecha + apertura automática).
  const acc11 = ejecutar(2, aceptar(prop11.id_propuesta, 921, {
    cantidad: 6, precio: 4, unidad: "'unidad'", confirmado: true, fecha: hoy,
  }));
  assert.equal(acc11.propuesta.estado, 'aceptada');
  assert.equal(acc11.transicion.cantidad_disponible, 6);
  assert.equal(sql(`SELECT tipo || ':' || saldo_posterior FROM public.movimientos_inventario WHERE id_producto='${p(11)}' ORDER BY id_movimiento;`), 'apertura:6.00');
  // Reintento idempotente con la misma clave -> mismo recibo, una sola apertura.
  assert.deepEqual(ejecutar(2, aceptar(prop11.id_propuesta, 921, {
    cantidad: 6, precio: 4, unidad: "'unidad'", confirmado: true, fecha: hoy,
  })), acc11);
  // Clave reutilizada con otros argumentos -> 22023.
  falla(actor(2) + aceptar(prop11.id_propuesta, 921, {
    cantidad: 7, precio: 4, unidad: "'unidad'", confirmado: true, fecha: hoy,
  }), '22023');

  // 8b. Preventa -> Venta directa con cosecha ya confirmada previamente (producto 13): rechaza fecha distinta, acepta sin repetir cosecha.
  falla(actor(2) + aceptar(prop13.id_propuesta, 922, {
    cantidad: 10, precio: 2.5, unidad: "'unidad'", confirmado: true, fecha: hoy + '-1',
  }), '40001');
  const acc13 = ejecutar(2, aceptar(prop13.id_propuesta, 922, {
    cantidad: 10, precio: 2.5, unidad: "'unidad'", confirmado: true,
  }));
  assert.equal(acc13.propuesta.estado, 'aceptada');
  assert.equal(sql(`SELECT revision FROM private.fase021_cosechas WHERE id_producto='${p(13)}';`), '1');

  // 8c. Venta directa -> Canales alternativos con reintento concurrente (producto 30).
  await probarReintentoAceptacionConcurrente(prop30.id_propuesta, 923);
  assert.equal(sql(`SELECT f.nombre_fase FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual WHERE p.id_producto='${p(30)}';`), 'Canales alternativos');
  assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(30)}';`), '1');

  // 8d. Canales alternativos -> Aprovechamiento orgánico (producto 14): oculta y cierra libro con destino_organico.
  const acc14 = ejecutar(2, aceptar(prop14.id_propuesta, 924, { confirmado: true }));
  assert.equal(acc14.propuesta.estado, 'aceptada');
  assert.equal(acc14.transicion.estado_publicacion, false);
  assert.equal(sql(`SELECT tipo || ':' || saldo_posterior FROM public.movimientos_inventario WHERE id_producto='${p(14)}' ORDER BY id_movimiento;`), 'apertura:5.00\ndestino_organico:0.00');
  assert.deepEqual(ejecutar(2, aceptar(prop14.id_propuesta, 924, { confirmado: true })), acc14);
  console.log('8. Tres transiciones aceptadas, integridad de inventario e idempotencia/concurrencia.');

  // 9. Cambios manuales posteriores vuelven obsoleta la propuesta activa e impiden aceptarla.
  const prop32 = propsDe(32)[0];
  sql(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(32)}',5,4,'unidad',1,true);`);
  falla(actor(2) + aceptar(prop32.id_propuesta, 925, { cantidad: 5, precio: 4, unidad: "'unidad'", confirmado: true }), '23514');
  assert.equal(ejecutar(2, consultar(prop32.id_propuesta)).vigente, false);
  const trasManual = ejecutar(2, sincronizarMias());
  assert.equal(trasManual.invalidadas >= 1, true);
  assert.equal(ejecutar(2, consultar(prop32.id_propuesta)).estado, 'obsoleta');
  assert.equal(ejecutar(2, consultar(prop32.id_propuesta)).motivo_invalidacion, 'cambio_manual_de_fase');
  console.log('9. Cambio manual posterior detectado al aceptar y marcado como obsoleto al sincronizar.');

  // 10. Reserva/pedido y ocultación posteriores a la generación invalidan la propuesta activa.
  const prop35 = propsDe(35)[0];
  // Crear acuerdo y pedido reservando 2 unidades sobre producto 35 (habilitando temporalmente solo en este ensayo local?
  // No: para no tocar agro_operaciones_comerciales ni controles comerciales, usamos negociación pendiente/aceptada sin pedido,
  // y además probamos reserva sobre producto 6 tras liberar su pedido!).
  // En producto 35: creamos una compra directa pendiente (negociación sin convertir) -> bloquea propuesta 35!
  sql(actor(3) + `SELECT public.comp01_operar('crear','${p(35)}',gen_random_uuid(),2,'unidad',4);`);
  falla(actor(2) + aceptar(prop35.id_propuesta, 926, { cantidad: 5, precio: 4, unidad: "'unidad'", confirmado: true }), '23514');
  ejecutar(2, sincronizarMias());
  assert.equal(ejecutar(2, consultar(prop35.id_propuesta)).estado, 'obsoleta');
  assert.match(ejecutar(2, consultar(prop35.id_propuesta)).motivo_invalidacion, /negociacion_pendiente/);

  // En producto 6: probar reserva real abierta posterior a la propuesta y recuperación tras entrega.
  const pedido6 = sql(`SELECT o.id_pedido FROM public.pedidos o JOIN public.detalles_pedido d USING (id_pedido) WHERE d.id_producto='${p(6)}' LIMIT 1;`);
  for (const [cta, acc, rev] of [[2, 'preparar', 0], [2, 'despachar', 1], [3, 'confirmar_recepcion', 2]]) {
    resultado(cta, `SELECT public.agro_operar_pedido('${pedido6}','${acc}',${rev},gen_random_uuid());`);
  }
  ejecutar(2, confirmarCosecha(6, hoy + '-4', 927));
  ejecutar(2, sincronizarMias());
  const prop6 = propsDe(6)[0];
  assert.equal(prop6.estado, 'pendiente');

  const ac6 = JSON.parse(sql(actor(3) + `SELECT public.comp01_operar('crear','${p(6)}',gen_random_uuid(),2,'unidad',3.125);`));
  const ac6Ok = JSON.parse(sql(actor(2) + `SELECT public.comp01_operar('aceptar','${ac6.id_negociacion}',gen_random_uuid());`));
  // Insertar pedido canónico y reserva PED-01 sobre el acuerdo aceptado sin alterar controles comerciales.
  const ped6Post = sql(`
    BEGIN;
    WITH ped AS (
      INSERT INTO public.pedidos(id_comprador,id_productor,monto_total,estado_pedido,id_negociacion,
        id_propuesta,version_propuesta,estado_propuesta,id_conversacion,origen,confirmado_en,moneda,id_detalle_canonico)
      SELECT n.id_comprador,n.id_productor,6.25,'confirmado',n.id_negociacion,
        '${ac6Ok.id_propuesta}',${ac6Ok.version},'aceptada',n.id_conversacion,n.origen,clock_timestamp(),'USD',
        '50000000-0000-0000-0000-000000000006'::uuid
      FROM private.negociaciones_comerciales n WHERE n.id_negociacion='${ac6.id_negociacion}'
      RETURNING id_pedido
    ), det AS (
      INSERT INTO public.detalles_pedido(id_detalle,id_pedido,id_producto,id_negociacion,cantidad_solicitada,
        precio_unitario_congelado,subtotal,nombre_producto_historico,unidad_pactada)
      SELECT '50000000-0000-0000-0000-000000000006'::uuid,id_pedido,'${p(6)}','${ac6.id_negociacion}',
        2,3.125,6.25,'Producto 6','unidad' FROM ped
      RETURNING id_pedido, id_detalle
    ), res AS (
      INSERT INTO private.reservas_pedido(id_pedido,id_detalle,id_producto)
      SELECT id_pedido,id_detalle,'${p(6)}' FROM det
      RETURNING id_reserva
    ), mov AS (
      INSERT INTO public.movimientos_inventario(id_producto,tipo,unidad_medida,cantidad,saldo_anterior,
        saldo_posterior,id_responsable,motivo,clave_operacion,id_reserva)
      SELECT '${p(6)}','reserva','unidad',2,16,14,'${u(2)}','Reserva ensayo FASE-02.3',gen_random_uuid(),id_reserva FROM res
    )
    UPDATE public.productos SET cantidad_disponible=14 WHERE id_producto='${p(6)}';
    SELECT id_pedido FROM public.pedidos WHERE id_negociacion='${ac6.id_negociacion}';
    COMMIT;
  `).split('\n').filter(Boolean).pop();

  falla(actor(2) + aceptar(prop6.id_propuesta, 928, { cantidad: 16, precio: 3.125, unidad: "'unidad'", confirmado: true }), '23514');
  ejecutar(2, sincronizarMias());
  const prop6Obs = ejecutar(2, consultar(prop6.id_propuesta));
  assert.equal(prop6Obs.estado, 'obsoleta');
  assert.match(prop6Obs.motivo_invalidacion, /reserva_abierta/);
  assert.match(prop6Obs.motivo_invalidacion, /pedido_abierto/);

  // Tras entregar el segundo pedido, vuelve a generarse propuesta limpia con el libre restante (14).
  for (const [cta, acc, rev] of [[2, 'preparar', 0], [2, 'despachar', 1], [3, 'confirmar_recepcion', 2]]) {
    resultado(cta, `SELECT public.agro_operar_pedido('${ped6Post}','${acc}',${rev},gen_random_uuid());`);
  }
  ejecutar(2, sincronizarMias());
  const prop6Nueva = propsDe(6)[0];
  assert.equal(prop6Nueva.estado, 'pendiente');
  assert.equal(prop6Nueva.stock_evaluado, 14);
  // Si además se oculta después de generarse, la nueva propuesta también queda bloqueada y obsoleta.
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(6)}';`);
  falla(actor(2) + aceptar(prop6Nueva.id_propuesta, 929, { cantidad: 14, precio: 3.125, unidad: "'unidad'", confirmado: true }), '23514');
  ejecutar(2, sincronizarMias());
  assert.equal(ejecutar(2, consultar(prop6Nueva.id_propuesta)).estado, 'obsoleta');
  // Verificar que los controles comerciales permanecen apagados (intactos).
  assert.equal(sql('SELECT count(*) FROM private.agro_operaciones_comerciales WHERE NOT habilitada;'), '3');
  console.log('10. Negociación, reserva posterior, ocultación e integridad de controles verificadas.');
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
