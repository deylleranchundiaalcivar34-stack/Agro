-- FASE-07.6 · Grupo 2 (P7–P12) — Inspección remota READ ONLY previa a pruebas con escrituras.
-- Objetivo: identificar categorías, referencias aprobadas candidatas para P7 (agrupación en
-- private.fase073_mapa) y publicaciones existentes/ensayo antes de autorizar cualquier escritura
-- en P7–P12, sin exponer PII ni modificar datos productivos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH alias_agg AS (
  SELECT
    a.id_producto_referencia,
    count(*)::integer AS total_alias,
    array_agg(a.nombre ORDER BY a.nombre) AS aliases
  FROM public.alias_producto_referencia a
  GROUP BY a.id_producto_referencia
),
titulares AS (
  SELECT
    p.id_productor,
    'PRODUCTOR_' || dense_rank() OVER (ORDER BY p.id_productor)::text AS alias_productor
  FROM (SELECT DISTINCT id_productor FROM public.productos) p
),
categorias_resumen AS (
  SELECT
    c.id_categoria,
    c.nombre_categoria,
    count(r.id) FILTER (WHERE r.estado = 'aprobado')::integer AS refs_aprobadas,
    count(r.id) FILTER (WHERE r.estado = 'aprobado' AND m.referencia IS NULL)::integer AS refs_sin_agrupar,
    count(r.id) FILTER (WHERE m.referencia = m.tipo)::integer AS tipos_canonicos,
    count(r.id) FILTER (WHERE m.referencia IS NOT NULL AND m.referencia <> m.tipo)::integer AS variedades_agrupadas,
    (
      SELECT count(*)::integer FROM public.productos p WHERE p.id_categoria = c.id_categoria
    ) AS productos_actuales,
    (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id_regla', rg.id_regla,
        'ambito', CASE
          WHEN rg.id_producto IS NOT NULL THEN 'publicacion'
          WHEN rg.id_tipo IS NOT NULL THEN 'tipo'
          ELSE 'categoria'
        END,
        'vigente_desde', rg.vigente_desde,
        'directa_d', rg.dias_alternativos,
        'alternativos_d', rg.dias_revision_organica - rg.dias_alternativos
      ) ORDER BY rg.id_regla), '[]'::jsonb)
      FROM private.fase021_reglas rg
      WHERE rg.id_categoria = c.id_categoria
    ) AS reglas_categoria
  FROM public.categorias_agricolas c
  LEFT JOIN public.productos_referencia r ON r.id_categoria = c.id_categoria
  LEFT JOIN private.fase073_mapa m ON m.referencia = r.id
  GROUP BY c.id_categoria, c.nombre_categoria
),
referencias_p7 AS (
  SELECT
    r.id AS id_referencia,
    r.id_categoria,
    c.nombre_categoria,
    r.nombre,
    r.variedad,
    r.estado,
    COALESCE(al.total_alias, 0) AS total_alias,
    COALESCE(al.aliases, ARRAY[]::text[]) AS aliases,
    m.tipo AS id_tipo_actual,
    m.habilitada AS mapa_habilitada,
    COALESCE(m.revision, 0) AS mapa_revision,
    CASE
      WHEN r.estado <> 'aprobado' THEN 'NO_APROBADA'
      WHEN m.referencia IS NULL THEN 'SIN_AGRUPAR_CANDIDATA'
      WHEN m.referencia = m.tipo THEN 'CANONICO_ACTUAL'
      ELSE 'VARIEDAD_ACTUAL'
    END AS estado_p7
  FROM public.productos_referencia r
  JOIN public.categorias_agricolas c ON c.id_categoria = r.id_categoria
  LEFT JOIN alias_agg al ON al.id_producto_referencia = r.id
  LEFT JOIN private.fase073_mapa m ON m.referencia = r.id
),
productos_p9_p12 AS (
  SELECT
    p.id_producto,
    t.alias_productor,
    p.nombre_producto,
    p.id_categoria,
    c.nombre_categoria,
    lower(btrim(f.nombre_fase)) AS fase,
    p.estado_publicacion,
    p.cantidad_disponible,
    p.unidad_medida,
    p.fecha_estimada_cosecha::date AS fecha_estimada_cosecha,
    private.ped01_comprometido(p.id_producto) AS reservado_abierto,
    (SELECT count(*)::integer FROM public.movimientos_inventario mi WHERE mi.id_producto = p.id_producto) AS movimientos_inv,
    cl.referencia AS id_referencia_clasificada,
    cos.fecha_real_cosecha,
    EXISTS (
      SELECT 1 FROM private.fase023_propuestas pr
      WHERE pr.id_producto = p.id_producto AND pr.estado = 'pendiente'
    ) AS tiene_propuesta_pendiente,
    EXISTS (
      SELECT 1 FROM private.fase021_reglas rg WHERE rg.id_producto = p.id_producto
    ) AS tiene_regla_propia,
    CASE
      WHEN private.ped01_comprometido(p.id_producto) > 0 THEN 'PROTEGIDO_RESERVA_ABIERTA'
      WHEN EXISTS (SELECT 1 FROM private.fase023_propuestas pr WHERE pr.id_producto = p.id_producto AND pr.estado = 'pendiente')
        THEN 'CON_PROPUESTA_ACTIVA'
      ELSE 'REVISAR_CON_PROPIETARIA'
    END AS cautela_operativa
  FROM public.productos p
  JOIN titulares t ON t.id_productor = p.id_productor
  JOIN public.categorias_agricolas c ON c.id_categoria = p.id_categoria
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  LEFT JOIN private.fase073_clasificacion cl ON cl.producto = p.id_producto
  LEFT JOIN private.fase021_cosechas cos ON cos.id_producto = p.id_producto AND cos.confirmado_por = p.id_productor
),
estado_global AS (
  SELECT
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073_activa,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03_activa,
    (SELECT jsonb_object_agg(operacion, habilitada)
     FROM private.agro_operaciones_comerciales
     WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) AS controles_comerciales,
    (SELECT count(*)::integer FROM cron.job
     WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push')) AS crons_activos
)
SELECT '01_categorias_y_reglas' AS seccion, to_jsonb(cr) AS detalle
FROM categorias_resumen cr
UNION ALL
SELECT '02_referencias_candidatas_p7', to_jsonb(rp)
FROM referencias_p7 rp
UNION ALL
SELECT '03_productos_actuales_sin_pii', to_jsonb(pp)
FROM productos_p9_p12 pp
UNION ALL
SELECT '04_estado_controles_y_cron', to_jsonb(eg)
FROM estado_global eg
ORDER BY 1, 2;

ROLLBACK;
