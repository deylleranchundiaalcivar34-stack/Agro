-- FASE-07.6 · Verificación remota READ ONLY posterior a P7–P8 (Tubérculos: Papa / Papa Superchola).
-- Comprueba persistencia de agrupación, auditoría de versiones, retirada efectiva de la regla
-- de ensayo (vigencia 27/12/2026), ausencia de reglas programadas de Papa, conservación de
-- id_regla = 1 y preservación de controles e invariantes del servidor, sin modificar datos ni exponer PII.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH refs_tuberculos AS (
  SELECT
    r.id AS id_referencia,
    r.nombre,
    r.variedad,
    r.estado,
    c.id_categoria,
    c.nombre_categoria,
    m.tipo AS id_tipo,
    m.habilitada,
    m.revision,
    CASE
      WHEN m.referencia IS NULL THEN 'SIN_AGRUPAR'
      WHEN m.referencia = m.tipo THEN 'CANONICO'
      ELSE 'VARIEDAD'
    END AS rol_p7
  FROM public.productos_referencia r
  JOIN public.categorias_agricolas c ON c.id_categoria = r.id_categoria
  LEFT JOIN private.fase073_mapa m ON m.referencia = r.id
  WHERE public.agro_normalizar_nombre_referencia(c.nombre_categoria) LIKE '%tuberculo%'
     OR public.agro_normalizar_nombre_referencia(r.nombre) LIKE '%papa%'
),
resumen_mapa_tuberculos AS (
  SELECT
    count(*) FILTER (WHERE rol_p7 = 'CANONICO')::integer AS canonicos,
    count(*) FILTER (WHERE rol_p7 = 'VARIEDAD')::integer AS variedades,
    count(*) FILTER (WHERE rol_p7 = 'SIN_AGRUPAR' AND estado = 'aprobado')::integer AS sin_agrupar,
    count(*) FILTER (WHERE habilitada IS FALSE)::integer AS inactivas
  FROM refs_tuberculos
),
reglas_actuales AS (
  SELECT
    rg.id_regla,
    rg.id_producto,
    rg.id_categoria,
    rg.id_tipo,
    rg.vigente_desde,
    rg.dias_alternativos AS dias_venta_directa,
    (rg.dias_revision_organica - rg.dias_alternativos) AS dias_canales_alternativos,
    rg.dias_revision_organica
  FROM private.fase021_reglas rg
),
auditoria_historia AS (
  SELECT
    h.evento,
    h.entidad,
    h.operacion,
    h.registrado_en,
    h.anterior,
    h.posterior
  FROM private.fase073_historia h
  WHERE h.entidad IN ('fase073_mapa', 'fase021_reglas')
  ORDER BY h.evento DESC
  LIMIT 30
),
recibos_fase073 AS (
  SELECT
    r.registrado_en,
    r.argumentos->>0 AS tipo_recibo,
    r.argumentos AS argumentos,
    r.resultado AS resultado
  FROM private.fase073_recibos r
  WHERE (r.argumentos->>0) IN ('mapa', 'periodos_tipo')
  ORDER BY r.registrado_en DESC
  LIMIT 20
),
controles_y_reservas AS (
  SELECT
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073_activa,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03_activa,
    (SELECT jsonb_object_agg(operacion, habilitada)
     FROM private.agro_operaciones_comerciales
     WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) AS controles_comerciales,
    (SELECT count(*)::integer FROM private.reservas_pedido r
     WHERE private.ped01_comprometido(r.id_producto, r.id_reserva) > 0) AS reservas_abiertas,
    EXISTS (
      SELECT 1 FROM private.fase021_reglas
      WHERE id_regla = 1 AND id_categoria = 3 AND id_producto IS NULL AND id_tipo IS NULL
        AND dias_alternativos = 120 AND dias_revision_organica = 180
    ) AS regla_historica_1_intacta,
    NOT EXISTS (
      SELECT 1 FROM private.fase021_reglas rg
      JOIN public.productos_referencia r ON r.id = rg.id_tipo
      WHERE public.agro_normalizar_nombre_referencia(r.nombre) LIKE '%papa%'
    ) AS cero_reglas_papa_restantes
)
SELECT '01_resumen_tuberculos' AS seccion, to_jsonb(r) AS detalle
FROM resumen_mapa_tuberculos r
UNION ALL
SELECT '02_mapa_papa_superchola', to_jsonb(rt)
FROM refs_tuberculos rt
WHERE rol_p7 <> 'SIN_AGRUPAR'
   OR public.agro_normalizar_nombre_referencia(rt.nombre) LIKE '%papa%'
UNION ALL
SELECT '03_reglas_vigentes_en_bd', to_jsonb(ra)
FROM reglas_actuales ra
UNION ALL
SELECT '04_auditoria_fase073_historia', to_jsonb(ah)
FROM auditoria_historia ah
UNION ALL
SELECT '05_recibos_fase073', to_jsonb(rf)
FROM recibos_fase073 rf
UNION ALL
SELECT '06_invariantes_y_verificacion', to_jsonb(cr)
FROM controles_y_reservas cr
ORDER BY 1, 2;

ROLLBACK;
