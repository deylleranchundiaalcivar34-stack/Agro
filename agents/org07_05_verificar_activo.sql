-- ORG-07 · Verificación posterior READ ONLY tras activar ORG07.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH pruebas(nombre, ok, detalle) AS (
  SELECT
    '01_registro_71',
    count(*) = 71 AND max(version::text) = '20261221000002'
      AND md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version)) = '333cf66f3a1a35fae4f53e1505163e41',
    jsonb_build_object('total', count(*), 'ultima', max(version))
  FROM supabase_migrations.schema_migrations
  UNION ALL
  SELECT
    '02_controles_activos',
    private.org07_habilitada() IS TRUE
      AND (SELECT habilitada FROM private.org03_control WHERE id) IS TRUE
      AND (SELECT habilitada FROM private.fase073_control WHERE id) IS TRUE
      AND (SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
           WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) IS TRUE
      AND (SELECT count(*) = 2 AND bool_and(active) FROM cron.job
           WHERE jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push')) IS TRUE,
    jsonb_build_object(
      'org07', private.org07_habilitada(),
      'org03', (SELECT habilitada FROM private.org03_control WHERE id),
      'fase073', (SELECT habilitada FROM private.fase073_control WHERE id)
    )
  UNION ALL
  SELECT
    '03_auditoria_activacion',
    EXISTS (
      SELECT 1 FROM private.org03_historia
      WHERE entidad = 'org07_control' AND operacion = 'UPDATE' AND posterior->>'habilitada' = 'true'
    ),
    jsonb_build_object(
      'eventos_org07_control',
      (SELECT count(*) FROM private.org03_historia WHERE entidad = 'org07_control')
    )
  UNION ALL
  SELECT
    '04_aislamiento_inicial',
    (SELECT count(*) = 0 FROM private.org07_entregas)
      AND (SELECT count(*) = 0 FROM public.solicitudes_contacto s
           JOIN private.negociaciones_comerciales n USING (id_solicitud)
           WHERE s.contexto = 'organico'),
    jsonb_build_object('entregas', (SELECT count(*) FROM private.org07_entregas))
)
SELECT '00_RESUMEN_GLOBAL' AS seccion,
  CASE WHEN bool_and(ok) THEN 'OK_ACTIVA_ORG07' ELSE 'ALERTA_ACTIVA' END AS estado,
  jsonb_build_object('aprobadas', count(*) FILTER (WHERE ok), 'total', count(*)) AS detalle
FROM pruebas
UNION ALL
SELECT nombre, CASE WHEN ok THEN 'OK' ELSE 'ALERTA' END, detalle
FROM pruebas
ORDER BY seccion;

ROLLBACK;
