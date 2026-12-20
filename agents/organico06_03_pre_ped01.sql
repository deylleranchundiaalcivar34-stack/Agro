-- ORG-06.3 · Inspección previa READ ONLY antes de desplegar 20261220050000_ped01_compatibilidad_contraofertas_comp01.sql.
-- No modifica tablas, funciones, permisos, controles ni datos comerciales o de Cron.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH mig AS (
  SELECT
    count(*) AS total,
    count(DISTINCT version::text) AS distintas,
    max(version::text) AS ultima,
    count(*) FILTER (WHERE version::text <= '20261218000005') AS n64,
    pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)
      FILTER (WHERE version::text <= '20261218000005')) AS h64,
    count(*) FILTER (WHERE version::text <= '20261219000003') AS n67,
    pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)
      FILTER (WHERE version::text <= '20261219000003')) AS h67,
    count(*) FILTER (WHERE (version::text, name::text) IN (
      ('20261219000001', 'fase073_tipos_agricolas_relojes'),
      ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
      ('20261219000003', 'org04_chat_consultas_organicas')
    )) AS trio,
    count(*) FILTER (WHERE (version::text, COALESCE(name::text, '')) =
      ('20261220045051', 'comp01_contraofertas_versionadas')) AS comp01_68,
    count(*) FILTER (WHERE version::text = '20261220050000') AS ya_69,
    pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)) AS h68
  FROM supabase_migrations.schema_migrations
),
fn_prev AS (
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
rpcs_esperadas(firma, debe_ser_secdef) AS (
  VALUES
    ('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)', true),
    ('public.comp01_responder_versionado(text,uuid,uuid,integer,uuid,numeric,numeric)', true),
    ('public.comp01_listar(uuid,integer,timestamp with time zone,uuid)', true),
    ('public.comp01_listar_versionado(uuid,integer,timestamp with time zone,uuid)', true),
    ('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)', true),
    ('public.agro_consultar_pedido_acuerdo(uuid)', true)
),
rpcs_check AS (
  SELECT
    r.firma,
    (p.oid IS NOT NULL
      AND p.prosecdef IS NOT DISTINCT FROM r.debe_ser_secdef
      AND p.proconfig IS NOT DISTINCT FROM ARRAY['search_path=""']
      AND pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE')
      AND NOT pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE')
      AND NOT pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE')) AS ok,
    pg_catalog.pg_get_function_arguments(p.oid) AS argumentos
  FROM rpcs_esperadas r
  LEFT JOIN pg_catalog.pg_proc p ON p.oid = pg_catalog.to_regprocedure(r.firma)
),
acuerdos AS (
  SELECT
    count(*) FILTER (WHERE n.origen = 'precio_publicado' AND n.estado = 'pendiente') AS cp_pendientes,
    count(*) FILTER (WHERE n.origen = 'precio_publicado' AND n.estado = 'aceptada') AS cp_aceptadas,
    count(*) FILTER (WHERE n.origen = 'negociada' AND n.estado = 'pendiente') AS neg_pendientes,
    count(*) FILTER (WHERE n.origen = 'negociada' AND n.estado = 'aceptada') AS neg_aceptadas,
    count(*) FILTER (WHERE n.origen = 'precio_publicado' AND p.version >= 2 AND p.estado = 'pendiente') AS v2_pendientes,
    count(*) FILTER (WHERE n.origen = 'precio_publicado' AND p.version >= 2 AND p.estado = 'aceptada') AS v2_aceptadas,
    count(*) FILTER (
      WHERE n.origen = 'precio_publicado' AND p.version >= 2 AND n.estado = 'aceptada' AND p.estado = 'aceptada'
        AND NOT EXISTS (SELECT 1 FROM public.pedidos pe WHERE pe.id_negociacion = n.id_negociacion)
    ) AS v2_aceptadas_sin_pedido
  FROM private.negociaciones_comerciales n
  JOIN private.propuestas_comerciales p ON p.id_propuesta = n.id_propuesta_actual
),
ped_res AS (
  SELECT
    (SELECT count(*) FROM public.pedidos) AS pedidos_totales,
    (SELECT COALESCE(jsonb_object_agg(estado_pedido, cnt), '{}'::jsonb)
     FROM (SELECT estado_pedido::text AS estado_pedido, count(*) AS cnt FROM public.pedidos GROUP BY 1) s) AS pedidos_por_estado,
    (SELECT count(*) FROM public.pedidos WHERE origen = 'precio_publicado' AND version_propuesta >= 2) AS pedidos_v2_previos,
    (SELECT count(*) FROM private.reservas_pedido) AS reservas_totales,
    (SELECT count(*) FROM private.reservas_pedido r WHERE private.ped01_comprometido(r.id_producto, r.id_reserva) > 0) AS reservas_abiertas,
    (SELECT COALESCE(sum(private.ped01_comprometido(r.id_producto, r.id_reserva)), 0) FROM private.reservas_pedido r) AS cantidad_comprometida_abierta,
    (SELECT count(*) FROM private.reservas_pedido r WHERE private.ped01_comprometido(r.id_producto, r.id_reserva) < 0) AS reservas_anomalas
),
controles AS (
  SELECT
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03,
    (SELECT jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS comerciales,
    (SELECT habilitada AND fallos_consecutivos = 0 FROM private.fase024_configuracion WHERE id IS TRUE) AS evaluador,
    (SELECT count(*) = 2 AND count(DISTINCT jobname) = 2 AND bool_and(active)
     FROM cron.job WHERE jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push')) AS cron_ok,
    (SELECT count(*) FROM public.solicitudes_contacto WHERE contexto = 'organico') AS consultas_org
),
pruebas(bloque, ok, detalle) AS (
  SELECT '01_migraciones_68',
    total = 68 AND distintas = 68 AND ultima = '20261220045051'
    AND n64 = 64 AND h64 = '91ed275c37adf1b6e1d72e0c5d36daf1'
    AND n67 = 67 AND h67 = 'b42fc1eade6c74756dd1d010b783b73d'
    AND trio = 3 AND comp01_68 = 1 AND ya_69 = 0
    AND h68 = '8b262902c2ef9c8b22c898818c83bfdd',
    pg_catalog.to_jsonb(m)
  FROM mig m
  UNION ALL
  SELECT '02_funcion_ped01_previa',
    count(*) = 1
    AND bool_and(
      prosecdef IS FALSE
      AND owner = 'postgres'
      AND proconfig IS NOT DISTINCT FROM ARRAY['search_path=""']
      AND fuga_acl IS FALSE
      AND sha256_cuerpo = '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5'
    ),
    COALESCE((SELECT pg_catalog.jsonb_build_object(
      'sha256_cuerpo', sha256_cuerpo, 'owner', owner, 'secdef', prosecdef, 'fuga_acl', fuga_acl
    ) FROM fn_prev), '{}'::jsonb)
  FROM fn_prev
  UNION ALL
  SELECT '03_rpcs_comp01',
    count(*) = 6 AND bool_and(ok),
    pg_catalog.jsonb_object_agg(firma, pg_catalog.jsonb_build_object('ok', ok, 'argumentos', argumentos))
  FROM rpcs_check
  UNION ALL
  SELECT '04_acuerdos_contraofertas',
    true,
    pg_catalog.to_jsonb(a)
  FROM acuerdos a
  UNION ALL
  SELECT '05_pedidos_reservas',
    reservas_anomalas = 0 AND pedidos_v2_previos = 0,
    pg_catalog.to_jsonb(p)
  FROM ped_res p
  UNION ALL
  SELECT '06_controles_estado',
    fase073 IS TRUE AND org03 IS FALSE AND evaluador IS TRUE AND cron_ok IS TRUE
    AND consultas_org = 0
    AND comerciales @> '{"inventario":true,"ventas_externas":true,"confirmar_pedidos":true}'::jsonb,
    pg_catalog.to_jsonb(c)
  FROM controles c
)
SELECT '00_RESUMEN_GLOBAL' AS bloque,
       bool_and(ok) AS ok,
       pg_catalog.jsonb_build_object(
         'dictamen', CASE WHEN bool_and(ok) THEN 'OK_PREVIA_PED01' ELSE 'REVISAR_ALERTAS' END,
         'aprobadas', count(*) FILTER (WHERE ok IS TRUE),
         'totales', count(*),
         'alertas', COALESCE(pg_catalog.string_agg(bloque, ', ' ORDER BY bloque) FILTER (WHERE ok IS NOT TRUE), 'ninguna')
       ) AS detalle
FROM pruebas
UNION ALL
SELECT bloque, ok, detalle FROM pruebas ORDER BY bloque;

ROLLBACK;
