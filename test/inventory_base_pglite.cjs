const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { PGlite } = require(process.argv[2] || '@electric-sql/pglite');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

// Esquema mínimo, identidades simuladas y permisos heredados de la aplicación.
const esquema = `
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE ROLE agro_direct_sale_executor;
CREATE SCHEMA auth;
CREATE SCHEMA private;
CREATE SCHEMA agro_direct_sale_private;
GRANT USAGE ON SCHEMA agro_direct_sale_private TO agro_direct_sale_executor;
CREATE TABLE public.usuarios(id_usuario uuid PRIMARY KEY, rol text NOT NULL);
CREATE TABLE public.fases_comercializacion(id_fase integer PRIMARY KEY, nombre_fase text NOT NULL);
INSERT INTO public.fases_comercializacion VALUES (1,'Venta directa'),(2,'Preventa');
INSERT INTO public.usuarios VALUES
 ('10000000-0000-0000-0000-000000000001','producer'),
 ('10000000-0000-0000-0000-000000000002','producer'),
 ('10000000-0000-0000-0000-000000000003','admin');
CREATE TABLE public.productos(
  id_producto uuid PRIMARY KEY,
  id_productor uuid NOT NULL REFERENCES public.usuarios,
  id_fase_actual integer NOT NULL REFERENCES public.fases_comercializacion,
  unidad_medida text,
  cantidad_disponible numeric(10,2) NOT NULL,
  estado_publicacion boolean,
  CONSTRAINT productos_cantidad_disponible_positiva CHECK (cantidad_disponible > 0)
);
CREATE TABLE public.solicitudes_contacto(id_producto uuid, cantidad_solicitada numeric);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $fn$
  SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$fn$;
CREATE FUNCTION private.has_role(text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER AS $fn$
  SELECT EXISTS(SELECT 1 FROM public.usuarios WHERE id_usuario=auth.uid() AND rol=$1);
$fn$;
GRANT USAGE ON SCHEMA auth,private TO authenticated;
GRANT SELECT, UPDATE (cantidad_disponible,unidad_medida) ON public.productos TO authenticated;
ALTER TABLE public.productos ENABLE ROW LEVEL SECURITY;
CREATE POLICY lectura_propia ON public.productos FOR SELECT TO authenticated
  USING (id_productor = auth.uid());
CREATE POLICY edicion_propia ON public.productos FOR UPDATE TO authenticated
  USING (id_productor = auth.uid()) WITH CHECK (id_productor = auth.uid());
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon,authenticated,service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon,authenticated,service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA private GRANT EXECUTE ON FUNCTIONS TO anon,authenticated,service_role;
`;

async function main() {
  const db = new PGlite();
  try {
    await db.exec(esquema);
    const migration = read('supabase/historico_no_ejecutar/int-04.1/20261204000000_base_inventario.sql');
    // Una concesión por otro rol sobre una secuencia debe abortar la instalación.
    await db.exec(`
      CREATE ROLE inventario_privilegio_heredado;
      GRANT inventario_privilegio_heredado TO authenticated;
      ALTER DEFAULT PRIVILEGES IN SCHEMA public
        GRANT USAGE ON SEQUENCES TO inventario_privilegio_heredado;
    `);
    await assert.rejects(db.exec(migration), { code: '42501' });
    await db.exec('ROLLBACK');
    const { rows: [failed] } = await db.query(`
      SELECT to_regclass('public.movimientos_inventario') IS NULL AS revertido
    `);
    assert.equal(failed.revertido, true);
    await db.exec(`
      ALTER DEFAULT PRIVILEGES IN SCHEMA public
        REVOKE USAGE ON SEQUENCES FROM inventario_privilegio_heredado;
    `);
    await db.exec(migration);
    // Las funciones elevadas y el libro se crean con el dueño de la migración.
    const { rows: [permisos] } = await db.query(`
      SELECT count(*)::int AS elevadas,
             bool_and(p.proowner = c.relowner) AS mismo_dueno,
             bool_and('search_path=""' = ANY(p.proconfig)) AS ruta_vacia
      FROM pg_proc p
      CROSS JOIN pg_class c
      WHERE c.oid = 'public.movimientos_inventario'::regclass AND p.prosecdef
        AND p.proname IN ('agro_inventario_proteger_saldo', 'agro_inventario_mover',
          'agro_consultar_inventario', 'agro_registrar_entrada_inventario',
          'agro_ajustar_inventario_libre', 'agro_registrar_perdida_inventario')
    `);
    assert.deepEqual(permisos, { elevadas: 6, mismo_dueno: true, ruta_vacia: true });
    const resultados = await db.exec(read('agents/pruebas_inventario_etapa_02_2_2.sql'));
    const filas = resultados.flatMap((resultado) => resultado.rows);
    assert(filas.some((fila) => fila.resultado?.includes('superadas')));

    // La consulta posterior verifica que el rollback ya cerró la transacción.
    const { rows: [estado] } = await db.query(`
      SELECT (SELECT count(*) FROM public.productos)::int AS productos,
             (SELECT count(*) FROM public.movimientos_inventario)::int AS movimientos,
             to_regprocedure('private.inventario_prueba_fallo()') IS NULL AS sin_funcion_prueba
    `);
    assert.deepEqual(estado, { productos: 0, movimientos: 0, sin_funcion_prueba: true });
    await testCommercialPhases(db);
    await testInventoryHistory(db);
    await testNegotiation(db);
    await testExternalSales(db);
    await testDirectPurchase(db);
    await db.exec(read('supabase/historico_no_ejecutar/int-04.1/20261205000003_negociacion_condiciones.sql'));
    const conditions = await db.exec(read('agents/pruebas_negociacion_condiciones_etapa_03_3_4.sql'));
    assert(conditions.some(({ rows }) => rows.some((row) => row.resultado === 'Condiciones comerciales superadas')));
    console.log('PGlite: condiciones comerciales confirmadas y recibos compatibles.');
    await db.exec(`
      GRANT EXECUTE ON FUNCTION public.agro_crear_negociacion(uuid,numeric,text,numeric,text,uuid)
        TO PUBLIC, negociacion_heredada;
      GRANT EXECUTE ON FUNCTION private.agro_negociacion_escribir_v2(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid,uuid)
        TO negociacion_heredada;
    `);
    await db.exec(read('supabase/historico_no_ejecutar/int-04.1/20261206000000_endurecer_firmas_comerciales.sql'));
    const hybrid = await db.exec(read('agents/pruebas_integracion_hibrida_etapa_03_3_5.sql'));
    assert(hybrid.some(({ rows }) => rows.some((row) => row.resultado === 'Integración híbrida superada')));
    const { rows: [afterHybrid] } = await db.query(`
      SELECT (SELECT count(*) FROM private.eventos_negociacion)::int AS eventos,
        (SELECT count(*) FROM private.ventas_externas)::int AS ventas,
        (SELECT count(*) FROM public.movimientos_inventario)::int AS movimientos
    `);
    assert.deepEqual(afterHybrid, { eventos: 0, ventas: 0, movimientos: 0 });
    console.log('PGlite: integración híbrida, permisos efectivos y recuperación de solo lectura.');
    console.log('PGlite: matriz de inventario y comprobación posterior al ROLLBACK superadas.');
  } finally {
    await db.close();
  }
}

// Verifica instalación, permisos efectivos y lectura reversible del historial.
async function testInventoryHistory(db) {
  const migration = read('supabase/historico_no_ejecutar/int-04.1/20261204000001_historial_inventario.sql');
  const receipts = read('supabase/historico_no_ejecutar/int-04.1/20261204000002_recibo_inventario.sql');
  await db.exec(`
    GRANT inventario_privilegio_heredado TO anon;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public
      GRANT EXECUTE ON FUNCTIONS TO inventario_privilegio_heredado;
  `);
  await assert.rejects(db.exec(migration), { code: '42501' });
  await db.exec('ROLLBACK');
  await assert.rejects(db.exec(receipts), { code: '42501' });
  await db.exec(`ROLLBACK;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public
      REVOKE EXECUTE ON FUNCTIONS FROM inventario_privilegio_heredado;
  `);
  await db.exec(migration);
  await db.exec(receipts);
  const { rows: [security] } = await db.query(`
    SELECT prosecdef AND 'search_path=""' = ANY(proconfig)
      AND proowner = (SELECT relowner FROM pg_class
        WHERE oid = 'public.movimientos_inventario'::regclass) AS protegido
    FROM pg_proc WHERE proname = 'agro_listar_movimientos_inventario'
  `);
  assert.equal(security.protegido, true);
  const result = await db.exec(read('agents/pruebas_inventario_etapa_02_3.sql'));
  assert(result.some(({ rows }) => rows.some((row) => row.resultado === 'Historial superado')));
  const verification = await db.exec(read('agents/pruebas_inventario_etapa_02_4.sql'));
  assert(verification.some(({ rows }) => rows.some((row) => row.resultado === 'Recibos superados')));
  const { rows: [state] } = await db.query(`
    SELECT NOT EXISTS (SELECT 1 FROM public.movimientos_inventario)
       AND NOT EXISTS (SELECT 1 FROM public.productos) AS revertido
  `);
  assert.equal(state.revertido, true);
  console.log('PGlite: historial, ACL heredadas y ROLLBACK superados.');
}

// Instala los cuerpos históricos exactos sobre catálogos y roles sintéticos.
async function testCommercialPhases(db) {
  await db.exec(`
    INSERT INTO public.fases_comercializacion VALUES
      (3,'Canales alternativos'),(4,'Aprovechamiento orgánico');
    ALTER TABLE public.productos ADD COLUMN precio_unitario numeric DEFAULT 1;
    ALTER TABLE public.productos ADD COLUMN recomendacion text DEFAULT 'compostaje';
    ALTER TABLE public.usuarios ADD COLUMN id_tipo_usuario integer DEFAULT 2;
    CREATE TABLE public.tipos_usuario(id_tipo_usuario integer, nombre_tipo text);
    INSERT INTO public.tipos_usuario VALUES (2,'producer');
    CREATE TABLE public.historial_fases_producto(
      id_historial uuid DEFAULT gen_random_uuid(), id_producto uuid, id_fase_nueva integer
    );
    CREATE FUNCTION agro_direct_sale_private.jwt_user_id()
      RETURNS uuid LANGUAGE sql AS 'SELECT auth.uid()';
    GRANT USAGE ON SCHEMA agro_direct_sale_private,auth TO agro_direct_sale_executor;
    GRANT SELECT ON public.productos,public.usuarios,public.tipos_usuario,
      public.fases_comercializacion,public.historial_fases_producto TO agro_direct_sale_executor;
    GRANT INSERT ON public.historial_fases_producto TO agro_direct_sale_executor;
    GRANT UPDATE ON public.productos TO agro_direct_sale_executor;
    CREATE POLICY ejecutor_comercial ON public.productos TO agro_direct_sale_executor USING (true);
    GRANT UPDATE (id_fase_actual) ON public.productos TO authenticated;
  `);
  const definitions = [
    ['20261107_product_direct_sale_jwt_claims.sql', 'venta_directa',
      'text,numeric,numeric,text,bigint,boolean', 'f554b6b689e496bd77ac0cb9c37af38b'],
    ['20261108_product_alternative_channels.sql', 'canales_alternativos',
      'text,numeric,numeric,text,bigint,boolean', 'b3d043b13da69f925bd8c3d66287f333'],
    ['20261112_product_organic_utilization.sql', 'aprovechamiento_organico',
      'text,bigint,boolean', '3f02b04c1c6010d898f4a5c5376f71a1'],
  ];
  for (const [file, phase, args, hash] of definitions) {
    const name = `public.agro_pasar_a_${phase}`;
    const source = read(`supabase/historico_no_ejecutar/${file}`).replace(/\r\n/g, '\n');
    const start = source.lastIndexOf('CREATE ', source.indexOf(`FUNCTION ${name}(`));
    const bodyStart = source.indexOf('AS $$', start) + 5;
    const bodyEnd = source.indexOf('$$;', bodyStart);
    assert.equal(createHash('md5').update(source.slice(bodyStart, bodyEnd)).digest('hex'), hash);
    await db.exec(source.slice(start, bodyEnd + 3));
    await db.exec(`ALTER FUNCTION ${name}(${args}) OWNER TO agro_direct_sale_executor;
      REVOKE ALL ON FUNCTION ${name}(${args}) FROM PUBLIC;
      GRANT EXECUTE ON FUNCTION ${name}(${args}) TO authenticated;`);
  }
  const result = await db.exec(read('agents/pruebas_inventario_etapa_02_2_4.sql'));
  assert(result.some(({ rows }) => rows.some((row) => row.resultado === 'Fases superadas')));
  const { rows: [counts] } = await db.query(`
    SELECT (SELECT count(*) FROM public.productos)::int AS productos,
           (SELECT count(*) FROM public.movimientos_inventario)::int AS movimientos,
           (SELECT count(*) FROM public.historial_fases_producto)::int AS fases,
           (SELECT count(*) FROM private.agro_inventario_corte)::int AS corte
  `);
  assert.deepEqual(counts, { productos: 0, movimientos: 0, fases: 0, corte: 0 });
}

// Prepara las dependencias sintéticas sin crear las funciones comerciales.
async function prepareNegotiationFixture(db) {
  await db.exec(`
    INSERT INTO public.usuarios VALUES
      ('10000000-0000-0000-0000-000000000004','buyer'),
      ('10000000-0000-0000-0000-000000000005','buyer');
    CREATE TABLE public.chats_negociacion (
      id_chat uuid PRIMARY KEY, id_producto uuid NOT NULL REFERENCES public.productos,
      id_comprador uuid NOT NULL REFERENCES public.usuarios, UNIQUE(id_producto,id_comprador)
    );
    CREATE TABLE public.mensajes (id_mensaje uuid PRIMARY KEY, tipo_contenido text);
    CREATE TABLE public.pedidos (id_pedido uuid PRIMARY KEY);
    CREATE TABLE public.detalles_pedido (id_detalle uuid PRIMARY KEY);
    CREATE FUNCTION private.can_access_chat(uuid) RETURNS boolean
      LANGUAGE sql STABLE SET search_path = '' AS $fn$
        SELECT EXISTS (SELECT 1 FROM public.chats_negociacion c
          JOIN public.productos p USING (id_producto)
          WHERE c.id_chat = $1 AND auth.uid() IN (c.id_comprador,p.id_productor));
      $fn$;
  `);
}

// Reutiliza la base simulada con inventario, fases, historial y recibos instalados.
async function testNegotiation(db) {
  await prepareNegotiationFixture(db);
  await db.exec(`
    CREATE ROLE negociacion_heredada;
    GRANT negociacion_heredada TO authenticated;
    ALTER DEFAULT PRIVILEGES IN SCHEMA private
      GRANT EXECUTE ON FUNCTIONS TO negociacion_heredada;
  `);
  const migration = read('supabase/historico_no_ejecutar/int-04.1/20261205000000_negociacion_comercial.sql');
  await assert.rejects(db.exec(migration), { code: '42501' });
  await db.exec('ROLLBACK');
  const { rows: [failed] } = await db.query(`
    SELECT to_regclass('private.negociaciones_comerciales') IS NULL AS revertido,
      to_regprocedure('public.agro_aceptar_propuesta(uuid,uuid,integer,uuid)') IS NULL AS sin_rpc
  `);
  assert.deepEqual(failed, { revertido: true, sin_rpc: true });
  await db.exec(`
    ALTER DEFAULT PRIVILEGES IN SCHEMA private
      REVOKE EXECUTE ON FUNCTIONS FROM negociacion_heredada;
    GRANT negociacion_heredada TO authenticated WITH INHERIT FALSE;
    ALTER DEFAULT PRIVILEGES IN SCHEMA private
      GRANT SELECT ON TABLES TO negociacion_heredada;
  `);
  await assert.rejects(db.exec(migration), { code: '42501' });
  await db.exec('ROLLBACK');
  await db.exec(`
    ALTER DEFAULT PRIVILEGES IN SCHEMA private REVOKE SELECT ON TABLES FROM negociacion_heredada;
  `);
  await db.exec(migration);
  const result = await db.exec(read('agents/pruebas_negociacion_etapa_03_2.sql'));
  assert(result.some(({ rows }) => rows.some((row) => row.resultado === 'Negociación superada')));
  const { rows: [after] } = await db.query(`
    SELECT (SELECT count(*) FROM private.negociaciones_comerciales)::int AS negociaciones,
      (SELECT count(*) FROM private.propuestas_comerciales)::int AS propuestas,
      (SELECT count(*) FROM private.eventos_negociacion)::int AS eventos,
      (SELECT count(*) FROM public.movimientos_inventario)::int AS movimientos,
      (SELECT count(*) FROM public.productos)::int AS productos
  `);
  assert.deepEqual(after, { negociaciones: 0, propuestas: 0, eventos: 0, movimientos: 0, productos: 0 });
  console.log('PGlite: negociación, ACL heredadas y comprobación posterior al ROLLBACK superadas.');
}

// Valida la extensión sobre la misma línea base, incluidas ACL y reversión.
async function testExternalSales(db) {
  const migration = read('supabase/historico_no_ejecutar/int-04.1/20261205000001_ventas_externas.sql');
  await db.exec(`
    ALTER DEFAULT PRIVILEGES IN SCHEMA private
      GRANT SELECT ON TABLES TO negociacion_heredada;
  `);
  await assert.rejects(db.exec(migration), { code: '42501' });
  await db.exec('ROLLBACK');
  const { rows: [before] } = await db.query(`
    SELECT to_regclass('private.ventas_externas') IS NULL AS sin_tabla,
      EXISTS (SELECT FROM pg_constraint WHERE conrelid='public.movimientos_inventario'::regclass
        AND conname='movimientos_inventario_check2') AS conserva_check
  `);
  assert.deepEqual(before, { sin_tabla: true, conserva_check: true });
  await db.exec(`
    ALTER DEFAULT PRIVILEGES IN SCHEMA private REVOKE SELECT ON TABLES FROM negociacion_heredada;
  `);
  await db.exec(migration);
  const result = await db.exec(read('agents/pruebas_ventas_externas_etapa_03_2_2.sql'));
  assert(result.some(({ rows }) => rows.some((row) => row.resultado === 'Ventas externas superadas')));
  const { rows: [after] } = await db.query(`
    SELECT (SELECT count(*) FROM private.ventas_externas)::int AS ventas,
      (SELECT count(*) FROM public.movimientos_inventario)::int AS movimientos,
      (SELECT count(*) FROM public.productos)::int AS productos
  `);
  assert.deepEqual(after, { ventas: 0, movimientos: 0, productos: 0 });
  const negotiation = await db.exec(read('agents/pruebas_negociacion_etapa_03_2.sql'));
  assert(negotiation.some(({ rows }) => rows.some((row) => row.resultado === 'Negociación superada')));
  await db.exec("DELETE FROM public.usuarios WHERE rol = 'buyer'");
  for (const [file, expected] of [
    ['pruebas_inventario_etapa_02_2_4.sql', 'Fases superadas'],
    ['pruebas_inventario_etapa_02_3.sql', 'Historial superado'],
    ['pruebas_inventario_etapa_02_4.sql', 'Recibos superados'],
  ]) {
    const regression = await db.exec(read('agents/' + file));
    assert(regression.some(({ rows }) => rows.some((row) => row.resultado === expected)));
  }
  console.log('PGlite: ventas externas, ACL asumibles y comprobación posterior al ROLLBACK superadas.');
}

// Comprueba permisos y compatibilidad de recibos creados antes de añadir el origen.
async function testDirectPurchase(db) {
  const migration = read('supabase/historico_no_ejecutar/int-04.1/20261205000002_compra_directa.sql');
  await db.exec(`
    INSERT INTO public.usuarios VALUES
      ('10000000-0000-0000-0000-000000000004','buyer'),
      ('10000000-0000-0000-0000-000000000005','buyer');
    ALTER DEFAULT PRIVILEGES IN SCHEMA private
      GRANT EXECUTE ON FUNCTIONS TO negociacion_heredada;
  `);
  await assert.rejects(db.exec(migration), { code: '42501' });
  await db.exec('ROLLBACK');
  const { rows: [failed] } = await db.query(`
    SELECT to_regprocedure('public.agro_solicitar_compra_directa(uuid,uuid,numeric,numeric,uuid,text)') IS NULL AS sin_rpc,
      NOT EXISTS (SELECT FROM pg_attribute WHERE attrelid = 'private.negociaciones_comerciales'::regclass
        AND attname = 'origen' AND NOT attisdropped) AS sin_origen
  `);
  assert.deepEqual(failed, { sin_rpc: true, sin_origen: true });
  await db.exec(`
    ALTER DEFAULT PRIVILEGES IN SCHEMA private REVOKE EXECUTE ON FUNCTIONS FROM negociacion_heredada;
    INSERT INTO public.productos (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion)
    VALUES ('40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',1,'kg',3,true);
    INSERT INTO public.chats_negociacion VALUES
      ('40000000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000004');
    SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000004',false);
    SET ROLE authenticated;
  `);
  const original = () => db.query(`
    SELECT agro_crear_negociacion('40000000-0000-0000-0000-000000000002',1,'kg',2,NULL,
      '40000000-0000-0000-0000-000000000003') AS recibo
  `);
  const { rows: [before] } = await original();
  await db.exec('RESET ROLE');
  await db.exec(migration);
  await db.exec('SET ROLE authenticated');
  const { rows: [after] } = await original();
  assert.deepEqual(after, before);
  const { rows: [detail] } = await db.query(
    "SELECT agro_consultar_negociacion($1)->>'origen' AS origen", [before.recibo.id_negociacion]);
  assert.equal(detail.origen, 'negociada');
  await db.exec('RESET ROLE');
  const result = await db.exec(read('agents/pruebas_compra_directa_etapa_03_2_3.sql'));
  assert(result.some(({ rows }) => rows.some((row) => row.resultado === 'Compra directa superada')));
  const { rows: [state] } = await db.query(`
    SELECT (SELECT count(*) FROM private.negociaciones_comerciales)::int AS negociaciones,
      (SELECT count(*) FROM private.eventos_negociacion)::int AS eventos,
      (SELECT count(*) FROM private.ventas_externas)::int AS ventas,
      (SELECT count(*) FROM public.movimientos_inventario)::int AS libro
  `);
  assert.deepEqual(state, { negociaciones: 1, eventos: 1, ventas: 0, libro: 0 });
  await db.exec(`BEGIN;
    DELETE FROM private.eventos_negociacion;
    DELETE FROM private.propuestas_comerciales;
    DELETE FROM private.negociaciones_comerciales;
    DELETE FROM public.chats_negociacion;
    DELETE FROM public.productos;
    COMMIT;`);
  const regression = await db.exec(read('agents/pruebas_negociacion_etapa_03_2.sql'));
  assert(regression.some(({ rows }) => rows.some((row) => row.resultado === 'Negociación superada')));
  console.log('PGlite: compra directa, recibos previos, ACL asumibles y ROLLBACK superados.');
}

module.exports = { esquema, prepareNegotiationFixture };

if (require.main === module) {
  main().catch((error) => {
    console.error(error.code, error.message, error.where);
    process.exitCode = 1;
  });
}
