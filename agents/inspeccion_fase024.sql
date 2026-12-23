-- FASE-02.4 · Inspección de solo lectura para pg_cron, permisos y dependencias de programación.
-- Ejecutar completo en SQL Editor y exportar el resultado a CSV. No modifica datos ni expone comandos en claro.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';

WITH
extensiones_objetivo(nombre) AS (
  VALUES ('pg_cron'), ('pg_net'), ('supabase_vault'), ('pgcrypto')
),
roles_objetivo(rol) AS (
  VALUES ('anon'), ('authenticated'), ('authenticator'), ('service_role'), ('agro_direct_sale_executor'), ('postgres')
),
roles AS (
  SELECT r.rol, p.oid, p.rolsuper, p.rolbypassrls
  FROM roles_objetivo r
  LEFT JOIN pg_roles p ON p.rolname = r.rol
),
esquema_cron AS (
  SELECT n.oid, n.nspname, n.nspowner, n.nspacl
  FROM pg_namespace n
  WHERE n.nspname = 'cron'
),
tablas_objetivo(esquema, nombre) AS (
  VALUES
    ('cron', 'job'),
    ('cron', 'job_run_details'),
    ('private', 'fase021_reglas'),
    ('private', 'fase021_cosechas'),
    ('private', 'fase022_operaciones'),
    ('private', 'fase023_propuestas'),
    ('private', 'fase023_operaciones'),
    ('private', 'fase023_eventos_aviso'),
    ('private', 'fase023_ejecuciones_lote'),
    ('private', 'fase024_configuracion'),
    ('private', 'fase024_historial_programacion'),
    ('private', 'fase024_operaciones')
),
rel AS (
  SELECT t.esquema, t.nombre, t.esquema || '.' || t.nombre AS objeto,
         c.oid, c.relkind, c.relrowsecurity, c.relforcerowsecurity, c.relowner, c.relacl, n.oid AS ns
  FROM tablas_objetivo t
  LEFT JOIN pg_namespace n ON n.nspname = t.esquema
  LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = t.nombre AND c.relkind IN ('r','p','v','m','f')
),
rutinas_objetivo(firma) AS (
  VALUES
    ('cron.schedule(text,text)'),
    ('cron.schedule(text,text,text)'),
    ('cron.schedule_in_database(text,text,text,text,text,boolean)'),
    ('cron.unschedule(bigint)'),
    ('cron.unschedule(text)'),
    ('cron.alter_job(bigint,text,text,text,text,boolean)'),
    ('private.fase021_evaluar(date,uuid,uuid,integer)'),
    ('private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)'),
    ('private.fase023_ejecutar_lote(date,integer)'),
    ('private.fase024_ejecutar_programado(text,date,uuid,boolean)'),
    ('public.agro_sincronizar_mis_propuestas_fase(uuid,integer)'),
    ('public.agro_aceptar_propuesta_fase(uuid,uuid,numeric,numeric,text,boolean,date)'),
    ('public.agro_confirmar_cosecha(uuid,date,uuid,integer,text)')
),
rut AS (
  SELECT o.firma, p.oid, p.prosecdef, p.proowner, p.pronamespace,
         coalesce(p.proconfig, ARRAY[]::text[]) AS proconfig
  FROM rutinas_objetivo o
  LEFT JOIN pg_proc p ON p.oid = to_regprocedure(o.firma)
),
-- Consulta dinámica en solo lectura sobre cron.job solo si existe y es legible por la sesión actual.
jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_schema_privilege(current_user, 'cron', 'USAGE')
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT j.jobid::text AS jobid, coalesce(j.jobname, '''') AS jobname, '
      || 'j.schedule::text AS schedule, j.active::text AS active, '
      || 'coalesce(j.database, '''') AS database, coalesce(j.username, '''') AS username, '
      || 'coalesce(j.nodename, '''') AS nodename, md5(coalesce(j.command, '''')) AS command_md5, '
      || '(lower(coalesce(j.command, '''')) ~ ''fase02|agro_'') AS menciona_fase02 '
      || 'FROM cron.job j ORDER BY j.jobid',
      false, false, ''
    )
  END AS doc
),
runs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job_run_details') IS NOT NULL
     AND has_schema_privilege(current_user, 'cron', 'USAGE')
     AND has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
    THEN query_to_xml(
      'SELECT d.jobid::text AS jobid, count(*)::text AS total, '
      || 'count(*) FILTER (WHERE d.status = ''succeeded'')::text AS exitosos, '
      || 'count(*) FILTER (WHERE d.status <> ''succeeded'')::text AS fallidos, '
      || 'max(d.start_time)::text AS ultimo_inicio '
      || 'FROM cron.job_run_details d GROUP BY d.jobid ORDER BY d.jobid',
      false, false, ''
    )
  END AS doc
),
informe(seccion, objeto, estado, detalle) AS (
  SELECT '00_sesion', 'FASE-02.4', 'CONTEXTO', jsonb_build_object(
    'aislamiento', current_setting('transaction_isolation'),
    'solo_lectura', current_setting('transaction_read_only'),
    'postgres', current_setting('server_version_num'),
    'zona', current_setting('TimeZone'),
    'usuario_actual', current_user,
    'fecha_utc', transaction_timestamp() AT TIME ZONE 'UTC'
  )
  UNION ALL
  SELECT '01_extension', e.nombre,
    CASE WHEN x.extname IS NOT NULL THEN 'INSTALADA'
         WHEN a.name IS NOT NULL THEN 'DISPONIBLE_NO_INSTALADA'
         ELSE 'NO_DISPONIBLE' END,
    jsonb_build_object(
      'version_instalada', x.extversion,
      'version_disponible', a.default_version,
      'esquema', n.nspname,
      'reubicable', x.extrelocatable
    )
  FROM extensiones_objetivo e
  LEFT JOIN pg_available_extensions a ON a.name = e.nombre
  LEFT JOIN pg_extension x ON x.extname = e.nombre
  LEFT JOIN pg_namespace n ON n.oid = x.extnamespace
  UNION ALL
  SELECT '02_config_cron', s.name, 'CONFIGURACION', jsonb_build_object(
    'valor', s.setting, 'unidad', s.unit, 'contexto', s.context, 'origen', s.source
  )
  FROM pg_settings s
  WHERE s.name LIKE 'cron.%' OR s.name = 'TimeZone'
  UNION ALL
  SELECT '03_esquema_cron', 'cron',
    CASE WHEN c.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END,
    jsonb_build_object(
      'propietario', pg_get_userbyid(c.nspowner),
      'permisos_uso', (SELECT jsonb_object_agg(u.rol, has_schema_privilege(u.oid, c.oid, 'USAGE'))
                       FROM roles u WHERE u.oid IS NOT NULL AND c.oid IS NOT NULL)
    )
  FROM (SELECT 1) dummy LEFT JOIN esquema_cron c ON true
  UNION ALL
  SELECT '04_relacion', r.objeto,
    CASE WHEN r.oid IS NULL THEN 'AUSENTE'
         WHEN r.esquema = 'private' AND NOT r.relrowsecurity THEN 'REVISAR_RLS'
         ELSE 'PRESENTE' END,
    jsonb_build_object(
      'tipo', r.relkind,
      'propietario', pg_get_userbyid(r.relowner),
      'rls', r.relrowsecurity,
      'permisos', (
        SELECT jsonb_object_agg(u.rol, jsonb_build_object(
          'uso_esquema', has_schema_privilege(u.oid, r.ns, 'USAGE'),
          'privilegios', ARRAY(
            SELECT priv FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE']) priv
            WHERE has_table_privilege(u.oid, r.oid, priv)
          )
        ))
        FROM roles u WHERE u.oid IS NOT NULL AND r.oid IS NOT NULL
      )
    )
  FROM rel r
  UNION ALL
  SELECT '05_rutina', f.firma,
    CASE WHEN f.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END,
    jsonb_build_object(
      'propietario', pg_get_userbyid(f.proowner),
      'security_definer', f.prosecdef,
      'search_path_fijado', EXISTS (SELECT FROM unnest(f.proconfig) cfg WHERE cfg LIKE 'search_path=%'),
      'ejecucion', (
        SELECT jsonb_object_agg(u.rol, jsonb_build_object(
          'uso_esquema', has_schema_privilege(u.oid, f.pronamespace, 'USAGE'),
          'execute', has_function_privilege(u.oid, f.oid, 'EXECUTE')
        ))
        FROM roles u WHERE u.oid IS NOT NULL AND f.oid IS NOT NULL
      )
    )
  FROM rut f
  UNION ALL
  SELECT '06_tareas_cron',
    'job:' || coalesce(nullif(x.jobname, ''), x.jobid),
    CASE WHEN x.active = 'true' THEN 'ACTIVA' ELSE 'PAUSADA' END,
    jsonb_build_object(
      'jobid', x.jobid,
      'jobname', x.jobname,
      'schedule', x.schedule,
      'database', x.database,
      'username', x.username,
      'nodename', x.nodename,
      'command_md5', x.command_md5,
      'menciona_fase02', x.menciona_fase02
    )
  FROM jobs_xml j
  CROSS JOIN LATERAL xmltable(
    '/table/row' PASSING j.doc COLUMNS
      jobid text PATH 'jobid',
      jobname text PATH 'jobname',
      schedule text PATH 'schedule',
      active text PATH 'active',
      database text PATH 'database',
      username text PATH 'username',
      nodename text PATH 'nodename',
      command_md5 text PATH 'command_md5',
      menciona_fase02 text PATH 'menciona_fase02'
  ) x
  WHERE j.doc IS NOT NULL
  UNION ALL
  SELECT '07_historial_cron',
    'job:' || x.jobid,
    CASE WHEN x.fallidos::bigint > 0 THEN 'CON_FALLOS' ELSE 'SIN_FALLOS' END,
    jsonb_build_object(
      'total', x.total::bigint,
      'exitosos', x.exitosos::bigint,
      'fallidos', x.fallidos::bigint,
      'ultimo_inicio', x.ultimo_inicio
    )
  FROM runs_xml r
  CROSS JOIN LATERAL xmltable(
    '/table/row' PASSING r.doc COLUMNS
      jobid text PATH 'jobid',
      total text PATH 'total',
      exitosos text PATH 'exitosos',
      fallidos text PATH 'fallidos',
      ultimo_inicio text PATH 'ultimo_inicio'
  ) x
  WHERE r.doc IS NOT NULL
)
SELECT seccion, objeto, estado, detalle
FROM informe
ORDER BY seccion, objeto, estado;

ROLLBACK;
