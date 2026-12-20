// Validación integral local en PG17 de los scripts de despliegue y reversión de FASE-07.6 + ORG-07 (70 y 71).
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla } = require('./pruebas_chat03_local.cjs');
const { prepararEntorno } = require('./pruebas_fase0753_c_local.cjs');

function sembrarRegistro69() {
  const line = readFileSync('agents/resultados_fase0752_d.csv', 'utf8').split(/\r?\n/)[1];
  const jsonStr = line.slice(line.indexOf('{'), line.lastIndexOf('}') + 1).replace(/""/g, '"');
  const m64 = JSON.parse(jsonStr).migraciones;
  sql(`
    CREATE SCHEMA IF NOT EXISTS supabase_migrations;
    CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
      version text PRIMARY KEY,
      statements text[],
      name text
    );
    TRUNCATE supabase_migrations.schema_migrations;
  `);
  const vals = [
    ...m64.map((m) => [m.version, m.name]),
    ['20261219000001', 'fase073_tipos_agricolas_relojes'],
    ['20261219000002', 'org03_ofertas_aprovechamiento_organico'],
    ['20261219000003', 'org04_chat_consultas_organicas'],
    ['20261220045051', 'comp01_contraofertas_versionadas'],
    ['20261220050000', 'ped01_compatibilidad_contraofertas_comp01'],
  ]
    .map(([v, n]) => `('${v}', ARRAY['-- seed'], '${n}')`)
    .join(',\n');
  sql(`INSERT INTO supabase_migrations.schema_migrations (version, statements, name) VALUES ${vals};`);
}

function resumen(texto) {
  const out = sql(texto).split(/\r?\n/).find((l) => l.startsWith('00_RESUMEN_GLOBAL|'));
  assert(out, 'Debe existir fila 00_RESUMEN_GLOBAL');
  return out.split('|')[1];
}

async function main() {
  prepararEntorno(() => {});
  archivo('agents/organico06_02_comp01_recuperada.sql');
  archivo('supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql');
  sembrarRegistro69();

  sql(`
    UPDATE private.fase073_control SET habilitada = true WHERE id IS TRUE;
    UPDATE private.org03_control SET habilitada = true WHERE id IS TRUE;
    UPDATE private.agro_operaciones_comerciales SET habilitada = true
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos');
    UPDATE private.fase024_configuracion SET habilitada = true, fallos_consecutivos = 0 WHERE id IS TRUE;
    CREATE SCHEMA IF NOT EXISTS cron;
    CREATE TABLE IF NOT EXISTS cron.job (jobid bigint PRIMARY KEY, jobname text, active boolean);
    INSERT INTO cron.job VALUES
      (1, 'agro_fase024_evaluacion_periodica', true),
      (2, 'agro_fase025_despacho_push', true)
      ON CONFLICT (jobid) DO NOTHING;
  `);

  // 1. Inspección previa sobre línea base de 69 migraciones -> OK_PREVIA_ORG07.
  assert.equal(resumen(readFileSync('agents/org07_01_inspeccion_previa.sql', 'utf8')), 'OK_PREVIA_ORG07');

  // 2. Registro prematuro debe fallar antes de instalar 70 y 71 (55000).
  falla(readFileSync('agents/org07_02_registrar_70_71.sql', 'utf8'), '55000');

  // 3. Instalar 70 y 71 pasivamente, registrar idempotente y verificar OK_PASIVA_71.
  archivo('supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql');
  archivo('supabase/migrations/20261221000002_org07_entregas_organicas.sql');
  archivo('agents/org07_02_registrar_70_71.sql');
  archivo('agents/org07_02_registrar_70_71.sql'); // idempotente
  assert.equal(sql('SELECT count(*) FROM supabase_migrations.schema_migrations;'), '71');
  assert.equal(resumen(readFileSync('agents/org07_03_postcheck_pasivo.sql', 'utf8')), 'OK_PASIVA_71');

  // 4. Guardia negativa de activación y activación exclusiva autorizada -> OK_ACTIVA_ORG07.
  const activarSql = readFileSync('agents/org07_04_activar.sql', 'utf8');
  falla(activarSql, 'Falta confirmación expresa');
  sql(activarSql.replace("'PENDIENTE'", "'ACTIVAR_SOLO_ORG07'"));
  assert.equal(resumen(readFileSync('agents/org07_05_verificar_activo.sql', 'utf8')), 'OK_ACTIVA_ORG07');

  // 5. Guardia negativa de pausa y pausa controlada -> OK_PAUSA_ORG07 sin apagar ORG03/FASE073/comercio.
  const pausarSql = readFileSync('agents/org07_06_pausar.sql', 'utf8');
  falla(pausarSql, 'Falta confirmación expresa');
  sql(pausarSql.replace("'PENDIENTE'", "'PAUSAR_SOLO_ORG07'"));
  assert.equal(resumen(readFileSync('agents/org07_07_verificar_pausa.sql', 'utf8')), 'OK_PAUSA_ORG07');

  console.log('Despliegue 70+71, activación exclusiva y pausa ORG-07 validados en PG17 OK.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
