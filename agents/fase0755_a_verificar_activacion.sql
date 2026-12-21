-- FASE-07.5.5.A — Verificación posterior de solo lectura tras activar exclusivamente FASE073.
-- Confirma FASE073=true, ORG03=false, evaluador nuevo operativo sin transiciones automáticas,
-- reserva abierta protegida, controles comerciales y Cron intactos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH checks AS (
  SELECT '01_fase073_activo_y_auditado' AS verificacion,
    CASE WHEN (SELECT count(*) = 1 AND bool_and(habilitada = true) FROM private.fase073_control WHERE id IS TRUE)
      AND EXISTS (SELECT 1 FROM private.fase073_historia WHERE entidad = 'fase073_control' AND operacion = 'UPDATE')
      THEN 'OK' ELSE 'ALERTA' END AS estado,
    'fase073=' || COALESCE((SELECT habilitada::text FROM private.fase073_control WHERE id IS TRUE), 'ausente') AS detalle

  UNION ALL
  SELECT '02_org03_sigue_desactivado',
    CASE WHEN (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.org03_control WHERE id IS TRUE)
      THEN 'OK' ELSE 'ALERTA' END,
    'org03=' || COALESCE((SELECT habilitada::text FROM private.org03_control WHERE id IS TRUE), 'ausente')

  UNION ALL
  SELECT '03_historial_67_intacto',
    CASE WHEN (SELECT count(*) = 67 AND max(version::text) = '20261219000003' FROM supabase_migrations.schema_migrations)
      AND (SELECT count(*) = 64 AND pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text)) = '91ed275c37adf1b6e1d72e0c5d36daf1'
           FROM supabase_migrations.schema_migrations WHERE version::text <= '20261218000005')
      THEN 'OK' ELSE 'ALERTA' END,
    '67 migraciones (última 20261219000003) y 64 previas intactas'

  UNION ALL
  SELECT '04_evaluador_y_reserva_abierta',
    CASE WHEN NOT EXISTS (
      SELECT 1 FROM private.fase021_evaluar((pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date, NULL, NULL, 100) e
      WHERE 'reserva_abierta' = ANY(e.bloqueos) AND e.es_candidato
    )
    AND EXISTS (
      SELECT 1 FROM private.fase021_evaluar((pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date, NULL, NULL, 100) e
      WHERE 'reserva_abierta' = ANY(e.bloqueos)
    )
    AND EXISTS (SELECT 1 FROM private.fase021_reglas WHERE id_regla = 1 AND id_tipo IS NULL AND dias_alternativos = 120 AND dias_revision_organica >= 120)
    THEN 'OK' ELSE 'ALERTA' END,
    'private.fase021_evaluar delega al nuevo motor; reserva abierta bloqueada; id_regla=1 intacta'

  UNION ALL
  SELECT '05_comercio_cron_y_chat_intactos',
    CASE WHEN (
      SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')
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
    AND (SELECT count(*) FROM public.solicitudes_contacto WHERE contexto IS DISTINCT FROM 'comercial') = 0
    THEN 'OK' ELSE 'ALERTA' END,
    'Controles comerciales=true, 0 anomalías de reserva, 2 cron activos y 0 solicitudes no comerciales'
)
SELECT '00_RESUMEN_GLOBAL' AS verificacion,
  CASE WHEN bool_and(estado = 'OK') THEN 'OK_LISTO' ELSE 'ALERTA_REVISAR' END AS estado,
  jsonb_agg(jsonb_build_object('verificacion', verificacion, 'estado', estado))::text AS detalle
FROM checks
UNION ALL
SELECT verificacion, estado, detalle FROM checks
ORDER BY 1;

ROLLBACK;
