// Pruebas locales para FASE-07.5.5.A: inspección previa READ ONLY, activación exclusiva de FASE073,
// verificación posterior, desactivación sin pérdida de datos, reactivación y compatibilidad con APK previos.
// Uso: powershell -File agents/ejecutar_validacion_pg17_local.ps1 -Suites agents/pruebas_fase0755_a_local.cjs
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla, actor, p, u, s } = require('./pruebas_chat03_local.cjs');
const { hoy, leer: evaluar, de, bloqueado } = require('./pruebas_fase021_local.cjs');
const { prepararEntorno, leer, consultarOrganico, ofrecer } = require('./pruebas_fase0753_c_local.cjs');

const previaSql = 'agents/fase0755_a_previa_activacion.sql';
const activarSql = 'agents/fase0755_a_activar_fase073.sql';
const verificarSql = 'agents/fase0755_a_verificar_activacion.sql';
const desactivarSql = 'agents/fase0755_a_desactivar_fase073.sql';

function extraer64Base() {
  const txt = readFileSync('agents/fase0754_a_previa.sql', 'utf8');
  const pares = [...txt.matchAll(/\('(\d{14})','([^']*)'\)/g)];
  assert.equal(pares.length, 64);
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
  const activarSrc = readFileSync(activarSql, 'utf8');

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
      ${extraer64Base()},
      ('20261219000001', 'fase073_tipos_agricolas_relojes'),
      ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
      ('20261219000003', 'org04_chat_consultas_organicas');

      INSERT INTO public.productos_referencia(nombre, id_categoria, variedad, fuente, estado)
      VALUES ('Mora', 1, NULL, 'local', 'aprobado');
      UPDATE public.historial_fases_producto SET fecha_transicion = (${hoy} - 1) + time '05:00' WHERE id_producto = '${p(14)}';
      INSERT INTO public.historial_fases_producto(id_producto, id_fase_nueva, fecha_transicion)
      VALUES ('${p(14)}', 1, (${hoy} - 40) + time '06:00');
    `);
    leer(5, `SELECT public.agro_admin_configurar_periodos('${u(600)}', ${hoy}, 120, 60, NULL, 1, NULL, false);`);
    leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}', ${hoy} - 40, '${u(901)}', 0, NULL);`);
  });

  // 1. Inspección previa READ ONLY (simulación legado vs nuevo).
  const previaLines = archivo(previaSql).trim().split('\n').filter(Boolean);
  assert.equal(previaLines.length, 2, 'Deben devolverse 2 secciones previas');
  const secEstado = JSON.parse(previaLines[0].split('|')[1]);
  const secSim = JSON.parse(previaLines[1].split('|')[1]);
  assert.equal(secEstado.migrations_total, 67);
  assert.equal(secEstado.fase073_habilitada, false);
  assert.equal(secEstado.org03_habilitada, false);
  assert.equal(secSim.total_evaluados_legado, secSim.total_evaluados_nuevo);
  assert(secSim.reservas_abiertas_bloqueadas_en_nuevo >= 1);
  console.log('1. Inspección previa READ ONLY y simulación legado vs nuevo OK.');

  // 2. Guardia: rechaza activar si ORG03 estuviera activo.
  falla(`UPDATE private.org03_control SET habilitada = true;\n` + activarSrc, '55000');
  sql('UPDATE private.org03_control SET habilitada = false;');

  // 3. Activación exclusiva de FASE073 e idempotencia.
  archivo(activarSql);
  const hist1 = Number(sql(`SELECT count(*) FROM private.fase073_historia WHERE entidad = 'fase073_control' AND operacion = 'UPDATE';`));
  assert.equal(hist1, 1);
  archivo(activarSql);
  const hist2 = Number(sql(`SELECT count(*) FROM private.fase073_historia WHERE entidad = 'fase073_control' AND operacion = 'UPDATE';`));
  assert.equal(hist2, 1, 'Segunda ejecución idempotente no debe duplicar auditoría');
  assert.equal(sql('SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;'), 't|f');
  parseCheckRows(archivo(verificarSql));
  console.log('2. Activación exclusiva idempotente y postcheck OK_LISTO (5/5).');

  // 4. ORG03/ORG04 siguen bloqueados mientras FASE073 opera con clasificación, sin clasificar y APK previos.
  falla(actor(2) + ofrecer(41, 920, 0, true), '55000');
  falla(actor(1) + consultarOrganico(803, 41, 1, 'ORG apagado'), '55000');
  const catMora = sql(`SELECT id FROM public.productos_referencia WHERE nombre='Mora' LIMIT 1;`);
  sql(actor(5) + `SELECT public.agro_admin_agrupar_referencia('${u(921)}', ${catMora}, ${catMora}, true, 0);`);
  sql(actor(2) + `SELECT public.agro_clasificar_publicacion('${u(922)}', '${p(14)}', ${catMora}, 0);`);
  sql(actor(5) + `SELECT public.agro_admin_configurar_periodos_tipo('${u(923)}', ${catMora}, ${hoy}, 15, 25, NULL, false);`);

  // Clasificado p(14) (en canales alternativos) usa reloj independiente de 25d; p(6) bloqueado; APK viejo no ve id_tipo.
  assert.equal(de(evaluar(), 14).dias_umbral, 25);
  const viejoAdmin = JSON.parse(sql(actor(5) + 'SELECT public.agro_admin_listar_periodos(NULL, 1);'));
  assert.equal(viejoAdmin.length, 1);
  assert.equal(viejoAdmin[0].id_regla, 1);
  bloqueado(evaluar(), 6, 'pedido_abierto', 'reserva_abierta');
  console.log('3. FASE073 activa + ORG03 apagado + reserva abierta + APK previos OK.');

  // 5. Desactivación exclusiva de FASE073 sin pérdida de datos + idempotencia.
  archivo(desactivarSql);
  archivo(desactivarSql);
  assert.equal(sql('SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;'), 'f|f');
  falla(actor(5) + `SELECT public.agro_admin_listar_periodos_tipo(${catMora});`, '55000');
  assert.equal(sql(`SELECT count(*) FROM private.fase021_reglas WHERE id_tipo = ${catMora};`), '1', 'Regla por tipo preservada');
  assert.equal(sql(`SELECT count(*) FROM private.fase073_clasificacion WHERE producto = '${p(14)}';`), '1', 'Clasificación preservada');
  assert.equal(de(evaluar(), 14).dias_umbral, 180, 'Regresa exactamente al motor legado');
  console.log('4. Desactivación exclusiva sin pérdida de datos e idempotente OK.');

  // 6. Reactivación limpia recupera automáticamente los tipos y reglas preservados.
  archivo(activarSql);
  parseCheckRows(archivo(verificarSql));
  assert.equal(de(evaluar(), 14).dias_umbral, 25, 'Tras reactivar recupera inmediatamente el umbral de tipo (25d)');
  bloqueado(evaluar(), 6, 'pedido_abierto', 'reserva_abierta');
  console.log('5. Reactivación limpia y recuperación de configuración preservada OK.');
}

main();
