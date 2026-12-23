// Prueba positiva y negativa de la línea base de 68 migraciones en scripts ORG-06
// (01_inspeccion, 02_activar, 03_verificar, 06_verificar_pausa) y autonomía de 04_revertir.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql } = require('./pruebas_chat03_local.cjs');
const { prepararEntorno } = require('./pruebas_fase0753_c_local.cjs');

function parseCsvLine(line) {
  const row = [];
  let field = '';
  let inQ = false;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (inQ) {
      if (c === '"' && line[i + 1] === '"') {
        field += '"';
        i++;
      } else if (c === '"') {
        inQ = false;
      } else {
        field += c;
      }
    } else if (c === '"') {
      inQ = true;
    } else if (c === ',') {
      row.push(field);
      field = '';
    } else {
      field += c;
    }
  }
  row.push(field);
  return row;
}

function extraerBloqueRegistro(filePath) {
  const txt = readFileSync(filePath, 'utf8');
  const m = txt.match(
    /SELECT '01_registro',[\s\S]*?FROM supabase_migrations\.schema_migrations/,
  );
  assert(m, `No se encontró SELECT '01_registro' en ${filePath}`);
  return m[0].replace(/^SELECT '01_registro',/, 'SELECT ');
}

function main() {
  prepararEntorno(() => {});

  const csvRaw = readFileSync('agents/resultados_fase0752_d.csv', 'utf8');
  const fila01 = csvRaw
    .split(/\r?\n/)
    .find((l) => l.startsWith('01_migraciones_completas,'));
  assert(fila01, 'Falta 01_migraciones_completas en resultados_fase0752_d.csv');
  const migraciones64 = JSON.parse(parseCsvLine(fila01)[3]).migraciones;
  assert.equal(migraciones64.length, 64);

  const todas68 = [
    ...migraciones64,
    { version: '20261219000001', name: 'fase073_tipos_agricolas_relojes' },
    { version: '20261219000002', name: 'org03_ofertas_aprovechamiento_organico' },
    { version: '20261219000003', name: 'org04_chat_consultas_organicas' },
    { version: '20261220045051', name: 'comp01_contraofertas_versionadas' },
  ];

  sql(`
    CREATE SCHEMA IF NOT EXISTS supabase_migrations;
    CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
      version text PRIMARY KEY,
      statements text[],
      name text
    );
    TRUNCATE supabase_migrations.schema_migrations;
  `);

  const insertar = (rows) => {
    const vals = rows
      .map(
        (r) =>
          `('${r.version.replace(/'/g, "''")}','${r.name.replace(/'/g, "''")}')`,
      )
      .join(',\n');
    sql(`
      TRUNCATE supabase_migrations.schema_migrations;
      INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ${vals};
    `);
  };

  const scripts = [
    'agents/organico06_01_inspeccion.sql',
    'agents/organico06_02_activar.sql',
    'agents/organico06_03_verificar.sql',
    'agents/organico06_06_verificar_pausa.sql',
  ];
  const consultas = scripts.map((p) => ({
    path: p,
    selectSql: extraerBloqueRegistro(p),
  }));

  // 1. Caso positivo exacto: 68 migraciones reales.
  insertar(todas68);
  for (const c of consultas) {
    const res = sql(
      `WITH q(ok, detalle) AS (${c.selectSql}) SELECT jsonb_build_object('ok', ok, 'detalle', detalle)::text FROM q;`,
    );
    const parsed = JSON.parse(res);
    assert.equal(parsed.ok, true, `${c.path} debería aprobar con 68 exactas`);
    assert.equal(parsed.detalle.total, 68);
    assert.equal(parsed.detalle.ultima, '20261220045051');
    assert.equal(parsed.detalle.h64, '91ed275c37adf1b6e1d72e0c5d36daf1');
    assert.equal(parsed.detalle.h67, 'b42fc1eade6c74756dd1d010b783b73d');
    assert.equal(parsed.detalle.h68, '8b262902c2ef9c8b22c898818c83bfdd');
  }
  console.log('1. Validación positiva exacta de 68 migraciones en 4/4 scripts ORG-06 OK.');

  // 2. Casos negativos obligatorios: falta 68, nombre alterado, sustitución de versión y fila 69 futura.
  const negativos = [
    ['sin_comp01_67', todas68.slice(0, 67)],
    [
      'renombrada_comp01',
      todas68.map((r) =>
        r.version === '20261220045051' ? { ...r, name: 'comp01_alterada' } : r,
      ),
    ],
    [
      'version_sustituida',
      todas68.map((r) =>
        r.version === '20261220045051' ? { ...r, version: '20261220045052' } : r,
      ),
    ],
    [
      'migracion_69_extra',
      [...todas68, { version: '20261220050000', name: 'ped01_futura' }],
    ],
  ];

  for (const [etiqueta, rows] of negativos) {
    insertar(rows);
    for (const c of consultas) {
      const ok = sql(`WITH q(ok, detalle) AS (${c.selectSql}) SELECT ok FROM q;`);
      assert.equal(ok, 'f', `${c.path} debía rechazar caso negativo ${etiqueta}`);
    }
  }
  console.log('2. Rechazo negativo (67, renombre, sustitución, 69 futura) en 4/4 scripts ORG-06 OK.');

  // 3. Independencia de organico06_04_revertir.sql frente a schema_migrations y preservación de otros módulos.
  const revertirRaw = readFileSync('agents/organico06_04_revertir.sql', 'utf8');
  assert(!revertirRaw.includes('schema_migrations'), '04_revertir no debe depender de schema_migrations');
  sql(`UPDATE private.fase073_control SET habilitada=true, actualizado_en=statement_timestamp() WHERE id IS TRUE;`);
  sql(`UPDATE private.org03_control SET habilitada=true, actualizado_en=statement_timestamp() WHERE id IS TRUE;`);
  const revertirEjec = revertirRaw.replace(
    "confirmacion CONSTANT text := 'PENDIENTE';",
    "confirmacion CONSTANT text := 'PAUSAR_SOLO_ORG03';",
  );
  sql(`TRUNCATE supabase_migrations.schema_migrations;\n` + revertirEjec);
  assert.equal(
    sql(`SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;`),
    't|f',
  );
  console.log('3. Independencia y reversión exclusiva de organico06_04_revertir.sql OK.');
}

main();
