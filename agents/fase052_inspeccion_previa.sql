-- AGRO+ · FASE-05.2: Inspección previa de solo lectura para notificaciones push (pg_net, Vault y cola FASE-02.5).
-- Ejecutar en Supabase SQL Editor antes de instalar pg_net o habilitar el despacho push.

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

WITH
push_cola AS (
  SELECT estado, count(*) AS cantidad
  FROM private.fase025_cola_push
  GROUP BY estado
),
vault_xml AS (
  SELECT CASE
    WHEN to_regclass('vault.secrets') IS NOT NULL
     AND has_table_privilege(current_user, 'vault.secrets', 'SELECT')
    THEN query_to_xml(
      'SELECT name::text FROM vault.secrets WHERE name IN (''agro_fase052_edge_url'',''agro_fase052_push_hmac_secret'',''agro_fase052_gateway_jwt'') ORDER BY name',
      false, false, ''
    )
  END AS doc
),
vault_nombres AS (
  SELECT coalesce(jsonb_agg(x.name ORDER BY x.name), '[]'::jsonb) AS presentes
  FROM vault_xml vx,
    xmltable('//row' PASSING vx.doc COLUMNS name text PATH 'name') x
),
cfg_xml AS (
  SELECT CASE
    WHEN to_regclass('private.fase025_push_config') IS NOT NULL
    THEN query_to_xml(
      'SELECT habilitado::text, cron_expresion::text, nombre_tarea::text, max_reintentos::text, fallos_consecutivos::text FROM private.fase025_push_config WHERE id IS TRUE',
      false, false, ''
    )
  END AS doc
),
informe(seccion, clave, estado, detalle) AS (
  SELECT '01_extensiones', 'pg_net_y_requisitos',
    CASE
      WHEN (SELECT extversion FROM pg_extension WHERE extname = 'pg_net') IS NOT NULL
       AND to_regnamespace('net') IS NOT NULL
       AND EXISTS (
         SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'net' AND p.proname = 'http_post'
       )
      THEN 'PG_NET_INSTALADA'
      WHEN (SELECT default_version FROM pg_available_extensions WHERE name = 'pg_net') IS NOT NULL
      THEN 'PG_NET_DISPONIBLE_NO_INSTALADA'
      ELSE 'PG_NET_NO_DISPONIBLE'
    END,
    jsonb_build_object(
      'pg_net_disponible', (SELECT default_version FROM pg_available_extensions WHERE name = 'pg_net'),
      'pg_net_instalada', (SELECT extversion FROM pg_extension WHERE extname = 'pg_net'),
      'pgcrypto_instalada', (SELECT extversion FROM pg_extension WHERE extname = 'pgcrypto'),
      'hmac_schema', (
        SELECT n.nspname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE p.proname = 'hmac' AND pg_get_function_identity_arguments(p.oid) = 'bytea, bytea, text'
        LIMIT 1
      ),
      'vault_instalada', (SELECT extversion FROM pg_extension WHERE extname = 'supabase_vault'),
      'pg_cron_instalada', (SELECT extversion FROM pg_extension WHERE extname = 'pg_cron'),
      'net_http_response_existe', to_regclass('net._http_response') IS NOT NULL
    )

  UNION ALL
  SELECT '02_vault_secretos', 'nombres_configurados',
    CASE
      WHEN (SELECT presentes FROM vault_nombres) @> '["agro_fase052_edge_url","agro_fase052_gateway_jwt","agro_fase052_push_hmac_secret"]'::jsonb
      THEN 'VAULT_LISTO'
      ELSE 'PENDIENTE_CONFIGURAR_SECRETOS'
    END,
    jsonb_build_object('secretos_encontrados', (SELECT presentes FROM vault_nombres))

  UNION ALL
  SELECT '03_cola_y_dispositivos', 'estado_fase025',
    'SOLO_LECTURA',
    jsonb_build_object(
      'despacho_push_instalado', to_regclass('private.fase025_push_config') IS NOT NULL,
      'config_push', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'habilitado', x.habilitado, 'cron_expresion', x.cron_expresion,
          'nombre_tarea', x.nombre_tarea, 'max_reintentos', x.max_reintentos,
          'fallos_consecutivos', x.fallos_consecutivos
        )), '[]'::jsonb)
        FROM cfg_xml cx, xmltable('//row' PASSING cx.doc COLUMNS
          habilitado text PATH 'habilitado',
          cron_expresion text PATH 'cron_expresion',
          nombre_tarea text PATH 'nombre_tarea',
          max_reintentos text PATH 'max_reintentos',
          fallos_consecutivos text PATH 'fallos_consecutivos'
        ) x
      ),
      'cola_por_estado', coalesce((SELECT jsonb_object_agg(estado, cantidad) FROM push_cola), '{}'::jsonb),
      'total_dispositivos_fcm', (SELECT count(*) FROM public.dispositivos_fcm),
      'notificaciones_internas_activas', (SELECT count(*) FROM private.fase025_notificaciones WHERE estado_aviso = 'activo'),
      'controles_comerciales', (SELECT jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales)
    )
)
SELECT seccion, clave, estado, detalle
FROM informe
ORDER BY seccion, clave;

ROLLBACK;
