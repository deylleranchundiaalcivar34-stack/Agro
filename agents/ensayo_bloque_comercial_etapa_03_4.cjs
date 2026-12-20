const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { PGlite } = require(process.argv[2] || '@electric-sql/pglite');
const { esquema, prepareNegotiationFixture } = require('../test/inventory_base_pglite.cjs');
const { cierreB1, cierreC, generarLote, seccionesLote, tablasTruncate } =
  require('./lotes_despliegue_qa_03.cjs');

// El ensayo reproduce la cadena comercial previa a los contratos can?nicos.
const migrations = join(__dirname, '..', 'supabase', 'historico_no_ejecutar', 'int-04.1');
const read = (name) => readFileSync(join(migrations, name), 'utf8');
const files = [
  '20261205000000_negociacion_comercial.sql',
  '20261205000001_ventas_externas.sql',
  '20261205000002_compra_directa.sql',
  '20261205000003_negociacion_condiciones.sql',
  '20261206000000_endurecer_firmas_comerciales.sql',
];

const buyer = '10000000-0000-0000-0000-000000000004';
const seller = '10000000-0000-0000-0000-000000000001';
const product = '40000000-0000-0000-0000-000000000001';
const chat = '40000000-0000-0000-0000-000000000002';
const key = '40000000-0000-0000-0000-000000000003';

// El recibo se crea antes del endurecimiento para comprobar la compatibilidad en el corte.
const existingReceipt = (asAuthenticated = true) => `
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES ('${product}','${seller}',1,'kg',5,true,2);
  INSERT INTO public.chats_negociacion VALUES ('${chat}','${product}','${buyer}');
  ${asAuthenticated ? 'SET LOCAL ROLE authenticated;' : ''}
  SELECT set_config('request.jwt.claim.sub','${buyer}',true);
  SELECT public.agro_solicitar_compra_directa('${product}','${chat}',1,2,'${key}') AS recibo_legado;
  ${asAuthenticated ? 'RESET ROLE;' : ''}
`;

// Un fallo en el último archivo debe revertir también objetos y datos de los primeros.
const unexpectedOverload = `
  CREATE FUNCTION public.agro_aceptar_propuesta(uuid) RETURNS jsonb
    LANGUAGE sql AS $$ SELECT NULL::jsonb $$;
`;

function body(name) {
  const sql = read(name).trim();
  assert.match(sql, /^BEGIN;[\s\S]*COMMIT;$/);
  const result = sql.replace(/^BEGIN;\s*/, '').replace(/\s*COMMIT;$/, '');
  assert.doesNotMatch(result, /^\s*(BEGIN;|COMMIT;|ROLLBACK;)\s*$/m);
  return result;
}

function bundle(extra = '') {
  const sections = files.map(body);
  const hardening = sections.pop();
  return ['BEGIN;', ...sections, existingReceipt(), extra, hardening, 'COMMIT;'].join('\n');
}

async function snapshot(db) {
  const { rows: [result] } = await db.query(`
    SELECT
      (SELECT count(*)::int FROM public.productos) AS productos,
      (SELECT count(*)::int FROM public.chats_negociacion) AS chats,
      (SELECT count(*)::int FROM public.movimientos_inventario) AS movimientos,
      (SELECT count(*)::int FROM private.agro_inventario_corte) AS aperturas,
      (SELECT coalesce(jsonb_agg(conname ORDER BY conname),'[]'::jsonb)
        FROM pg_constraint WHERE conrelid='public.movimientos_inventario'::regclass) AS restricciones,
      (SELECT coalesce(jsonb_agg(pg_get_function_identity_arguments(p.oid) || ' ' || proname
          ORDER BY proname, pg_get_function_identity_arguments(p.oid)),'[]'::jsonb)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname IN ('public','private') AND proname LIKE 'agro_%') AS firmas,
      pg_get_functiondef('public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)'::regprocedure) AS historial_v1,
      to_regclass('private.eventos_negociacion') IS NULL AS sin_eventos,
      to_regclass('private.negociaciones_comerciales') IS NULL AS sin_negociaciones,
      to_regclass('private.propuestas_comerciales') IS NULL AS sin_propuestas,
      to_regclass('private.ventas_externas') IS NULL AS sin_ventas
  `);
  return result;
}

async function main() {
  const db = new PGlite();
  try {
    await db.exec(esquema);
    await db.exec('ALTER TABLE public.productos ADD COLUMN precio_unitario numeric(10,2) NOT NULL DEFAULT 1;');
    await prepareNegotiationFixture(db);
    for (const name of [
      '20261204000000_base_inventario.sql',
      '20261204000001_historial_inventario.sql',
      '20261204000002_recibo_inventario.sql',
    ]) {
      await db.exec(read(name));
    }
    const before = await snapshot(db);
    await assert.rejects(db.exec(bundle(unexpectedOverload)), {
      code: '42501',
      message: 'Hay una sobrecarga comercial sin revisar.',
    });
    await db.exec('ROLLBACK');
    assert.deepEqual(await snapshot(db), before);
    console.log('APROBADO: el fallo de endurecimiento revirtió tablas, firmas, restricciones y datos del lote.');

    const result = await db.exec(bundle());
    const legacy = result.flatMap((entry) => entry.rows).find((row) => row.recibo_legado).recibo_legado;
    const { rows: [acl] } = await db.query(`
      SELECT count(*)::int AS legadas,
        bool_and(NOT has_function_privilege('authenticated',p.oid,'EXECUTE')
          AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
          AND NOT has_function_privilege('service_role',p.oid,'EXECUTE')
          AND NOT has_function_privilege('agro_direct_sale_executor',p.oid,'EXECUTE')) AS denegadas
      FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public'
        AND p.proname IN ('agro_solicitar_compra_directa','agro_crear_negociacion','agro_crear_contraoferta',
          'agro_aceptar_propuesta','agro_rechazar_propuesta','agro_cancelar_negociacion')
    `);
    assert.deepEqual(acl, { legadas: 6, denegadas: true });
    await db.exec(`
      SET ROLE authenticated;
      SELECT set_config('request.jwt.claim.sub','${buyer}',false);
    `);
    const { rows: [receipt] } = await db.query(`
      SELECT public.agro_consultar_recibo_comercial('crear_directa','${product}','${chat}','${key}',
        'kg','venta directa',p_cantidad=>1,p_precio=>2) AS dato
    `);
    assert.deepEqual(receipt.dato, { estado: 'confirmado', recibo: legacy });
    const { rows: [newOffer] } = await db.query(`
      SELECT public.agro_operar_negociacion_v2('crear','${product}','${chat}',gen_random_uuid(),
        'kg','venta directa',p_cantidad=>1,p_precio=>2.1234) AS propuesta
    `);
    assert.equal(newOffer.propuesta.estado, 'pendiente');
    await db.exec('RESET ROLE');
    const { rows: [final] } = await db.query(`
      SELECT (SELECT count(*)::int FROM private.eventos_negociacion) AS eventos,
        (SELECT count(*)::int FROM public.pedidos) AS pedidos,
        (SELECT count(*)::int FROM public.movimientos_inventario) AS movimientos,
        (SELECT cantidad_disponible::int FROM public.productos WHERE id_producto='${product}') AS stock
    `);
    assert.deepEqual(final, { eventos: 2, pedidos: 0, movimientos: 0, stock: 5 });
    console.log('APROBADO: lote único, seis firmas cerradas y V2 operativo con recibo previo intacto.');
  } finally {
    await db.close();
  }
}

// Simula al instalador no superusuario de H2 sin otorgarle membresía del ejecutor.
async function ensayoQa03() {
  const db = new PGlite();
  try {
    await db.exec(esquema);
    await db.exec('ALTER TABLE public.productos ADD COLUMN precio_unitario numeric(10,2) NOT NULL DEFAULT 1;');
    await prepareNegotiationFixture(db);
    await db.exec(`
      CREATE ROLE qa03_instalador NOSUPERUSER BYPASSRLS;
      CREATE ROLE qa03_alcanzable;
      GRANT authenticated TO qa03_instalador WITH SET TRUE, INHERIT FALSE;
      GRANT qa03_alcanzable TO authenticated WITH SET TRUE, INHERIT FALSE;
      GRANT USAGE ON SCHEMA auth TO qa03_instalador, agro_direct_sale_executor;
      GRANT USAGE, CREATE ON SCHEMA public, private, agro_direct_sale_private TO qa03_instalador;
      ALTER TABLE public.productos OWNER TO qa03_instalador;
      ALTER TABLE public.solicitudes_contacto OWNER TO qa03_instalador;
      ALTER TABLE public.chats_negociacion OWNER TO qa03_instalador;
      GRANT SELECT ON public.usuarios, public.fases_comercializacion TO qa03_instalador;
      GRANT REFERENCES (id_usuario) ON public.usuarios TO qa03_instalador;
      GRANT SELECT, UPDATE (id_fase_actual) ON public.productos TO agro_direct_sale_executor;
      CREATE POLICY qa03_lectura_fase ON public.productos FOR SELECT TO agro_direct_sale_executor USING (true);
      CREATE POLICY qa03_escritura_fase ON public.productos FOR UPDATE TO agro_direct_sale_executor
        USING (true) WITH CHECK (true);
      CREATE FUNCTION public.qa03_transicion(uuid) RETURNS void
        LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $fn$
          UPDATE public.productos SET id_fase_actual = 1 WHERE id_producto = $1
        $fn$;
      ALTER FUNCTION public.qa03_transicion(uuid) OWNER TO agro_direct_sale_executor;
      REVOKE EXECUTE ON FUNCTION public.qa03_transicion(uuid) FROM PUBLIC, anon, service_role;
      GRANT EXECUTE ON FUNCTION public.qa03_transicion(uuid) TO authenticated;
      CREATE FUNCTION private.qa03_trigger_previo() RETURNS trigger LANGUAGE plpgsql AS $fn$
        BEGIN RETURN NEW; END;
      $fn$;
      CREATE TRIGGER qa03_trigger_previo BEFORE UPDATE ON public.productos
        FOR EACH ROW EXECUTE FUNCTION private.qa03_trigger_previo();
      SET SESSION AUTHORIZATION qa03_instalador;
      ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon,authenticated,service_role;
      ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon,authenticated,service_role,qa03_alcanzable;
    `);
    const { rows: [instalador] } = await db.query(`
      SELECT current_user = session_user AS mismo,
        pg_has_role(current_user, 'agro_direct_sale_executor', 'SET') AS asume,
        pg_has_role(current_user, 'agro_direct_sale_executor', 'USAGE') AS hereda
    `);
    assert.deepEqual(instalador, { mismo: true, asume: false, hereda: false });
    const b1 = generarLote('b1', true);
    await assert.rejects(db.exec(b1), { code: '42501' });
    await db.exec('ROLLBACK');
    const { rows: [reversionB1] } = await db.query(`
      SELECT to_regclass('public.movimientos_inventario') IS NULL AS sin_libro,
        EXISTS (SELECT FROM pg_constraint WHERE conname = 'productos_cantidad_disponible_positiva') AS check_original
    `);
    assert.deepEqual(reversionB1, { sin_libro: true, check_original: true });
    await db.exec('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM qa03_alcanzable;');
    await db.exec(b1);
    await db.exec(generarLote('b2', true));
    await db.exec(generarLote('b3', true));

    // Ejecuta el UPDATE de fase desde una función definidora del rol dedicado.
    await db.exec(`
      INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,
        cantidad_disponible,estado_publicacion) VALUES ('${product}','${seller}',2,'kg',5,true);
      SET ROLE authenticated;
      SELECT set_config('request.jwt.claim.sub','${seller}',false);
      SELECT public.qa03_transicion('${product}');
    `);
    const { rows: [inventario] } = await db.query(`
      SELECT public.agro_consultar_inventario('${product}') AS dato
    `);
    assert.equal(inventario.dato.incorporado, false);
    assert.equal(inventario.dato.cantidad_disponible, 5);
    await db.exec(`RESET ROLE; DELETE FROM public.productos WHERE id_producto='${product}';`);
    console.log('QA.3 B1–B3: instalador sin SET del ejecutor, ACL indirecta rechazada, lecturas y transición con corte vacío.');

    const { secciones, fuentes } = seccionesLote('c');
    assert.equal(fuentes.length, 5);
    // Inserta un recibo sintético entre C4 y C5 solo en el arnés.
    const hardening = secciones.findIndex((sql) => sql.includes('Hay una sobrecarga comercial sin revisar.'));
    assert(hardening > 0);
    const before = await snapshot(db);
    const c = [...secciones];
    c.splice(hardening, 0, existingReceipt(false));
    const falloFinal = [...c];
    falloFinal.splice(-1, 0, `GRANT EXECUTE ON FUNCTION ${cierreC[0]} TO qa03_alcanzable;`);
    await assert.rejects(db.exec(['BEGIN;', ...falloFinal, 'COMMIT;'].join('\n')), { code: '42501' });
    await db.exec('ROLLBACK');
    assert.deepEqual(await snapshot(db), before);

    // Ensaya el lote cerrado tal como se emite, primero sin conservar cambios.
    await db.exec(generarLote('c'));
    assert.deepEqual(await snapshot(db), before);
    const result = await db.exec(['BEGIN;', ...c, 'COMMIT;'].join('\n'));
    const previo = result.flatMap((r) => r.rows).find((row) => row.recibo_legado).recibo_legado;
    await db.exec(`SET ROLE authenticated;
      SELECT set_config('request.jwt.claim.sub','${buyer}',false);`);
    const { rows: [lectura] } = await db.query(`
      SELECT public.agro_consultar_recibo_comercial('crear_directa','${product}','${chat}','${key}',
        'kg','venta directa',p_cantidad=>1,p_precio=>2) AS dato,
        NOT EXISTS (
          SELECT FROM unnest($1::regprocedure[]) AS firmas(firma)
          WHERE has_function_privilege(current_user, firma, 'EXECUTE')
        ) AS escritores_cerrados
    `, [[...cierreB1, ...cierreC]]);
    assert.deepEqual(lectura, { dato: { estado: 'confirmado', recibo: previo }, escritores_cerrados: true });
    console.log('QA.3 C: fallo de cierre revierte el lote, recibo anterior recuperable y escritores cerrados.');
  } finally {
    await db.close();
  }
}

// Comprueba el cambio de metadatos sin ejecutar TRUNCATE.
async function ensayoTruncate() {
  const db = new PGlite();
  try {
    await db.exec(`
      CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role; CREATE ROLE qa03_delegado;
      GRANT qa03_delegado TO anon WITH SET TRUE, INHERIT FALSE;
      ${tablasTruncate.map((tabla) => `CREATE TABLE ${tabla}(id int);`).join('\n')}
      GRANT SELECT, TRUNCATE ON TABLE ${tablasTruncate.join(', ')} TO anon, authenticated, service_role;
      GRANT TRUNCATE ON TABLE ${tablasTruncate.at(-1)} TO qa03_delegado;
    `);
    const lote = generarLote('truncate', true);
    await assert.rejects(db.exec(lote), { code: '42501' });
    await db.exec('ROLLBACK');
    const verificar = async (esperado) => {
      const { rows } = await db.query(`
        SELECT has_table_privilege('anon', tabla, 'TRUNCATE') AS anon,
          has_table_privilege('authenticated', tabla, 'TRUNCATE') AS auth,
          has_table_privilege('service_role', tabla, 'TRUNCATE') AS interno,
          has_table_privilege('anon', tabla, 'SELECT') AS select_conservado
        FROM unnest($1::regclass[]) AS objetos(tabla)
      `, [tablasTruncate]);
      assert.equal(rows.length, 15);
      assert(rows.every((r) => r.anon === esperado && r.auth === esperado && r.interno && r.select_conservado));
    };
    await verificar(true);
    await db.exec(`REVOKE TRUNCATE ON TABLE ${tablasTruncate.at(-1)} FROM qa03_delegado;`);
    await db.exec(lote);
    await verificar(false);
    console.log('QA.3 TRUNCATE: rechazo por SET ROLE y retiro acotado con otras concesiones intactas.');
  } finally {
    await db.close();
  }
}

main().then(ensayoQa03).then(ensayoTruncate).catch((error) => {
  console.error(error.code, error.message, error.where);
  process.exitCode = 1;
});
