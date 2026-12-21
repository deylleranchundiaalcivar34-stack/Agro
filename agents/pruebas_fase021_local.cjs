// Solo para un clúster PostgreSQL desechable. El arnés fuerza 127.0.0.1 y crea su propia base.
const assert = require('node:assert/strict');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');
const { abrir, permiso, compra, confirmar, resultado, venta } = require('./pruebas_ped01_local.cjs');

const hoy = "(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";
const rpc = 'SELECT public.agro_evaluar_mis_fases();';
const leer = (cuenta = 2, consulta = rpc) => JSON.parse(sql(
  actor(cuenta) + 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;\n' + consulta + '\nROLLBACK;'));
const de = (filas, n) => {
  const coincidencias = filas.filter(f => f.id_producto === p(n));
  assert.equal(coincidencias.length, 1, 'Producto ' + n);
  return coincidencias[0];
};
const bloqueado = (filas, n, ...motivos) => {
  const f = de(filas, n);
  assert.equal(f.es_candidato, false);
  assert.equal(f.fase_sugerida, null);
  for (const motivo of motivos) assert(f.bloqueos.includes(motivo), JSON.stringify(f));
};
const candidato = (filas, n, fase) => {
  const f = de(filas, n);
  assert.deepEqual(f.bloqueos, []);
  assert.equal(f.es_candidato, true, JSON.stringify(f));
  assert.equal(f.fase_sugerida, fase);
};
const huella = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'public.pedidos', 'public.detalles_pedido', 'private.reservas_pedido', 'private.ventas_externas',
  'private.negociaciones_comerciales', 'private.agro_operaciones_comerciales',
  'private.fase021_reglas', 'private.fase021_cosechas',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

// Compartir el entorno con FASE-02.2 sin ejecutar sus regresiones al importar.
function prepararFases() {
  // Sembrar compromisos usando las RPC de PED, antes del corte HAB del escenario local.
  prepararHab021();
  function pedido(n, cantidad) {
    abrir(n);
    permiso(n);
    return resultado(2, confirmar(compra(n, cantidad))).id_pedido;
  }
  const parcial = pedido(6, 4);
  pedido(7, 20);
  // El escenario piloto previo a HAB registra una venta real de la base ficticia.
  abrir(8);
  sql(`INSERT INTO private.agro_inventario_piloto(id_producto,id_actor,operacion,vence_en)
    VALUES ('${p(8)}','${u(2)}','venta_externa',now()+interval '1 hour');`);
  resultado(2,venta(8,3));

  // El esquema mínimo de HAB no trae el catálogo, la previsión ni el historial inicial.
  sql(`
    -- Reproducir el historial de Supabase sin depender de la zona del equipo de prueba.
    ALTER TABLE public.historial_fases_producto RENAME COLUMN fecha_cambio TO fecha_transicion;
    ALTER TABLE public.historial_fases_producto ALTER COLUMN fecha_transicion TYPE timestamp
      USING fecha_transicion AT TIME ZONE 'UTC',
      ALTER COLUMN fecha_transicion SET DEFAULT (now() AT TIME ZONE 'UTC');
    CREATE TABLE public.categorias_agricolas (id_categoria integer PRIMARY KEY);
    INSERT INTO public.categorias_agricolas VALUES (1),(2);
    ALTER TABLE public.productos ADD COLUMN id_categoria integer DEFAULT 1 REFERENCES public.categorias_agricolas,
      ADD COLUMN fecha_estimada_cosecha date;
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,
      unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario,id_categoria)
    SELECT ('20000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,'${u(2)}',1,
      'Lote '||n,'unidad',5,n<>31,4,CASE WHEN n=32 THEN 2 ELSE 1 END FROM generate_series(30,37) n;
    UPDATE public.productos SET fecha_estimada_cosecha=${hoy} WHERE id_producto='${p(11)}';
    UPDATE public.productos SET fecha_estimada_cosecha=${hoy}+10 WHERE id_producto='${p(30)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      SELECT id_producto,CASE WHEN id_producto='${p(33)}' THEN 4 ELSE id_fase_actual END,
        (now() AT TIME ZONE 'UTC')-interval '1 day' FROM public.productos WHERE id_producto<>'${p(34)}';
  `);
  for (const nombre of ['20261214000000_inventario_automatico', '20261214000001_autorizacion_comercial_general',
    '20261215000000_hab031_resumen_publicaciones']) archivo('supabase/migrations/' + nombre + '.sql');
  compra(8, 2);
  sql(`
    WITH legado AS (
      INSERT INTO public.pedidos(id_comprador,id_productor,monto_total,estado_pedido)
      VALUES ('${u(3)}','${u(2)}',4,'pendiente') RETURNING id_pedido
    ) INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
      SELECT id_pedido,'${p(9)}',1,4,4 FROM legado;
  `);
  archivo('agents/fase021_motor_local.sql');
  return parcial;
}

module.exports = { prepararFases, leer, de, candidato, bloqueado, hoy };
if (require.main === module) {
  const parcial = prepararFases();
  bloqueado(leer(), 30, 'sin_cosecha_confirmada','sin_regla_vigente');

  // Periodos exclusivamente sintéticos. Validar ámbitos, límites, vigencias y fecha física.
  const regla = (producto, categoria, inicio, a, b) => `INSERT INTO private.fase021_reglas
    (id_producto,id_categoria,vigente_desde,dias_alternativos,dias_revision_organica)
    VALUES (${producto ? "'" + p(producto) + "'" : 'NULL'},${categoria},${hoy}+(${inicio}),${a},${b});`;
  for (const args of [[30,1,0,1,3],[null,null,0,1,3],[null,1,0,-1,3],[null,1,0,4,3],[null,1,0,0,0]]) {
    falla(regla(...args), '23514');
  }
  sql(regla(null,1,-10,8,12) + regla(null,1,0,3,6) + regla(null,1,1,7,9)
    + regla(35,null,-5,5,8) + regla(36,null,0,0,1));
  falla(regla(null,1,0,3,6), '23505');
  falla(`INSERT INTO private.fase021_cosechas VALUES ('${p(30)}','${u(2)}',${hoy}+1);`, '23514');
  sql(`INSERT INTO private.fase021_cosechas(id_producto,confirmado_por,fecha_real_cosecha)
    SELECT id_producto,CASE WHEN id_producto='${p(37)}' THEN '${u(1)}'::uuid ELSE id_productor END,
      ${hoy}-CASE WHEN id_producto='${p(14)}' THEN 6 WHEN id_producto='${p(36)}' THEN 0 ELSE 3 END
    FROM public.productos WHERE id_fase_actual IN (1,4);`);
  console.log('1. Configuración por ámbito, versiones y fechas válidas.');

  // Probar ACL y filtro de titular con dos productores, un comprador, un administrador y sin sesión.
  for (const rol of ['anon','authenticated','service_role','authenticator','agro_direct_sale_executor']) {
    falla('SET ROLE ' + rol + ';' + rpc, '42501');
    assert.equal(sql(`SELECT has_function_privilege('${rol}',
      'private.fase021_evaluar(date,uuid,uuid,integer)','EXECUTE');`), 'f');
  }
  for (const cuenta of [3,5]) falla(actor(cuenta) + rpc, '42501');
  for (const consulta of ['SELECT * FROM private.fase021_evaluar(current_date);',
    'SELECT * FROM private.fase021_cosechas;', 'SELECT * FROM private.fase021_reglas;',
    regla(30,null,0,1,2), `INSERT INTO private.fase021_cosechas VALUES ('${p(11)}','${u(2)}',${hoy});`]) {
    falla(actor(2) + consulta, '42501');
  }
  for (const limite of ['NULL',0,101]) falla(actor(2) + `SELECT public.agro_evaluar_mis_fases(NULL,${limite});`, '22023');
  falla('SELECT * FROM private.fase021_evaluar(NULL);','22023');
  const antes = huella();
  const filas = leer();
  for (const [cuenta, lista] of [[1,leer(1)],[2,filas]]) {
    assert(lista.length > 0 && lista.every(f => f.id_productor === u(cuenta)));
  }
  assert.deepEqual(leer(4), []);
  assert.deepEqual(leer(1, `SELECT public.agro_evaluar_mis_fases('${p(9)}');`), []);
  assert(!filas.some(f => f.id_producto === p(12)));
  console.log('2. Permisos, aislamiento, sesión, límites y fase terminal.');

  // Una fila por origen. Nunca tratar la previsión como saldo físico ni saltar una fase.
  candidato(filas, 11, 'venta directa');
  assert.equal(de(filas,11).stock_disponible, null);
  assert.equal(de(filas,11).cantidad_estimada, 30);
  bloqueado(filas,13,'sin_fecha_estimada');
  candidato(filas,30,'canales alternativos');
  assert.equal(de(filas,30).dias_umbral,3);
  assert.equal(de(filas,30).stock_disponible,5);
  assert.notEqual(de(filas,30).fecha_estimada_cosecha,de(filas,30).fecha_real_cosecha);
  candidato(filas,14,'aprovechamiento orgánico');
  assert.equal(de(filas,14).motivo,'revision_organica_manual');
  bloqueado(filas,31,'producto_oculto');
  bloqueado(filas,32,'sin_regla_vigente');
  bloqueado(filas,33,'historial_inconsistente');
  bloqueado(filas,34,'historial_ausente');
  assert.equal(de(filas,35).motivo,'antes_del_umbral');
  assert.equal(de(filas,35).dias_umbral,5);
  candidato(filas,36,'canales alternativos');
  bloqueado(filas,37,'sin_cosecha_confirmada');
  console.log('3. Tres transiciones, regla específica, cosecha real, visibilidad e historial.');

  // Una reserva parcial ya está descontada. El legado sigue bloqueando sin reserva.
  bloqueado(filas,6,'reserva_abierta','pedido_abierto');
  assert.equal(de(filas,6).stock_disponible,16);
  assert.equal(de(filas,6).reservado,4);
  bloqueado(filas,7,'sin_stock','pedido_abierto','reserva_abierta');
  assert.equal(de(filas,7).stock_disponible,0);
  bloqueado(filas,8,'negociacion_pendiente');
  assert.equal(de(filas,8).stock_disponible,17);
  assert.equal(de(filas,8).reservado,0);
  bloqueado(filas,9,'pedido_abierto');
  assert.equal(de(filas,9).reservado,0);
  console.log('4. Reserva parcial y total, pedido legado y acuerdo sin convertir.');

  // Lecturas sucesivas sin cambios y paginación del futuro planificador sin JWT.
  assert.deepEqual(leer(), filas);
  const pagina = leer(2,'SELECT public.agro_evaluar_mis_fases(NULL,3);');
  assert.deepEqual([...pagina,...leer(2,`SELECT public.agro_evaluar_mis_fases('${pagina.at(-1).id_producto}');`)], filas);
  const lote = (fecha, cursor='NULL', limite=100) => JSON.parse(sql(`BEGIN READ ONLY;
    SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.id_producto),'[]') FROM
    private.fase021_evaluar(${fecha},NULL,${cursor},${limite}) e; ROLLBACK;`));
  const todos = lote(hoy);
  assert.deepEqual(todos.filter(f => f.id_productor===u(2)),filas);
  const primeros = lote(hoy,'NULL',4);
  assert.deepEqual([...primeros,...lote(hoy,"'" + primeros.at(-1).id_producto + "'")],todos);
  assert.equal(de(lote(hoy+'+1'),30).dias_umbral,7);
  candidato(lote(hoy+'+12'),30,'canales alternativos');
  assert.equal(huella(),antes);
  console.log('5. Solo lectura, repetición, lotes, vigencia futura y ejecución atrasada.');

  // Cambio real a través de las RPC históricas, exclusivamente sobre el lote sintético.
  const claims = actor(2) + `SET request.jwt.claims = '{"sub":"${u(2)}"}';`;
  sql(claims + `SELECT public.agro_pasar_a_venta_directa('${p(11)}',6,4,'unidad',3,true);`);
  const cosechado = leer();
  bloqueado(cosechado,11,'sin_cosecha_confirmada');
  assert.equal(de(cosechado,11).stock_disponible,6);
  assert.notEqual(de(cosechado,11).id_historial,de(filas,11).id_historial);
  sql(claims + `SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,3,'unidad',1,true);`);
  assert.equal(de(leer(),30).motivo,'antes_del_umbral');
  candidato(lote(hoy+'+6'),30,'aprovechamiento orgánico');
  sql(claims + `SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`);
  assert(!leer().some(f => f.id_producto===p(30)));
  console.log('6. Relectura de las tres transiciones manuales y salida del ámbito comercial.');

  // La resolución PED cambia el diagnóstico aunque confirmar nuevos pedidos siga apagado.
  for (const [cuenta,accion,revision] of [[2,'preparar',0],[2,'despachar',1],[3,'confirmar_recepcion',2]]) {
    resultado(cuenta,`SELECT public.agro_operar_pedido('${parcial}','${accion}',${revision},gen_random_uuid());`);
    if (revision<2) bloqueado(leer(),6,'reserva_abierta','pedido_abierto');
  }
  candidato(leer(),6,'canales alternativos');
  assert.equal(de(leer(),6).reservado,0);
  assert.equal(sql('SELECT count(*) FROM private.agro_operaciones_comerciales WHERE NOT habilitada;'),'3');
  console.log('7. Preparación, despacho y entrega conciliada sin tocar los controles.');

  // Fechas límite, ausencia de orden temporal y días civiles independientes de la sesión.
  sql(`UPDATE public.productos SET fecha_estimada_cosecha=${hoy}+1 WHERE id_producto='${p(13)}';`);
  const futura = de(leer(),13);
  assert.equal(futura.motivo,'antes_del_umbral');
  assert.equal(futura.fase_sugerida,null);
  candidato(lote(hoy+'+1'),13,'venta directa');
  sql(`UPDATE public.productos SET fecha_estimada_cosecha=${hoy}-1 WHERE id_producto='${p(13)}';`);
  candidato(leer(),13,'venta directa');
  sql(`UPDATE public.productos SET fecha_estimada_cosecha='infinity' WHERE id_producto='${p(13)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      SELECT id_producto,id_fase_nueva,fecha_transicion FROM public.historial_fases_producto
      WHERE id_producto='${p(35)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      VALUES ('${p(36)}',1,(now() AT TIME ZONE 'UTC')+interval '1 hour');`);
  const inconsistencias = leer();
  bloqueado(inconsistencias,13,'fechas_inconsistentes');
  bloqueado(inconsistencias,35,'historial_inconsistente');
  bloqueado(inconsistencias,36,'historial_inconsistente');
  assert.deepEqual(leer(2,"SET LOCAL TIME ZONE 'Pacific/Kiritimati';" + rpc),inconsistencias);
  assert.equal(de(inconsistencias,13).fecha_evaluacion,sql('SELECT ' + hoy + ';'));
  console.log('8. Previsión futura, atrasada e infinita, empate, historial futuro y zona horaria.');
}
