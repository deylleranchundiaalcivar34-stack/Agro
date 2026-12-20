-- AGRO+ · FASE-06.1: Verificación integral de reglas, propuestas, notificaciones y pg_cron (SOLO LECTURA).
-- Seguro para ejecutar repetidamente en Supabase SQL Editor antes, durante y después de las pruebas Android.

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

WITH
cron_jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text, jobname::text, schedule::text, active::text '
      'FROM cron.job WHERE jobname LIKE ''agro_fase02%'' ORDER BY jobid',
      false, false, ''
    )
  END AS doc
),
cron_runs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job_run_details') IS NOT NULL
     AND has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
    THEN query_to_xml(
      'SELECT d.jobid::text, d.status::text, d.start_time::text, d.end_time::text, left(coalesce(d.return_message,''''), 160) AS msg '
      'FROM cron.job_run_details d JOIN cron.job j ON j.jobid = d.jobid '
      'WHERE j.jobname = ''agro_fase024_evaluacion_periodica'' ORDER BY d.start_time DESC LIMIT 10',
      false, false, ''
    )
  END AS doc
),
informe(seccion, clave, estado, detalle) AS (
  SELECT '01_reglas_comerciales', 'resumen',
    'SOLO_LECTURA',
    jsonb_build_object(
      'total_reglas', (SELECT count(*) FROM private.fase021_reglas),
      'reglas_categoria', (SELECT count(*) FROM private.fase021_reglas WHERE id_categoria IS NOT NULL),
      'reglas_producto', (SELECT count(*) FROM private.fase021_reglas WHERE id_producto IS NOT NULL),
      'detalle', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id_regla', r.id_regla,
          'ambito', CASE WHEN r.id_producto IS NOT NULL THEN 'producto' ELSE 'categoria' END,
          'id_producto', r.id_producto,
          'id_categoria', r.id_categoria,
          'categoria', c.nombre_categoria,
          'vigente_desde', r.vigente_desde,
          'dias_alternativos', r.dias_alternativos,
          'dias_revision_organica', r.dias_revision_organica
        ) ORDER BY r.vigente_desde DESC, r.id_regla DESC), '[]'::jsonb)
        FROM private.fase021_reglas r
        LEFT JOIN public.categorias_agricolas c ON c.id_categoria = r.id_categoria
      )
    )

  UNION ALL
  SELECT '02_cosechas_confirmadas', 'resumen',
    'SOLO_LECTURA',
    jsonb_build_object(
      'total_cosechas', (SELECT count(*) FROM private.fase021_cosechas),
      'ultimas_15', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id_producto', cs.id_producto,
          'fecha_real_cosecha', cs.fecha_real_cosecha,
          'confirmado_en', cs.confirmado_en
        ) ORDER BY cs.confirmado_en DESC), '[]'::jsonb)
        FROM (SELECT * FROM private.fase021_cosechas ORDER BY confirmado_en DESC LIMIT 15) cs
      )
    )

  UNION ALL
  SELECT '03_propuestas_fase', 'estado_actual',
    CASE
      WHEN EXISTS (
        SELECT 1 FROM private.fase023_propuestas
        WHERE estado IN ('pendiente','pospuesta')
        GROUP BY id_producto HAVING count(*) > 1
      ) THEN 'ALERTA_DUPLICADO_ACTIVO'
      ELSE 'OK'
    END,
    jsonb_build_object(
      'por_estado', coalesce((
        SELECT jsonb_object_agg(estado, cnt)
        FROM (SELECT estado, count(*) AS cnt FROM private.fase023_propuestas GROUP BY estado) s
      ), '{}'::jsonb),
      'ultimas_20', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id_propuesta', pr.id_propuesta,
          'id_producto', pr.id_producto,
          'fase_origen', pr.fase_origen,
          'fase_destino', pr.fase_destino,
          'estado', pr.estado,
          'motivo', pr.motivo,
          'motivo_invalidacion', pr.motivo_invalidacion,
          'proxima_evaluacion_en', pr.proxima_evaluacion_en,
          'generada_en', pr.generada_en,
          'resuelta_en', pr.resuelta_en
        ) ORDER BY pr.actualizada_en DESC), '[]'::jsonb)
        FROM (SELECT * FROM private.fase023_propuestas ORDER BY actualizada_en DESC LIMIT 20) pr
      )
    )

  UNION ALL
  SELECT '04_notificaciones_internas', 'bandeja_y_push_apagado',
    CASE
      WHEN (SELECT habilitado FROM private.fase025_push_config WHERE id IS TRUE) IS FALSE
      THEN 'OK_INTERNAS_ACTIVAS_PUSH_PAUSADO'
      ELSE 'REVISAR_ESTADO_PUSH'
    END,
    jsonb_build_object(
      'notificaciones_por_estado', coalesce((
        SELECT jsonb_object_agg(estado_aviso, cnt)
        FROM (SELECT estado_aviso, count(*) AS cnt FROM private.fase025_notificaciones GROUP BY estado_aviso) s
      ), '{}'::jsonb),
      'no_leidas_activas', (SELECT count(*) FROM private.fase025_notificaciones WHERE estado_aviso = 'activo' AND leida_en IS NULL),
      'cola_push_por_estado', coalesce((
        SELECT jsonb_object_agg(estado, cnt)
        FROM (SELECT estado, count(*) AS cnt FROM private.fase025_cola_push GROUP BY estado) s
      ), '{}'::jsonb),
      'ultimas_15', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id_notificacion', n.id_notificacion,
          'id_propuesta', n.id_propuesta,
          'id_producto', n.id_producto,
          'ciclo_aviso', n.ciclo_aviso,
          'tipo_transicion', n.tipo_transicion,
          'estado_propuesta', n.estado_propuesta,
          'estado_aviso', n.estado_aviso,
          'leida_en', n.leida_en,
          'resuelto_en', n.resuelto_en
        ) ORDER BY n.actualizado_en DESC), '[]'::jsonb)
        FROM (SELECT * FROM private.fase025_notificaciones ORDER BY actualizado_en DESC LIMIT 15) n
      )
    )

  UNION ALL
  SELECT '05_cron_y_controles', 'evaluacion_y_controles',
    CASE
      WHEN cfg.habilitada IS TRUE
       AND coalesce(ops.controles ->> 'inventario', 'false') = 'true'
       AND coalesce(ops.controles ->> 'ventas_externas', 'false') = 'true'
       AND coalesce(ops.controles ->> 'confirmar_pedidos', 'true') = 'false'
      THEN 'OK'
      ELSE 'REVISAR'
    END,
    jsonb_build_object(
      'fecha_guayaquil', (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date,
      'cron_habilitada', cfg.habilitada,
      'cron_expresion', cfg.cron_expresion,
      'ultima_ejecucion_en', cfg.ultima_ejecucion_en,
      'ultimo_estado', cfg.ultimo_estado,
      'fallos_consecutivos', cfg.fallos_consecutivos,
      'trabajos_pg_cron', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'jobid', x.jobid, 'jobname', x.jobname, 'schedule', x.schedule, 'active', x.active
        )), '[]'::jsonb)
        FROM cron_jobs_xml cx, xmltable('//row' PASSING cx.doc COLUMNS
          jobid text PATH 'jobid', jobname text PATH 'jobname',
          schedule text PATH 'schedule', active text PATH 'active'
        ) x
      ),
      'ultimas_corridas_pg_cron', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'jobid', x.jobid, 'status', x.status, 'start_time', x.start_time, 'end_time', x.end_time, 'msg', x.msg
        )), '[]'::jsonb)
        FROM cron_runs_xml rx, xmltable('//row' PASSING rx.doc COLUMNS
          jobid text PATH 'jobid', status text PATH 'status',
          start_time text PATH 'start_time', end_time text PATH 'end_time', msg text PATH 'msg'
        ) x
      ),
      'ultimas_10_corridas_fase024', (
        SELECT coalesce(jsonb_agg(to_jsonb(h) ORDER BY h.iniciado_en DESC, h.id_corrida DESC), '[]'::jsonb)
        FROM (SELECT * FROM private.fase024_historial_programacion ORDER BY iniciado_en DESC, id_corrida DESC LIMIT 10) h
      ),
      'controles_comerciales', ops.controles
    )
  FROM private.fase024_configuracion cfg
  CROSS JOIN (
    SELECT jsonb_object_agg(operacion, habilitada) AS controles
    FROM private.agro_operaciones_comerciales
  ) ops
  WHERE cfg.id IS TRUE
)
SELECT seccion, clave, estado, detalle
FROM informe
ORDER BY seccion;

ROLLBACK;
