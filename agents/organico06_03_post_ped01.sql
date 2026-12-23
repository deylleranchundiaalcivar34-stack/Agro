-- ORG-06.3 · Verificación posterior READ ONLY tras desplegar (y opcionalmente registrar)
-- la migración 20261220050000_ped01_compatibilidad_contraofertas_comp01.sql.
-- No modifica tablas, funciones, controles ni datos comerciales.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH fn_post AS (
  SELECT
    p.oid,
    p.prosecdef,
    p.proconfig,
    pg_catalog.pg_get_userbyid(p.proowner)::text AS owner,
    pg_catalog.encode(
      pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')),
      'hex'
    ) AS sha256_cuerpo,
    EXISTS (
      SELECT 1 FROM (VALUES ('public'), ('anon'), ('authenticated'), ('authenticator'), ('service_role'), ('agro_direct_sale_executor')) r(rol)
      WHERE pg_catalog.has_function_privilege(r.rol, p.oid, 'EXECUTE')
    ) AS fuga_acl
  FROM pg_catalog.pg_proc p
  WHERE p.oid = pg_catalog.to_regprocedure(
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'
  )
),
mig AS (
  SELECT
    count(*) AS total,
    count(DISTINCT version::text) AS distintas,
    max(version::text) AS ultima,
    pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)
      FILTER (WHERE version::text <= '20261220045051')) AS h68,
    count(*) FILTER (WHERE (version::text, COALESCE(name::text, '')) =
      ('20261220050000', 'ped01_compatibilidad_contraofertas_comp01')) AS mig69_ok,
    pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)) AS h_actual
  FROM supabase_migrations.schema_migrations
),
rpcs_comp01 AS (
  SELECT
    count(*) = 4 AND bool_and(
      p.prosecdef IS TRUE
      AND p.proconfig IS NOT DISTINCT FROM ARRAY['search_path=""']
      AND pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE')
      AND NOT pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE')
    ) AS ok,
    pg_catalog.jsonb_object_agg(
      r.firma,
      (p.oid IS NOT NULL AND pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'))
    ) AS detalle
  FROM (VALUES
    ('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'),
    ('public.comp01_responder_versionado(text,uuid,uuid,integer,uuid,numeric,numeric)'),
    ('public.comp01_listar_versionado(uuid,integer,timestamp with time zone,uuid)'),
    ('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)')
  ) r(firma)
  LEFT JOIN pg_catalog.pg_proc p ON p.oid = pg_catalog.to_regprocedure(r.firma)
),
controles AS (
  SELECT
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03,
    (SELECT jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS comerciales,
    (SELECT habilitada AND fallos_consecutivos = 0 FROM private.fase024_configuracion WHERE id IS TRUE) AS evaluador,
    (SELECT count(*) = 2 AND count(DISTINCT jobname) = 2 AND bool_and(active)
     FROM cron.job WHERE jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push')) AS cron_ok
),
estado_datos AS (
  SELECT
    (SELECT count(*) FROM public.pedidos) AS pedidos_totales,
    (SELECT count(*) FROM public.pedidos WHERE origen = 'precio_publicado' AND version_propuesta >= 2) AS pedidos_v2,
    (SELECT count(*) FROM private.reservas_pedido r WHERE private.ped01_comprometido(r.id_producto, r.id_reserva) > 0) AS reservas_abiertas,
    (SELECT count(*) FROM private.reservas_pedido r WHERE private.ped01_comprometido(r.id_producto, r.id_reserva) < 0) AS reservas_anomalas,
    (SELECT count(*) FROM public.solicitudes_contacto WHERE contexto = 'organico') AS consultas_org
),
pruebas(bloque, ok, detalle) AS (
  SELECT '01_funcion_ped01_actualizada',
    count(*) = 1
    AND bool_and(
      prosecdef IS FALSE
      AND owner = 'postgres'
      AND proconfig IS NOT DISTINCT FROM ARRAY['search_path=""']
      AND fuga_acl IS FALSE
      AND sha256_cuerpo = '3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95'
    ),
    COALESCE((SELECT pg_catalog.jsonb_build_object(
      'sha256_cuerpo', sha256_cuerpo, 'owner', owner, 'secdef', prosecdef, 'fuga_acl', fuga_acl
    ) FROM fn_post), '{}'::jsonb)
  FROM fn_post
  UNION ALL
  SELECT '02_migracion_69_registrada',
    total = 69 AND distintas = 69 AND ultima = '20261220050000'
    AND h68 = '8b262902c2ef9c8b22c898818c83bfdd'
    AND mig69_ok = 1
    AND h_actual = 'e6b6c344a8249eff07755ae64296166d',
    pg_catalog.to_jsonb(m) || pg_catalog.jsonb_build_object(
      'estado_registro', CASE WHEN mig69_ok = 1 AND total = 69 THEN 'REGISTRADA_69' ELSE 'PENDIENTE_REGISTRO' END
    )
  FROM mig m
  UNION ALL
  SELECT '03_rpcs_comp01_vigentes', ok, detalle FROM rpcs_comp01
  UNION ALL
  SELECT '04_controles_invariantes',
    fase073 IS TRUE AND org03 IS FALSE AND evaluador IS TRUE AND cron_ok IS TRUE
    AND comerciales @> '{"inventario":true,"ventas_externas":true,"confirmar_pedidos":true}'::jsonb,
    pg_catalog.to_jsonb(c)
  FROM controles c
  UNION ALL
  SELECT '05_integridad_datos',
    reservas_anomalas = 0 AND consultas_org = 0,
    pg_catalog.to_jsonb(d)
  FROM estado_datos d
)
SELECT '00_RESUMEN_GLOBAL' AS bloque,
       bool_and(ok) AS ok,
       pg_catalog.jsonb_build_object(
         'dictamen', CASE WHEN bool_and(ok) THEN 'OK_POST_PED01' ELSE 'REVISAR_POST_PED01' END,
         'aprobadas', count(*) FILTER (WHERE ok IS TRUE),
         'totales', count(*),
         'alertas', COALESCE(pg_catalog.string_agg(bloque, ', ' ORDER BY bloque) FILTER (WHERE ok IS NOT TRUE), 'ninguna')
       ) AS detalle
FROM pruebas
UNION ALL
SELECT bloque, ok, detalle FROM pruebas ORDER BY bloque;

ROLLBACK;
