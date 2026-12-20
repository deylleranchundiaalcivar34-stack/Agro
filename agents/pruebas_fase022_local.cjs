// Ejecutar únicamente contra un PostgreSQL desechable. El arnés fija la conexión a 127.0.0.1.
const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, p, u, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, leer, de, candidato, bloqueado, hoy } = require('./pruebas_fase021_local.cjs');

const ejecutar = (n, sentencia) => JSON.parse(sql(actor(n) + sentencia));
const confirmar = (n, fecha, clave, revision=0, motivo='NULL') =>
  `SELECT public.agro_confirmar_cosecha('${p(n)}',${fecha},'${u(clave)}',${revision},${motivo});`;
const ficha = n => `SELECT public.agro_consultar_cosecha('${p(n)}');`;
const configurar = (clave, venta, canales, producto=null, categoria=1, version='NULL', retirar=false, desde=hoy) =>
  `SELECT public.agro_admin_configurar_periodos('${u(clave)}',${desde},${venta},${canales},
    ${producto ? "'" + p(producto) + "'" : 'NULL'},${categoria},${version},${retirar});`;
const listar = 'SELECT public.agro_admin_listar_periodos(NULL,1);';
const cantidad = clave => sql(`SELECT count(*) FROM private.fase022_operaciones WHERE clave_operacion='${u(clave)}';`);
const huella = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos','public.historial_fases_producto','public.movimientos_inventario','private.ventas_externas',
  'public.pedidos','public.detalles_pedido','private.reservas_pedido','private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

// Mantener abierta la primera transacción hasta observar que la segunda espera el mismo lote.
async function reintentoConcurrente() {
  const a = sesion('fase022_a'), b = sesion('fase022_b');
  const sentencia = confirmar(31,hoy,801);
  try {
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + sentencia + '\n');
    const recibo = JSON.parse(await primera);
    const segunda = b.linea();
    b.enviar(actor(2) + sentencia + '\n');
    let espera = false;
    for (let i=0; i<20 && !espera; i++) {
      espera = sql(`SELECT EXISTS (SELECT FROM pg_stat_activity WHERE application_name='fase022_b'
        AND cardinality(pg_blocking_pids(pid))>0);`) === 't';
      if (!espera) await esperar(50);
    }
    a.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    assert.deepEqual(JSON.parse(await segunda),recibo);
    await Promise.all([a.confirmar(),b.confirmar()]);
    assert(espera,'El segundo reintento debe esperar la confirmación');
    assert.equal(cantidad(801),'1');
  } finally { a.terminar(); b.terminar(); }
}

async function main() {
  prepararFases();
  const original = huella();
  archivo('agents/fase022_cosecha_periodos_local.sql');
  assert.equal(sql('SELECT count(*) FROM private.fase021_reglas;'),'0');
  assert.equal(sql('SELECT count(*) FROM private.fase021_cosechas;'),'0');
  const alta = confirmar(30,hoy+'-4',701);
  const general = configurar(710,3,4);
  // Autenticación, titularidad y denegación del acceso a datos privados.
  for (const rol of ['anon','authenticated','authenticator','service_role','agro_direct_sale_executor']) {
    for (const consulta of [alta, ficha(30), general, listar]) falla('SET ROLE '+rol+';'+consulta,'42501');
  }
  for (const n of [1,3,5]) {
    falla(actor(n)+alta,'42501');
    falla(actor(n)+ficha(30),'42501');
  }
  for (const n of [1,2,3]) {
    falla(actor(n)+general,'42501');
    falla(actor(n)+configurar(711,1,2,30,null),'42501');
    falla(actor(n)+listar,'42501');
  }
  for (const sentencia of ['SELECT * FROM private.fase022_operaciones;',
    'DELETE FROM private.fase022_operaciones;', 'UPDATE private.fase021_cosechas SET revision=7;',
    'DELETE FROM private.fase021_reglas;', 'SELECT private.fase022_recibo(NULL,NULL,NULL,NULL);']) {
    falla(actor(5)+sentencia,'42501');
  }
  assert.equal(cantidad(701),'0');
  console.log('1. Roles, aislamiento de dos propietarios y tablas privadas.');

  // El día de Ecuador manda sobre el huso de la conexión. La previsión futura se preserva.
  for (const fecha of ['NULL',hoy+'+1',"'infinity'","'-infinity'"]) falla(actor(2)+confirmar(30,fecha,701),'22023');
  falla(actor(2)+confirmar(30,"'2026-02-30'",701),'22008');
  falla(actor(2)+alta.replace("'"+u(701)+"'",'NULL'),'22023');
  falla(actor(2)+confirmar(12,hoy,701),'23514');
  const preventa = ejecutar(2,confirmar(13,hoy,709));
  assert.equal(preventa.revision,1);
  assert.equal(huella(),original);
  candidato(leer(),13,'venta directa');
  assert.equal(de(leer(),13).motivo,'cosecha_real_confirmada');
  assert.deepEqual(ejecutar(2,ficha(30)),{id_producto:p(30),revision:0});
  const primera = ejecutar(2,"SET TIME ZONE 'Pacific/Kiritimati';"+alta);
  assert.equal(primera.confirmado_por,u(2));
  assert.equal(primera.revision,1);
  assert.equal(primera.fecha_real_cosecha,sql('SELECT '+hoy+'-4;'));
  assert.equal(Date.parse(primera.confirmado_en),Date.parse(ejecutar(2,ficha(30)).confirmado_en));
  assert.deepEqual(ejecutar(2,alta),primera);
  assert.equal(cantidad(701),'1');
  falla(actor(2)+confirmar(30,hoy,701),'22023');
  falla(actor(2)+confirmar(31,hoy,701),'22023');
  falla(actor(2)+confirmar(30,hoy+'-4',702),'40001');
  bloqueado(leer(),30,'sin_regla_vigente');
  assert.notEqual(de(leer(),30).fecha_estimada_cosecha,primera.fecha_real_cosecha);
  console.log('2. Confirmación, fases permitidas, fechas inválidas, previsión y reintentos.');

  // Rechazar cambios sin motivo, escrituras obsoletas y revisiones sin cambio efectivo.
  for (const motivo of ['NULL',"'  '","E'\\t\\n'","repeat('x',501)"]) {
    falla(actor(2)+confirmar(30,hoy,702,1,motivo),'22023');
  }
  falla(actor(2)+confirmar(30,hoy+'-4',702,1,"'Sin cambio'"),'22023');
  const correccion = confirmar(30,hoy+'-5',702,1,"'Revisión de la bitácora'");
  const segunda = ejecutar(2,correccion);
  assert.equal(segunda.revision,2);
  assert.deepEqual(ejecutar(2,correccion),segunda);
  assert.deepEqual(ejecutar(2,alta),primera);
  assert.deepEqual(ejecutar(2,ficha(30)),segunda);
  falla(actor(2)+confirmar(30,hoy,703,1,"'Edición anterior'"),'40001');
  const registro = JSON.parse(sql(`SELECT to_jsonb(a) FROM private.fase022_operaciones a
    WHERE clave_operacion='${u(702)}';`));
  assert.equal(registro.id_actor,u(2));
  assert.equal(registro.argumentos.motivo,'Revisión de la bitácora');
  assert.equal(registro.anterior.fecha_real_cosecha,primera.fecha_real_cosecha);
  assert.deepEqual(registro.resultado,segunda);
  assert.equal(cantidad(702),'1');
  assert.equal(cantidad(703),'0');
  assert.equal(huella(),original);
  console.log('3. Corrección, auditoría, lectura vigente y conflicto de revisión.');

  // Dos duraciones sintéticas se traducen a umbrales acumulados desde la fecha real.
  for (const consulta of [configurar(710,1,2,30,1),configurar(710,1,2,null,null),configurar(710,1,2,null,999),
    configurar(710,0,0),configurar(710,-1,4),configurar(710,5,-1),configurar(710,2147483647,1),
    configurar(710,null,2),configurar(710,1,2,null,1,'NULL',false,"'infinity'"),
    configurar(710,null,null,null,1,'NULL',true)]) falla(actor(5)+consulta,'22023');
  const cat = ejecutar(5,general);
  assert.deepEqual(ejecutar(5,general),cat);
  assert.equal(cat.dias_alternativos,3);
  assert.equal(cat.dias_revision_organica,7);
  assert.equal(ejecutar(5,listar)[0].dias_canales_alternativos,4);
  falla(actor(5)+configurar(710,1,2),'22023');
  falla(actor(5)+configurar(712,1,2),'40001');
  candidato(leer(),30,'canales alternativos');
  ejecutar(2,confirmar(32,hoy,705));
  bloqueado(leer(),32,'sin_regla_vigente');
  const especial = ejecutar(5,configurar(713,6,2,30,null));
  assert.equal(de(leer(),30).motivo,'antes_del_umbral');
  const otra = ejecutar(5,configurar(714,5,1,30,null,especial.id_regla));
  assert.notEqual(otra.id_regla,especial.id_regla);
  assert.equal(de(leer(),30).id_regla,otra.id_regla);
  falla(actor(5)+configurar(715,2,2,30,null,especial.id_regla),'40001');
  const retirar = configurar(716,null,null,30,null,otra.id_regla,true);
  assert.deepEqual(ejecutar(5,retirar),{retirada:otra.id_regla});
  assert.deepEqual(ejecutar(5,retirar),{retirada:otra.id_regla});
  assert.equal(de(leer(),30).id_regla,cat.id_regla);
  ejecutar(5,configurar(717,9,2,null,1,'NULL',false,hoy+'+1'));
  assert.equal(de(leer(),30).id_regla,cat.id_regla);
  assert.equal(ejecutar(5,listar).length,2);
  console.log('4. Periodos, prioridad, ausencia, reemplazo, retiro y vigencia futura.');

  // La documentación de cosecha no consume existencias, ni siquiera con PED abierto.
  for (const n of [6,7,8,14]) ejecutar(2,confirmar(n,hoy+'-7',750+n));
  const filas = leer();
  bloqueado(filas,6,'pedido_abierto','reserva_abierta');
  assert.equal(de(filas,6).stock_disponible,16);
  assert.equal(de(filas,6).reservado,4);
  bloqueado(filas,7,'sin_stock','reserva_abierta');
  bloqueado(filas,8,'negociacion_pendiente');
  assert.equal(de(filas,8).stock_disponible,17);
  candidato(filas,14,'aprovechamiento orgánico');
  assert.equal(de(filas,14).dias_umbral,7);
  assert.equal(huella(),original);
  console.log('5. Saldos, reservas, acuerdo, venta externa, umbral orgánico y controles intactos.');

  await reintentoConcurrente();
  assert.equal(huella(),original);
  bloqueado(leer(),31,'producto_oculto');
  sql(actor(2)+'BEGIN;'+confirmar(35,hoy,802)+'ROLLBACK;');
  assert.equal(cantidad(802),'0');
  assert.equal(ejecutar(2,ficha(35)).revision,0);
  console.log('6. Reintentos simultáneos, ocultos y reversión atómica.');

  // Solo las RPC manuales del titular cambian fase y generan movimientos en la base ficticia.
  const claims = actor(2)+`SET request.jwt.claims = '{"sub":"${u(2)}"}';`;
  sql(claims+`SELECT public.agro_pasar_a_venta_directa('${p(11)}',6,4,'unidad',3,true);`);
  bloqueado(leer(),11,'sin_cosecha_confirmada');
  const posApertura = huella();
  ejecutar(2,confirmar(11,hoy,811));
  assert.equal(huella(),posApertura);
  assert.equal(de(leer(),11).stock_disponible,6);
  sql(claims+`SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,3,'unidad',1,true);`);
  assert.equal(de(leer(),30).motivo,'antes_del_umbral');
  assert.equal(de(leer(),30).dias_umbral,7);
  const posCambio = huella();
  ejecutar(2,confirmar(30,hoy+'-7',812,2,"'Contraste con registro de campo'"));
  assert.equal(huella(),posCambio);
  candidato(leer(),30,'aprovechamiento orgánico');
  sql(claims+`SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`);
  falla(actor(2)+confirmar(30,hoy,813,3,"'Cambio posterior'"),'23514');
  assert.deepEqual(ejecutar(2,alta),primera);
  assert(!leer().some(f=>f.id_producto===p(30)));
  console.log('7. Transiciones manuales, corrección en canales y recuperación de recibo histórico.');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
