-- FASE-07.6 + ORG-07 · Verificación pasiva READ ONLY tras instalar y registrar 70 y 71.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH rpc AS (
  SELECT f.firma,
    (p.oid IS NOT NULL AND p.prosecdef
      AND p.proconfig && ARRAY['search_path=""','search_path=']
      AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
      AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
      AND NOT has_function_privilege('service_role', p.oid, 'EXECUTE')
      AND NOT EXISTS (
        SELECT FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
      )) IS TRUE AS ok
  FROM (VALUES
    ('public.agro_consultar_fecha_cosecha_publica(uuid)'),
    ('public.agro_organico_entrega_operar(text,uuid,uuid,bigint,numeric,text)'),
    ('public.agro_listar_entregas_organicas(uuid,uuid)')
  ) f(firma)
  LEFT JOIN pg_proc p ON p.oid = to_regprocedure(f.firma)
),
tablas_priv AS (
  SELECT c.relname,
    c.relrowsecurity AND NOT EXISTS (
      SELECT FROM (VALUES ('anon'),('authenticated'),('service_role')) r(rol)
      WHERE has_table_privilege(r.rol, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
         OR has_any_column_privilege(r.rol, c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')
    ) AS ok
  FROM pg_class c
  WHERE c.relnamespace = 'private'::regnamespace
    AND c.relname IN ('org07_control', 'org07_entregas', 'org07_eventos')
),
realtime_pub AS (
  SELECT EXISTS (
    SELECT 1 FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace AND c.relname = 'org07_actualizaciones'
      AND c.relrowsecurity
      AND NOT has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
      AND has_table_privilege('authenticated', c.oid, 'SELECT')
      AND NOT has_table_privilege('authenticated', c.oid, 'INSERT,UPDATE,DELETE,TRUNCATE')
  ) AS ok
),
pruebas(nombre, ok, detalle) AS (
  SELECT
    '01_registro_71',
    count(*) = 71 AND count(DISTINCT version::text) = 71
      AND max(version::text) = '20261221000002'
      AND md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version)
          FILTER (WHERE version::text <= '20261220050000')) = 'e6b6c344a8249eff07755ae64296166d'
      AND md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version)) = '333cf66f3a1a35fae4f53e1505163e41',
    jsonb_build_object(
      'total', count(*),
      'ultima', max(version),
      'h71', md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version))
    )
  FROM supabase_migrations.schema_migrations
  UNION ALL
  SELECT '02_rpc_y_permisos', bool_and(ok), jsonb_object_agg(firma, ok) FROM rpc
  UNION ALL
  SELECT '03_tablas_privadas_y_realtime',
    (SELECT count(*) = 3 AND bool_and(ok) FROM tablas_priv) AND (SELECT ok FROM realtime_pub),
    jsonb_build_object('privadas', (SELECT jsonb_object_agg(relname, ok) FROM tablas_priv), 'realtime', (SELECT ok FROM realtime_pub))
  UNION ALL
  SELECT '04_estado_pasivo_y_controles',
    private.org07_habilitada() IS FALSE
      AND (SELECT habilitada FROM private.fase073_control WHERE id) IS TRUE
      AND (SELECT habilitada FROM private.org03_control WHERE id) IS TRUE
      AND (SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
           WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos'))
      AND (SELECT count(*) = 0 FROM private.org07_entregas)
      AND (SELECT count(*) = 0 FROM private.org07_eventos),
    jsonb_build_object(
      'org07', private.org07_habilitada(),
      'fase073', (SELECT habilitada FROM private.fase073_control WHERE id),
      'org03', (SELECT habilitada FROM private.org03_control WHERE id),
      'entregas', (SELECT count(*) FROM private.org07_entregas)
    )
)
SELECT '00_RESUMEN_GLOBAL' AS seccion,
  CASE WHEN bool_and(ok) THEN 'OK_PASIVA_71' ELSE 'ALERTA_PASIVA' END AS estado,
  jsonb_build_object('aprobadas', count(*) FILTER (WHERE ok), 'total', count(*)) AS detalle
FROM pruebas
UNION ALL
SELECT nombre, CASE WHEN ok THEN 'OK' ELSE 'ALERTA' END, detalle
FROM pruebas
ORDER BY seccion;

ROLLBACK;
