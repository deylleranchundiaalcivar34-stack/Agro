-- FASE-07.5.1 · Inspección remota previa conjunta (SOLO LECTURA)
-- Alcance: FASE-07.3/07.4 + ORG-03/04/05 + Inventario + Chat + Notificaciones + Seguridad.
-- Ejecutar el bloque completo en Supabase SQL Editor y exportar el resultado único a CSV.
-- Garantías:
--   1. Transacción REPEATABLE READ READ ONLY terminada con ROLLBACK.
--   2. Cero escrituras, cero DDL, cero invocaciones a RPC de negocio.
--   3. Cero secretos, tokens FCM, contraseñas, contenido de Vault, mensajes, PII ni coordenadas exactas.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

WITH
-- 0. Catálogos auxiliares de tablas y rutinas objetivo
tablas_objetivo(ambito, esquema, nombre) AS (
  VALUES
    -- Automatización de fases (base e instalación esperada de FASE-07.3)
    ('fase073_base', 'public', 'productos'),
    ('fase073_base', 'public', 'categorias_agricolas'),
    ('fase073_base', 'public', 'productos_referencia'),
    ('fase073_base', 'public', 'alias_producto_referencia'),
    ('fase073_base', 'public', 'fases_comercializacion'),
    ('fase073_base', 'public', 'historial_fases_producto'),
    ('fase073_base', 'private', 'fase021_reglas'),
    ('fase073_base', 'private', 'fase021_cosechas'),
    ('fase073_base', 'private', 'fase022_operaciones'),
    ('fase073_base', 'private', 'fase023_propuestas'),
    ('fase073_base', 'private', 'fase023_operaciones'),
    ('fase073_base', 'private', 'fase023_eventos_aviso'),
    ('fase073_base', 'private', 'fase023_ejecuciones_lote'),
    ('fase073_base', 'private', 'fase024_configuracion'),
    ('fase073_base', 'private', 'fase024_historial_programacion'),
    ('fase073_base', 'private', 'fase025_notificaciones'),
    ('fase073_base', 'private', 'fase025_cola_push'),
    ('fase073_nuevo', 'private', 'fase073_mapa'),
    ('fase073_nuevo', 'private', 'fase073_clasificacion'),
    ('fase073_nuevo', 'private', 'fase073_recibos'),
    ('fase073_nuevo', 'private', 'fase073_historia'),
    -- Aprovechamiento orgánico e inventario
    ('org_base', 'public', 'alternativas_aprovechamiento'),
    ('org_base', 'public', 'fotografias_producto'),
    ('org_base', 'public', 'ubicaciones_productores_publicas'),
    ('org_base', 'public', 'movimientos_inventario'),
    ('org_base', 'public', 'pedidos'),
    ('org_base', 'public', 'detalles_pedido'),
    ('org_base', 'private', 'reservas_pedido'),
    ('org_base', 'private', 'recibos_pedido'),
    ('org_base', 'private', 'negociaciones_comerciales'),
    ('org_base', 'private', 'ventas_externas'),
    ('org_base', 'private', 'agro_operaciones_comerciales'),
    ('org_base', 'private', 'agro_inventario_corte'),
    ('org_nuevo', 'private', 'org03_lotes'),
    ('org_nuevo', 'private', 'org03_recibos'),
    -- Chat y notificaciones
    ('chat_base', 'public', 'solicitudes_contacto'),
    ('chat_base', 'public', 'conversaciones_privadas'),
    ('chat_base', 'public', 'conversaciones_chats_historicos'),
    ('chat_base', 'public', 'mensajes'),
    ('chat_base', 'public', 'chat03_tarjetas_solicitud'),
    ('chat_base', 'public', 'chat04_lecturas'),
    ('chat_base', 'public', 'chats_lecturas'),
    ('chat_base', 'public', 'alertas_notificaciones'),
    ('chat_base', 'public', 'dispositivos_fcm'),
    ('chat_base', 'private', 'chat05_push_emitidos'),
    ('chat_base', 'private', 'chat05_entregas_v2')
),
rutinas_objetivo(ambito, firma) AS (
  VALUES
    -- FASE-07.3 esperadas (nuevas o reemplazadas) y prerequisitos de fases
    ('fase073_req', 'private.fase021_evaluar(date,uuid,uuid,integer)'),
    ('fase073_req', 'private.fase023_evaluar_producto(uuid,date)'),
    ('fase073_req', 'public.agro_buscar_productos_referencia(text)'),
    ('fase073_req', 'public.agro_admin_configurar_periodos(uuid,date,integer,integer,bigint,integer,uuid,boolean)'),
    ('fase073_req', 'public.agro_admin_listar_periodos(integer,uuid)'),
    ('fase073_req', 'public.agro_consultar_cosecha(uuid)'),
    ('fase073_req', 'public.agro_confirmar_cosecha(uuid,date,uuid,bigint,text)'),
    ('fase073_nuevo', 'public.agro_listar_tipos_agricolas(integer)'),
    ('fase073_nuevo', 'public.agro_admin_agrupar_referencia(uuid,bigint,bigint,boolean,bigint)'),
    ('fase073_nuevo', 'public.agro_clasificar_publicacion(uuid,uuid,bigint,bigint)'),
    ('fase073_nuevo', 'public.agro_admin_configurar_periodos_tipo(uuid,bigint,date,integer,integer,bigint,boolean)'),
    ('fase073_nuevo', 'public.agro_admin_listar_periodos_tipo(bigint)'),
    ('fase073_nuevo', 'public.agro_consultar_periodo_publicacion(uuid)'),
    -- Orgánico, transiciones e inventario
    ('org_req', 'private.has_role(text)'),
    ('org_req', 'private.can_view_product(uuid)'),
    ('org_req', 'private.agro_operacion_habilitada(text)'),
    ('org_req', 'private.agro_inventario_cambio_fase()'),
    ('org_req', 'private.agro_inventario_validar_solicitud()'),
    ('org_req', 'public.agro_inventario_validar_solicitud()'),
    ('org_req', 'private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)'),
    ('org_req', 'private.agro_negociacion_elegible(public.productos,text,text,numeric)'),
    ('org_req', 'public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)'),
    ('org_req', 'public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)'),
    ('org_req', 'public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)'),
    ('org_req', 'public.agro_resumir_mis_publicaciones(uuid[])'),
    ('org_req', 'public.agro_registrar_venta_externa(text,numeric,text)'),
    ('org_req', 'public.agro_ajustar_inventario_libre(text,numeric,text)'),
    ('org_req', 'public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'),
    ('org_req', 'public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)'),
    ('org_req', 'public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'),
    ('org_nuevo', 'public.agro_consultar_mi_disponibilidad_organica(uuid)'),
    ('org_nuevo', 'public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)'),
    ('org_nuevo', 'public.agro_ofrecer_organico(uuid,uuid,bigint)'),
    ('org_nuevo', 'public.agro_retirar_oferta_organica(uuid,uuid,bigint)'),
    ('org_nuevo', 'public.agro_listar_ofertas_organicas(uuid,integer)'),
    -- Chat y notificaciones
    ('chat_req', 'public.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
    ('chat_req', 'private.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
    ('chat_req', 'public.chat03_responder_solicitud(uuid,boolean)'),
    ('chat_req', 'private.chat03_responder_solicitud(uuid,boolean)'),
    ('chat_req', 'private.chat03_acceso(uuid,boolean)'),
    ('chat_req', 'private.neg01_contexto(uuid)'),
    ('chat_req', 'private.notify_contact_request()'),
    ('chat_req', 'private.notify_new_chat_message()'),
    ('chat_req', 'public.chat04_marcar_lectura(uuid,timestamptz)'),
    ('chat_req', 'public.chat05_autorizar_push_v2(uuid,text,uuid)'),
    ('chat_req', 'public.chat05_reservar_dispositivo_v2(text,uuid,text)'),
    ('chat_req', 'public.chat06_resolver_aviso(text,uuid)'),
    ('org04_nuevo', 'public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)'),
    ('org04_nuevo', 'public.agro_contexto_consulta(uuid)')
),
-- Consultas protegidas vía query_to_xml para tolerar tablas/esquemas opcionales
migraciones_xml AS (
  SELECT CASE
    WHEN to_regclass('supabase_migrations.schema_migrations') IS NOT NULL
     AND has_schema_privilege(current_user, 'supabase_migrations', 'USAGE')
     AND has_table_privilege(current_user, 'supabase_migrations.schema_migrations', 'SELECT')
    THEN query_to_xml(
      'SELECT version::text AS v, coalesce(name, '''') AS n '
      || 'FROM supabase_migrations.schema_migrations ORDER BY version',
      false, false, ''
    )
  END AS doc
),
migraciones AS (
  SELECT
    (xpath('count(//row)', doc))[1]::text::integer AS total,
    (SELECT max(x.v) FROM xmltable('//row' PASSING doc COLUMNS v text PATH 'v') x) AS ultima_version,
    (SELECT md5(string_agg(x.v || ':' || x.n, '|' ORDER BY x.v))
       FROM xmltable('//row' PASSING doc COLUMNS v text PATH 'v', n text PATH 'n') x) AS huella_md5,
    (SELECT jsonb_agg(jsonb_build_object('version', x.v, 'name', x.n) ORDER BY x.v)
       FROM xmltable('//row' PASSING doc COLUMNS v text PATH 'v', n text PATH 'n') x) AS lista_completa
  FROM migraciones_xml
),
cron_jobs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job') IS NOT NULL
     AND has_schema_privilege(current_user, 'cron', 'USAGE')
     AND has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text AS jobid, coalesce(jobname, '''') AS jobname, '
      || 'schedule::text AS schedule, active::text AS active '
      || 'FROM cron.job ORDER BY jobid',
      false, false, ''
    )
  END AS doc
),
cron_runs_xml AS (
  SELECT CASE
    WHEN to_regclass('cron.job_run_details') IS NOT NULL
     AND has_schema_privilege(current_user, 'cron', 'USAGE')
     AND has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text AS jobid, status::text AS status, '
      || 'to_char(max(end_time) AT TIME ZONE ''UTC'', ''YYYY-MM-DD"T"HH24:MI:SS"Z"'') AS ultimo_utc, '
      || 'count(*)::text AS total '
      || 'FROM cron.job_run_details GROUP BY jobid, status ORDER BY jobid, status',
      false, false, ''
    )
  END AS doc
),
controles_xml AS (
  SELECT CASE
    WHEN to_regclass('private.agro_operaciones_comerciales') IS NOT NULL
     AND has_table_privilege(current_user, 'private.agro_operaciones_comerciales', 'SELECT')
    THEN query_to_xml(
      'SELECT operacion::text AS op, habilitada::text AS hab FROM private.agro_operaciones_comerciales ORDER BY operacion',
      false, false, ''
    )
  END AS doc
),
referencias_xml AS (
  SELECT CASE
    WHEN to_regclass('public.productos_referencia') IS NOT NULL
     AND has_table_privilege(current_user, 'public.productos_referencia', 'SELECT')
    THEN query_to_xml(
      'SELECT id_categoria::text AS cat, coalesce(estado, ''sin_estado'')::text AS est, count(*)::text AS cnt '
      || 'FROM public.productos_referencia GROUP BY 1, 2 ORDER BY 1, 2',
      false, false, ''
    )
  END AS doc
),
alias_xml AS (
  SELECT CASE
    WHEN to_regclass('public.alias_producto_referencia') IS NOT NULL
     AND has_table_privilege(current_user, 'public.alias_producto_referencia', 'SELECT')
    THEN query_to_xml(
      'SELECT count(*)::text AS cnt FROM public.alias_producto_referencia',
      false, false, ''
    )
  END AS doc
),
fotos_xml AS (
  SELECT CASE
    WHEN to_regclass('public.fotografias_producto') IS NOT NULL
     AND has_table_privilege(current_user, 'public.fotografias_producto', 'SELECT')
    THEN query_to_xml(
      'SELECT count(*)::text AS total, '
      || 'count(*) FILTER (WHERE url_fotografia ~* ''^https://res\\.cloudinary\\.com/[^/]+/image/upload/v[0-9]+/[^?#]+\\.(jpg|jpeg|png|webp)$'')::text AS cloudinary_ok, '
      || 'count(*) FILTER (WHERE url_fotografia LIKE ''%token=%'' OR url_fotografia LIKE ''%?%'')::text AS con_query_params '
      || 'FROM public.fotografias_producto',
      false, false, ''
    )
  END AS doc
),
alternativas_xml AS (
  SELECT CASE
    WHEN to_regclass('public.alternativas_aprovechamiento') IS NOT NULL
     AND has_table_privilege(current_user, 'public.alternativas_aprovechamiento', 'SELECT')
    THEN query_to_xml(
      'SELECT count(*)::text AS total FROM public.alternativas_aprovechamiento',
      false, false, ''
    )
  END AS doc
),
reglas_xml AS (
  SELECT CASE
    WHEN to_regclass('private.fase021_reglas') IS NOT NULL
     AND has_table_privilege(current_user, 'private.fase021_reglas', 'SELECT')
    THEN query_to_xml(
      'SELECT (id_producto IS NOT NULL)::text AS es_prod, id_categoria::text AS cat, '
      || 'vigente_desde::text AS desde, dias_alternativos::text AS dir_o_acum, dias_revision_organica::text AS rev_org, '
      || 'count(*)::text AS cnt FROM private.fase021_reglas GROUP BY 1,2,3,4,5 ORDER BY 1,2,3',
      false, false, ''
    )
  END AS doc
),
cosechas_xml AS (
  SELECT CASE
    WHEN to_regclass('private.fase021_cosechas') IS NOT NULL
     AND has_table_privilege(current_user, 'private.fase021_cosechas', 'SELECT')
    THEN query_to_xml(
      'SELECT count(*)::text AS total, count(*) FILTER (WHERE revision > 1)::text AS corregidas FROM private.fase021_cosechas',
      false, false, ''
    )
  END AS doc
),
propuestas_xml AS (
  SELECT CASE
    WHEN to_regclass('private.fase023_propuestas') IS NOT NULL
     AND has_table_privilege(current_user, 'private.fase023_propuestas', 'SELECT')
    THEN query_to_xml(
      'SELECT estado::text AS est, fase_origen::text AS orig, fase_destino::text AS dest, count(*)::text AS cnt '
      || 'FROM private.fase023_propuestas GROUP BY 1,2,3 ORDER BY 1,2,3',
      false, false, ''
    )
  END AS doc
),
rel_objetos AS (
  SELECT t.ambito, t.esquema, t.nombre, t.esquema || '.' || t.nombre AS objeto,
    c.oid, c.relkind, c.relrowsecurity, c.relforcerowsecurity, c.relowner
  FROM tablas_objetivo t
  LEFT JOIN pg_namespace n ON n.nspname = t.esquema
  LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = t.nombre AND c.relkind IN ('r','p','v','m')
),
-- Análisis agregado de productos, historial, reservas y libros sin invocar RPC ni exponer PII
productos_resumen AS (
  SELECT
    count(*) AS total_productos,
    count(*) FILTER (WHERE lower(btrim(coalesce(f.nombre_fase,''))) = 'aprovechamiento orgánico') AS organicos_total,
    count(*) FILTER (WHERE lower(btrim(coalesce(f.nombre_fase,''))) = 'aprovechamiento orgánico' AND p.estado_publicacion IS DISTINCT FROM false) AS organicos_pub_invalida,
    count(*) FILTER (WHERE p.estado_publicacion IS TRUE) AS publicados_total
  FROM public.productos p
  LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
),
productos_fase AS (
  SELECT coalesce(f.nombre_fase, 'sin_fase') AS fase, count(*) AS total,
    count(*) FILTER (WHERE p.estado_publicacion IS TRUE) AS publicados,
    count(*) FILTER (WHERE p.fecha_estimada_cosecha IS NULL) AS sin_estimada
  FROM public.productos p
  LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  GROUP BY 1
),
organicos_libros AS (
  SELECT
    p.id_producto,
    u.id_movimiento IS NOT NULL AS tiene_libro,
    u.tipo AS ultimo_tipo,
    u.saldo_posterior,
    (u.id_movimiento IS NOT NULL
      AND u.tipo = 'destino_organico'
      AND u.saldo_posterior = 0
      AND u.cantidad = p.cantidad_disponible
      AND u.cantidad = u.saldo_anterior) AS libro_concilia
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  LEFT JOIN LATERAL (
    SELECT m.* FROM public.movimientos_inventario m
    WHERE m.id_producto = p.id_producto
    ORDER BY m.id_movimiento DESC LIMIT 1
  ) u ON true
  WHERE lower(btrim(f.nombre_fase)) = 'aprovechamiento orgánico'
),
reservas_xml AS (
  SELECT CASE
    WHEN to_regclass('private.reservas_pedido') IS NOT NULL
     AND to_regclass('public.movimientos_inventario') IS NOT NULL
    THEN query_to_xml(
      'SELECT r.id_reserva::text AS id_res, coalesce(o.estado_pedido, '''')::text AS est, '
      || 'coalesce(sum(CASE WHEN m.tipo = ''reserva'' THEN m.cantidad ELSE -m.cantidad END), 0)::text AS saldo '
      || 'FROM private.reservas_pedido r '
      || 'LEFT JOIN public.pedidos o ON o.id_pedido = r.id_pedido '
      || 'LEFT JOIN public.movimientos_inventario m ON m.id_reserva = r.id_reserva AND m.id_producto = r.id_producto '
      || 'GROUP BY r.id_reserva, o.estado_pedido',
      false, false, ''
    )
  END AS doc
),
rutinas_info AS (
  SELECT r.ambito, r.firma,
    p.oid,
    p.prosecdef,
    p.proowner,
    p.proconfig,
    p.prosrc,
    n.oid AS schema_oid
  FROM rutinas_objetivo r
  LEFT JOIN pg_proc p ON (
    (r.firma NOT LIKE '%(public.productos,%' OR to_regtype('public.productos') IS NOT NULL)
    AND p.oid = to_regprocedure(r.firma)
  )
  LEFT JOIN pg_namespace n ON n.oid = p.pronamespace
),
informe(seccion, objeto, estado, detalle) AS (
  -- 00. Sesión, zona horaria y extensiones
  SELECT '00_sesion_y_extensiones', 'servidor', 'CONTEXTO', jsonb_build_object(
    'postgres', current_setting('server_version_num'),
    'timezone', current_setting('TimeZone'),
    'cron_timezone', current_setting('cron.timezone', true),
    'hoy_ecuador', (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date,
    'usuario_actual', current_user,
    'aislamiento', current_setting('transaction_isolation'),
    'solo_lectura', current_setting('transaction_read_only'),
    'overrides_rol_db', coalesce((
      SELECT jsonb_agg(jsonb_build_object('db', d.datname, 'rol', r.rolname, 'config', s.setconfig))
      FROM pg_db_role_setting s
      LEFT JOIN pg_database d ON d.oid = s.setdatabase
      LEFT JOIN pg_roles r ON r.oid = s.setrole
    ), '[]'::jsonb)
  )

  UNION ALL
  SELECT '00_sesion_y_extensiones', e.nombre,
    CASE WHEN x.extname IS NOT NULL THEN 'INSTALADA'
         WHEN a.name IS NOT NULL THEN 'DISPONIBLE_NO_INSTALADA'
         ELSE 'NO_DISPONIBLE' END,
    jsonb_build_object('version_instalada', x.extversion, 'version_disponible', a.default_version, 'esquema', n.nspname)
  FROM (VALUES ('pg_cron'), ('pg_net'), ('pgcrypto'), ('supabase_vault'), ('unaccent'), ('pg_trgm')) AS e(nombre)
  LEFT JOIN pg_extension x ON x.extname = e.nombre
  LEFT JOIN pg_namespace n ON n.oid = x.extnamespace
  LEFT JOIN pg_available_extensions a ON a.name = e.nombre

  UNION ALL
  SELECT '00_sesion_y_extensiones', 'cron.trabajos_y_ejecuciones',
    CASE WHEN to_regnamespace('cron') IS NULL THEN 'ESQUEMA_CRON_AUSENTE' ELSE 'CRON_ACTIVO' END,
    jsonb_build_object(
      'jobs', coalesce((
        SELECT jsonb_agg(jsonb_build_object('jobid', x.jobid, 'jobname', x.jobname, 'schedule', x.schedule, 'active', x.active))
        FROM cron_jobs_xml j, xmltable('//row' PASSING j.doc COLUMNS jobid text PATH 'jobid', jobname text PATH 'jobname', schedule text PATH 'schedule', active text PATH 'active') x
      ), '[]'::jsonb),
      'resumen_ejecuciones', coalesce((
        SELECT jsonb_agg(jsonb_build_object('jobid', x.jobid, 'status', x.status, 'ultimo_utc', x.ultimo_utc, 'total', x.total::int))
        FROM cron_runs_xml r, xmltable('//row' PASSING r.doc COLUMNS jobid text PATH 'jobid', status text PATH 'status', ultimo_utc text PATH 'ultimo_utc', total text PATH 'total') x
      ), '[]'::jsonb)
    )

  -- 01. Historial de migraciones
  UNION ALL
  SELECT '01_migraciones', 'supabase_migrations.schema_migrations',
    CASE WHEN m.total IS NULL THEN 'NO_LEGIBLE'
         WHEN m.total = 64 AND m.ultima_version = '20261218000005' THEN 'SIN_CAMBIOS_DESDE_FASE051'
         ELSE 'REVISAR_DIFERENCIAS' END,
    jsonb_build_object(
      'total', m.total,
      'referencia_esperada_conocida', 64,
      'ultima_version', m.ultima_version,
      'huella_md5', m.huella_md5,
      'migraciones', coalesce(m.lista_completa, '[]'::jsonb)
    )
  FROM migraciones m

  -- 02. Automatización de fases (FASE-07.3 / FASE-02.*)
  UNION ALL
  SELECT '02_fase073_y_automatizacion', o.objeto,
    CASE WHEN o.oid IS NOT NULL AND o.ambito = 'fase073_nuevo' THEN 'COLISION_YA_EXISTE'
         WHEN o.oid IS NOT NULL THEN 'PRESENTE'
         WHEN o.ambito = 'fase073_nuevo' THEN 'LIBRE_PARA_INSTALAR'
         ELSE 'AUSENTE' END,
    jsonb_build_object(
      'ambito', o.ambito,
      'tipo_rel', o.relkind,
      'rls', o.relrowsecurity,
      'columnas', coalesce((
        SELECT jsonb_agg(jsonb_build_object('col', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod), 'notnull', a.attnotnull) ORDER BY a.attnum)
        FROM pg_attribute a WHERE a.attrelid = o.oid AND a.attnum > 0 AND NOT a.attisdropped
      ), '[]'::jsonb),
      'constraints_check', coalesce((
        SELECT jsonb_agg(jsonb_build_object('nombre', k.conname, 'def', pg_get_constraintdef(k.oid)) ORDER BY k.conname)
        FROM pg_constraint k WHERE k.conrelid = o.oid AND k.contype = 'c'
      ), '[]'::jsonb),
      'indices', coalesce((
        SELECT jsonb_agg(jsonb_build_object('nombre', ic.relname, 'unico', i.indisunique, 'def', pg_get_indexdef(i.indexrelid)) ORDER BY ic.relname)
        FROM pg_index i JOIN pg_class ic ON ic.oid = i.indexrelid WHERE i.indrelid = o.oid AND i.indisvalid
      ), '[]'::jsonb)
    )
  FROM rel_objetos o
  WHERE o.ambito IN ('fase073_base', 'fase073_nuevo')

  UNION ALL
  SELECT '02_fase073_y_automatizacion', 'resumen_catalogo_reglas_y_fases', 'AUDITORIA',
    jsonb_build_object(
      'referencias_por_categoria_y_estado', coalesce((
        SELECT jsonb_agg(jsonb_build_object('categoria', x.cat, 'estado', x.est, 'total', x.cnt::int))
        FROM referencias_xml r, xmltable('//row' PASSING r.doc COLUMNS cat text PATH 'cat', est text PATH 'est', cnt text PATH 'cnt') x
      ), '[]'::jsonb),
      'total_alias', coalesce((SELECT x.cnt::int FROM alias_xml a, xmltable('//row' PASSING a.doc COLUMNS cnt text PATH 'cnt') x LIMIT 1), 0),
      'reglas_fase021', coalesce((
        SELECT jsonb_agg(jsonb_build_object('es_producto', x.es_prod, 'categoria', x.cat, 'desde', x.desde, 'dias_alternativos_col', x.dir_o_acum, 'dias_rev_org_col', x.rev_org, 'total', x.cnt::int))
        FROM reglas_xml rg, xmltable('//row' PASSING rg.doc COLUMNS es_prod text PATH 'es_prod', cat text PATH 'cat', desde text PATH 'desde', dir_o_acum text PATH 'dir_o_acum', rev_org text PATH 'rev_org', cnt text PATH 'cnt') x
      ), '[]'::jsonb),
      'cosechas_reales', coalesce((
        SELECT jsonb_build_object('total', x.total::int, 'corregidas', x.corregidas::int)
        FROM cosechas_xml cs, xmltable('//row' PASSING cs.doc COLUMNS total text PATH 'total', corregidas text PATH 'corregidas') x LIMIT 1
      ), '{}'::jsonb),
      'propuestas_fase023', coalesce((
        SELECT jsonb_agg(jsonb_build_object('estado', x.est, 'origen', x.orig, 'destino', x.dest, 'total', x.cnt::int))
        FROM propuestas_xml pr, xmltable('//row' PASSING pr.doc COLUMNS est text PATH 'est', orig text PATH 'orig', dest text PATH 'dest', cnt text PATH 'cnt') x
      ), '[]'::jsonb),
      'empates_fecha_transicion', (
        SELECT count(*) FROM (SELECT id_producto, fecha_transicion FROM public.historial_fases_producto GROUP BY 1,2 HAVING count(*) > 1) e
      ),
      'productos_por_fase', (SELECT coalesce(jsonb_agg(to_jsonb(pf)), '[]'::jsonb) FROM productos_fase pf)
    )

  UNION ALL
  SELECT '02_fase073_y_automatizacion', 'colisiones_nombres_fase073', 'VERIFICACION',
    jsonb_build_object(
      'rutinas_coincidentes', coalesce((
        SELECT jsonb_agg(jsonb_build_object('firma', n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', 'owner', pg_get_userbyid(p.proowner)))
        FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE (n.nspname = 'private' AND p.proname LIKE 'fase073_%')
           OR (n.nspname = 'public' AND p.proname IN (
             'agro_listar_tipos_agricolas','agro_admin_agrupar_referencia','agro_clasificar_publicacion',
             'agro_admin_configurar_periodos_tipo','agro_admin_listar_periodos_tipo','agro_consultar_periodo_publicacion'
           ))
      ), '[]'::jsonb)
    )

  -- 03. Aprovechamiento orgánico, fotografías, zona pública y alternativas
  UNION ALL
  SELECT '03_organico_y_catalogo', o.objeto,
    CASE WHEN o.oid IS NOT NULL AND o.ambito = 'org_nuevo' THEN 'COLISION_YA_EXISTE'
         WHEN o.oid IS NOT NULL THEN 'PRESENTE'
         WHEN o.ambito = 'org_nuevo' THEN 'LIBRE_PARA_INSTALAR'
         ELSE 'AUSENTE' END,
    jsonb_build_object(
      'ambito', o.ambito,
      'tipo_rel', o.relkind,
      'rls', o.relrowsecurity,
      'columnas', coalesce((
        SELECT jsonb_agg(jsonb_build_object('col', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod), 'notnull', a.attnotnull, 'default_expr', pg_get_expr(d.adbin, d.adrelid)) ORDER BY a.attnum)
        FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
        WHERE a.attrelid = o.oid AND a.attnum > 0 AND NOT a.attisdropped
      ), '[]'::jsonb)
    )
  FROM rel_objetos o
  WHERE o.ambito IN ('org_base', 'org_nuevo')

  UNION ALL
  SELECT '03_organico_y_catalogo', 'resumen_organico_y_multimedia', 'AUDITORIA',
    jsonb_build_object(
      'columna_oferta_organica_activa', EXISTS (
        SELECT 1 FROM pg_attribute WHERE attrelid = 'public.productos'::regclass AND attname = 'oferta_organica_activa' AND NOT attisdropped
      ),
      'total_productos', pr.total_productos,
      'publicados_total', pr.publicados_total,
      'organicos_total', pr.organicos_total,
      'organicos_con_publicacion_invalida', pr.organicos_pub_invalida,
      'organicos_sin_libro', (SELECT count(*) FROM organicos_libros WHERE NOT tiene_libro),
      'organicos_libro_concilia', (SELECT count(*) FROM organicos_libros WHERE libro_concilia),
      'organicos_libro_revisar', (SELECT count(*) FROM organicos_libros WHERE tiene_libro AND NOT libro_concilia),
      'recomendaciones_alternativas', coalesce((SELECT x.total::int FROM alternativas_xml ax, xmltable('//row' PASSING ax.doc COLUMNS total text PATH 'total') x LIMIT 1), 0),
      'fotografias_resumen', coalesce((
        SELECT jsonb_build_object('total', x.total::int, 'cloudinary_validas', x.cloudinary_ok::int, 'con_query_params', x.con_query_params::int)
        FROM fotos_xml fx, xmltable('//row' PASSING fx.doc COLUMNS total text PATH 'total', cloudinary_ok text PATH 'cloudinary_ok', con_query_params text PATH 'con_query_params') x LIMIT 1
      ), '{}'::jsonb)
    )
  FROM productos_resumen pr

  -- 04. Inventario, triggers de solicitudes y control comercial
  UNION ALL
  SELECT '04_inventario_y_triggers', n.nspname || '.' || c.relname || ':' || t.tgname, 'TRIGGER',
    jsonb_build_object(
      'habilitado', t.tgenabled::text,
      'interno', t.tgisinternal,
      'funcion', t.tgfoid::regprocedure::text,
      'definicion_completa', pg_get_triggerdef(t.oid, true)
    )
  FROM pg_trigger t
  JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE NOT t.tgisinternal
    AND n.nspname IN ('public', 'private')
    AND c.relname IN ('productos', 'solicitudes_contacto', 'conversaciones_privadas', 'mensajes', 'movimientos_inventario', 'fase021_reglas')

  UNION ALL
  SELECT '04_inventario_y_triggers', 'resumen_controles_y_reservas', 'AUDITORIA',
    jsonb_build_object(
      'controles_comerciales', coalesce((
        SELECT jsonb_agg(jsonb_build_object('operacion', x.op, 'habilitada', x.hab))
        FROM controles_xml cx, xmltable('//row' PASSING cx.doc COLUMNS op text PATH 'op', hab text PATH 'hab') x
      ), '[]'::jsonb),
      'reservas_totales', coalesce((SELECT count(*) FROM reservas_xml rx, xmltable('//row' PASSING rx.doc COLUMNS id_res text PATH 'id_res') x), 0),
      'reservas_abiertas', coalesce((SELECT count(*) FROM reservas_xml rx, xmltable('//row' PASSING rx.doc COLUMNS saldo text PATH 'saldo') x WHERE x.saldo::numeric > 0), 0),
      'reservas_cerradas', coalesce((SELECT count(*) FROM reservas_xml rx, xmltable('//row' PASSING rx.doc COLUMNS saldo text PATH 'saldo') x WHERE x.saldo::numeric = 0), 0),
      'reservas_anomalas', coalesce((SELECT count(*) FROM reservas_xml rx, xmltable('//row' PASSING rx.doc COLUMNS saldo text PATH 'saldo', est text PATH 'est') x WHERE x.saldo::numeric < 0 OR (x.saldo::numeric = 0) IS DISTINCT FROM (x.est IN ('entregado', 'cancelado'))), 0),
      'pedidos_totales', (SELECT count(*) FROM public.pedidos),
      'negociaciones_totales', (SELECT count(*) FROM private.negociaciones_comerciales)
    )

  -- 05. Chat, notificaciones, Realtime y contexto orgánico
  UNION ALL
  SELECT '05_chat_y_notificaciones', o.objeto,
    CASE WHEN o.oid IS NOT NULL THEN 'PRESENTE' ELSE 'AUSENTE' END,
    jsonb_build_object(
      'tipo_rel', o.relkind,
      'rls', o.relrowsecurity,
      'force_rls', o.relforcerowsecurity,
      'realtime', EXISTS (
        SELECT 1 FROM pg_publication_tables pt
        WHERE pt.pubname = 'supabase_realtime' AND pt.schemaname = o.esquema AND pt.tablename = o.nombre
      ),
      'columnas', coalesce((
        SELECT jsonb_agg(jsonb_build_object('col', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod), 'notnull', a.attnotnull, 'default_expr', pg_get_expr(d.adbin, d.adrelid)) ORDER BY a.attnum)
        FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
        WHERE a.attrelid = o.oid AND a.attnum > 0 AND NOT a.attisdropped
      ), '[]'::jsonb),
      'constraints_check', coalesce((
        SELECT jsonb_agg(jsonb_build_object('nombre', k.conname, 'def', pg_get_constraintdef(k.oid)) ORDER BY k.conname)
        FROM pg_constraint k WHERE k.conrelid = o.oid AND k.contype = 'c'
      ), '[]'::jsonb),
      'indices', coalesce((
        SELECT jsonb_agg(jsonb_build_object('nombre', ic.relname, 'unico', i.indisunique, 'def', pg_get_indexdef(i.indexrelid)) ORDER BY ic.relname)
        FROM pg_index i JOIN pg_class ic ON ic.oid = i.indexrelid WHERE i.indrelid = o.oid AND i.indisvalid
      ), '[]'::jsonb)
    )
  FROM rel_objetos o
  WHERE o.ambito = 'chat_base'

  UNION ALL
  SELECT '05_chat_y_notificaciones', 'solicitudes_contacto_campos_org04', 'VERIFICACION',
    jsonb_build_object(
      'tiene_contexto', EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.solicitudes_contacto'::regclass AND attname = 'contexto' AND NOT attisdropped),
      'tiene_ciclo_organico', EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.solicitudes_contacto'::regclass AND attname = 'ciclo_organico' AND NOT attisdropped),
      'vista_tarjetas_tiene_contexto', EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.chat03_tarjetas_solicitud'::regclass AND attname = 'contexto' AND NOT attisdropped),
      'solicitudes_totales', (SELECT count(*) FROM public.solicitudes_contacto),
      'conversaciones_totales', (SELECT count(*) FROM public.conversaciones_privadas)
    )

  -- 06. Seguridad: rutinas (firmas, search_path, SECURITY DEFINER, GRANT EXECUTE) y RLS/ACL
  UNION ALL
  SELECT '06_seguridad_rutinas', ri.firma,
    CASE WHEN ri.oid IS NOT NULL AND ri.ambito IN ('fase073_nuevo', 'org_nuevo', 'org04_nuevo') THEN 'COLISION_YA_EXISTE'
         WHEN ri.oid IS NOT NULL THEN 'PRESENTE'
         WHEN ri.ambito IN ('fase073_nuevo', 'org_nuevo', 'org04_nuevo') THEN 'LIBRE_PARA_INSTALAR'
         ELSE 'AUSENTE' END,
    jsonb_build_object(
      'ambito', ri.ambito,
      'owner', CASE WHEN ri.oid IS NOT NULL THEN pg_get_userbyid(ri.proowner) END,
      'security_definer', ri.prosecdef,
      'config', coalesce(ri.proconfig, ARRAY[]::text[]),
      'uso_esquema_auth', CASE WHEN ri.schema_oid IS NOT NULL THEN has_schema_privilege('authenticated', ri.schema_oid, 'USAGE') END,
      'exec_public', CASE WHEN ri.oid IS NOT NULL THEN has_function_privilege('public', ri.oid, 'EXECUTE') END,
      'exec_anon', CASE WHEN ri.oid IS NOT NULL THEN has_function_privilege('anon', ri.oid, 'EXECUTE') END,
      'exec_authenticated', CASE WHEN ri.oid IS NOT NULL THEN has_function_privilege('authenticated', ri.oid, 'EXECUTE') END,
      'refs_relevantes', CASE WHEN ri.oid IS NOT NULL THEN ARRAY(
        SELECT x FROM unnest(ARRAY[
          'agro_inventario_validar_solicitud', 'estado_publicacion', 'destino_organico',
          'ped01_comprometido', 'fecha_transicion', 'fecha_real_cosecha', 'has_role',
          'fase021_reglas', 'solicitudes_contacto', 'contexto', 'org03'
        ]) x WHERE strpos(lower(ri.prosrc), x) > 0
      ) END
    )
  FROM rutinas_info ri

  UNION ALL
  SELECT '06_seguridad_politicas_y_acl', o.objeto, 'PERMISOS_Y_RLS',
    jsonb_build_object(
      'owner', CASE WHEN o.oid IS NOT NULL THEN pg_get_userbyid(o.relowner) END,
      'rls', o.relrowsecurity,
      'force_rls', o.relforcerowsecurity,
      'anon_select', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('anon', o.oid, 'SELECT') END,
      'anon_insert', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('anon', o.oid, 'INSERT') END,
      'anon_update', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('anon', o.oid, 'UPDATE') END,
      'anon_delete', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('anon', o.oid, 'DELETE') END,
      'auth_select', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('authenticated', o.oid, 'SELECT') END,
      'auth_insert', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('authenticated', o.oid, 'INSERT') END,
      'auth_update', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('authenticated', o.oid, 'UPDATE') END,
      'auth_delete', CASE WHEN o.oid IS NOT NULL THEN has_table_privilege('authenticated', o.oid, 'DELETE') END,
      'auth_update_cols', CASE WHEN o.oid IS NOT NULL THEN ARRAY(
        SELECT a.attname FROM pg_attribute a
        WHERE a.attrelid = o.oid AND a.attnum > 0 AND NOT a.attisdropped
          AND has_column_privilege('authenticated', o.oid, a.attnum, 'UPDATE')
        ORDER BY a.attnum
      ) END,
      'politicas', coalesce((
        SELECT jsonb_agg(jsonb_build_object('nombre', p.policyname, 'cmd', p.cmd, 'permissive', p.permissive, 'roles', p.roles, 'using', p.qual, 'check', p.with_check) ORDER BY p.policyname)
        FROM pg_policies p WHERE p.schemaname = o.esquema AND p.tablename = o.nombre
      ), '[]'::jsonb)
    )
  FROM rel_objetos o
  WHERE o.oid IS NOT NULL
)
SELECT seccion, objeto, estado, detalle
FROM informe
ORDER BY seccion, objeto;

ROLLBACK;
