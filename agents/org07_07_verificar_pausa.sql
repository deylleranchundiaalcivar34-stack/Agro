-- ORG-07 · Verificación READ ONLY de pausa controlada.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH pruebas(nombre, ok, detalle) AS (
  SELECT
    '01_registro_71',
    count(*) = 71 AND md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version)) = '333cf66f3a1a35fae4f53e1505163e41',
    jsonb_build_object('total', count(*), 'ultima', max(version))
  FROM supabase_migrations.schema_migrations
  UNION ALL
  SELECT
    '02_pausa_sin_danar_modulos',
    private.org07_habilitada() IS FALSE
      AND (SELECT habilitada FROM private.org03_control WHERE id) IS TRUE
      AND (SELECT habilitada FROM private.fase073_control WHERE id) IS TRUE
      AND (SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
           WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) IS TRUE,
    jsonb_build_object(
      'org07', private.org07_habilitada(),
      'org03', (SELECT habilitada FROM private.org03_control WHERE id),
      'fase073', (SELECT habilitada FROM private.fase073_control WHERE id)
    )
)
SELECT '00_RESUMEN_GLOBAL' AS seccion,
  CASE WHEN bool_and(ok) THEN 'OK_PAUSA_ORG07' ELSE 'ALERTA_PAUSA' END AS estado,
  jsonb_build_object('aprobadas', count(*) FILTER (WHERE ok), 'total', count(*)) AS detalle
FROM pruebas
UNION ALL
SELECT nombre, CASE WHEN ok THEN 'OK' ELSE 'ALERTA' END, detalle
FROM pruebas
ORDER BY seccion;

ROLLBACK;
