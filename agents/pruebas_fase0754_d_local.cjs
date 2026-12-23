// Pruebas locales para FASE-07.5.4.D: estructura de schema_migrations, guardias contra
// alteración del historial de 64 migraciones, registro transaccional idempotente y
// verificación READ ONLY de cierre pasivo (total=67, ultima=20261219000003).
// Uso: powershell -File agents/ejecutar_validacion_pg17_local.ps1 -Suites agents/pruebas_fase0754_d_local.cjs
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const { hoy } = require('./pruebas_fase021_local.cjs');
const { prepararEntorno, leer } = require('./pruebas_fase0753_c_local.cjs');

const regSql = 'agents/fase0754_d_registrar_migraciones.sql';
const verSql = 'agents/fase0754_d_verificar_registro.sql';

function extraer64Base() {
  const txt = readFileSync('agents/fase0754_a_previa.sql', 'utf8');
  const pares = [...txt.matchAll(/\('(\d{14})','([^']*)'\)/g)];
  assert.equal(pares.length, 64, 'Se esperan exactamente 64 pares base en fase0754_a_previa.sql');
  return pares.map(([, v, n]) => `('${v}', '${n}')`).join(',\n');
}

const parseCheckRows = (raw) => {
  const filas = raw.trim().split('\n').filter(Boolean).map((l) => {
    const [verificacion, estado, detalle] = l.split('|');
    return { verificacion, estado, detalle };
  });
  const resumen = filas.find((f) => f.verificacion === '00_RESUMEN_GLOBAL');
  assert(resumen, `Falta 00_RESUMEN_GLOBAL en:\n${raw}`);
  assert.equal(resumen.estado, 'OK_LISTO', `Verificación con alerta:\n${raw}`);
  return filas;
};

function main() {
  const registrarSrc = readFileSync(regSql, 'utf8');

  prepararEntorno(() => {
    sql(`
      UPDATE private.agro_operaciones_comerciales SET habilitada = true
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos') AND NOT habilitada;

      CREATE SCHEMA IF NOT EXISTS cron;
      CREATE SEQUENCE IF NOT EXISTS cron.jobid_seq;
      CREATE TABLE IF NOT EXISTS cron.job (
        jobid bigint PRIMARY KEY DEFAULT nextval('cron.jobid_seq'),
        schedule text NOT NULL,
        command text NOT NULL,
        active boolean NOT NULL DEFAULT true,
        jobname text NOT NULL
      );
      INSERT INTO cron.job(jobname, schedule, command, active) VALUES
        ('agro_fase024_evaluacion_periodica', '0 5,11,17,23 * * *', 'SELECT private.fase024_ejecutar_programado();', true),
        ('agro_fase025_despacho_push', '*/2 * * * *', 'SELECT private.fase052_despachar_push_programado();', true);

      CREATE SCHEMA IF NOT EXISTS supabase_migrations;
      CREATE TABLE supabase_migrations.schema_migrations (
        version text PRIMARY KEY,
        statements text[],
        name text
      );
      INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES
      ${extraer64Base()};

      INSERT INTO public.productos_referencia(nombre, id_categoria, variedad, fuente, estado)
      VALUES ('Mora', 1, NULL, 'local', 'aprobado');
      UPDATE public.historial_fases_producto SET fecha_transicion = (${hoy} - 1) + time '05:00' WHERE id_producto = '${p(14)}';
      INSERT INTO public.historial_fases_producto(id_producto, id_fase_nueva, fecha_transicion)
      VALUES ('${p(14)}', 1, (${hoy} - 40) + time '06:00');
    `);
    leer(5, `SELECT public.agro_admin_configurar_periodos('${u(600)}', ${hoy}, 120, 60, NULL, 1, NULL, false);`);
    leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}', ${hoy} - 40, '${u(901)}', 0, NULL);`);

    // 1. Guardia pre-instalación: no debe permitir registrar si las 3 migraciones aún no existen en la BD.
    falla(registrarSrc, '55000');
    assert.equal(sql('SELECT count(*) FROM supabase_migrations.schema_migrations;'), '64');
    console.log('1. Guardia contra registro sin migraciones instaladas OK.');
  });

  // 2. Guardias con las 3 migraciones ya instaladas pasivamente:
  // 2a. Abortar si algún registro previo falta o fue alterado.
  sql(`BEGIN; DELETE FROM supabase_migrations.schema_migrations WHERE version = '20261218000005'; ` +
      `DO $$ BEGIN RAISE EXCEPTION 'prueba_rollback'; EXCEPTION WHEN raise_exception THEN NULL; END $$; ROLLBACK;`);
  falla(
    `DELETE FROM supabase_migrations.schema_migrations WHERE version = '20261218000005';\n` + registrarSrc,
    '55000',
  );
  // Restaurar prueba negativa sin afectar base (la sentencia psql anterior hizo COMMIT hasta DELETE porque el bloque externo no estaba en BEGIN; reinsertamos fila 64 para comprobarlo limpio):
  // Mejor: envolver cada prueba de fallo en su propio BEGIN..SAVEPOINT/ROLLBACK dentro de la sesión psql:
  assert.equal(sql('SELECT count(*) FROM supabase_migrations.schema_migrations;'), '63');
  sql(`INSERT INTO supabase_migrations.schema_migrations(version, name) VALUES ('20261218000005', 'fase025_notificaciones_avisos');`);

  // Verificar con transacción revertida que también aborta ante migración ajena posterior o columna extra obligatoria:
  falla(
    `INSERT INTO supabase_migrations.schema_migrations(version, name) VALUES ('20261218999999', 'cambio_equipo');\n` +
      registrarSrc,
    '55000',
  );
  sql(`DELETE FROM supabase_migrations.schema_migrations WHERE version = '20261218999999';`);

  falla(
    `ALTER TABLE supabase_migrations.schema_migrations ADD COLUMN extra_obli text NOT NULL DEFAULT 'x';
     ALTER TABLE supabase_migrations.schema_migrations ALTER COLUMN extra_obli DROP DEFAULT;\n` + registrarSrc,
    '55000',
  );
  sql(`ALTER TABLE supabase_migrations.schema_migrations DROP COLUMN extra_obli;`);

  // Si controles estuvieran activados, también aborta registrar como pasivo.
  falla(
    `UPDATE private.fase073_control SET habilitada = true;\n` + registrarSrc,
    '55000',
  );
  sql(`UPDATE private.fase073_control SET habilitada = false;`);
  assert.equal(sql('SELECT count(*) FROM supabase_migrations.schema_migrations;'), '64');
  console.log('2. Guardias de historial previo, equipo, estructura y controles pasivos OK.');

  // 3. Registro transaccional (1ra ejecución) y reejecución idempotente (2da ejecución).
  archivo(regSql);
  const trasPrimera = sql(
    `SELECT count(*) || '|' || max(version) || '|' || md5(string_agg(version || ':' || COALESCE(name,''), '|' ORDER BY version) FILTER (WHERE version <= '20261218000005')) FROM supabase_migrations.schema_migrations;`,
  );
  assert.equal(trasPrimera, '67|20261219000003|91ed275c37adf1b6e1d72e0c5d36daf1');

  archivo(regSql);
  const trasSegunda = sql(
    `SELECT count(*) || '|' || max(version) || '|' || md5(string_agg(version || ':' || COALESCE(name,''), '|' ORDER BY version) FILTER (WHERE version <= '20261218000005')) FROM supabase_migrations.schema_migrations;`,
  );
  assert.equal(trasSegunda, '67|20261219000003|91ed275c37adf1b6e1d72e0c5d36daf1');
  console.log('3. Registro transaccional e idempotencia (2 ejecuciones, 67 filas, MD5 64 previas intacto) OK.');

  // 4. Verificación READ ONLY final.
  const filas = parseCheckRows(archivo(verSql));
  assert.equal(filas.length, 7, 'Debe devolver 00_RESUMEN_GLOBAL + 6 verificaciones');
  console.log('4. Verificación READ ONLY posterior (00_RESUMEN_GLOBAL = OK_LISTO, 6/6) OK.');
}

main();
