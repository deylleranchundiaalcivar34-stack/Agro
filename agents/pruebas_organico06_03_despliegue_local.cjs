// Validación integral local de ORG-06.3:
// 1. Prechecks READ ONLY (68 migraciones, hash previo 60711b75..., RPCs COMP-01).
// 2. Rechazo de 20261220050000 ante precondiciones alteradas.
// 3. Instalación transaccional, rechazo anti-reaplicación, registro idempotente (69) y postcheck READ ONLY.
// 4. Confirmación v1, v2 (concurrente, reserva única), v3 (idempotente), compatibilidad APK antiguo y aislamiento orgánico.
// 5. Reversión controlada con evaluación de pedidos v >= 2 creados tras la instalación y preservación de FASE073=true / ORG03=false.
// 6. Prueba positiva/negativa de la futura regla de 69 migraciones (sin alterar aún los scripts ORG-06 de producción).
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sql, archivo, falla, actor, sesion, p, u, s, envio, respuesta } = require('./pruebas_chat03_local.cjs');
const { setTimeout: esperar } = require('node:timers/promises');
const { hoy, leer: evaluar, de, bloqueado } = require('./pruebas_fase021_local.cjs');
const { confirmar, saldo, verificarLecturaPedido } = require('./pruebas_ped01_local.cjs');
const { prepararEntorno, consultarOrganico, responder: responderContacto, ofrecer } =
  require('./pruebas_fase0753_c_local.cjs');

const mig69Path = 'supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql';
const prePath = 'agents/organico06_03_pre_ped01.sql';
const postPath = 'agents/organico06_03_post_ped01.sql';
const regPath = 'agents/organico06_03_registrar_migracion_69.sql';
const revPath = 'agents/organico06_03_revertir_ped01.sql';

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

function parseBloques(rawSqlOutput) {
  const lines = rawSqlOutput.trim().split('\n').filter(Boolean);
  const map = new Map();
  for (const line of lines) {
    const [bloque, ok, detalleRaw] = line.split('|');
    if (bloque === 'ROLLBACK' || !detalleRaw) continue;
    map.set(bloque, { ok: ok === 't', detalle: JSON.parse(detalleRaw) });
  }
  return map;
}

async function confirmacionConcurrente(acuerdo, prodNum) {
  const saldoAntes = Number(saldo(prodNum));
  const a = sesion('ped063_a');
  const b = sesion('ped063_b');
  try {
    const resA = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + confirmar(acuerdo, `'${u(910)}'`) + '\n');
    const pedA = JSON.parse(await resA);
    assert.equal(pedA.resultado, 'confirmado');

    const resB = b.linea();
    resB.catch(() => {});
    b.enviar(actor(2) + confirmar(acuerdo, `'${u(911)}'`) + '\n');

    let bloqueada = false;
    for (let i = 0; i < 30 && !bloqueada; i++) {
      bloqueada =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='ped063_b' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!bloqueada) await esperar(50);
    }
    assert(bloqueada, 'La segunda confirmación simultánea debe serializarse');

    a.enviar('COMMIT;\n');
    a.cerrar();
    const pedB = JSON.parse(await resB);
    b.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert.equal(pedB.id_pedido, pedA.id_pedido);
    assert.equal(pedB.resultado, 'existente');
    assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido WHERE id_producto='${p(prodNum)}';`), '1');
    assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(prodNum)}' AND tipo='reserva';`), '1');
    assert.equal(Number(saldo(prodNum)), saldoAntes - 2);
    return pedA.id_pedido;
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  let convMixta;
  prepararEntorno((conv) => {
    convMixta = conv;
  });

  // Sembrar línea base equivalente a remoto (68 migraciones, rol postgres propietario, controles activos, FASE073=t, ORG03=f, Cron).
  const csvRaw = readFileSync('agents/resultados_fase0752_d.csv', 'utf8');
  const fila01 = csvRaw.split(/\r?\n/).find((l) => l.startsWith('01_migraciones_completas,'));
  const migraciones64 = JSON.parse(parseCsvLine(fila01)[3]).migraciones;
  const todas68 = [
    ...migraciones64,
    { version: '20261219000001', name: 'fase073_tipos_agricolas_relojes' },
    { version: '20261219000002', name: 'org03_ofertas_aprovechamiento_organico' },
    { version: '20261219000003', name: 'org04_chat_consultas_organicas' },
    { version: '20261220045051', name: 'comp01_contraofertas_versionadas' },
  ];

  archivo('agents/organico06_02_comp01_recuperada.sql');
  sql(`
    DO $$ BEGIN
      IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'postgres') THEN
        CREATE ROLE postgres SUPERUSER;
      END IF;
    END $$;
    ALTER FUNCTION private.agro_motivo_confirmacion(
      private.negociaciones_comerciales, private.propuestas_comerciales,
      public.productos, text, public.movimientos_inventario
    ) OWNER TO postgres;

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
    INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES
    ${todas68.map((r) => `('${r.version}','${r.name}')`).join(',\n')};
  `);
  leer(2, `SELECT public.agro_ajustar_inventario_libre('${p(5)}', 10, 'Reposición test', gen_random_uuid());`);

  // Crear acuerdo v2 aceptado ANTES del despliegue para reproducir el bloqueo actual.
  const v2Pre = operarV1(3, 'crear', p(8), 901, 2, 'unidad', 3.125);
  const v2P2 = responderV2(2, 'contraofertar', v2Pre.id_negociacion, v2Pre.id_propuesta, 1, 902, 2, 2.8);
  const v2PreAcc = responderV2(3, 'aceptar', v2Pre.id_negociacion, v2P2.id_propuesta, 2, 903);
  falla(actor(2) + confirmar(v2PreAcc, `'${u(904)}'`), 'acuerdo_no_vigente');

  // 1. Inspección previa READ ONLY.
  const preMap = parseBloques(sql(readFileSync(prePath, 'utf8')));
  assert.equal(preMap.get('00_RESUMEN_GLOBAL').ok, true, JSON.stringify([...preMap.entries()]));
  assert.equal(preMap.get('00_RESUMEN_GLOBAL').detalle.dictamen, 'OK_PREVIA_PED01');
  assert.equal(preMap.get('01_migraciones_68').ok, true);
  assert.equal(preMap.get('02_funcion_ped01_previa').ok, true);
  assert.equal(preMap.get('03_rpcs_comp01').ok, true);
  assert.equal(preMap.get('04_acuerdos_contraofertas').detalle.v2_aceptadas_sin_pedido, 1);
  assert.equal(preMap.get('06_controles_estado').ok, true);
  console.log('1. Inspección previa READ ONLY y reproducción previa v2 OK.');

  // 2. Rechazo ante precondición inválida (rollback de simulación sin tocar DB).
  const migSrc = readFileSync(mig69Path, 'utf8');
  falla(
    `BEGIN;\nALTER FUNCTION private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario) RENAME TO agro_motivo_confirmacion_tmp;\n` +
      migSrc.replace(/^BEGIN;/m, '').replace(/COMMIT;\s*$/m, '') +
      `\nROLLBACK;`,
    '55000',
  );
  // También falla si comp01_responder_versionado cambia o falta: comprobado por preflight 55000 en la migración.
  console.log('2. Rechazo ante precondiciones incorrectas (SQLSTATE 55000) OK.');

  // 3. Instalación formal de la migración 69 + anti-reaplicación + registro idempotente + postcheck READ ONLY.
  archivo(mig69Path);
  falla(migSrc, '55000');

  // Postcheck antes del registro detecta PENDIENTE_REGISTRO pero función OK.
  const postAntesReg = parseBloques(sql(readFileSync(postPath, 'utf8')));
  assert.equal(postAntesReg.get('01_funcion_ped01_actualizada').ok, true);
  assert.equal(postAntesReg.get('02_migracion_69_registrada').detalle.estado_registro, 'PENDIENTE_REGISTRO');

  // Registro idempotente (2 ejecuciones).
  archivo(regPath);
  archivo(regPath);

  const postDespuesReg = parseBloques(sql(readFileSync(postPath, 'utf8')));
  assert.equal(postDespuesReg.get('00_RESUMEN_GLOBAL').ok, true);
  assert.equal(postDespuesReg.get('00_RESUMEN_GLOBAL').detalle.dictamen, 'OK_POST_PED01');
  assert.equal(postDespuesReg.get('02_migracion_69_registrada').detalle.estado_registro, 'REGISTRADA_69');
  assert.equal(postDespuesReg.get('02_migracion_69_registrada').detalle.h_actual, 'e6b6c344a8249eff07755ae64296166d');
  console.log('3. Instalación 20261220050000, anti-reaplicación, registro idempotente (69) y postcheck READ ONLY OK.');

  // 4. Confirmación v2 concurrente (acuerdo previamente bloqueado), reserva única, v3 idempotente, v1 y compatibilidad APK antiguo.
  process.env.AGRO_PG_DB = sql('SELECT current_database();');
  const pedV2 = await confirmacionConcurrente(v2PreAcc, 8);
  verificarLecturaPedido(pedV2);
  assert.equal(sql(`SELECT version_propuesta || '|' || monto_total FROM public.pedidos WHERE id_pedido='${pedV2}';`), '2|5.60');

  const v3c = operarV1(3, 'crear', p(5), 920, 1, 'unidad', 3.125);
  const v3p2 = responderV2(2, 'contraofertar', v3c.id_negociacion, v3c.id_propuesta, 1, 921, 3, 2.95);
  const v3p3 = responderV2(3, 'contraofertar', v3c.id_negociacion, v3p2.id_propuesta, 2, 922, 2, 3.0);
  const v3Acc = responderV2(2, 'aceptar', v3c.id_negociacion, v3p3.id_propuesta, 3, 923);
  const pedV3a = leer(2, confirmar(v3Acc, `'${u(924)}'`));
  const pedV3b = leer(2, confirmar(v3Acc, `'${u(924)}'`));
  assert.equal(pedV3a.resultado, 'confirmado');
  assert.equal(pedV3a.id_pedido, pedV3b.id_pedido);

  // Regresión v1 + rechazo limpio en comp01_operar para APK antiguo sobre propuesta v2 pendiente.
  const v1c = operarV1(3, 'crear', p(5), 930, 1, 'unidad', 3.125);
  const v1Acc = responderV2(2, 'aceptar', v1c.id_negociacion, v1c.id_propuesta, 1, 931);
  assert.equal(leer(2, confirmar(v1Acc, `'${u(932)}'`)).resultado, 'confirmado');

  const v2Apk = operarV1(3, 'crear', p(5), 940, 1, 'unidad', 3.125);
  responderV2(2, 'contraofertar', v2Apk.id_negociacion, v2Apk.id_propuesta, 1, 941, 1, 2.5);
  falla(actor(3) + `SELECT public.comp01_operar('cancelar','${v2Apk.id_negociacion}','${u(942)}');`, 'Actualiza AGRO\\+');
  falla(actor(2) + `SELECT public.comp01_operar('aceptar','${v2Apk.id_negociacion}','${u(943)}');`, 'Actualiza AGRO\\+');
  console.log('4. Confirmación v2 concurrente, v3 idempotente, v1 y compatibilidad APK antiguo OK.');

  // 5. Aislamiento orgánico + conservación de FASE073=true / ORG03=false.
  sql(`UPDATE private.org03_control SET habilitada = true WHERE id IS TRUE;`);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(950)}',0,3.0);`);
  assert.equal(leer(2, ofrecer(41, 951, 1, true)).activa, true);
  sql(actor(1) + consultarOrganico(952, 41, 1));
  sql(actor(2) + responderContacto(952, true));
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(41)}','${u(953)}',1,'lb',3.75);`, '23514');
  assert.equal(sql(`SELECT count(*) FROM public.pedidos p JOIN public.detalles_pedido d USING(id_pedido) WHERE d.id_producto='${p(41)}';`), '0');
  sql(`UPDATE private.org03_control SET habilitada = false WHERE id IS TRUE;`);
  assert.equal(sql(`SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;`), 't|f');
  console.log('5. Aislamiento orgánico y conservación FASE073=t / ORG03=f OK.');

  // 6. Reversión controlada con evaluación de pedidos v >= 2 posteriores y rechazo tras revertir.
  falla(readFileSync(revPath, 'utf8'), '55000');
  const revExec = readFileSync(revPath, 'utf8').replace(
    "confirmacion CONSTANT text := 'PENDIENTE';",
    "confirmacion CONSTANT text := 'REVERTIR_SOLO_PED01_COMP01';",
  );
  const revOut = sql(revExec);
  const lastRev = revOut.trim().split('\n').pop();
  const [pedV2Exist, pedV2Abiertos, f073Rev, org03Rev] = lastRev.split('|');
  assert(Number(pedV2Exist) >= 2 && Number(pedV2Abiertos) >= 2);
  assert.equal(f073Rev, 't');
  assert.equal(org03Rev, 'f');
  // Los pedidos existentes siguen válidos; una nueva confirmación v2 vuelve a quedar bloqueada con acuerdo_no_vigente.
  const v2TrasRev = operarV1(3, 'crear', p(5), 960, 1, 'unidad', 3.125);
  const v2pRev = responderV2(2, 'contraofertar', v2TrasRev.id_negociacion, v2TrasRev.id_propuesta, 1, 961, 1, 2.5);
  const v2AccRev = responderV2(3, 'aceptar', v2TrasRev.id_negociacion, v2pRev.id_propuesta, 2, 962);
  falla(actor(2) + confirmar(v2AccRev, `'${u(963)}'`), 'acuerdo_no_vigente');
  falla(revExec, '55000');
  console.log('6. Reversión controlada, evaluación de pedidos v >= 2 y bloqueo posterior OK.');

  // 7. Verificar futura regla exacta de 69 migraciones (sin modificar archivos ORG-06 actuales).
  const check69 = `
    SELECT count(*) = 69 AND count(DISTINCT version::text) = 69
      AND max(version::text) = '20261220050000'
      AND count(*) FILTER (WHERE version::text <= '20261220045051') = 68
      AND pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)
        FILTER (WHERE version::text <= '20261220045051')) = '8b262902c2ef9c8b22c898818c83bfdd'
      AND count(*) FILTER (WHERE (version::text, COALESCE(name::text, '')) = ('20261220050000', 'ped01_compatibilidad_contraofertas_comp01')) = 1
      AND pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)) = 'e6b6c344a8249eff07755ae64296166d'
    FROM supabase_migrations.schema_migrations
  `;
  assert.equal(sql(check69), 't');
  sql(`INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ('20261220051000', 'extra');`);
  assert.equal(sql(check69), 'f');
  console.log('7. Regla futura exacta de 69 migraciones (h69=e6b6c344...) positiva y negativa OK.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
