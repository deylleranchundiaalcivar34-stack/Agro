-- AGRO+ · FASE-05.1: Inspección previa de solo lectura para pg_cron e historial completo.
-- Ejecutar completo en Supabase SQL Editor antes de instalar pg_cron o usar HAB-06.2 actualizado.
-- No realiza escrituras ni modifica configuraciones, migraciones o controles comerciales.

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '25s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

WITH
mig_esperadas(version, nombre, grupo) AS (
  VALUES
    ('20261030210826','security_foundation','base'),
    ('20261030211840','phase0_preorders','base'),
    ('20261030213802','registration_profiles','base'),
    ('20261030220422','remove_public_admin_requests','base'),
    ('20261107160013','public_producer_locations','base'),
    ('20261107161259','chat_unique_realtime','base'),
    ('20261108133128','allow_producer_interest','base'),
    ('20261108180000','chat_authenticated_marketplace_initiation','base'),
    ('20261108180259','restore_chat_participant_roles','base'),
    ('20261108190919','public_chat_contact_profiles_and_typing','base'),
    ('20261117120000','add_legumbres_category','base'),
    ('20261118032308','contact_requests_and_notifications','base'),
    ('20261118033120','show_contact_request_message_in_chat','base'),
    ('20261118035024','product_favorites','base'),
    ('20261118041109','chat_read_receipts_and_images','base'),
    ('20261118135349','unified_profile_private_phone','base'),
    ('20261121204148','add_public_location_admin_fields','base'),
    ('20261122040126','fcm_device_tokens_and_message_notifications','base'),
    ('20261202000000','admin_gestionar_categorias','base'),
    ('20261202000001','admin_eliminar_categoria','base'),
    ('20261204000000','base_inventario','base'),
    ('20261204000001','historial_inventario','base'),
    ('20261204000002','recibo_inventario','base'),
    ('20261204182954','notification_created_at','base'),
    ('20261205000001','ventas_externas','base'),
    ('20261205223622','catalogo_agricola_referencia','base'),
    ('20261206221926','admin_actualizar_mi_perfil','base'),
    ('20261206221936','admin_catalogo_agricola','base'),
    ('20261206221939','admin_estadisticas','base'),
    ('20261208000000','piloto_inventario_basico','base'),
    ('20261208000001','piloto_ventas_externas','base'),
    ('20261208000002','chat_conversaciones_unificadas','base'),
    ('20261208000003','chat_lecturas_y_escritura','base'),
    ('20261208000004','chat_realtime_y_push','base'),
    ('20261208000005','negociacion_canonica','base'),
    ('20261208184643','recorridos_privados','base'),
    ('20261209000000','compra_directa_canonica','base'),
    ('20261209000001','pedidos_reservas','base'),
    ('20261209000002','resolucion_reservas','base'),
    ('20261209000003','pedidos_lectura_chat','base'),
    ('20261209000004','mis_pedidos','base'),
    ('20261210000100','revocar_truncate_roles_aplicacion','base'),
    ('20261210001317','reintentos_push_por_dispositivo','base'),
    ('20261210001320','avisos_comerciales_y_navegacion','base'),
    ('20261210002458','limitar_consultas_openrouteservice','base'),
    ('20261210035127','indices_consultas_frecuentes','base'),
    ('20261210203228','ampliar_puntos_y_guardar_borradores_privados','mapas'),
    ('20261212150327','guardar_calculo_recorridos_privados','mapas'),
    ('20261212171109','programar_recorridos_semanales_privados','mapas'),
    ('20261212175710','ejecutar_recorridos_privados','mapas'),
    ('20261212194322','compartir_visitas_comerciales_privadas','mapas'),
    ('20261212221824','solicitudes_visita_comercial','mapas'),
    ('20261214000000','inventario_automatico','hab'),
    ('20261214000001','autorizacion_comercial_general','hab'),
    ('20261215000000','hab031_resumen_publicaciones','hab'),
    ('20261216170405','limitar_reconocimiento_producto','reconocimiento'),
    ('20261216175927','validar_fotos_y_presupuesto_gemini','reconocimiento'),
    ('20261216220439','preservar_precision_incorporacion_visitas','mapas'),
    ('20261216221007','conservar_coordenadas_visitas_al_guardar','mapas'),
    ('20261218000001','fase021_motor_evaluacion','fase02'),
    ('20261218000002','fase022_cosecha_periodos','fase02'),
    ('20261218000003','fase023_propuestas_asistidas','fase02'),
    ('20261218000004','fase024_programacion_control','fase02'),
    ('20261218000005','fase025_notificaciones_avisos','fase02')
),
remoto_mig AS (
  SELECT version::text AS version, name::text AS name
  FROM supabase_migrations.schema_migrations
),
cotejo_mig AS (
  SELECT
    count(r.version) AS total_remotas,
    count(e.version) FILTER (WHERE r.version IS NOT NULL) AS coincidentes,
    array_agg(r.version ORDER BY r.version) FILTER (WHERE e.version IS NULL) AS adicionales_desconocidas,
    array_agg(e.version ORDER BY e.version) FILTER (WHERE r.version IS NULL) AS faltantes,
    array_agg(e.version ORDER BY e.version) FILTER (
      WHERE r.version IS NOT NULL
        AND (
          (e.grupo IN ('mapas','reconocimiento') AND r.name IS DISTINCT FROM e.nombre)
          OR (e.grupo IN ('hab','fase02') AND nullif(r.name, '') IS NOT NULL AND r.name <> e.nombre)
        )
    ) AS nombres_distintos
  FROM mig_esperadas e
  FULL JOIN remoto_mig r ON r.version = e.version
),
cron_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text, jobname::text, schedule::text, command::text, active::text FROM cron.job ORDER BY jobid',
      false, false, ''
    )
  END AS doc
),
cron_jobs AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'jobid', x.jobid, 'jobname', x.jobname, 'schedule', x.schedule, 'command', x.command, 'active', x.active
  ) ORDER BY x.jobid), '[]'::jsonb) AS jobs
  FROM cron_xml cx,
    xmltable('//row' PASSING cx.doc COLUMNS
      jobid text PATH 'jobid',
      jobname text PATH 'jobname',
      schedule text PATH 'schedule',
      command text PATH 'command',
      active text PATH 'active'
    ) x
),
informe(seccion, clave, estado, detalle) AS (
  SELECT '01_entorno', 'zona_horaria_y_postgres',
    CASE
      WHEN coalesce(current_setting('cron.timezone', true), current_setting('TimeZone', true)) IN ('GMT','UTC','America/Guayaquil')
      THEN 'OK'
      ELSE 'REVISAR_ZONA_HORARIA'
    END,
    jsonb_build_object(
      'current_user', current_user,
      'postgres_version', current_setting('server_version'),
      'timezone_servidor', current_setting('TimeZone', true),
      'cron_timezone', current_setting('cron.timezone', true),
      'fecha_guayaquil', (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date,
      'cron_recomendado_00_06_12_18_gye', CASE
        WHEN coalesce(current_setting('cron.timezone', true), current_setting('TimeZone', true)) = 'America/Guayaquil'
        THEN '0 0,6,12,18 * * *'
        ELSE '0 5,11,17,23 * * *'
      END
    )

  UNION ALL
  SELECT '02_extension_pg_cron', 'disponibilidad_e_instalacion',
    CASE
      WHEN (SELECT extversion FROM pg_extension WHERE extname = 'pg_cron') IS NOT NULL
       AND to_regnamespace('cron') IS NOT NULL
       AND to_regclass('cron.job') IS NOT NULL
       AND to_regprocedure('cron.schedule(text,text,text)') IS NOT NULL
      THEN 'INSTALADA'
      WHEN (SELECT default_version FROM pg_available_extensions WHERE name = 'pg_cron') IS NOT NULL
      THEN 'DISPONIBLE_NO_INSTALADA'
      ELSE 'NO_DISPONIBLE'
    END,
    jsonb_build_object(
      'disponible_version', (SELECT default_version FROM pg_available_extensions WHERE name = 'pg_cron'),
      'instalada_version', (SELECT extversion FROM pg_extension WHERE extname = 'pg_cron'),
      'esquema_extension', (SELECT n.nspname FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace WHERE e.extname = 'pg_cron'),
      'esquema_cron_existe', to_regnamespace('cron') IS NOT NULL,
      'cron_job_existe', to_regclass('cron.job') IS NOT NULL,
      'cron_run_details_existe', to_regclass('cron.job_run_details') IS NOT NULL,
      'cron_schedule_existe', to_regprocedure('cron.schedule(text,text,text)') IS NOT NULL,
      'cron_unschedule_existe', to_regprocedure('cron.unschedule(bigint)') IS NOT NULL,
      'permiso_uso_cron', CASE WHEN to_regnamespace('cron') IS NOT NULL THEN has_schema_privilege(current_user, 'cron', 'USAGE') ELSE NULL END
    )

  UNION ALL
  SELECT '03_historial_migraciones', 'conciliacion_64',
    CASE
      WHEN c.total_remotas = 64
       AND c.coincidentes = 64
       AND c.adicionales_desconocidas IS NULL
       AND c.faltantes IS NULL
       AND c.nombres_distintos IS NULL
      THEN 'CONFORME_64'
      ELSE 'DIFERENCIA_HISTORIAL'
    END,
    to_jsonb(c)
  FROM cotejo_mig c

  UNION ALL
  SELECT '04_historial_completo', 'versiones_remotas', 'LISTADO',
    jsonb_build_object(
      'total', (SELECT count(*) FROM remoto_mig),
      'ultimas_10', (
        SELECT coalesce(jsonb_agg(jsonb_build_object('version', r.version, 'name', r.name) ORDER BY r.version DESC), '[]'::jsonb)
        FROM (SELECT version, name FROM remoto_mig ORDER BY version DESC LIMIT 10) r
      ),
      'todas', (
        SELECT coalesce(jsonb_agg(jsonb_build_object('version', r.version, 'name', r.name) ORDER BY r.version), '[]'::jsonb)
        FROM remoto_mig r
      )
    )

  UNION ALL
  SELECT '05_estado_fase024', 'configuracion_y_controles',
    CASE
      WHEN cfg.habilitada IS FALSE
       AND coalesce(ops.controles ->> 'inventario', 'false') = 'true'
       AND coalesce(ops.controles ->> 'ventas_externas', 'false') = 'true'
       AND coalesce(ops.controles ->> 'confirmar_pedidos', 'true') = 'false'
      THEN 'LISTA_PARA_CONFIGURAR'
      ELSE 'REVISAR_ESTADO'
    END,
    jsonb_build_object(
      'configuracion', to_jsonb(cfg),
      'controles_comerciales', ops.controles,
      'reglas_totales', (SELECT count(*) FROM private.fase021_reglas),
      'propuestas_activas', (SELECT count(*) FROM private.fase023_propuestas WHERE estado IN ('pendiente','pospuesta')),
      'notificaciones_total', (SELECT count(*) FROM private.fase025_notificaciones),
      'trabajos_cron', (SELECT jobs FROM cron_jobs)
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
ORDER BY seccion, clave;

ROLLBACK;
