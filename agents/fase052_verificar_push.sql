-- AGRO+ · FASE-05.2: Verificación del despacho push, reintentos, errores y deduplicación (SOLO LECTURA).

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

WITH
cfg AS (
  SELECT * FROM private.fase025_push_config WHERE id IS TRUE
),
jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
    THEN query_to_xml(
      'SELECT jobid::text, jobname::text, schedule::text, active::text FROM cron.job '
      'WHERE jobname = ''agro_fase025_despacho_push'' OR command ILIKE ''%fase052_despachar_push_programado%''',
      false, false, ''
    )
  END AS doc
),
jobs AS (
  SELECT x.jobid, x.jobname, x.schedule, x.active::boolean AS active
  FROM jobs_xml jx,
    xmltable('//row' PASSING jx.doc COLUMNS
      jobid text PATH 'jobid', jobname text PATH 'jobname',
      schedule text PATH 'schedule', active text PATH 'active'
    ) x
),
cola_estado AS (
  SELECT estado, count(*) AS cantidad
  FROM private.fase025_cola_push
  GROUP BY estado
),
informe(seccion, estado, detalle) AS (
  SELECT '01_config_y_cron_push',
    CASE
      WHEN to_regnamespace('net') IS NULL THEN 'PG_NET_NO_INSTALADA'
      WHEN c.habilitado AND (SELECT count(*) FROM jobs WHERE active) = 1 THEN 'ACTIVO_UNICO'
      WHEN NOT c.habilitado AND (SELECT count(*) FROM jobs) = 0 THEN 'PAUSADO_LIMPIO'
      ELSE 'DESINCRONIZADO'
    END,
    jsonb_build_object(
      'pg_net_version', (SELECT extversion FROM pg_extension WHERE extname = 'pg_net'),
      'habilitado', c.habilitado,
      'cron_expresion', c.cron_expresion,
      'max_reintentos', c.max_reintentos,
      'fallos_consecutivos', c.fallos_consecutivos,
      'ultima_corrida_en', c.ultima_corrida_en,
      'ultimo_estado', c.ultimo_estado,
      'ultimo_error', c.ultimo_error,
      'trabajos_cron', (SELECT coalesce(jsonb_agg(to_jsonb(j)), '[]'::jsonb) FROM jobs j)
    )
  FROM cfg c

  UNION ALL
  SELECT '02_cola_y_entregas',
    CASE
      WHEN EXISTS (SELECT 1 FROM private.fase025_cola_push WHERE estado = 'fallo_temporal') THEN 'CON_REINTENTOS_PENDIENTES'
      ELSE 'OK'
    END,
    jsonb_build_object(
      'cola_por_estado', coalesce((SELECT jsonb_object_agg(estado, cantidad) FROM cola_estado), '{}'::jsonb),
      'entregas_aceptadas', (SELECT count(*) FROM private.fase025_entregas_push WHERE aceptado_en IS NOT NULL),
      'tokens_invalidados', (SELECT count(*) FROM private.fase025_entregas_push WHERE invalidado_en IS NOT NULL),
      'envios_http_pendientes', (SELECT count(*) FROM private.fase025_push_envios_http WHERE conciliado IS FALSE),
      'ultimos_10_envios_http', (
        SELECT coalesce(jsonb_agg(to_jsonb(h) ORDER BY h.id_envio DESC), '[]'::jsonb)
        FROM (SELECT * FROM private.fase025_push_envios_http ORDER BY id_envio DESC LIMIT 10) h
      )
    )

  UNION ALL
  SELECT '03_seguridad_y_controles',
    CASE
      WHEN (SELECT count(*) FROM (
        SELECT id_notificacion FROM private.fase025_cola_push GROUP BY id_notificacion HAVING count(*) > 1
      ) d) = 0
      AND coalesce(ops.controles ->> 'inventario', 'false') = 'true'
      AND coalesce(ops.controles ->> 'ventas_externas', 'false') = 'true'
      AND coalesce(ops.controles ->> 'confirmar_pedidos', 'true') = 'false'
      THEN 'INTEGRO'
      ELSE 'REVISAR'
    END,
    jsonb_build_object(
      'rls_config', (SELECT relrowsecurity FROM pg_class WHERE oid = 'private.fase025_push_config'::regclass),
      'rls_entregas', (SELECT relrowsecurity FROM pg_class WHERE oid = 'private.fase025_entregas_push'::regclass),
      'rls_envios_http', (SELECT relrowsecurity FROM pg_class WHERE oid = 'private.fase025_push_envios_http'::regclass),
      'execute_anon_autorizar', has_function_privilege('anon', 'public.fase052_autorizar_push(uuid,uuid,text)', 'EXECUTE'),
      'execute_auth_autorizar', has_function_privilege('authenticated', 'public.fase052_autorizar_push(uuid,uuid,text)', 'EXECUTE'),
      'execute_service_autorizar', has_function_privilege('service_role', 'public.fase052_autorizar_push(uuid,uuid,text)', 'EXECUTE'),
      'controles_comerciales', ops.controles
    )
  FROM (
    SELECT jsonb_object_agg(operacion, habilitada) AS controles
    FROM private.agro_operaciones_comerciales
  ) ops
)
SELECT seccion, estado, detalle
FROM informe
ORDER BY seccion;

ROLLBACK;
