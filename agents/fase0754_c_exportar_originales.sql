-- FASE-07.5.4.C — Inspección de solo lectura previa a 20261219000001..000003.
-- Propósito: exportar definiciones originales (DDL, propietarios, ACL, triggers,
-- índices, restricciones, políticas RLS y línea base operativa) de todos los
-- objetos remotos afectados por FASE-07.3, ORG-03 y ORG-04 antes de instalar.
-- Solo lectura. No expone mensajes privados, PII, credenciales ni comandos Cron crudos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH funciones_objetivo(firma) AS (VALUES
  ('private.fase021_evaluar(date,uuid,uuid,integer)'),
  ('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
  ('public.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
  ('private.notify_contact_request()'),
  ('private.neg01_contexto(uuid)'),
  ('private.agro_inventario_validar_solicitud()'),
  ('private.ped01_comprometido(uuid,uuid)'),
  ('public.agro_impedir_venta_organica()')
),
funciones AS (
  SELECT
    o.firma,
    p.oid IS NOT NULL AS existe,
    pg_catalog.pg_get_userbyid(p.proowner)::text AS propietario,
    p.prosecdef AS security_definer,
    p.proconfig AS configuracion,
    p.proacl::text AS acl_raw,
    has_function_privilege('public', p.oid, 'EXECUTE') AS exec_public,
    has_function_privilege('anon', p.oid, 'EXECUTE') AS exec_anon,
    has_function_privilege('authenticated', p.oid, 'EXECUTE') AS exec_authenticated,
    has_function_privilege('service_role', p.oid, 'EXECUTE') AS exec_service_role,
    CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator')
         THEN has_function_privilege('authenticator', p.oid, 'EXECUTE') END AS exec_authenticator,
    CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'agro_direct_sale_executor')
         THEN has_function_privilege('agro_direct_sale_executor', p.oid, 'EXECUTE') END AS exec_direct_sale,
    encode(sha256(convert_to(replace(pg_catalog.pg_get_functiondef(p.oid), E'\r\n', E'\n'), 'UTF8')), 'hex') AS sha256_ddl,
    pg_catalog.pg_get_functiondef(p.oid) AS ddl
  FROM funciones_objetivo o
  LEFT JOIN pg_catalog.pg_proc p ON p.oid = to_regprocedure(o.firma)
),
vista AS (
  SELECT
    'public.chat03_tarjetas_solicitud'::text AS vista,
    c.oid IS NOT NULL AS existe,
    pg_catalog.pg_get_userbyid(c.relowner)::text AS propietario,
    c.reloptions AS opciones,
    c.relacl::text AS acl_raw,
    has_table_privilege('public', c.oid, 'SELECT') AS select_public,
    has_table_privilege('anon', c.oid, 'SELECT') AS select_anon,
    has_table_privilege('authenticated', c.oid, 'SELECT') AS select_authenticated,
    has_table_privilege('service_role', c.oid, 'SELECT') AS select_service_role,
    (SELECT count(*) FROM pg_catalog.pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped) AS columnas,
    pg_catalog.pg_get_viewdef(c.oid, true) AS ddl
  FROM pg_catalog.pg_class c
  WHERE c.oid = to_regclass('public.chat03_tarjetas_solicitud')
),
tablas_objetivo(esquema, tabla) AS (VALUES
  ('private', 'fase021_reglas'),
  ('private', 'fase023_propuestas'),
  ('public', 'solicitudes_contacto'),
  ('public', 'productos'),
  ('public', 'productos_referencia'),
  ('public', 'conversaciones_privadas'),
  ('public', 'alertas_notificaciones')
),
triggers_exp AS (
  SELECT
    t.esquema || '.' || t.tabla AS tabla,
    tr.tgname::text AS nombre_trigger,
    tr.tgenabled::text AS modo,
    pg_catalog.pg_get_triggerdef(tr.oid, true) AS ddl
  FROM tablas_objetivo t
  JOIN pg_catalog.pg_class c ON c.oid = to_regclass(t.esquema || '.' || t.tabla)
  JOIN pg_catalog.pg_trigger tr ON tr.tgrelid = c.oid AND NOT tr.tgisinternal
),
tablas_meta AS (
  SELECT
    t.esquema || '.' || t.tabla AS tabla,
    c.oid IS NOT NULL AS existe,
    pg_catalog.pg_get_userbyid(c.relowner)::text AS propietario,
    c.relrowsecurity AS rls_habilitado,
    c.relforcerowsecurity AS rls_forzado,
    c.relacl::text AS acl_raw,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'pos', a.attnum,
        'nombre', a.attname::text,
        'tipo', pg_catalog.format_type(a.atttypid, a.atttypmod),
        'notnull', a.attnotnull
      ) ORDER BY a.attnum)
      FROM pg_catalog.pg_attribute a
      WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    ), '[]'::jsonb) AS columnas,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'nombre', con.conname::text,
        'tipo', con.contype::text,
        'ddl', pg_catalog.pg_get_constraintdef(con.oid, true)
      ) ORDER BY con.conname)
      FROM pg_catalog.pg_constraint con
      WHERE con.conrelid = c.oid
    ), '[]'::jsonb) AS restricciones,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'nombre', ic.relname::text,
        'unico', idx.indisunique,
        'ddl', pg_catalog.pg_get_indexdef(idx.indexrelid)
      ) ORDER BY ic.relname)
      FROM pg_catalog.pg_index idx
      JOIN pg_catalog.pg_class ic ON ic.oid = idx.indexrelid
      WHERE idx.indrelid = c.oid
    ), '[]'::jsonb) AS indices
  FROM tablas_objetivo t
  LEFT JOIN pg_catalog.pg_class c ON c.oid = to_regclass(t.esquema || '.' || t.tabla)
),
politicas AS (
  SELECT
    p.schemaname::text AS esquema,
    p.tablename::text AS tabla,
    p.policyname::text AS politica,
    p.permissive::text AS permisiva,
    p.roles::text[] AS roles,
    p.cmd::text AS comando,
    p.qual AS usando,
    p.with_check AS con_check
  FROM pg_catalog.pg_policies p
  JOIN tablas_objetivo t ON t.esquema = p.schemaname AND t.tabla = p.tablename
),
linea_base AS (
  SELECT jsonb_build_object(
    'captura_utc', transaction_timestamp(),
    'migraciones_total', (SELECT count(*) FROM supabase_migrations.schema_migrations),
    'migracion_ultima', (SELECT max(version::text) FROM supabase_migrations.schema_migrations),
    'controles_comerciales', (SELECT jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales),
    'regla_1', (SELECT to_jsonb(r) FROM private.fase021_reglas r WHERE r.id_regla = 1),
    'solicitudes_total', (SELECT count(*) FROM public.solicitudes_contacto),
    'reservas_abiertas', (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ),
    'cron_jobs', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'jobid', j.jobid,
        'jobname', j.jobname,
        'schedule', j.schedule,
        'active', j.active
      ) ORDER BY j.jobid)
      FROM cron.job j
    ), '[]'::jsonb)
  ) AS detalle
)
SELECT '01_funciones' AS seccion, f.firma AS objeto, to_jsonb(f) - 'firma' AS detalle FROM funciones f
UNION ALL
SELECT '02_vista', v.vista, to_jsonb(v) - 'vista' FROM vista v
UNION ALL
SELECT '03_triggers', t.tabla || '.' || t.nombre_trigger, to_jsonb(t) FROM triggers_exp t
UNION ALL
SELECT '04_tablas_indices_constraints', tm.tabla, to_jsonb(tm) - 'tabla' FROM tablas_meta tm
UNION ALL
SELECT '05_politicas_rls', p.esquema || '.' || p.tabla || '.' || p.politica, to_jsonb(p) FROM politicas p
UNION ALL
SELECT '06_linea_base', 'resumen', lb.detalle FROM linea_base lb
ORDER BY 1, 2;

ROLLBACK;
