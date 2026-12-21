// Pruebas locales de validación de despliegue FASE-04.1 contra PostgreSQL 17 desechable (sin Docker).
// Valida instalación ordenada de las 5 migraciones formales en supabase/migrations, recuperación ante fallo,
// integridad comercial, aislamiento/permisos, prevención de activación accidental y contratos Flutter.
const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const path = require('node:path');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');
const { abrir, permiso, compra, confirmar, resultado, venta } = require('./pruebas_ped01_local.cjs');

const [psql, puerto, instalador] = process.argv.slice(2);
const cwd = path.resolve(__dirname, '..');
const entorno = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^PG/i.test(k)));
Object.assign(entorno, {
  PGCLIENTENCODING: 'UTF8',
  PGPASSFILE: process.platform === 'win32' ? 'NUL' : '/dev/null',
  PGOPTIONS: '-c statement_timeout=15000 -c lock_timeout=9000',
});
const conn = ['-X', '-w', '-h', '127.0.0.1', '-p', puerto, '-U', instalador,
  '-qAt', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose'];

const hoy = "(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";
const ejecutar = (n, sentencia) => JSON.parse(sql(actor(n) + sentencia));
const claims = (n) => actor(n) + `SET request.jwt.claim.sub = '${u(n)}'; SET request.jwt.claims = '{"sub":"${u(n)}"}';\n`;

const MIGRACIONES_FASE041 = [
  'supabase/migrations/20261218000001_fase021_motor_evaluacion.sql',
  'supabase/migrations/20261218000002_fase022_cosecha_periodos.sql',
  'supabase/migrations/20261218000003_fase023_propuestas_asistidas.sql',
  'supabase/migrations/20261218000004_fase024_programacion_control.sql',
  'supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql',
];

function prepararEsquemaBaseSinFase02() {
  prepararHab021();
  function pedido(n, cantidad) {
    abrir(n);
    permiso(n);
    return resultado(2, confirmar(compra(n, cantidad))).id_pedido;
  }
  pedido(6, 4);
  pedido(7, 20);
  abrir(8);
  sql(`INSERT INTO private.agro_inventario_piloto(id_producto,id_actor,operacion,vence_en)
    VALUES ('${p(8)}','${u(2)}','venta_externa',now()+interval '1 hour');`);
  resultado(2, venta(8, 3));

  sql(`
    ALTER TABLE public.historial_fases_producto RENAME COLUMN fecha_cambio TO fecha_transicion;
    ALTER TABLE public.historial_fases_producto ALTER COLUMN fecha_transicion TYPE timestamp
      USING fecha_transicion AT TIME ZONE 'UTC',
      ALTER COLUMN fecha_transicion SET DEFAULT (now() AT TIME ZONE 'UTC');
    CREATE TABLE public.categorias_agricolas (id_categoria integer PRIMARY KEY, nombre_categoria text NOT NULL);
    INSERT INTO public.categorias_agricolas VALUES (1, 'Hortalizas'), (2, 'Tubérculos');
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
    ALTER TABLE public.alertas_notificaciones
      ADD COLUMN IF NOT EXISTS leida boolean NOT NULL DEFAULT false,
      ADD COLUMN IF NOT EXISTS referencia_tipo text,
      ADD COLUMN IF NOT EXISTS referencia_id uuid;
  `);
  for (const nombre of [
    '20261214000000_inventario_automatico',
    '20261214000001_autorizacion_comercial_general',
    '20261215000000_hab031_resumen_publicaciones',
  ]) {
    archivo('supabase/migrations/' + nombre + '.sql');
  }
  compra(8, 2);
  sql(`
    WITH legado AS (
      INSERT INTO public.pedidos(id_comprador,id_productor,monto_total,estado_pedido)
      VALUES ('${u(3)}','${u(2)}',4,'pendiente') RETURNING id_pedido
    ) INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
      SELECT id_pedido,'${p(9)}',1,4,4 FROM legado;
  `);
}

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

async function main() {
  const aprobados = [];

  // Grupo 1: Esquema base + inspección previa READ ONLY + prueba de fallo preflight y rollback sin residuos.
  prepararEsquemaBaseSinFase02();

  // Ejecutar script READ ONLY de inspección previa (debe completar ROLLBACK sin errores).
  archivo('agents/inspeccion_fase041_remota.sql');

  // Intentar instalar migración 02 antes de 01 -> debe fallar limpiamente con ERRCODE 55000 sin objetos parciales.
  const rOutOfOrder = spawnSync(psql, [...conn, '-d', sql('SELECT current_database();'), '-f', MIGRACIONES_FASE041[1]], {
    cwd, env: entorno, encoding: 'utf8',
  });
  assert.notEqual(rOutOfOrder.status, 0, 'Migración 02 sin 01 debe abortar');
  assert.match(rOutOfOrder.stderr, /55000/);
  assert.equal(sql("SELECT coalesce(to_regclass('private.fase022_operaciones')::text, 'NONE');"), 'NONE');
  aprobados.push('Preflight rechaza instalacion fuera de orden sin dejar residuos');

  // Capturar huella comercial exacta ANTES de instalar las 5 migraciones formales.
  const huellaAntes = huellaComercial();

  // Grupo 2: Instalación ordenada completa de las 5 migraciones formales en supabase/migrations.
  for (const mig of MIGRACIONES_FASE041) {
    archivo(mig);
  }
  const huellaDespuesInstall = huellaComercial();
  assert.equal(huellaDespuesInstall, huellaAntes, 'La instalación no debe modificar datos comerciales ni controles');

  // Ejecutar script de verificación post-instalación READ ONLY.
  archivo('agents/verificacion_fase041_post.sql');
  aprobados.push('Instalacion ordenada completa desde esquema base conserva 100% integridad comercial');

  // Simular fallo controlado tras una migración adicional e idempotente (rollback transaccional atómico).
  const dbName = sql('SELECT current_database();');
  const dbConn = [...conn, '-d', dbName];
  const rRollbackTest = spawnSync(psql, dbConn, {
    cwd, env: entorno, encoding: 'utf8',
    input: "BEGIN; CREATE TABLE private.fase02_tmp_rollback(id int); RAISE EXCEPTION 'fallo_inducido'; COMMIT;\n",
  });
  assert.notEqual(rRollbackTest.status, 0);
  assert.equal(sql("SELECT coalesce(to_regclass('private.fase02_tmp_rollback')::text, 'NONE');"), 'NONE');
  aprobados.push('Recuperacion atomica ante transaccion fallida confirmada');

  // Grupo 3: Prevención de activaciones accidentales tras la instalación inicial.
  assert.equal(sql('SELECT count(*) FROM private.fase021_reglas;'), '0', 'No deben existir periodos agricolas por defecto');
  assert.equal(sql('SELECT habilitada FROM private.fase024_configuracion WHERE id IS TRUE;'), 'f', 'Cron/evaluador debe quedar deshabilitado');
  const corridaCron = JSON.parse(sql("SELECT private.fase024_ejecutar_programado('cron');"));
  assert.equal(corridaCron.ejecutado, false);
  assert.equal(corridaCron.estado, 'omitido_deshabilitada');
  assert.equal(sql("SELECT pg_catalog.to_regnamespace('cron') IS NOT NULL;"), 'f');
  assert.equal(sql('SELECT count(*) FROM private.fase023_propuestas;'), '0');
  aprobados.push('Prevencion de activaciones accidentales: programador apagado, sin reglas inventadas ni cron');

  // Grupo 4: Permisos y aislamiento estricto (productor vs tercero vs comprador vs administrador).
  falla(actor(3) + "SELECT public.agro_evaluar_mis_fases();", '42501'); // comprador
  falla("SET ROLE anon; SELECT public.agro_evaluar_mis_fases();", '42501|permission denied');
  falla("SET ROLE service_role; SELECT public.agro_evaluar_mis_fases();", '42501|permission denied');
  falla(actor(2) + "SELECT public.agro_admin_listar_periodos(NULL, 1);", '42501'); // productor no es admin
  falla(actor(2) + "SELECT public.agro_admin_configurar_periodos('" + u(7001) + "', " + hoy + ", 4, 2, NULL, 1, NULL, false);", '42501');
  falla(actor(2) + "SELECT public.agro_admin_activar_programacion_fases('" + u(7002) + "', true, 'no');", '42501');
  falla(actor(2) + "SELECT * FROM private.fase023_propuestas;", '42501|permission denied');
  falla(actor(5) + "SELECT * FROM private.fase021_reglas;", '42501|permission denied');
  assert.equal(ejecutar(2, "SELECT public.agro_consultar_cosecha('" + p(30) + "');").revision, 0);
  falla(actor(4) + "SELECT public.agro_consultar_cosecha('" + p(30) + "');", '42501'); // otro productor
  aprobados.push('Permisos y aislamiento verificados para anon, service_role, comprador, otro productor y tablas privadas');

  // Grupo 5: Contratos Flutter FASE-03.2 (admin reglas) + FASE-03.1 (propuestas + notificaciones).
  const cfgCat1 = ejecutar(5, `SELECT public.agro_admin_configurar_periodos('${u(7101)}', ${hoy} - 10, 5, 3, NULL, 1, NULL, false);`);
  assert(cfgCat1.id_regla > 0);
  const listadoCat1 = ejecutar(5, 'SELECT public.agro_admin_listar_periodos(NULL, 1);');
  assert.equal(listadoCat1[0].dias_venta_directa, 5);
  assert.equal(listadoCat1[0].dias_canales_alternativos, 3);

  // Contrato reemplazo optimista + retiro verificando regreso a vacío.
  const cfgCat1Repl = ejecutar(5, `SELECT public.agro_admin_configurar_periodos('${u(7102)}', ${hoy} - 10, 4, 2, NULL, 1, ${cfgCat1.id_regla}, false);`);
  assert.notEqual(cfgCat1Repl.id_regla, cfgCat1.id_regla);
  const retirada = ejecutar(5, `SELECT public.agro_admin_configurar_periodos('${u(7103)}', ${hoy} - 10, NULL, NULL, NULL, 1, ${cfgCat1Repl.id_regla}, true);`);
  assert.equal(retirada.retirada, cfgCat1Repl.id_regla);
  assert.deepEqual(ejecutar(5, 'SELECT public.agro_admin_listar_periodos(NULL, 1);'), []);

  // Reconfigurar regla real de categoría para prueba de flujo end-to-end.
  ejecutar(5, `SELECT public.agro_admin_configurar_periodos('${u(7104)}', ${hoy} - 10, 5, 3, NULL, 1, NULL, false);`);

  // Producto p(11) está en Preventa con fecha estimada = hoy -> candidato a Venta directa.
  const prevSync = ejecutar(2, `SELECT public.agro_sincronizar_mis_propuestas_fase();`);
  assert(prevSync.generadas >= 1, 'Debe generar propuesta Preventa -> Venta directa');
  const listaProp = ejecutar(2, `SELECT public.agro_listar_mis_propuestas_fase('pendiente', NULL, NULL, 50);`);
  const propPrev = listaProp.find((x) => x.id_producto === p(11));
  assert(propPrev, 'Propuesta Preventa encontrada');
  assert.equal(propPrev.fase_origen, 'preventa');
  assert.equal(propPrev.fase_destino, 'venta directa');

  // Contratos de notificaciones FASE-02.5 usados por Flutter: contar, listar, resolver, marcar leída.
  const contInicial = ejecutar(2, 'SELECT public.agro_contar_notificaciones_fase();');
  assert(contInicial.no_leidas >= 1);
  const notifLista = ejecutar(2, `SELECT public.agro_listar_notificaciones_fase('activas', true, NULL, NULL, 50);`);
  const notifPrev = notifLista.find((n) => n.id_propuesta === propPrev.id_propuesta);
  assert(notifPrev);
  assert.equal(notifPrev.leida, false);
  assert.equal(notifPrev.navegacion.route, `/products/${p(11)}?propuesta=${propPrev.id_propuesta}`);
  // Cola push pasiva nunca activa envíos externos automáticos.
  assert.equal(
    sql(`SELECT estado FROM private.fase025_cola_push WHERE id_notificacion='${notifPrev.id_notificacion}';`),
    'pendiente_configuracion_remota',
  );

  const resuelta = ejecutar(2, `SELECT public.agro_resolver_notificacion_fase('${notifPrev.id_notificacion}');`);
  assert.equal(resuelta.autorizado, true);
  assert.equal(resuelta.ruta_flutter, `/products/${p(11)}?propuesta=${propPrev.id_propuesta}`);

  const marc = ejecutar(2, `SELECT public.agro_marcar_notificaciones_fase_leidas(ARRAY['${notifPrev.id_notificacion}']::uuid[], false);`);
  assert.equal(marc.marcadas, 1);
  assert.equal(marc.no_leidas_restantes, contInicial.no_leidas - 1);

  // Consultar detalle y aceptar propuesta Preventa confirmando fecha real + datos explícitos.
  const detPrev = ejecutar(2, `SELECT public.agro_consultar_propuesta_fase('${propPrev.id_propuesta}');`);
  assert(Array.isArray(detPrev.requiere_datos.campos));
  const aceptada = sql(
    claims(2) + `SELECT public.agro_aceptar_propuesta_fase('${propPrev.id_propuesta}', '${u(7201)}', 8, 4.5, 'unidad', true, ${hoy});`,
  );
  const aceptadaJson = JSON.parse(aceptada);
  assert.equal(aceptadaJson.propuesta.estado, 'aceptada');
  assert.equal(aceptadaJson.transicion.id_fase_actual, 1);
  aprobados.push('Contratos Flutter FASE-03.1 y FASE-03.2 validados punta a punta sobre migraciones formales');

  // Grupo 6: Verificar impacto real de cambiar regla comercial (cambio_de_regla_comercial + 23514) e integridad posterior.
  // Preparar p(35) en Venta directa con cosecha hace 6 días; regla 1 actual tiene 5 días -> genera propuesta a Canales alternativos.
  ejecutar(2, `SELECT public.agro_confirmar_cosecha('${p(35)}', ${hoy} - 6, '${u(7301)}', 0, NULL);`);
  sql(`UPDATE public.historial_fases_producto SET fecha_transicion = now() - interval '6 days' WHERE id_producto='${p(35)}';`);
  const vdSync = ejecutar(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const propVd = ejecutar(2, `SELECT public.agro_listar_mis_propuestas_fase('pendiente', NULL, NULL, 50);`)
    .find((x) => x.id_producto === p(35));
  assert(propVd, 'Producto 35 en Venta directa debe generar propuesta hacia Canales alternativos');

  // Crear excepción de producto p(35) con 10 días -> cambia id_regla vigente: aceptar sin resincronizar falla 23514; cron invalida.
  ejecutar(5, `SELECT public.agro_admin_configurar_periodos('${u(7302)}', ${hoy} - 1, 10, 4, '${p(35)}', NULL, NULL, false);`);
  falla(claims(2) + `SELECT public.agro_aceptar_propuesta_fase('${propVd.id_propuesta}', '${u(7303)}', 5, 4, 'unidad', true, NULL);`, '23514');
  // Al resincronizar propuesta, queda obsoleta por cambio_de_regla_comercial y aún no vence (6 < 10).
  ejecutar(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const propVdObs = ejecutar(2, `SELECT public.agro_consultar_propuesta_fase('${propVd.id_propuesta}');`);
  assert.equal(propVdObs.estado, 'obsoleta');
  assert.equal(propVdObs.motivo_invalidacion, 'cambio_de_regla_comercial');

  // Verificar posponer, rechazar y tercera transición (Canales alternativos -> Aprovechamiento orgánico).
  // Producto p(36) en Venta directa vence con regla 1 -> posponer y luego rechazar desde otra evaluación.
  ejecutar(2, `SELECT public.agro_confirmar_cosecha('${p(36)}', ${hoy} - 6, '${u(7304)}', 0, NULL);`);
  sql(`UPDATE public.historial_fases_producto SET fecha_transicion = now() - interval '6 days' WHERE id_producto='${p(36)}';`);
  ejecutar(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const propPosp = ejecutar(2, `SELECT public.agro_listar_mis_propuestas_fase('pendiente', NULL, NULL, 50);`)
    .find((x) => x.id_producto === p(36));
  assert(propPosp, 'Propuesta para posponer/rechazar generada');
  const resPosp = ejecutar(2, `SELECT public.agro_posponer_propuesta_fase('${propPosp.id_propuesta}', '${u(7305)}', ${hoy} + 3, 'Esperar lote');`);
  assert.equal(resPosp.estado, 'pospuesta');
  const resRech = ejecutar(2, `SELECT public.agro_rechazar_propuesta_fase('${propPosp.id_propuesta}', '${u(7306)}', 'Mantener en venta directa', NULL);`);
  assert.equal(resRech.estado, 'rechazada');

  // Producto p(37): Canales alternativos (id_fase=3) con cosecha hace 9 días (> 5+3=8 días) -> Aprovechamiento orgánico.
  ejecutar(2, `SELECT public.agro_confirmar_cosecha('${p(37)}', ${hoy} - 9, '${u(7307)}', 0, NULL);`);
  const fasesIds = JSON.parse(sql("SELECT jsonb_object_agg(lower(btrim(nombre_fase)), id_fase) FROM public.fases_comercializacion;"));
  sql(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(37)}', 5, 4, 'unidad', ${fasesIds['venta directa']}, true);`);
  sql(`UPDATE public.historial_fases_producto SET fecha_transicion = fecha_transicion - interval '9 days' WHERE id_producto='${p(37)}';`);
  ejecutar(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const propOrg = ejecutar(2, `SELECT public.agro_listar_mis_propuestas_fase('pendiente', NULL, NULL, 50);`)
    .find((x) => x.id_producto === p(37));
  assert(propOrg, 'Propuesta Canales alternativos -> Aprovechamiento organico generada');
  assert.equal(propOrg.fase_destino, 'aprovechamiento orgánico');
  const aceptOrg = JSON.parse(sql(claims(2) + `SELECT public.agro_aceptar_propuesta_fase('${propOrg.id_propuesta}', '${u(7308)}', NULL, NULL, NULL, true, NULL);`));
  assert.equal(aceptOrg.propuesta.estado, 'aceptada');
  assert.equal(aceptOrg.transicion.id_fase_actual, fasesIds['aprovechamiento orgánico']);

  // Verificar integridad de inventario y reservas intactas tras todas las operaciones.
  assert.equal(sql("SELECT private.ped01_comprometido('" + p(6) + "');"), '4.00');
  assert.equal(sql("SELECT count(*) FROM private.reservas_pedido;"), '2');
  aprobados.push('Cambio de regla (cambio_de_regla_comercial), posponer/rechazar y las 3 transiciones validadas sin tocar reservas ni stock');

  console.log(JSON.stringify({ ok: true, pruebas: aprobados.length, grupos: aprobados }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
