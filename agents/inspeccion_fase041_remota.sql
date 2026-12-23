-- FASE-04.1 · Inspección remota previa (SOLO LECTURA) en Supabase.
-- Ejecutar completo en SQL Editor antes de cualquier instalación. No expone datos personales ni secretos.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '25s';
SET LOCAL lock_timeout = '3s';

WITH
roles_objetivo(rol) AS (
  VALUES ('anon'), ('authenticated'), ('authenticator'), ('service_role'), ('agro_direct_sale_executor'), ('postgres')
),
ext_objetivo(nombre) AS (
  VALUES ('pg_cron'), ('pg_net'), ('pgcrypto'), ('supabase_vault')
),
tablas_req(esquema, nombre) AS (
  VALUES
    ('public', 'productos'),
    ('public', 'categorias_agricolas'),
    ('public', 'usuarios'),
    ('public', 'tipos_usuario'),
    ('public', 'fases_comercializacion'),
    ('public', 'historial_fases_producto'),
    ('public', 'movimientos_inventario'),
    ('public', 'pedidos'),
    ('public', 'detalles_pedido'),
    ('public', 'alertas_notificaciones'),
    ('public', 'dispositivos_fcm'),
    ('private', 'reservas_pedido'),
    ('private', 'negociaciones_comerciales'),
    ('private', 'agro_operaciones_comerciales'),
    ('private', 'fase021_reglas'),
    ('private', 'fase021_cosechas'),
    ('private', 'fase022_operaciones'),
    ('private', 'fase023_propuestas'),
    ('private', 'fase023_operaciones'),
    ('private', 'fase023_eventos_aviso'),
    ('private', 'fase023_ejecuciones_lote'),
    ('private', 'fase024_configuracion'),
    ('private', 'fase024_historial_programacion'),
    ('private', 'fase024_operaciones'),
    ('private', 'fase025_notificaciones'),
    ('private', 'fase025_cola_push')
),
rutinas_req(firma) AS (
  VALUES
    ('private.has_role(text)'),
    ('private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)'),
    ('private.agro_inventario_cambio_fase()'),
    ('private.agro_operacion_habilitada(text)'),
    ('private.ped01_comprometido(uuid,uuid)'),
    ('agro_direct_sale_private.jwt_user_id()'),
    ('public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)'),
    ('public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)'),
    ('public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)'),
    ('public.agro_resumir_mis_publicaciones(uuid[])')
),
migraciones_xml AS (
  SELECT CASE
    WHEN to_regclass('supabase_migrations.schema_migrations') IS NOT NULL
     AND has_schema_privilege(current_user, 'supabase_migrations', 'USAGE')
     AND has_table_privilege(current_user, 'supabase_migrations.schema_migrations', 'SELECT')
    THEN query_to_xml(
      'SELECT m.version::text AS version, coalesce(m.name, '''') AS name '
      || 'FROM supabase_migrations.schema_migrations m ORDER BY m.version',
      false, false, ''
    )
  END AS doc
),
migraciones AS (
  SELECT
    coalesce(xpath('string-join(//row/version, ",")', doc)::text, '') AS versiones_csv,
    (xpath('count(//row)', doc))[1]::text::integer AS total_migraciones,
    (
      SELECT jsonb_agg(jsonb_build_object('version', x.v, 'name', x.n) ORDER BY x.v)
      FROM xmltable(
        '//row' PASSING doc
        COLUMNS v text PATH 'version', n text PATH 'name'
      ) x
      WHERE x.v >= '20261215000000'
    ) AS recientes,
    (
      SELECT md5(string_agg(x.v || ':' || x.n, '|' ORDER BY x.v))
      FROM xmltable(
        '//row' PASSING doc
        COLUMNS v text PATH 'version', n text PATH 'name'
      ) x
    ) AS huella_md5,
    (
      SELECT max(x.v)
      FROM xmltable('//row' PASSING doc COLUMNS v text PATH 'version') x
    ) AS ultima_version
  FROM migraciones_xml
),
controles_xml AS (
  SELECT CASE
    WHEN to_regclass('private.agro_operaciones_comerciales') IS NOT NULL
     AND has_table_privilege(current_user, 'private.agro_operaciones_comerciales', 'SELECT')
    THEN query_to_xml(
      'SELECT operacion::text AS operacion, habilitada::text AS habilitada '
      || 'FROM private.agro_operaciones_comerciales ORDER BY operacion',
      false, false, ''
    )
  END AS doc
),
jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_schema_privilege(current_user, 'cron', 'USAGE')
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT j.jobid::text AS jobid, coalesce(j.jobname, '''') AS jobname, '
      || 'j.schedule::text AS schedule, j.active::text AS active '
      || 'FROM cron.job j ORDER BY j.jobid',
      false, false, ''
    )
  END AS doc
),
informe(seccion, objeto, estado, detalle) AS (
  -- 00. Contexto de sesión y zona horaria
  SELECT '00_sesion_zona', 'servidor', 'CONTEXTO', jsonb_build_object(
    'postgres', current_setting('server_version_num'),
    'timezone', current_setting('TimeZone'),
    'cron_timezone', current_setting('cron.timezone', true),
    'usuario_actual', current_user,
    'aislamiento', current_setting('transaction_isolation'),
    'solo_lectura', current_setting('transaction_read_only'),
    'overrides_rol_db', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'db', d.datname, 'rol', r.rolname, 'config', s.setconfig
      )), '[]'::jsonb)
      FROM pg_db_role_setting s
      LEFT JOIN pg_database d ON d.oid = s.setdatabase
      LEFT JOIN pg_roles r ON r.oid = s.setrole
    )
  )

  UNION ALL
  -- 01. Historial de migraciones remotas (sin asumir que siguen siendo 59)
  SELECT '01_migraciones', 'supabase_migrations.schema_migrations',
    CASE
      WHEN m.total_migraciones IS NULL THEN 'NO_LEGIBLE'
      WHEN m.total_migraciones = 59 AND m.ultima_version = '20261216221007' THEN 'SIN_CAMBIOS_DESDE_FASE022'
      ELSE 'CAMBIO_DETECTADO_REVISAR'
    END,
    jsonb_build_object(
      'total_actual', m.total_migraciones,
      'referencia_previa', 59,
      'ultima_version_actual', m.ultima_version,
      'ultima_version_previa', '20261216221007',
      'huella_md5', m.huella_md5,
      'migraciones_desde_20261215', coalesce(m.recientes, '[]'::jsonb)
    )
  FROM migraciones m

  UNION ALL
  -- 02. Roles internos esperados
  SELECT '02_roles', r.rol,
    CASE WHEN p.oid IS NOT NULL THEN 'PRESENTE' ELSE 'AUSENTE' END,
    jsonb_build_object('rolsuper', p.rolsuper, 'rolbypassrls', p.rolbypassrls)
  FROM roles_objetivo r
  LEFT JOIN pg_roles p ON p.rolname = r.rol

  UNION ALL
  -- 03. Extensiones y pg_cron / pg_net
  SELECT '03_extensiones', e.nombre,
    CASE WHEN x.extname IS NOT NULL THEN 'INSTALADA'
         WHEN a.name IS NOT NULL THEN 'DISPONIBLE_NO_INSTALADA'
         ELSE 'NO_DISPONIBLE' END,
    jsonb_build_object(
      'version_instalada', x.extversion,
      'version_disponible', a.default_version,
      'esquema', n.nspname
    )
  FROM ext_objetivo e
  LEFT JOIN pg_extension x ON x.extname = e.nombre
  LEFT JOIN pg_namespace n ON n.oid = x.extnamespace
  LEFT JOIN pg_available_extensions a ON a.name = e.nombre

  UNION ALL
  SELECT '03_extensiones', 'cron.job',
    CASE WHEN to_regnamespace('cron') IS NULL THEN 'ESQUEMA_CRON_AUSENTE' ELSE 'CRON_PRESENTE' END,
    jsonb_build_object(
      'jobs', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'jobid', x.jobid, 'jobname', x.jobname, 'schedule', x.schedule, 'active', x.active
        ))
        FROM jobs_xml j,
        xmltable('//row' PASSING j.doc COLUMNS jobid text PATH 'jobid', jobname text PATH 'jobname',
          schedule text PATH 'schedule', active text PATH 'active') x
      ), '[]'::jsonb)
    )

  UNION ALL
  -- 04. Tablas existentes, columnas, tipos y RLS
  SELECT '04_tablas', t.esquema || '.' || t.nombre,
    CASE
      WHEN c.oid IS NOT NULL AND t.nombre LIKE 'fase02%' THEN 'COLISION_YA_EXISTE'
      WHEN c.oid IS NOT NULL THEN 'OK'
      WHEN t.nombre LIKE 'fase02%' THEN 'LIBRE_PARA_INSTALAR'
      ELSE 'FALTANTE'
    END,
    jsonb_build_object(
      'rls', c.relrowsecurity,
      'force_rls', c.relforcerowsecurity,
      'columnas', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'nombre', a.attname,
          'tipo', format_type(a.atttypid, a.atttypmod),
          'notnull', a.attnotnull
        ) ORDER BY a.attnum), '[]'::jsonb)
        FROM pg_attribute a
        WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
      )
    )
  FROM tablas_req t
  LEFT JOIN pg_namespace n ON n.nspname = t.esquema
  LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = t.nombre AND c.relkind IN ('r','p')

  UNION ALL
  -- 05. Privilegios RLS y publicación Realtime relevante
  SELECT '05_realtime_y_permisos', 'public.alertas_notificaciones / dispositivos_fcm', 'VERIFICACION',
    jsonb_build_object(
      'alertas_select_auth', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'SELECT'),
      'alertas_insert_auth', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'INSERT'),
      'alertas_update_tabla_auth', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'UPDATE'),
      'alertas_update_leida_auth', has_column_privilege('authenticated', 'public.alertas_notificaciones', 'leida', 'UPDATE'),
      'alertas_update_otras_cols_auth', (
        SELECT coalesce(jsonb_agg(a.attname ORDER BY a.attnum), '[]'::jsonb)
        FROM pg_attribute a
        WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
          AND a.attnum > 0 AND NOT a.attisdropped
          AND a.attname <> 'leida'
          AND has_column_privilege('authenticated', 'public.alertas_notificaciones', a.attname, 'UPDATE')
      ),
      'alertas_realtime', EXISTS (
        SELECT 1 FROM pg_publication_tables pt
        WHERE pt.pubname = 'supabase_realtime' AND pt.schemaname = 'public' AND pt.tablename = 'alertas_notificaciones'
      ),
      'dispositivos_fcm_realtime', EXISTS (
        SELECT 1 FROM pg_publication_tables pt
        WHERE pt.pubname = 'supabase_realtime' AND pt.schemaname = 'public' AND pt.tablename = 'dispositivos_fcm'
      ),
      'politicas_alertas_y_fcm', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'tabla', pol.tablename, 'politica', pol.policyname, 'cmd', pol.cmd, 'roles', pol.roles
        ) ORDER BY pol.tablename, pol.policyname), '[]'::jsonb)
        FROM pg_policies pol
        WHERE pol.schemaname = 'public' AND pol.tablename IN ('alertas_notificaciones', 'dispositivos_fcm')
      )
    )

  UNION ALL
  -- 06. Funciones prerequisito y posibles colisiones de nombres
  SELECT '06_funciones_req', r.firma,
    CASE WHEN p.oid IS NOT NULL THEN 'OK' ELSE 'FALTANTE' END,
    jsonb_build_object(
      'security_definer', p.prosecdef,
      'owner', pg_get_userbyid(p.proowner),
      'config', coalesce(p.proconfig, ARRAY[]::text[])
    )
  FROM rutinas_req r
  LEFT JOIN pg_proc p ON p.oid = to_regprocedure(r.firma)

  UNION ALL
  SELECT '06_colisiones_rutinas', n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
    'COLISION_DETECTADA',
    jsonb_build_object('owner', pg_get_userbyid(p.proowner), 'security_definer', p.prosecdef)
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE (
    (n.nspname IN ('public', 'private') AND p.proname ~ '^fase02[1-5]_')
    OR (
      n.nspname = 'public'
      AND p.proname = ANY(ARRAY[
        'agro_evaluar_mis_fases',
        'agro_consultar_cosecha',
        'agro_confirmar_cosecha',
        'agro_admin_configurar_periodos',
        'agro_admin_listar_periodos',
        'agro_sincronizar_mis_propuestas_fase',
        'agro_listar_mis_propuestas_fase',
        'agro_consultar_propuesta_fase',
        'agro_posponer_propuesta_fase',
        'agro_rechazar_propuesta_fase',
        'agro_aceptar_propuesta_fase',
        'agro_admin_consultar_programacion_fases',
        'agro_admin_configurar_programacion_fases',
        'agro_admin_activar_programacion_fases',
        'agro_admin_recuperar_evaluacion_fases',
        'agro_contar_notificaciones_fase',
        'agro_listar_notificaciones_fase',
        'agro_marcar_notificaciones_fase_leidas',
        'agro_resolver_notificacion_fase'
      ])
    )
  )

  UNION ALL
  -- 07. Salud agregada de inventario, historial, pedidos y controles comerciales (sin PII)
  SELECT '07_consistencia_operativa', 'resumen_comercial_e_inventario', 'AUDITORIA',
    jsonb_build_object(
      'controles_comerciales', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'operacion', x.operacion, 'habilitada', x.habilitada
        ))
        FROM controles_xml c,
        xmltable('//row' PASSING c.doc COLUMNS operacion text PATH 'operacion',
          habilitada text PATH 'habilitada') x
      ), '[]'::jsonb),
      'productos_por_fase', (
        SELECT coalesce(jsonb_object_agg(f.nombre_fase, cnt), '{}'::jsonb)
        FROM (
          SELECT coalesce(f.nombre_fase, 'sin_fase') AS nombre_fase, count(*) AS cnt
          FROM public.productos p
          LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
          GROUP BY 1
        ) f
      ),
      'empates_historial_utc', (
        SELECT count(*) FROM (
          SELECT id_producto, fecha_transicion
          FROM public.historial_fases_producto
          GROUP BY 1, 2
          HAVING count(*) > 1
        ) d
      ),
      'reservas_resumen_ped01', (
        SELECT jsonb_build_object(
          'totales', count(*),
          'abiertas', count(*) FILTER (WHERE s.saldo > 0),
          'cerradas', count(*) FILTER (WHERE s.saldo = 0),
          'anomalas', count(*) FILTER (
            WHERE s.saldo < 0 OR (s.saldo = 0) IS DISTINCT FROM (s.estado_pedido IN ('entregado', 'cancelado'))
          ),
          'cantidad_comprometida_abierta', coalesce(sum(s.saldo) FILTER (WHERE s.saldo > 0), 0)
        )
        FROM (
          SELECT r.id_reserva, o.estado_pedido,
            private.ped01_comprometido(r.id_producto, r.id_reserva) AS saldo
          FROM private.reservas_pedido r
          LEFT JOIN public.pedidos o ON o.id_pedido = r.id_pedido
        ) s
      ),
      'pedidos_totales', (SELECT count(*) FROM public.pedidos)
    )
)
SELECT seccion, objeto, estado, detalle
FROM informe
ORDER BY seccion, objeto;

ROLLBACK;
