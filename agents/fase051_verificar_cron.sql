-- AGRO+ · FASE-05.1: Verificación de pg_cron, historial de corridas, errores y deduplicación (SOLO LECTURA).
-- Seguro para ejecutar en cualquier momento en Supabase SQL Editor.

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

WITH
cfg AS (
  SELECT * FROM private.fase024_configuracion WHERE id IS TRUE
),
jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text, jobname::text, schedule::text, command::text, active::text, username::text '
      'FROM cron.job WHERE jobname = ''agro_fase024_evaluacion_periodica'' OR command ILIKE ''%fase024_ejecutar_programado%'' '
      'ORDER BY jobid',
      false, false, ''
    )
  END AS doc
),
jobs AS (
  SELECT x.jobid::bigint AS jobid, x.jobname, x.schedule, x.command, x.active::boolean AS active, x.username
  FROM jobs_xml jx,
    xmltable('//row' PASSING jx.doc COLUMNS
      jobid text PATH 'jobid',
      jobname text PATH 'jobname',
      schedule text PATH 'schedule',
      command text PATH 'command',
      active text PATH 'active',
      username text PATH 'username'
    ) x
),
runs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job_run_details') IS NOT NULL
     AND has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
    THEN query_to_xml(
      'SELECT d.runid::text, d.jobid::text, d.status::text, d.return_message::text, d.start_time::text, d.end_time::text '
      'FROM cron.job_run_details d '
      'JOIN cron.job j ON j.jobid = d.jobid '
      'WHERE j.jobname = ''agro_fase024_evaluacion_periodica'' OR j.command ILIKE ''%fase024_ejecutar_programado%'' '
      'ORDER BY d.start_time DESC, d.runid DESC LIMIT 20',
      false, false, ''
    )
  END AS doc
),
runs AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'runid', x.runid,
    'jobid', x.jobid,
    'status', x.status,
    'return_message', x.return_message,
    'start_time', x.start_time,
    'end_time', x.end_time
  ) ORDER BY x.start_time DESC), '[]'::jsonb) AS detalles,
  count(*) FILTER (WHERE lower(coalesce(x.status, '')) NOT IN ('succeeded', 'running', 'starting')) AS fallos_cron
  FROM runs_xml rx,
    xmltable('//row' PASSING rx.doc COLUMNS
      runid text PATH 'runid',
      jobid text PATH 'jobid',
      status text PATH 'status',
      return_message text PATH 'return_message',
      start_time text PATH 'start_time',
      end_time text PATH 'end_time'
    ) x
),
dedup AS (
  SELECT
    (SELECT count(*) FROM (
      SELECT id_producto FROM private.fase023_propuestas
      WHERE estado IN ('pendiente','pospuesta')
      GROUP BY id_producto HAVING count(*) > 1
    ) p) AS propuestas_activas_duplicadas,
    (SELECT count(*) FROM (
      SELECT id_propuesta FROM private.fase023_eventos_aviso
      GROUP BY id_propuesta HAVING count(*) > 1
    ) a) AS avisos_duplicados,
    (SELECT count(*) FROM (
      SELECT id_propuesta FROM private.fase025_notificaciones
      GROUP BY id_propuesta HAVING count(*) > 1
    ) n) AS notificaciones_duplicadas
),
informe(seccion, estado, detalle) AS (
  SELECT '01_trabajo_pg_cron',
    CASE
      WHEN to_regnamespace('cron') IS NULL THEN 'PG_CRON_NO_INSTALADA'
      WHEN c.habilitada AND (SELECT count(*) FROM jobs) = 1 AND (SELECT count(*) FROM jobs WHERE active) = 1 THEN 'ACTIVO_UNICO'
      WHEN NOT c.habilitada AND (SELECT count(*) FROM jobs) = 0 THEN 'PAUSADO_LIMPIO'
      ELSE 'DESINCRONIZADO'
    END,
    jsonb_build_object(
      'pg_cron_version', (SELECT extversion FROM pg_extension WHERE extname = 'pg_cron'),
      'timezone_servidor', current_setting('TimeZone', true),
      'cron_timezone', current_setting('cron.timezone', true),
      'habilitada_config', c.habilitada,
      'cron_expresion_config', c.cron_expresion,
      'fallos_consecutivos', c.fallos_consecutivos,
      'cursor_pendiente', c.cursor_pendiente,
      'ultimo_estado', c.ultimo_estado,
      'ultima_ejecucion_en', c.ultima_ejecucion_en,
      'ultimo_error_codigo', c.ultimo_error_codigo,
      'ultimo_error_mensaje', c.ultimo_error_mensaje,
      'trabajos_cron', (SELECT coalesce(jsonb_agg(to_jsonb(j) ORDER BY j.jobid), '[]'::jsonb) FROM jobs j)
    )
  FROM cfg c

  UNION ALL
  SELECT '02_historial_pg_cron',
    CASE WHEN r.fallos_cron = 0 THEN 'SIN_ERRORES_CRON' ELSE 'CON_ERRORES_CRON' END,
    jsonb_build_object('fallos_cron', r.fallos_cron, 'ultimas_20_ejecuciones_cron', r.detalles)
  FROM runs r

  UNION ALL
  SELECT '03_historial_fase024',
    CASE
      WHEN EXISTS (SELECT 1 FROM private.fase024_historial_programacion WHERE estado = 'error_controlado')
      THEN 'CON_ERRORES_CONTROLADOS_REVISAR'
      ELSE 'OK'
    END,
    jsonb_build_object(
      'total_corridas', (SELECT count(*) FROM private.fase024_historial_programacion),
      'completadas', (SELECT count(*) FROM private.fase024_historial_programacion WHERE estado = 'completado'),
      'omitidas_solapamiento', (SELECT count(*) FROM private.fase024_historial_programacion WHERE estado = 'omitido_solapamiento'),
      'omitidas_deshabilitada', (SELECT count(*) FROM private.fase024_historial_programacion WHERE estado = 'omitido_deshabilitada'),
      'errores_controlados', (SELECT count(*) FROM private.fase024_historial_programacion WHERE estado = 'error_controlado'),
      'ultimas_15', (
        SELECT coalesce(jsonb_agg(to_jsonb(h) ORDER BY h.iniciado_en DESC, h.id_corrida DESC), '[]'::jsonb)
        FROM (
          SELECT * FROM private.fase024_historial_programacion
          ORDER BY iniciado_en DESC, id_corrida DESC LIMIT 15
        ) h
      )
    )

  UNION ALL
  SELECT '04_deduplicacion_y_controles',
    CASE
      WHEN d.propuestas_activas_duplicadas = 0
       AND d.avisos_duplicados = 0
       AND d.notificaciones_duplicadas = 0
       AND (SELECT count(*) FROM jobs) <= 1
       AND coalesce(ops.controles ->> 'inventario', 'false') = 'true'
       AND coalesce(ops.controles ->> 'ventas_externas', 'false') = 'true'
       AND coalesce(ops.controles ->> 'confirmar_pedidos', 'true') = 'false'
      THEN 'INTEGRO'
      ELSE 'REVISAR'
    END,
    jsonb_build_object(
      'trabajos_cron_count', (SELECT count(*) FROM jobs),
      'propuestas_activas_duplicadas', d.propuestas_activas_duplicadas,
      'avisos_duplicados', d.avisos_duplicados,
      'notificaciones_duplicadas', d.notificaciones_duplicadas,
      'propuestas_totales', (SELECT count(*) FROM private.fase023_propuestas),
      'avisos_pendientes', (SELECT count(*) FROM private.fase023_eventos_aviso WHERE procesado_en IS NULL),
      'controles_comerciales', ops.controles
    )
  FROM dedup d
  CROSS JOIN (
    SELECT jsonb_object_agg(operacion, habilitada) AS controles
    FROM private.agro_operaciones_comerciales
  ) ops
)
SELECT seccion, estado, detalle
FROM informe
ORDER BY seccion;

ROLLBACK;
