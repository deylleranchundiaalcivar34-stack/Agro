-- FASE-07.6 · INC-FASE076-01 — Inspección remota READ ONLY de agro_consultar_periodo_publicacion
-- en las tres fases afectadas (Preventa, Venta directa con reserva abierta y Aprovechamiento orgánico),
-- sin modificar datos ni exponer PII, tokens, nombres o mensajes.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH muestra AS (
  SELECT DISTINCT ON (lower(btrim(f.nombre_fase)))
    lower(btrim(f.nombre_fase)) AS fase,
    p.id_producto,
    p.id_productor,
    p.cantidad_disponible,
    private.ped01_comprometido(p.id_producto) AS reservado_actual
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  WHERE lower(btrim(f.nombre_fase)) IN ('preventa', 'venta directa', 'aprovechamiento orgánico')
  ORDER BY
    lower(btrim(f.nombre_fase)),
    (private.ped01_comprometido(p.id_producto) > 0) DESC,
    p.id_producto
),
eval_muestra AS MATERIALIZED (
  -- Ejecuta la RPC bajo rol authenticated y el sub del productor propietario por cada fase.
  SELECT
    m.fase,
    m.id_producto,
    m.cantidad_disponible,
    m.reservado_actual,
    (
      SELECT set_config('request.jwt.claims', jsonb_build_object('sub', m.id_productor::text, 'role', 'authenticated')::text, true)
    ) AS _claims,
    public.agro_consultar_periodo_publicacion(m.id_producto) AS payload
  FROM muestra m
),
meta_rpc AS (
  SELECT
    pg_catalog.pg_get_userbyid(p.proowner)::text AS owner,
    p.prosecdef AS security_definer,
    p.proconfig AS proconfig,
    has_function_privilege('public', p.oid, 'EXECUTE') AS exec_public,
    has_function_privilege('anon', p.oid, 'EXECUTE') AS exec_anon,
    has_function_privilege('authenticated', p.oid, 'EXECUTE') AS exec_authenticated,
    pg_catalog.pg_get_function_arguments(p.oid) AS argumentos
  FROM pg_catalog.pg_proc p
  WHERE p.oid = to_regprocedure('public.agro_consultar_periodo_publicacion(uuid)')
),
resumen AS (
  SELECT
    e.fase,
    e.id_producto,
    e.cantidad_disponible,
    e.reservado_actual,
    (
      SELECT pg_catalog.jsonb_object_agg(k, jsonb_typeof(v))
      FROM jsonb_each(e.payload) AS kv(k, v)
    ) AS tipos_json,
    e.payload->'origen' AS origen,
    e.payload->'duracion' AS duracion,
    e.payload->'dias_en_fase' AS dias_en_fase,
    e.payload->'dias_restantes' AS dias_restantes,
    e.payload->'error_historial' AS error_historial,
    e.payload->'bloqueos' AS bloqueos,
    e.payload->'es_candidato' AS es_candidato,
    jsonb_typeof(e.payload->'id_historial') AS tipo_id_historial
  FROM eval_muestra e
)
SELECT '01_rpc_seguridad_y_firma' AS seccion, to_jsonb(m) AS detalle FROM meta_rpc m
UNION ALL
SELECT '02_payload_' || replace(r.fase, ' ', '_'), to_jsonb(r) FROM resumen r
UNION ALL
SELECT '03_conteo_productos_con_historial',
  jsonb_build_object(
    'total_productos', count(*),
    'con_historial_uuid', count(*) FILTER (
      WHERE EXISTS (SELECT 1 FROM public.historial_fases_producto h WHERE h.id_producto = p.id_producto)
    ),
    'clasificados_fase073', (SELECT count(*) FROM private.fase073_clasificacion),
    'tipos_agrupados', (SELECT count(*) FROM private.fase073_mapa)
  )
FROM public.productos p
ORDER BY 1;

ROLLBACK;
