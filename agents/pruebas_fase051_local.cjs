// Pruebas locales FASE-05.1 contra PostgreSQL 17 desechable (sin Docker).
// Valida:
//   1. Inspección previa de solo lectura (64 migraciones) y HAB-06.2 actualizado (sin habilitar pedidos).
//   2. Configuración/activación de cron ('0 5,11,17,23 * * *' para 00/06/12/18 America/Guayaquil en UTC/GMT)
//      con limpieza de duplicados (cron simulado en PG17 local).
//   3. Reconfiguración de frecuencia ('0 * * * *' <-> '0 5,11,17,23 * * *') garantizando 1 solo job.
//   4. Ejecución controlada, invariancia de 9 tablas comerciales, prevención de solapamiento,
//      cero duplicación de propuestas/avisos y verificación READ ONLY (fase051_verificar_cron.sql).
//   5. Pausa segura no destructiva (fase051_pausar_cron.sql) conservando historial y controles.
//
// NOTA: El esquema cron (`cron.job`, `cron.job_run_details`, `cron.schedule`, `cron.unschedule`) se simula
// en PostgreSQL 17 local; `CREATE EXTENSION pg_cron` (fase051_instalar_pg_cron.sql) corresponde a Supabase real.

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const { sql, archivo, sesion, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');
const { abrir, permiso, compra, confirmar, resultado, venta } = require('./pruebas_ped01_local.cjs');

const [psql, puerto, instalador] = process.argv.slice(2);
assert(psql && /^\d+$/.test(puerto) && instalador, 'Uso: node agents/pruebas_fase051_local.cjs PSQL PUERTO INSTALADOR');

const hoy = "(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";

const MIGRACIONES_FASE02 = [
  'supabase/migrations/20261218000001_fase021_motor_evaluacion.sql',
  'supabase/migrations/20261218000002_fase022_cosecha_periodos.sql',
  'supabase/migrations/20261218000003_fase023_propuestas_asistidas.sql',
  'supabase/migrations/20261218000004_fase024_programacion_control.sql',
  'supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql',
];

const huellaComercial = () => sql('SELECT md5(jsonb_build_array(' + [
  'public.productos', 'public.historial_fases_producto', 'public.movimientos_inventario',
  'private.ventas_externas', 'public.pedidos', 'public.detalles_pedido',
  'private.reservas_pedido', 'private.agro_operaciones_comerciales',
  'private.negociaciones_comerciales',
].map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ')::text);');

function prepararEntornoProduccionSimulado() {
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
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      SELECT id_producto,id_fase_actual,(now() AT TIME ZONE 'UTC')-interval '1 day' FROM public.productos;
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

  for (const ruta of MIGRACIONES_FASE02) {
    archivo(ruta);
  }

  // Dejar los controles como en producción confirmada: inventario=true, ventas_externas=true, confirmar_pedidos=false.
  sql(`
    UPDATE private.agro_operaciones_comerciales
    SET habilitada = (operacion IN ('inventario', 'ventas_externas'));
    CREATE SCHEMA IF NOT EXISTS supabase_migrations;
    CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
      version text PRIMARY KEY,
      statements text[],
      name text
    );
  `);

  // Poblar las 64 migraciones del historial remoto (46 base + 8 mapas + 3 hab + 2 reconocimiento + 5 fase02).
  const hab062VerifySql = execFileSync(process.execPath, [path.join(__dirname, 'hab062.cjs'), 'verificar'], {
    encoding: 'utf8',
  });
  const m = hab062VerifySql.match(/WITH esperado\(version,nombre,grupo\) AS \(VALUES\n([\s\S]+?)\)\nSELECT count/);
  assert(m, 'No se pudo extraer el manifiesto de 64 migraciones desde hab062.cjs');
  const rows = [...m[1].matchAll(/\('(\d{14})','(\w+)','(\w+)'\)/g)];
  assert.equal(rows.length, 64);

  const valuesSql = rows
    .map(([, v, n, g]) => {
      // Simular que HAB y FASE-02 se registraron con migration repair (name NULL en algunos casos, exacto en otros).
      const storedName = g === 'hab' || v === '20261218000001' ? 'NULL' : `'${n}'`;
      return `('${v}', ${storedName})`;
    })
    .join(',\n');
  sql(`INSERT INTO supabase_migrations.schema_migrations(version, name) VALUES ${valuesSql};`);
}

function crearCronSimulado() {
  sql(`
    CREATE SCHEMA cron;
    CREATE TABLE cron.job (
      jobid bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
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
}

async function main() {
  const aprobados = [];

  // Grupo 1: Inspección previa READ ONLY (64 migraciones) y HAB-06.2 verificar sin habilitar pedidos.
  prepararEntornoProduccionSimulado();
  const insPrev = archivo('agents/fase051_inspeccion_previa.sql');
  assert.match(insPrev, /01_entorno\|zona_horaria_y_postgres\|OK\|/);
  assert.match(insPrev, /03_historial_migraciones\|conciliacion_64\|CONFORME_64\|/);
  assert.match(insPrev, /05_estado_fase024\|configuracion_y_controles\|LISTA_PARA_CONFIGURAR\|/);
  assert.doesNotMatch(insPrev, /ALERTA|DIFERENCIA_HISTORIAL/);

  const hab062Sql = execFileSync(process.execPath, [path.join(__dirname, 'hab062.cjs'), 'verificar'], {
    encoding: 'utf8',
  });
  const outHab = sql(hab062Sql);
  assert.match(outHab, /^64\|3\|\|\|/m, 'Total esperado=64, registradas=3, pendientes y diferencias nulos');
  assert.match(outHab, /\|t\|f$/m, 'historial_conforme=t y corte_inicial_conforme=f');
  assert.equal(
    sql("SELECT habilitada FROM private.agro_operaciones_comerciales WHERE operacion='confirmar_pedidos';"),
    'f',
    'confirmar_pedidos debe permanecer apagado',
  );
  aprobados.push('Inspección previa (64 migraciones) y verificación HAB-06.2 sin habilitar pedidos');

  // Grupo 2: Configuración y activación en UTC ('0 5,11,17,23 * * *') + eliminación de duplicados previos.
  const huellaAntes = huellaComercial();
  crearCronSimulado();
  // Sembrar un job duplicado antiguo para confirmar limpieza automática antes de programar el oficial.
  sql(`INSERT INTO cron.job(schedule, command, jobname)
    VALUES ('0 * * * *', 'SELECT private.fase024_ejecutar_programado(''cron'');', 'job_duplicado_legado');`);

  const actOut = archivo('agents/fase051_configurar_activar_cron.sql');
  assert.match(actOut, /\|agro_fase024_evaluacion_periodica\|0 5,11,17,23 \* \* \*\|SELECT private\.fase024_ejecutar_programado\('cron'\);\|t\|/);
  assert.equal(
    sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica' OR command ILIKE '%fase024_ejecutar_programado%';"),
    '1',
  );
  assert.equal(sql("SELECT habilitada FROM private.fase024_configuracion WHERE id IS TRUE;"), 't');
  assert.equal(huellaComercial(), huellaAntes, 'Activar Cron no debe cambiar tablas comerciales');
  aprobados.push('Configuración y activación en horario 00/06/12/18 Ecuador (0 5,11,17,23 * * * UTC) con trabajo único');

  // Grupo 3: Reconfiguración de frecuencia ('0 * * * *' <-> '0 5,11,17,23 * * *') sin duplicar jobs.
  const jobIdOriginal = sql("SELECT jobid FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';");
  const reconfOut = archivo('agents/fase051_cambiar_frecuencia_cron.sql');
  assert.match(reconfOut, /^t\|0 \* \* \* \*\|/m);
  assert.equal(sql('SELECT count(*) FROM cron.job;'), '1');
  assert.equal(sql("SELECT jobid FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';"), jobIdOriginal);

  archivo('agents/fase051_configurar_activar_cron.sql');
  assert.equal(sql('SELECT count(*) FROM cron.job;'), '1');
  assert.equal(sql("SELECT schedule FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';"), '0 5,11,17,23 * * *');
  assert.equal(sql("SELECT private.fase024_cron_valido('*/5 * * * *');"), 'f');
  aprobados.push('Reconfiguración de frecuencia sin duplicar trabajos programados');

  // Grupo 4: Ejecución controlada, invariancia comercial, prevención de solapamiento, deduplicación e inspección.
  // Configurar una regla temporal para probar también que propuestas y avisos NO se duplican en corridas repetidas.
  sql(`
    INSERT INTO private.fase021_reglas(id_categoria, vigente_desde, dias_alternativos, dias_revision_organica)
    VALUES (1, ${hoy} - 5, 1, 2);
  `);
  const pruebaOut = archivo('agents/fase051_prueba_controlada.sql');
  const lineaPrueba = pruebaOut.split(/\r?\n/).find((l) => l.startsWith('completado|manual_admin|'));
  assert(lineaPrueba, `Salida inesperada de fase051_prueba_controlada.sql:\n${pruebaOut}`);
  const colsPrueba = lineaPrueba.split('|');
  assert.equal(colsPrueba[9], 't', 'huella_comercial_intacta debe ser t');
  assert.deepEqual(JSON.parse(colsPrueba[10]), {
    inventario: true,
    ventas_externas: true,
    confirmar_pedidos: false,
  });
  assert.equal(huellaComercial(), huellaAntes, 'Ejecución controlada no debe alterar inventario, fases, precios ni pedidos');

  // Simular dos ejecuciones reales del comando programado por Cron y validar cero duplicados.
  const cmdCron = sql("SELECT command FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';");
  const cronRun1 = JSON.parse(sql(cmdCron));
  const cronRun2 = JSON.parse(sql(cmdCron));
  assert.equal(cronRun1.estado, 'completado');
  assert.equal(cronRun2.estado, 'completado');
  assert.equal(cronRun2.generadas, 0, 'Segunda corrida no debe regenerar propuestas activas duplicadas');
  assert.equal(
    sql("SELECT count(*) FROM (SELECT id_producto FROM private.fase023_propuestas WHERE estado IN ('pendiente','pospuesta') GROUP BY id_producto HAVING count(*)>1) s;"),
    '0',
  );
  assert.equal(
    sql("SELECT count(*) FROM (SELECT id_propuesta FROM private.fase023_eventos_aviso GROUP BY id_propuesta HAVING count(*)>1) s;"),
    '0',
  );

  // Verificar bloqueo ante solapamiento simultáneo mientras otra transacción sostiene la corrida.
  const holder = sesion('fase051_holder');
  try {
    const p1 = holder.linea();
    holder.enviar(`BEGIN;\nSELECT private.fase024_ejecutar_programado('cron');\n`);
    const rHolder = JSON.parse(await p1);
    assert.equal(rHolder.ejecutado, true);

    const solapado = JSON.parse(sql(cmdCron));
    assert.equal(solapado.estado, 'omitido_solapamiento');
    assert.equal(solapado.ejecutado, false);

    holder.enviar('COMMIT;\n');
    holder.cerrar();
    await holder.confirmar();
  } finally {
    holder.terminar();
  }

  sql(`
    INSERT INTO cron.job_run_details(jobid, runid, database, username, command, status, return_message, start_time, end_time)
    SELECT jobid, 1, current_database(), current_user, command, 'succeeded', '1 row', clock_timestamp(), clock_timestamp()
    FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';
  `);
  const verOut = archivo('agents/fase051_verificar_cron.sql');
  assert.match(verOut, /01_trabajo_pg_cron\|ACTIVO_UNICO\|/);
  assert.match(verOut, /02_historial_pg_cron\|SIN_ERRORES_CRON\|/);
  assert.match(verOut, /03_historial_fase024\|OK\|/);
  assert.match(verOut, /04_deduplicacion_y_controles\|INTEGRO\|/);
  assert.equal(huellaComercial(), huellaAntes);
  aprobados.push('Ejecución controlada, invariancia comercial, solapamiento y cero duplicados');

  // Grupo 5: Pausa segura no destructiva conserva historial, propuestas, avisos y controles.
  const histAntesPausa = Number(sql('SELECT count(*) FROM private.fase024_historial_programacion;'));
  const propsAntesPausa = Number(sql('SELECT count(*) FROM private.fase023_propuestas;'));
  const pausaOut = archivo('agents/fase051_pausar_cron.sql');
  assert.match(pausaOut, /^f\|0 5,11,17,23 \* \* \*\|/m);
  assert.equal(sql("SELECT count(*) FROM cron.job WHERE jobname='agro_fase024_evaluacion_periodica';"), '0');
  assert.equal(Number(sql('SELECT count(*) FROM private.fase024_historial_programacion;')), histAntesPausa);
  assert.equal(Number(sql('SELECT count(*) FROM private.fase023_propuestas;')), propsAntesPausa);
  const verPostPausa = archivo('agents/fase051_verificar_cron.sql');
  assert.match(verPostPausa, /01_trabajo_pg_cron\|PAUSADO_LIMPIO\|/);
  assert.equal(huellaComercial(), huellaAntes);
  aprobados.push('Pausa segura no destructiva conservando historial y controles');

  console.log(JSON.stringify({
    ok: true,
    entorno: 'PostgreSQL 17 local desechable (esquema cron simulado)',
    pruebas: aprobados.length,
    grupos: aprobados,
  }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
