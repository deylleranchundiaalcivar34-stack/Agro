// Validación integral local de ORG-06.4 sobre la línea base confirmada de 69 migraciones:
// 1. Validación positiva y negativa de '01_registro' en 01_inspeccion, 02_activar, 03_verificar y 06_verificar_pausa.
// 2. Ciclo completo 01_inspeccion (OK_PREVIA) -> 02_activar (ORG03=true) -> 03_verificar (OK_ACTIVACION).
// 3. Preservación de FASE073=true, controles comerciales, pedidos y reservas abiertas; bloqueo orgánico en producto con reserva abierta.
// 4. Pausa controlada (04_revertir -> 06_verificar_pausa OK_PAUSA) y validación funcional de consultas orgánicas ORG-04 con ORG03=true.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla, actor, p, u } = require('./pruebas_chat03_local.cjs');
const { leer: evaluar, bloqueado } = require('./pruebas_fase021_local.cjs');
const { confirmar, saldo } = require('./pruebas_ped01_local.cjs');
const { prepararEntorno, consultarOrganico, responder: responderContacto, ofrecer } =
  require('./pruebas_fase0753_c_local.cjs');

const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const operarV1 = (n, accion, ref, clave, cant = null, unidad = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_operar('${accion}','${ref}','${u(clave)}',${cant === null ? 'NULL' : cant},${unidad === null ? 'NULL' : `'${unidad}'`},${precio === null ? 'NULL' : precio});`,
  );
const responderV2 = (n, accion, neg, prop, ver, clave, cant = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_responder_versionado('${accion}','${neg}','${prop}',${ver},'${u(clave)}',${cant === null ? 'NULL' : cant},${precio === null ? 'NULL' : precio});`,
  );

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
  const m = txt.match(/SELECT '01_registro',[\s\S]*?FROM supabase_migrations\.schema_migrations/);
  assert(m, `No se encontró SELECT '01_registro' en ${filePath}`);
  return m[0].replace(/^SELECT '01_registro',/, 'SELECT ');
}

function parseResumenOrg06(rawOut) {
  const rows = rawOut.trim().split('\n').filter(Boolean);
  const res = new Map();
  for (const r of rows) {
    if (r === 'ROLLBACK' || r === 'COMMIT') continue;
    const [verificacion, estado, detalle] = r.split('|');
    if (verificacion && estado && detalle) {
      res.set(verificacion, { estado, detalle: JSON.parse(detalle) });
    }
  }
  return res;
}

function main() {
  prepararEntorno(() => {});

  const csvRaw = readFileSync('agents/resultados_fase0752_d.csv', 'utf8');
  const fila01 = csvRaw.split(/\r?\n/).find((l) => l.startsWith('01_migraciones_completas,'));
  const migraciones64 = JSON.parse(parseCsvLine(fila01)[3]).migraciones;
  const todas69 = [
    ...migraciones64,
    { version: '20261219000001', name: 'fase073_tipos_agricolas_relojes' },
    { version: '20261219000002', name: 'org03_ofertas_aprovechamiento_organico' },
    { version: '20261219000003', name: 'org04_chat_consultas_organicas' },
    { version: '20261220045051', name: 'comp01_contraofertas_versionadas' },
    { version: '20261220050000', name: 'ped01_compatibilidad_contraofertas_comp01' },
  ];

  // Instalar 68 (COMP-01) y 69 (PED-01), simular roles/cron/estado remoto de producción.
  archivo('agents/organico06_02_comp01_recuperada.sql');
  archivo('supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql');

  sql(`
    UPDATE private.fase073_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;
    UPDATE private.fase024_configuracion SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;
    UPDATE private.org03_control SET habilitada = false, actualizado_en = statement_timestamp() WHERE id IS TRUE;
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
    CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
      version text PRIMARY KEY,
      statements text[],
      name text
    );
  `);

  const insertarMigs = (rows) => {
    const vals = rows
      .map((r) => `('${r.version.replace(/'/g, "''")}','${r.name.replace(/'/g, "''")}')`)
      .join(',\n');
    sql(`TRUNCATE supabase_migrations.schema_migrations; INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ${vals};`);
  };

  const scripts = [
    'agents/organico06_01_inspeccion.sql',
    'agents/organico06_02_activar.sql',
    'agents/organico06_03_verificar.sql',
    'agents/organico06_06_verificar_pausa.sql',
  ];
  const consultas = scripts.map((path) => ({ path, selectSql: extraerBloqueRegistro(path) }));

  // 1. Casos positivos y negativos de '01_registro' (69 exactas vs 68/renombre/sustitución/70).
  const negativos = [
    ['faltante_69_solo_68', todas69.slice(0, 68)],
    [
      'renombrada_69',
      todas69.map((r) => (r.version === '20261220050000' ? { ...r, name: 'ped01_otro' } : r)),
    ],
    [
      'sustituida_69',
      todas69.map((r) => (r.version === '20261220050000' ? { ...r, version: '20261220050001' } : r)),
    ],
    ['extra_70', [...todas69, { version: '20261220060000', name: 'org07_futura' }]],
  ];
  for (const [etiqueta, rows] of negativos) {
    insertarMigs(rows);
    for (const c of consultas) {
      const ok = sql(`WITH q(ok, detalle) AS (${c.selectSql}) SELECT ok FROM q;`);
      assert.equal(ok, 'f', `${c.path} debía rechazar ${etiqueta}`);
    }
  }

  insertarMigs(todas69);
  for (const c of consultas) {
    const out = JSON.parse(
      sql(`WITH q(ok, detalle) AS (${c.selectSql}) SELECT jsonb_build_object('ok', ok, 'detalle', detalle)::text FROM q;`),
    );
    assert.equal(out.ok, true, `${c.path} debería aprobar con 69 exactas`);
    assert.equal(out.detalle.total, 69);
    assert.equal(out.detalle.ultima, '20261220050000');
    assert.equal(out.detalle.h68, '8b262902c2ef9c8b22c898818c83bfdd');
    assert.equal(out.detalle.h69, 'e6b6c344a8249eff07755ae64296166d');
  }
  console.log('1. Validación positiva y negativa (68/renombre/sustitución/70) en 4/4 scripts ORG-06 OK.');

  // Crear pedido v2 con reserva abierta en p(8) ANTES de inspeccionar y activar ORG03.
  const saldoInicialP8 = Number(saldo(8));
  const v2c = operarV1(3, 'crear', p(8), 1001, 1, 'unidad', 3.125);
  const v2p = responderV2(2, 'contraofertar', v2c.id_negociacion, v2c.id_propuesta, 1, 1002, 2, 2.75);
  const v2Acc = responderV2(3, 'aceptar', v2c.id_negociacion, v2p.id_propuesta, 2, 1003);
  const pedRes = leer(2, confirmar(v2Acc, `'${u(1004)}'`));
  assert.equal(pedRes.resultado, 'confirmado');
  const comprometidoAntes = sql(`SELECT private.ped01_comprometido('${p(8)}');`);
  assert.equal(Number(comprometidoAntes), 2);

  // 2. Inspección previa READ ONLY -> OK_PREVIA (11/11).
  const preOut = parseResumenOrg06(sql(readFileSync('agents/organico06_01_inspeccion.sql', 'utf8')));
  assert.equal(preOut.get('00_RESUMEN_GLOBAL').estado, 'OK_PREVIA');
  assert.equal(preOut.get('00_RESUMEN_GLOBAL').detalle.comprobaciones, 11);
  assert.equal(preOut.get('00_RESUMEN_GLOBAL').detalle.alertas, 0);
  assert.equal(sql(`SELECT habilitada FROM private.org03_control WHERE id IS TRUE;`), 'f');
  console.log('2. Inspección previa READ ONLY (organico06_01_inspeccion.sql -> OK_PREVIA 11/11) OK.');

  // 3. Activación exclusiva sin confirmación falla; con confirmación activa ORG03 -> OK_ACTIVACION (12/12).
  falla(readFileSync('agents/organico06_02_activar.sql', 'utf8'), 'Falta confirmación expresa');
  const actExec = readFileSync('agents/organico06_02_activar.sql', 'utf8').replace(
    "confirmacion CONSTANT text := 'PENDIENTE';",
    "confirmacion CONSTANT text := 'ACTIVAR_SOLO_ORG03';",
  );
  sql(actExec);
  const postOut = parseResumenOrg06(sql(readFileSync('agents/organico06_03_verificar.sql', 'utf8')));
  assert.equal(postOut.get('00_RESUMEN_GLOBAL').estado, 'OK_ACTIVACION');
  assert.equal(postOut.get('00_RESUMEN_GLOBAL').detalle.comprobaciones, 12);
  assert.equal(postOut.get('00_RESUMEN_GLOBAL').detalle.alertas, 0);
  assert.equal(postOut.get('12_auditoria').estado, 'OK');
  console.log('3. Activación exclusiva ORG03 (organico06_02_activar + 03_verificar -> OK_ACTIVACION 12/12) OK.');

  // 4. FASE073, controles comerciales, pedidos, reservas abiertas y protección de p(8) intactos tras activar ORG03.
  assert.equal(
    sql(`SELECT f.habilitada, o.habilitada, (SELECT count(*) FROM private.agro_operaciones_comerciales WHERE habilitada) FROM private.fase073_control f CROSS JOIN private.org03_control o;`),
    't|t|3',
  );
  assert.equal(Number(saldo(8)), saldoInicialP8 - 2);
  assert.equal(sql(`SELECT private.ped01_comprometido('${p(8)}');`), comprometidoAntes);
  assert.equal(sql(`SELECT estado_pedido FROM public.pedidos WHERE id_pedido='${pedRes.id_pedido}';`), 'confirmado');
  assert.equal(sql(`SELECT private.org03_libre('${p(8)}');`), 'f');
  bloqueado(evaluar(), 8, 'pedido_abierto', 'reserva_abierta');
  // Un producto con reserva abierta tampoco puede gestionarse como oferta orgánica.
  falla(actor(2) + `SELECT public.agro_ofrecer_organico('${p(8)}','${u(1005)}',0);`, '(23514|42501)');
  console.log('4. FASE073=t, controles comerciales=3, pedido/reserva abierta intactos y protegidos frente a ORG03 OK.');

  // 5. Pausa controlada (04_revertir -> 06_verificar_pausa OK_PAUSA) antes de consultas orgánicas.
  falla(readFileSync('agents/organico06_04_revertir.sql', 'utf8'), 'Falta confirmación expresa');
  const revExec = readFileSync('agents/organico06_04_revertir.sql', 'utf8').replace(
    "confirmacion CONSTANT text := 'PENDIENTE';",
    "confirmacion CONSTANT text := 'PAUSAR_SOLO_ORG03';",
  );
  sql(revExec);
  const pausaOut = parseResumenOrg06(sql(readFileSync('agents/organico06_06_verificar_pausa.sql', 'utf8')));
  assert.equal(pausaOut.get('00_RESUMEN_GLOBAL').estado, 'OK_PAUSA');
  assert.equal(pausaOut.get('00_RESUMEN_GLOBAL').detalle.alertas, 0);
  assert.equal(
    sql(`SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;`),
    't|f',
  );
  console.log('5. Pausa controlada (organico06_04_revertir + 06_verificar_pausa -> OK_PAUSA) preservando FASE073=t OK.');

  // 6. Reactivación controlada para comprobar que ORG-04 funciona en consultas orgánicas y mantiene aislamiento comercial.
  sql(`UPDATE private.org03_control SET habilitada = true WHERE id IS TRUE;`);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(1010)}',0,3.0);`);
  assert.equal(leer(2, ofrecer(41, 1011, 1, true)).activa, true);
  sql(actor(1) + consultarOrganico(1012, 41, 1));
  sql(actor(2) + responderContacto(1012, true));
  const ctx = leer(1, `SELECT public.agro_contexto_consulta('${'40000000-0000-0000-0000-000000001012'}'::uuid);`);
  assert.equal(ctx.contexto, 'organico');
  assert.equal(ctx.id_producto, p(41));
  const tarjeta = sql(actor(1) + `SELECT contexto FROM public.chat03_tarjetas_solicitud WHERE id_solicitud='${'40000000-0000-0000-0000-000000001012'}';`);
  assert.equal(tarjeta, 'organico');
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(41)}','${u(1013)}',1,'lb',3.75);`, '23514');
  console.log('6. Flujo ORG-04 con ORG03=true, contexto tarjeta y aislamiento comercial OK.');
}

main();
