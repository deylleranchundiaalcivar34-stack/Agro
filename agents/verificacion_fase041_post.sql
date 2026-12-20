-- FASE-04.1 · Verificación posterior a la instalación del esquema/RPC (SOLO LECTURA).
-- Comprueba migraciones registradas, tablas, RLS, privilegios, ausencia de activación automática y controles intactos.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
SET LOCAL lock_timeout = '3s';

WITH
mig_esperadas(version) AS (
  VALUES
    ('20261218000001'),
    ('20261218000002'),
    ('20261218000003'),
    ('20261218000004'),
    ('20261218000005')
),
tablas_esp(objeto) AS (
  VALUES
    ('private.fase021_reglas'),
    ('private.fase021_cosechas'),
    ('private.fase022_operaciones'),
    ('private.fase023_propuestas'),
    ('private.fase023_operaciones'),
    ('private.fase023_eventos_aviso'),
    ('private.fase023_ejecuciones_lote'),
    ('private.fase024_configuracion'),
    ('private.fase024_historial_programacion'),
    ('private.fase024_operaciones'),
    ('private.fase025_notificaciones'),
    ('private.fase025_cola_push')
),
rpcs_esp(firma) AS (
  VALUES
    ('public.agro_evaluar_mis_fases(uuid,integer)'),
    ('public.agro_consultar_cosecha(uuid)'),
    ('public.agro_confirmar_cosecha(uuid,date,uuid,integer,text)'),
    ('public.agro_admin_configurar_periodos(uuid,date,integer,integer,uuid,integer,bigint,boolean)'),
    ('public.agro_admin_listar_periodos(uuid,integer)'),
    ('public.agro_sincronizar_mis_propuestas_fase(uuid,integer)'),
    ('public.agro_listar_mis_propuestas_fase(text,uuid,uuid,integer)'),
    ('public.agro_consultar_propuesta_fase(uuid)'),
    ('public.agro_posponer_propuesta_fase(uuid,uuid,date,text)'),
    ('public.agro_rechazar_propuesta_fase(uuid,uuid,text,date)'),
    ('public.agro_aceptar_propuesta_fase(uuid,uuid,numeric,numeric,text,boolean,date)'),
    ('public.agro_admin_consultar_programacion_fases()'),
    ('public.agro_admin_configurar_programacion_fases(uuid,text,integer,integer,integer,integer)'),
    ('public.agro_admin_activar_programacion_fases(uuid,boolean,text)'),
    ('public.agro_admin_recuperar_evaluacion_fases(uuid,uuid,boolean,text)'),
    ('public.agro_contar_notificaciones_fase()'),
    ('public.agro_listar_notificaciones_fase(text,boolean,timestamptz,uuid,integer)'),
    ('public.agro_marcar_notificaciones_fase_leidas(uuid[],boolean)'),
    ('public.agro_resolver_notificacion_fase(uuid)')
),
mig_xml AS (
  SELECT CASE
    WHEN to_regclass('supabase_migrations.schema_migrations') IS NOT NULL
     AND has_table_privilege(current_user, 'supabase_migrations.schema_migrations', 'SELECT')
    THEN query_to_xml(
      'SELECT version::text AS v FROM supabase_migrations.schema_migrations WHERE version >= ''20261218000001''',
      false, false, ''
    )
  END AS doc
),
informe(seccion, objeto, estado, detalle) AS (
  SELECT '01_migraciones', m.version,
    CASE WHEN EXISTS (
      SELECT 1 FROM mig_xml mx, xmltable('//row' PASSING mx.doc COLUMNS v text PATH 'v') x
      WHERE x.v = m.version
    ) THEN 'REGISTRADA' ELSE 'NO_REGISTRADA' END,
    jsonb_build_object('verificado_en', statement_timestamp())
  FROM mig_esperadas m

  UNION ALL
  SELECT '02_tablas_privadas', t.objeto,
    CASE
      WHEN c.oid IS NULL THEN 'FALTANTE'
      WHEN NOT c.relrowsecurity THEN 'ALERTA_SIN_RLS'
      WHEN has_table_privilege('authenticated', t.objeto, 'SELECT')
        OR has_table_privilege('anon', t.objeto, 'SELECT')
        OR has_table_privilege('service_role', t.objeto, 'SELECT')
        OR has_table_privilege('agro_direct_sale_executor', t.objeto, 'SELECT')
        THEN 'ALERTA_PRIVILEGIO_EXCESIVO'
      ELSE 'OK_AISLADA'
    END,
    jsonb_build_object('rls', c.relrowsecurity, 'acl', c.relacl::text)
  FROM tablas_esp t
  LEFT JOIN pg_class c ON c.oid = to_regclass(t.objeto)

  UNION ALL
  SELECT '03_rpcs_publicas', r.firma,
    CASE
      WHEN p.oid IS NULL THEN 'FALTANTE'
      WHEN NOT p.prosecdef THEN 'ALERTA_NO_DEFINER'
      WHEN NOT has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'SIN_GRANT_AUTHENTICATED'
      WHEN has_function_privilege('anon', p.oid, 'EXECUTE')
        OR has_function_privilege('public', p.oid, 'EXECUTE') THEN 'ALERTA_EXECUTE_PUBLIC_ANON'
      ELSE 'OK'
    END,
    jsonb_build_object('owner', pg_get_userbyid(p.proowner), 'config', p.proconfig)
  FROM rpcs_esp r
  LEFT JOIN pg_proc p ON p.oid = to_regprocedure(r.firma)

  UNION ALL
  SELECT '04_estado_inicial_seguro', 'automatizacion_pasiva',
    CASE
      WHEN (SELECT count(*) FROM private.fase021_reglas) = 0
       AND (SELECT habilitada FROM private.fase024_configuracion WHERE id IS TRUE) IS FALSE
       AND (SELECT count(*) FROM private.fase025_cola_push WHERE estado <> 'pendiente_configuracion_remota') = 0
      THEN 'OK_PASIVA'
      ELSE 'REVISAR_ESTADO'
    END,
    jsonb_build_object(
      'reglas_creadas', (SELECT count(*) FROM private.fase021_reglas),
      'programacion_habilitada', (SELECT habilitada FROM private.fase024_configuracion WHERE id IS TRUE),
      'propuestas_activas', (SELECT count(*) FROM private.fase023_propuestas),
      'notificaciones', (SELECT count(*) FROM private.fase025_notificaciones),
      'cola_push_no_pasiva', (SELECT count(*) FROM private.fase025_cola_push WHERE estado <> 'pendiente_configuracion_remota')
    )
)
SELECT seccion, objeto, estado, detalle
FROM informe
ORDER BY seccion, objeto;

ROLLBACK;
