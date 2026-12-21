// Validación local integral de 20261220045051_comp01_contraofertas_versionadas (ORG-06.2)
// sobre PostgreSQL 17 temporal junto con FASE-07.3, ORG-03, ORG-04, PED-01, NEG-01, Inventario y Chat.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const crypto = require('node:crypto');
const { sql, archivo, falla, actor, p, u, s, envio, respuesta } = require('./pruebas_chat03_local.cjs');
const { hoy, leer: evaluar, de, bloqueado } = require('./pruebas_fase021_local.cjs');
const { confirmar, saldo, verificarLecturaPedido } = require('./pruebas_ped01_local.cjs');
const { claims, prepararEntorno, consultarOrganico, responder: responderContacto, ofrecer } =
  require('./pruebas_fase0753_c_local.cjs');
const jwtClaims =
  typeof claims === 'function'
    ? claims
    : (n) => actor(n) + `SET request.jwt.claims='{"sub":"${u(n)}"}';\n`;

const csvPath = 'agents/organico06_02_recuperar_comp01_resultado.csv';
const compSqlPath = 'agents/organico06_02_comp01_recuperada.sql';
const expectedBytes = 15104;
const expectedSha = '812f9034aa55e418067a313590df735040f07f755ab59f8f3eb5eb056749ab77';

function parseCsv(text) {
  const rows = [];
  let row = [];
  let field = '';
  let inQ = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (inQ) {
      if (c === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i++;
        } else {
          inQ = false;
        }
      } else {
        field += c;
      }
    } else if (c === '"') {
      inQ = true;
    } else if (c === ',') {
      row.push(field);
      field = '';
    } else if (c === '\r') {
      // ignore CR
    } else if (c === '\n') {
      row.push(field);
      rows.push(row);
      row = [];
      field = '';
    } else {
      field += c;
    }
  }
  if (field !== '' || row.length > 0) {
    row.push(field);
    rows.push(row);
  }
  return rows;
}

const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const operarV1 = (n, accion, ref, clave, cant = null, unidad = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_operar('${accion}','${ref}','${u(clave)}',` +
      `${cant === null ? 'NULL' : cant},${unidad === null ? 'NULL' : `'${unidad}'`},${precio === null ? 'NULL' : precio});`,
  );
const responderV2 = (n, accion, neg, prop, ver, clave, cant = null, precio = null) =>
  leer(
    n,
    `SELECT public.comp01_responder_versionado('${accion}','${neg}','${prop}',${ver},'${u(clave)}',` +
      `${cant === null ? 'NULL' : cant},${precio === null ? 'NULL' : precio});`,
  );
const listarV1 = (n, conv) => leer(n, `SELECT public.comp01_listar('${conv}');`);
const listarV2 = (n, conv) => leer(n, `SELECT public.comp01_listar_versionado('${conv}');`);

function main() {
  // 0. Verificar integridad exacta del CSV y del SQL extraído antes de ejecutar.
  const csvRows = parseCsv(readFileSync(csvPath, 'utf8'));
  const hdr = csvRows[0];
  const csvRecs = csvRows.slice(1).map((r) => Object.fromEntries(hdr.map((k, i) => [k, r[i]])));
  const sqlText = readFileSync(compSqlPath, 'utf8');
  assert.equal(Buffer.byteLength(sqlText, 'utf8'), expectedBytes);
  assert.equal(crypto.createHash('sha256').update(sqlText, 'utf8').digest('hex'), expectedSha);

  // 1. Preparar base completa (CHAT, NEG-01, COMP-01, PED-01, HAB-06.2, FASE-02.1..02.5, FASE-07.3, ORG-03, ORG-04).
  const convMixtaHistorica = prepararEntorno(() => {
    // Asegurar avisos comerciales chat06 exactamente como en producción.
    archivo('supabase/migrations/20261210001320_avisos_comerciales_y_navegacion.sql');
    sql(`
      UPDATE private.agro_operaciones_comerciales SET habilitada=true
      WHERE operacion IN ('inventario','ventas_externas','confirmar_pedidos') AND NOT habilitada;
      INSERT INTO public.productos_referencia(nombre,id_categoria,variedad,fuente,estado)
      VALUES ('Mora',1,NULL,'local','aprobado');
    `);
  });

  // Activar FASE073=true, ORG03=false y asegurar producto 5 en venta directa con libro + precio_unitario = 3.125.
  sql(`
    UPDATE private.fase073_control SET habilitada=true, actualizado_en=statement_timestamp();
    UPDATE public.productos SET id_fase_actual=1, estado_publicacion=true, precio_unitario=3.1250
    WHERE id_producto='${p(5)}';
  `);

  // Instalar literalmente el SQL recuperado de 20261220045051.
  archivo(compSqlPath);
  console.log('1. Preflight, tamaño (15104 B), SHA-256 e instalación literal de COMP-01 versionado OK.');

  // 2. Contrastar firmas, permisos y huellas SHA-256 con filas 02_RUTINA del CSV remoto.
  const csvRutinas = Object.fromEntries(
    csvRecs.filter((r) => r.bloque === '02_RUTINA').map((r) => [r.objeto, JSON.parse(r.detalle)]),
  );
  const localRutinasRows = JSON.parse(
    sql(`
      BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
      SET LOCAL search_path = pg_catalog, pg_temp;
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'firma', n.nspname||'.'||p.proname||'('||pg_catalog.oidvectortypes(p.proargtypes)||')',
        'argumentos', pg_catalog.pg_get_function_arguments(p.oid),
        'retorno', pg_catalog.pg_get_function_result(p.oid),
        'definidor', p.prosecdef,
        'anon', pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'),
        'authenticated', pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'),
        'service_role', pg_catalog.has_function_privilege('service_role', p.oid, 'EXECUTE'),
        'acceso_public', EXISTS (
          SELECT FROM pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
          WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
        ),
        'sha256_cuerpo', pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\\r\\n', E'\\n'), 'UTF8')), 'hex')
      ))
      FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname IN ('public','private') AND p.prokind = 'f'
        AND (p.proname ~ '^(comp01_|neg01_)|contraoferta' OR p.proname IN (
          'agro_motivo_confirmacion','agro_contexto_pedido_valido','agro_confirmar_pedido',
          'agro_negociacion_elegible','agro_contexto_consulta','org04_validar','org03_libre','fase021_evaluar'));
      ROLLBACK;
    `),
  );
  const localRutinas = Object.fromEntries(localRutinasRows.map((r) => [r.firma, r]));
  const diferenciasRutinas = [];
  for (const [firma, rem] of Object.entries(csvRutinas)) {
    const loc = localRutinas[firma];
    assert(loc, `Falta rutina local ${firma}`);
    for (const k of ['argumentos', 'retorno', 'definidor', 'anon', 'authenticated', 'service_role', 'acceso_public', 'sha256_cuerpo']) {
      if (loc[k] !== rem[k]) {
        diferenciasRutinas.push({ firma, campo: k, remoto: rem[k], local: loc[k] });
      }
    }
  }
  assert.deepEqual(
    diferenciasRutinas,
    [],
    `Diferencias inesperadas vs 02_RUTINA remoto: ${JSON.stringify(diferenciasRutinas)}`,
  );
  console.log(`2. Coincidencia exacta (${Object.keys(csvRutinas).length}/${Object.keys(csvRutinas).length} rutinas 02_RUTINA: firma, permisos y sha256_cuerpo) OK.`);

  // Verificar producto 5 elegible en Venta directa antes de pruebas COMP-01.
  // Sembrar comprador secundario 4 y asegurar comprador 3 con rol buyer y productor 2 con rol producer.
  sql(`INSERT INTO public.usuarios(id_usuario, rol, id_tipo_usuario) VALUES('${u(4)}', 'buyer', 2) ON CONFLICT DO NOTHING;`);

  // 3. Caso 1 & 2: creación v1, contraofertas sucesivas v2 (productor) -> v3 (comprador), control de versiones e idempotencia.
  falla(actor(3) + `SELECT public.comp01_operar('crear','${p(5)}','${u(901)}',2,'unidad',99.0);`, 'P0001');
  falla(actor(3) + `SELECT public.comp01_operar('crear','${p(5)}','${u(902)}',999,'unidad',3.125);`, '23514');
  falla(actor(2) + `SELECT public.comp01_operar('crear','${p(5)}','${u(903)}',1,'unidad',3.125);`, '42501');

  const c1 = operarV1(3, 'crear', p(5), 910, 2, 'unidad', 3.125);
  assert.deepEqual([c1.version, c1.estado], [1, 'pendiente']);
  assert.deepEqual(operarV1(3, 'crear', p(5), 910, 2, 'unidad', 3.125), c1); // idempotencia crear

  // Mientras hay negociación pendiente, FASE-07.3 bloquea transición del producto 5.
  bloqueado(evaluar(), 5, 'negociacion_pendiente');

  const salaCompra = c1.id_conversacion;
  const negId = c1.id_negociacion;
  // Autor v1 (comprador 3) no puede aceptar/rechazar/contraofertar su propia v1; tampoco puede un tercero (4).
  falla(actor(3) + `SELECT public.comp01_responder_versionado('aceptar','${negId}','${c1.id_propuesta}',1,'${u(911)}');`, '42501');
  falla(actor(3) + `SELECT public.comp01_responder_versionado('contraofertar','${negId}','${c1.id_propuesta}',1,'${u(912)}',2,2.5);`, '42501');
  falla(actor(4) + `SELECT public.comp01_responder_versionado('aceptar','${negId}','${c1.id_propuesta}',1,'${u(913)}');`, '42501');
  falla(actor(4) + `SELECT public.comp01_listar_versionado('${salaCompra}');`, '42501');

  // Productor 2 contraoferta -> v2 (3 unidades a 2.80).
  const v2 = responderV2(2, 'contraofertar', negId, c1.id_propuesta, 1, 914, 3, 2.8);
  assert.deepEqual([v2.version, v2.estado], [2, 'pendiente']);
  assert.deepEqual(responderV2(2, 'contraofertar', negId, c1.id_propuesta, 1, 914, 3, 2.8), v2); // idempotencia v2
  falla(actor(2) + `SELECT public.comp01_responder_versionado('contraofertar','${negId}','${c1.id_propuesta}',1,'${u(914)}',4,2.8);`, '23505'); // clave incompatible

  // Cliente antiguo (comp01_operar) rechaza v > 1 cleanly.
  falla(actor(3) + `SELECT public.comp01_operar('cancelar','${negId}','${u(915)}');`, 'P0001');
  falla(actor(2) + `SELECT public.comp01_operar('aceptar','${negId}','${u(916)}');`, 'P0001');

  // Rechazo de versión/propuesta obsoleta (v1 ya sustituida).
  falla(actor(3) + `SELECT public.comp01_responder_versionado('aceptar','${negId}','${c1.id_propuesta}',1,'${u(917)}');`, 'P0001');
  falla(actor(3) + `SELECT public.comp01_responder_versionado('aceptar','${negId}','${v2.id_propuesta}',1,'${u(918)}');`, 'P0001');

  // Comprador 3 contraoferta v2 -> v3 (2 unidades a 3.00).
  const v3 = responderV2(3, 'contraofertar', negId, v2.id_propuesta, 2, 919, 2, 3.0);
  assert.deepEqual([v3.version, v3.estado], [3, 'pendiente']);
  // Comprador 3 (autor de v3) sí puede cancelar? Probemos primero listar versionado v1..v3 y luego crear otro flujo para cancelar/rechazar.
  const listaCompleta = listarV2(3, salaCompra);
  const filaActual = listaCompleta.find((x) => x.id_negociacion === negId);
  assert(filaActual, 'Debe listar la negociación versionada recién creada');
  assert.deepEqual(
    filaActual.propuestas.map((x) => [x.version, x.estado, x.cantidad, x.precio_unitario, x.total]),
    [
      [1, 'sustituida', '2', '3.125', '6.25'],
      [2, 'sustituida', '3', '2.8', '8.40'],
      [3, 'pendiente', '2', '3', '6.00'],
    ],
  );
  // Retrocompatibilidad lectura v1 (comp01_listar): proyecta v3 actual sin error.
  const listaLegacy = listarV1(3, salaCompra);
  const filaLegacy = listaLegacy.find((x) => x.id_negociacion === negId);
  assert(filaLegacy);
  assert.equal(filaLegacy.propuestas[0].id_propuesta, v3.id_propuesta);
  console.log('3. Creación, contraofertas v1→v2→v3, idempotencia, obsoletas, bloqueo cliente antiguo y lectura OK.');

  // 4. Caso 3 (aceptar, rechazar, cancelar) + Caso 7 (INCOMPATIBILIDAD PED-01 sobre v > 1 vs compatibilidad v1).
  // 4a. Aceptar v3 (comprador autor -> productor acepta).
  const v3Aceptada = responderV2(2, 'aceptar', negId, v3.id_propuesta, 3, 920);
  assert.deepEqual([v3Aceptada.version, v3Aceptada.estado], [3, 'aceptada']);
  // Verificar notificaciones emitidas por chat06_aviso_comercial (1 crear + v2 + v3 + aceptar = 4).
  assert.equal(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='${negId}' AND referencia_tipo='purchase';`), '4');
  // Verificar qué pasa al intentar confirmar pedido de v3 (precio_publicado con version > 1) en PED-01 actual!
  const consultaPedV3 = leer(2, `SELECT public.agro_consultar_pedido_acuerdo('${negId}');`);
  assert.deepEqual(consultaPedV3.acciones, []);
  assert.equal(consultaPedV3.motivo_confirmacion, 'acuerdo_no_vigente');
  falla(actor(2) + confirmar({ id_negociacion: negId, id_propuesta: v3.id_propuesta, version: 3 }, `'${u(921)}'`), 'acuerdo_no_vigente');

  // 4b. Probar también v2 (contraoferta de productor aceptada por comprador): confirma igualmente el bloqueo en PED-01 actual.
  const negV2Create = operarV1(3, 'crear', p(5), 922, 1, 'unidad', 3.125);
  const negV2P2 = responderV2(2, 'contraofertar', negV2Create.id_negociacion, negV2Create.id_propuesta, 1, 923, 2, 2.9);
  const negV2Accept = responderV2(3, 'aceptar', negV2Create.id_negociacion, negV2P2.id_propuesta, 2, 924);
  assert.equal(negV2Accept.estado, 'aceptada');
  assert.equal(leer(2, `SELECT public.agro_consultar_pedido_acuerdo('${negV2Create.id_negociacion}');`).motivo_confirmacion, 'acuerdo_no_vigente');
  falla(actor(2) + confirmar({ id_negociacion: negV2Create.id_negociacion, id_propuesta: negV2P2.id_propuesta, version: 2 }, `'${u(925)}'`), 'acuerdo_no_vigente');

  // 4c. Cancelar v2 por autor (productor) y rechazar v1 por productor.
  const negCancel = operarV1(3, 'crear', p(5), 926, 1, 'unidad', 3.125);
  const negCancelP2 = responderV2(2, 'contraofertar', negCancel.id_negociacion, negCancel.id_propuesta, 1, 927, 2, 2.75);
  falla(actor(3) + `SELECT public.comp01_responder_versionado('cancelar','${negCancel.id_negociacion}','${negCancelP2.id_propuesta}',2,'${u(928)}');`, '42501');
  assert.equal(responderV2(2, 'cancelar', negCancel.id_negociacion, negCancelP2.id_propuesta, 2, 929).estado, 'cancelada');

  const negRech = operarV1(3, 'crear', p(5), 930, 1, 'unidad', 3.125);
  assert.equal(responderV2(2, 'rechazar', negRech.id_negociacion, negRech.id_propuesta, 1, 931).estado, 'rechazada');

  // Usar p(8) (en venta directa con apertura y 0 pedidos abiertos) para confirmar v1 y verificar reserva única + bloqueos!
  sql(`UPDATE public.productos SET id_fase_actual=1, estado_publicacion=true, precio_unitario=3.1250 WHERE id_producto='${p(8)}';`);
  const saldoP8Antes = Number(saldo(8));
  const c8 = operarV1(3, 'crear', p(8), 932, 2, 'unidad', 3.125);
  const c8Acc = responderV2(2, 'aceptar', c8.id_negociacion, c8.id_propuesta, 1, 933);
  assert.equal(c8Acc.estado, 'aceptada');
  const consultaPedV1 = leer(2, `SELECT public.agro_consultar_pedido_acuerdo('${c8.id_negociacion}');`);
  assert.deepEqual(consultaPedV1.acciones, ['confirmar']);
  const pedRes = leer(2, confirmar(c8Acc, `'${u(934)}'`));
  assert.equal(pedRes.resultado, 'confirmado');
  assert.equal(leer(2, confirmar(c8Acc, `'${u(934)}'`)).id_pedido, pedRes.id_pedido); // idempotente: sin doble descuento
  assert.equal(Number(saldo(8)), saldoP8Antes - 2);
  verificarLecturaPedido(pedRes.id_pedido);
  bloqueado(evaluar(), 8, 'pedido_abierto', 'reserva_abierta');
  assert.equal(sql(`SELECT private.org03_libre('${p(8)}');`), 'f');
  console.log('4. Aceptar/rechazar/cancelar, PED-01 v1 con reserva única, e incompatibilidad confirmada PED-01 con contraoferta v>1 OK.');

  // 5. Casos 8, 9 y 12: Aislamiento ORG-03 / ORG-04 con ORG03=false y ORG03=true, sala mixta y paso posterior a orgánico.
  for (const orgActiva of [false, true]) {
    sql(`UPDATE private.org03_control SET habilitada=${orgActiva}, actualizado_en=statement_timestamp() WHERE id IS TRUE;`);
    if (orgActiva) {
      // Ofrecer lote orgánico histórico 41 y pasar lote 8 (sin reservas abiertas) a orgánico y ofrecerlo también.
      leer(2, `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(940)}',0,2.5);`);
      assert.equal(leer(2, ofrecer(41, 941, 1, true)).activa, true);

      // Verificar que lote orgánico activo 41 rechaza comp01_operar('crear') con comprador 1 y comprador 3.
      falla(actor(1) + `SELECT public.comp01_operar('crear','${p(41)}','${u(943)}',1,'lb',3.75);`, '23514');
      falla(actor(3) + `SELECT public.comp01_operar('crear','${p(41)}','${u(944)}',1,'lb',3.75);`, '23514');

      // Sala mixta: actor 1 envía consulta orgánica sobre 41 en la conversación histórica convMixtaHistorica.
      const salaOrg = sql(actor(1) + consultarOrganico(801, 41, 1.5));
      assert.equal(salaOrg, convMixtaHistorica);
      assert.equal(sql(actor(2) + responderContacto(801, true)), convMixtaHistorica);
      // La solicitud orgánica jamás puede ser operada con comp01_responder_versionado ni neg01 ni agro_confirmar_pedido.
      falla(actor(2) + `SELECT public.comp01_responder_versionado('aceptar','${s(801)}','${s(801)}',1,'${u(945)}');`, '42501');
      falla(actor(1) + `SELECT public.neg01_consultar('${s(801)}');`, '42501');
      assert.equal(
        sql(`SELECT count(*) FROM private.negociaciones_comerciales WHERE id_solicitud='${s(801)}' OR id_producto='${p(41)}';`),
        '0',
      );
      assert.equal(
        sql(`SELECT count(*) FROM public.pedidos p JOIN public.detalles_pedido d USING(id_pedido) WHERE d.id_producto='${p(41)}';`),
        '0',
      );
    } else {
      falla(actor(1) + `SELECT public.comp01_operar('crear','${p(41)}','${u(946)}',1,'lb',3.75);`, '23514');
      assert.equal(sql(`SELECT private.org03_libre('${p(41)}');`), 't');
    }
  }

  // Verificar producto 30: abrir compra COMP-01 v1 en Venta directa, pasar el lote a orgánico y confirmar rechazo 23514 al aceptar/contraofertar/crear.
  const negOrgAntiguo = operarV1(3, 'crear', p(30), 942, 1, 'unidad', 4);
  sql(jwtClaims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,4,'unidad',1,true);
    SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`);
  falla(actor(2) + `SELECT public.comp01_responder_versionado('aceptar','${negOrgAntiguo.id_negociacion}','${negOrgAntiguo.id_propuesta}',1,'${u(947)}');`, '23514');
  falla(actor(2) + `SELECT public.comp01_responder_versionado('contraofertar','${negOrgAntiguo.id_negociacion}','${negOrgAntiguo.id_propuesta}',1,'${u(948)}',1,1);`, '23514');
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(30)}','${u(949)}',1,'unidad',1);`, '23514');
  // El productor aún puede rechazar el acuerdo antiguo para cerrarlo limpiamente sin generar pedido ni reserva.
  assert.equal(responderV2(2, 'rechazar', negOrgAntiguo.id_negociacion, negOrgAntiguo.id_propuesta, 1, 950).estado, 'rechazada');
  sql(`UPDATE private.org03_control SET habilitada=false, actualizado_en=statement_timestamp();`);
  assert.equal(sql(`SELECT count(*) FROM public.solicitudes_contacto WHERE contexto='organico';`), '1');
  assert.equal(sql(`SELECT f.habilitada, o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;`), 't|f');
  console.log('5. Aislamiento total ORG-03 / ORG-04, sala mixta, paso a orgánico y controles FASE073=t / ORG03=f OK.');
}

main();
