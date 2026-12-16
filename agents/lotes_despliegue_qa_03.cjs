// Genera SQL revisable y sin conexión. El modo normal prepara un ensayo reversible.
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

const archivos = new Map([
  ['b1', ['20261204000000_base_inventario.sql']],
  ['b2', ['20261204000001_historial_inventario.sql']],
  ['b3', ['20261204000002_recibo_inventario.sql']],
  ['ventas-piloto', [
    '20261205000001_ventas_externas.sql',
    '20261208000001_piloto_ventas_externas.sql',
  ]],
  ['c', [
    '20261205000000_negociacion_comercial.sql',
    '20261205000001_ventas_externas.sql',
    '20261205000002_compra_directa.sql',
    '20261205000003_negociacion_condiciones.sql',
    '20261206000000_endurecer_firmas_comerciales.sql',
  ]],
  ['truncate', []],
  ['ped01', [
    '20261209000001_pedidos_reservas.sql',
    '20261209000002_resolucion_reservas.sql',
    '20261209000003_pedidos_lectura_chat.sql',
    '20261209000004_mis_pedidos.sql',
  ]],
]);

const clientes = ['anon', 'authenticated', 'service_role', 'agro_direct_sale_executor'];
const historialV1 = 'public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)';
const reciboInventario = 'public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)';
const cierreB1 = [
  'public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)',
  'public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)',
  'public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)',
];
const cierreC = [
  'public.agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)',
  'public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)',
  'public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)',
];
const legadasC = [
  'public.agro_solicitar_compra_directa(uuid,uuid,numeric,numeric,uuid,text)',
  'public.agro_crear_negociacion(uuid,numeric,text,numeric,text,uuid)',
  'public.agro_crear_contraoferta(uuid,uuid,integer,numeric,text,numeric,text,uuid)',
  'public.agro_aceptar_propuesta(uuid,uuid,integer,uuid)',
  'public.agro_rechazar_propuesta(uuid,uuid,integer,uuid)',
  'public.agro_cancelar_negociacion(uuid,uuid,integer,uuid)',
];

// Huella de los bytes originales, aunque el lote retire sus límites exteriores.
function migracion(nombre) {
  // PED-01 conserva su fuente activa. Los lotes anteriores reproducen el SQL hist?rico.
  const directorio = /^2026120900000[1-4]_/.test(nombre)
    ? ['migrations']
    : ['historico_no_ejecutar', 'int-04.1'];
  const bytes = readFileSync(join(__dirname, '..', 'supabase', ...directorio, nombre));
  const sql = new TextDecoder('utf-8', { fatal: true }).decode(bytes).trim();
  assert.match(sql, /^BEGIN;[\s\S]*COMMIT;$/, nombre);
  const cuerpo = sql.replace(/^BEGIN;\s*/, '').replace(/\s*COMMIT;$/, '');
  assert.doesNotMatch(cuerpo, /^\s*(BEGIN;|COMMIT;|ROLLBACK;)\s*$/mi, nombre);
  return { cuerpo, version: nombre.split('_')[0], nombre, sha256: createHash('sha256').update(bytes).digest('hex') };
}

const literal = (valor) => "'" + valor.replaceAll("'", "''") + "'";
const lista = (valores) => valores.map(literal).join(', ');
const propietarioLibro = `
DO $dueno$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_class
    WHERE oid = 'public.movimientos_inventario'::regclass
      AND relowner = current_user::regrole AND relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Se requiere el mismo dueño del libro con RLS activa.' USING ERRCODE = '42501';
  END IF;
END;
$dueno$;`;

const triggersPrevios = `
SELECT COALESCE(jsonb_object_agg(t.oid::text,
  jsonb_build_array(md5(pg_get_triggerdef(t.oid)), t.tgenabled)), '{}'::jsonb)
FROM pg_trigger t
WHERE t.tgrelid IN ('public.productos'::regclass, 'public.solicitudes_contacto'::regclass)
  AND NOT t.tgisinternal
  AND t.tgname NOT IN ('agro_inventario_alta','agro_inventario_cambio_fase',
    'agro_inventario_proteger_saldo','agro_inventario_validar_solicitud')`;

const preB1 = `
DO $pre_b1$
BEGIN
  IF session_user <> current_user
     OR pg_has_role(current_user, 'agro_direct_sale_executor', 'SET')
     OR pg_has_role(current_user, 'agro_direct_sale_executor', 'USAGE')
     OR NOT EXISTS (SELECT FROM pg_class WHERE oid = 'public.productos'::regclass
                       AND relowner = current_user::regrole)
     OR NOT has_table_privilege('public.solicitudes_contacto', 'TRIGGER')
     OR NOT has_column_privilege('public.usuarios','id_usuario','REFERENCES')
     OR NOT has_schema_privilege('public','CREATE')
     OR NOT has_schema_privilege('private','CREATE')
     OR NOT has_schema_privilege('agro_direct_sale_private','CREATE') THEN
    RAISE EXCEPTION 'Capacidad de instalación B1 incompatible.' USING ERRCODE = '42501';
  END IF;
  PERFORM set_config('agro_qa3.triggers_b1', (${triggersPrevios})::text, true);
END;
$pre_b1$;`;

const postB1 = `
DO $post_b1$
BEGIN
  IF EXISTS (SELECT FROM public.movimientos_inventario)
     OR EXISTS (SELECT FROM private.agro_inventario_corte)
     OR (${triggersPrevios}) IS DISTINCT FROM current_setting('agro_qa3.triggers_b1')::jsonb THEN
    RAISE EXCEPTION 'B1 alteró triggers previos o dejó el corte o libro ocupado.' USING ERRCODE = '55000';
  END IF;
END;
$post_b1$;`;

// Una firma se comprueba por OID, incluido EXECUTE por herencia y roles asumibles.
function verificarRutinas(cerradas, lecturas, soloEjecutor = []) {
  const firmas = [
    ...cerradas.map((firma) => [firma, null]),
    ...lecturas.map((firma) => [firma, 'authenticated']),
    ...soloEjecutor.map((firma) => [firma, 'agro_direct_sale_executor']),
  ];
  const valores = firmas.map(([firma, rol]) =>
    '(' + literal(firma) + '::regprocedure, ' + (rol ? literal(rol) : 'NULL') + '::name)').join(',\n      ');
  return `
DO $acl_final$
DECLARE
  esperado record;
  dueno oid := current_user::regrole;
BEGIN
  IF EXISTS (
    SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE (n.nspname || '.' || p.proname) IN (${lista(firmas.map(([firma]) => firma.split('(')[0]))})
      AND p.oid <> ALL(ARRAY[${lista(firmas.map(([firma]) => firma))}]::regprocedure[])
  ) THEN
    RAISE EXCEPTION 'Sobrecarga fuera del lote revisado.' USING ERRCODE = '42501';
  END IF;
  FOR esperado IN SELECT * FROM (VALUES
      ${valores}
    ) AS requisitos(firma, rol_permitido)
  LOOP
    IF NOT EXISTS (
      SELECT FROM pg_proc p WHERE p.oid = esperado.firma AND p.proowner = dueno
        AND 'search_path=""' = ANY(p.proconfig)
    ) OR EXISTS (
      SELECT FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
      WHERE p.oid = esperado.firma AND a.grantee <> dueno
        AND (esperado.rol_permitido IS NULL OR a.grantee <> to_regrole(esperado.rol_permitido)
             OR a.is_grantable)
    ) OR EXISTS (
      SELECT FROM pg_roles cliente
      WHERE cliente.rolname IN (${lista(clientes)})
        AND (has_function_privilege(cliente.oid, esperado.firma, 'EXECUTE')
             IS DISTINCT FROM coalesce(cliente.rolname = esperado.rol_permitido, false)
          OR EXISTS (
            SELECT FROM pg_roles destino
            WHERE pg_has_role(cliente.oid, destino.oid, 'SET') AND (
              has_function_privilege(destino.oid, esperado.firma, 'EXECUTE WITH GRANT OPTION')
              OR (cliente.rolname IS DISTINCT FROM esperado.rol_permitido
                  AND has_function_privilege(destino.oid, esperado.firma, 'EXECUTE'))
            )
          ))
    ) THEN
      RAISE EXCEPTION 'Propietario o EXECUTE final incompatible en %.', esperado.firma
        USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$acl_final$;`;
}

function verificarRelaciones(tablas, secuencias = []) {
  const objetos = [...tablas, ...secuencias];
  return `
DO $relaciones$
BEGIN
  IF EXISTS (
    SELECT FROM pg_class c
    WHERE c.oid = ANY(ARRAY[${lista(objetos)}]::regclass[]) AND (
      c.relowner <> current_user::regrole OR (c.relkind <> 'S' AND NOT c.relrowsecurity)
      OR EXISTS (
        SELECT FROM aclexplode(coalesce(c.relacl,
          acldefault(CASE WHEN c.relkind = 'S' THEN 's'::"char" ELSE 'r'::"char" END, c.relowner))) a
        WHERE a.grantee <> c.relowner
      ) OR EXISTS (
        SELECT FROM pg_attribute a CROSS JOIN LATERAL aclexplode(a.attacl) grant_col
        WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
          AND grant_col.grantee <> c.relowner
      ) OR EXISTS (
        SELECT FROM pg_roles cliente
        WHERE cliente.rolname IN (${lista(clientes)})
          AND (pg_has_role(cliente.oid, c.relowner, 'USAGE')
            OR pg_has_role(cliente.oid, c.relowner, 'SET'))
      )
    )
  ) THEN
    RAISE EXCEPTION 'ACL o propietario inesperado de una relación nueva.' USING ERRCODE = '42501';
  END IF;
END;
$relaciones$;`;
}

const retirarExecute = (firmas) =>
  'REVOKE EXECUTE ON FUNCTION ' + firmas.join(',\n  ') + ' FROM PUBLIC, ' + clientes.join(', ') + ' RESTRICT;';

// La propuesta abarca solo las 15 relaciones confirmadas por QA.1.
const tablasTruncate = [
  'alertas_notificaciones','chats_negociacion','detalles_pedido','fases_comercializacion',
  'historial_fases_producto','intereses_preventa','mensajes','metodos_pago','pedidos',
  'perfiles_contacto_publicos','productos','solicitudes_contacto','ubicaciones_geograficas',
  'ubicaciones_productores_publicas','usuarios',
].map((tabla) => 'public.' + tabla);

const fotoAcl = (filtro) => `
  SELECT coalesce(jsonb_agg(to_jsonb(a) ORDER BY a.grantor, a.grantee, a.privilege_type), '[]'::jsonb)
  FROM pg_class c CROSS JOIN LATERAL aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
  WHERE c.oid = objeto${filtro}`;

const propuestaTruncate = `
DO $truncate_qa$
DECLARE
  objeto regclass;
  esperada jsonb;
BEGIN
  FOREACH objeto IN ARRAY ARRAY[${lista(tablasTruncate)}]::regclass[]
  LOOP
    IF NOT EXISTS (SELECT FROM pg_class c WHERE c.oid = objeto
      AND c.relowner = current_user::regrole AND c.relkind IN ('r','p')) THEN
      RAISE EXCEPTION 'Revisar propietario o tipo de relación de %.', objeto USING ERRCODE = '42501';
    END IF;
    esperada := (${fotoAcl(" AND NOT (a.privilege_type = 'TRUNCATE' AND a.grantee IN ('anon'::regrole,'authenticated'::regrole))")});
    EXECUTE format('REVOKE TRUNCATE ON TABLE %s FROM anon, authenticated RESTRICT', objeto);
    IF (${fotoAcl('')}) IS DISTINCT FROM esperada OR EXISTS (
      SELECT FROM pg_roles cliente CROSS JOIN pg_roles destino
      WHERE cliente.rolname IN ('anon','authenticated')
        AND pg_has_role(cliente.oid, destino.oid, 'SET')
        AND has_table_privilege(destino.oid, objeto, 'TRUNCATE')
    ) THEN
      RAISE EXCEPTION 'Persiste TRUNCATE indirecto o cambió otra ACL de %.', objeto USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$truncate_qa$;`;

function seccionesLote(lote) {
  assert(archivos.has(lote), 'Lote válido: b1, b2, b3, c, truncate o ventas-piloto.');
  const fuente = archivos.get(lote).map(migracion);
  const cuerpos = fuente.map(({ cuerpo }) => cuerpo);
  let secciones;
  if (lote === 'b1') {
    secciones = [preB1, ...cuerpos, retirarExecute(cierreB1), postB1,
      verificarRelaciones(['public.movimientos_inventario','private.agro_inventario_corte'],
        ['public.movimientos_inventario_id_movimiento_seq']),
      verificarRutinas([...cierreB1, 'private.agro_inventario_abrir(uuid,uuid,text,uuid)',
        'private.agro_inventario_mover(uuid,text,numeric,text,uuid)', 'private.agro_inventario_proteger_saldo()',
        'private.agro_inventario_validar_solicitud()', 'private.agro_inventario_cambio_fase()',
        'private.agro_inventario_alta()'], ['public.agro_consultar_inventario(uuid)'],
      ['agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)'])];
  } else if (lote === 'ventas-piloto') {
    // C2 y los controles del piloto deben compartir el mismo COMMIT.
    secciones = [propietarioLibro, ...cuerpos];
  } else if (lote === 'c') {
    secciones = [propietarioLibro, verificarRutinas(cierreB1, [historialV1, reciboInventario]),
      ...cuerpos, retirarExecute(cierreC),
      verificarRelaciones(['private.ventas_externas','private.negociaciones_comerciales',
        'private.propuestas_comerciales','private.eventos_negociacion']),
      verificarRutinas([...cierreB1, ...cierreC, ...legadasC], [historialV1, reciboInventario,
        'public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)',
        'public.agro_consultar_negociacion(uuid)', 'public.agro_listar_negociaciones_chat(uuid,integer,timestamptz,uuid)',
        'public.agro_consultar_recibo_comercial(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)',
        'public.agro_consultar_venta_externa(uuid,bigint)', 'public.agro_verificar_venta_externa(uuid,uuid,jsonb)'])];
  } else if (lote === 'ped01') {
    // Conserva la definición que existe en el destino y verifica antes del único cierre.
    secciones = [
      "SELECT set_config('agro_ped01.huella_lectura',md5(pg_get_functiondef('private.can_access_order(uuid)'::regprocedure)),true);",
      ...cuerpos,
      readFileSync(join(__dirname, 'verificacion_despliegue_ped01.sql'), 'utf8'),
    ];
  } else if (lote === 'truncate') {
    secciones = [propuestaTruncate];
  } else {
    secciones = [propietarioLibro, ...cuerpos, verificarRutinas([], [lote === 'b2' ? historialV1 : reciboInventario])];
  }
  return { secciones, fuentes: fuente.map(({ version, nombre, sha256 }) => ({ version, nombre, sha256 })) };
}

function generarLote(lote, confirmar = false) {
  const { secciones, fuentes } = seccionesLote(lote);
  const transaccion = confirmar ? 'COMMIT' : 'ROLLBACK';
  const manifiesto = { lote, transaccion, fuentes };
  return [
    '-- QA.3. Usar psql -X con ON_ERROR_STOP=1 y guardar el resultado del cliente.',
    lote === 'ped01' ? 'BEGIN ISOLATION LEVEL REPEATABLE READ;' : 'BEGIN;',
    'SET LOCAL search_path = pg_catalog, pg_temp;',
    ...secciones,
    transaccion + ';',
    'SELECT ' + literal(JSON.stringify(manifiesto)) + '::pg_catalog.jsonb AS manifiesto_qa_03;',
    '',
  ].join('\n');
}

module.exports = { cierreB1, cierreC, generarLote, seccionesLote, tablasTruncate };
if (require.main === module) {
  const [lote, opcion, ...otros] = process.argv.slice(2);
  try {
    assert(!otros.length && (opcion === undefined || opcion === '--emitir-commit'),
      'Uso: node agents/lotes_despliegue_qa_03.cjs b1|b2|b3|c|truncate|ventas-piloto|ped01 [--emitir-commit]');
    process.stdout.write(generarLote(lote, opcion === '--emitir-commit'));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
