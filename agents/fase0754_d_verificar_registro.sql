-- FASE-07.5.4.D — Verificación final de solo lectura tras el registro de migraciones.
-- Comprueba 67 migraciones, historial previo intacto, controles FASE073/ORG03 en false,
-- controles comerciales activos, reserva abierta y trabajos Cron intactos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH resumen AS (
  SELECT
    count(*) AS total,
    max(version::text) AS ultima,
    count(*) FILTER (WHERE version::text <= '20261218000005') AS prev_total,
    pg_catalog.md5(
      pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text)
      FILTER (WHERE version::text <= '20261218000005')
    ) AS prev_md5
  FROM supabase_migrations.schema_migrations
),
esperadas(ver, nom) AS (VALUES
  ('20261219000001', 'fase073_tipos_agricolas_relojes'),
  ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
  ('20261219000003', 'org04_chat_consultas_organicas')
),
checks AS (
  SELECT '01_total_migraciones' AS verificacion,
    CASE WHEN (SELECT total = 67 FROM resumen) THEN 'OK' ELSE 'ALERTA' END AS estado,
    'total=' || (SELECT total FROM resumen) || ' (esperado=67)' AS detalle

  UNION ALL
  SELECT '02_ultima_version',
    CASE WHEN (SELECT ultima = '20261219000003' FROM resumen) THEN 'OK' ELSE 'ALERTA' END,
    'ultima=' || COALESCE((SELECT ultima FROM resumen), '(nula)')

  UNION ALL
  SELECT '03_tres_nuevas_registradas',
    CASE WHEN (
      SELECT count(*) = 3
      FROM esperadas e
      JOIN supabase_migrations.schema_migrations m
        ON m.version::text = e.ver AND m.name::text = e.nom
    ) THEN 'OK' ELSE 'ALERTA' END,
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object('version', m.version, 'name', m.name) ORDER BY m.version)::text
      FROM supabase_migrations.schema_migrations m
      WHERE m.version::text >= '20261219000001'
    ), '[]')

  UNION ALL
  SELECT '04_historial_anterior_intacto',
    CASE WHEN (SELECT prev_total = 64 AND prev_md5 = '91ed275c37adf1b6e1d72e0c5d36daf1' FROM resumen)
      THEN 'OK' ELSE 'ALERTA' END,
    (SELECT 'prev_total=' || prev_total || ', md5=' || COALESCE(prev_md5, '(nulo)') FROM resumen)

  UNION ALL
  SELECT '05_controles_pasivos',
    CASE WHEN (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.fase073_control)
      AND (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.org03_control)
      THEN 'OK' ELSE 'ALERTA' END,
    'fase073=' || COALESCE((SELECT habilitada::text FROM private.fase073_control WHERE id IS TRUE), 'ausente')
      || ', org03=' || COALESCE((SELECT habilitada::text FROM private.org03_control WHERE id IS TRUE), 'ausente')

  UNION ALL
  SELECT '06_comercio_reservas_cron',
    CASE WHEN (
      SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')
    )
    AND (
      SELECT count(*) >= 1 FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    )
    AND NOT EXISTS (
      SELECT 1 FROM private.reservas_pedido r
      LEFT JOIN public.pedidos p USING (id_pedido)
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) < 0 OR p.estado_pedido IS NULL
    )
    AND (SELECT count(*) = 2 FROM cron.job WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push'))
    THEN 'OK' ELSE 'ALERTA' END,
    'Controles comerciales=true, reservas abiertas=' || (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ) || ' (sin anomalías) y 2 cron jobs activos'
)
SELECT '00_RESUMEN_GLOBAL' AS verificacion,
  CASE WHEN bool_and(estado = 'OK') THEN 'OK_LISTO' ELSE 'ALERTA_REVISAR' END AS estado,
  jsonb_agg(jsonb_build_object('verificacion', verificacion, 'estado', estado))::text AS detalle
FROM checks
UNION ALL
SELECT verificacion, estado, detalle FROM checks
ORDER BY 1;

ROLLBACK;
