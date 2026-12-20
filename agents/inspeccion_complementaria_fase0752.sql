-- FASE-07.5.2: Inspeccion complementaria READ ONLY para conciliar esquema remoto antes de migrar FASE-07.3, ORG-03 y ORG-04.
-- Solo lectura (REPEATABLE READ READ ONLY + ROLLBACK). Sin datos personales, mensajes privados, coordenadas ni URLs crudas.
-- Codificado en ASCII puro con escapes Unicode para evitar alteraciones al copiar desde PowerShell.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

WITH
cfg_objetivo AS (
  SELECT *
  FROM (VALUES
    ('privada_evaluar_producto', 'private', 'fase023_evaluar_producto'),
    ('privada_evaluar_lote', 'private', 'fase021_evaluar'),
    ('privada_sincronizar_propuestas', 'private', 'fase023_sincronizar_propuestas'),
    ('rpc_configurar_periodos', 'public', 'agro_admin_configurar_periodos'),
    ('rpc_listar_periodos', 'public', 'agro_admin_listar_periodos'),
    ('rpc_confirmar_cosecha', 'public', 'agro_confirmar_cosecha'),
    ('rpc_ajustar_inventario', 'public', 'agro_ajustar_inventario_libre'),
    ('rpc_venta_externa', 'public', 'agro_registrar_venta_externa'),
    ('rpc_confirmar_pedido', 'public', 'agro_confirmar_pedido'),
    ('rpc_resumir_publicaciones', 'public', 'agro_resumir_mis_publicaciones'),
    ('rpc_comp01_operar', 'public', 'comp01_operar'),
    ('rpc_neg01_operar', 'public', 'neg01_operar'),
    ('rpc_responder_solicitud', 'public', 'chat03_responder_solicitud'),
    ('privada_enviar_solicitud', 'private', 'chat03_enviar_solicitud'),
    ('privada_neg01_contexto', 'private', 'neg01_contexto'),
    ('privada_notify_contact', 'private', 'notify_contact_request'),
    ('privada_validar_solicitud', 'private', 'agro_inventario_validar_solicitud'),
    ('privada_inv_cambio_fase', 'private', 'agro_inventario_cambio_fase'),
    ('privada_ped01_proteger_prod', 'private', 'ped01_proteger_producto'),
    ('privada_chat03_proteger_prod', 'private', 'chat03_proteger_producto')
  ) AS t(alias_clave, esquema, nombre)
),
migraciones AS (
  SELECT
    count(*)::bigint AS total_migraciones,
    md5(coalesce(string_agg(version || ':' || coalesce(name, ''), '|' ORDER BY version), '')) AS huella_md5,
    (SELECT jsonb_agg(jsonb_build_object('version', x.version, 'name', x.name) ORDER BY x.version DESC)
     FROM (SELECT version, name FROM supabase_migrations.schema_migrations ORDER BY version DESC LIMIT 5) x) AS ultimas_5
  FROM supabase_migrations.schema_migrations
),
entorno AS (
  SELECT
    '01_entorno'::text AS seccion,
    'resumen_bd'::text AS clave,
    'OK'::text AS estado,
    jsonb_build_object(
      'version_pg', version(),
      'timezone', current_setting('TimeZone'),
      'total_migraciones', (SELECT total_migraciones FROM migraciones),
      'huella_md5', (SELECT huella_md5 FROM migraciones),
      'ultimas_5_migraciones', (SELECT ultimas_5 FROM migraciones),
      'extensiones', (
        SELECT coalesce(jsonb_object_agg(extname, extversion ORDER BY extname), '{}'::jsonb)
        FROM pg_catalog.pg_extension
        WHERE extname IN ('pg_cron', 'pg_net', 'pgcrypto', 'pg_trgm', 'unaccent', 'supabase_vault')
      )
    ) AS detalle
),
firmas_reales AS (
  SELECT
    '02_firmas_y_permisos'::text AS seccion,
    o.alias_clave || ':' || coalesce(p.oid::regprocedure::text, 'NO_EXISTE') AS clave,
    CASE WHEN p.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END AS estado,
    CASE
      WHEN p.oid IS NULL THEN jsonb_build_object('esquema', o.esquema, 'nombre', o.nombre)
      ELSE jsonb_build_object(
        'firma', p.oid::regprocedure::text,
        'retorno', pg_catalog.pg_get_function_result(p.oid),
        'owner', pg_catalog.pg_get_userbyid(p.proowner),
        'security_definer', p.prosecdef,
        'proconfig', coalesce(to_jsonb(p.proconfig), '[]'::jsonb),
        'execute_public', pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE'),
        'execute_anon', pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'),
        'execute_authenticated', pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'),
        'execute_service_role', pg_catalog.has_function_privilege('service_role', p.oid, 'EXECUTE'),
        'execute_authenticator', CASE WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'authenticator')
          THEN pg_catalog.has_function_privilege('authenticator', p.oid, 'EXECUTE') END,
        'execute_direct_sale_exec', CASE WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'agro_direct_sale_executor')
          THEN pg_catalog.has_function_privilege('agro_direct_sale_executor', p.oid, 'EXECUTE') END
      )
    END AS detalle
  FROM cfg_objetivo o
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = o.esquema
  LEFT JOIN pg_catalog.pg_proc p ON p.pronamespace = n.oid AND p.proname = o.nombre
),
definiciones_criticas AS (
  SELECT
    '03_definiciones_criticas'::text AS seccion,
    d.esquema || '.' || d.nombre AS clave,
    CASE WHEN p.oid IS NULL THEN 'AUSENTE' ELSE 'OK' END AS estado,
    CASE
      WHEN p.oid IS NULL THEN '{}'::jsonb
      ELSE jsonb_build_object(
        'firma', p.oid::regprocedure::text,
        'owner', pg_catalog.pg_get_userbyid(p.proowner),
        'sha256_cuerpo', pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')), 'hex'),
        'definicion', pg_catalog.pg_get_functiondef(p.oid)
      )
    END AS detalle
  FROM (VALUES
    ('private', 'agro_inventario_validar_solicitud'),
    ('private', 'neg01_contexto'),
    ('private', 'notify_contact_request')
  ) AS d(esquema, nombre)
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = d.esquema
  LEFT JOIN pg_catalog.pg_proc p ON p.pronamespace = n.oid AND p.proname = d.nombre
),
triggers_tablas AS (
  SELECT
    '04_triggers_y_restricciones'::text AS seccion,
    'trigger:' || c.relname || '.' || t.tgname AS clave,
    CASE WHEN t.tgenabled IN ('O', 'A') THEN 'ACTIVO' ELSE 'DESHABILITADO:' || t.tgenabled END AS estado,
    jsonb_build_object(
      'tabla', n.nspname || '.' || c.relname,
      'trigger', t.tgname,
      'tgtype', t.tgtype,
      'tgenabled', t.tgenabled,
      'funcion', t.tgfoid::regprocedure::text,
      'funcion_owner', pg_catalog.pg_get_userbyid(p.proowner),
      'definicion', pg_catalog.pg_get_triggerdef(t.oid, true)
    ) AS detalle
  FROM pg_catalog.pg_trigger t
  JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  LEFT JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
  WHERE NOT t.tgisinternal
    AND n.nspname = 'public'
    AND c.relname IN ('productos', 'solicitudes_contacto', 'movimientos_inventario')
),
esquema_objetos_modificables AS (
  SELECT
    '04_triggers_y_restricciones'::text AS seccion,
    'tabla:' || n.nspname || '.' || c.relname AS clave,
    'INSPECCION'::text AS estado,
    jsonb_build_object(
      'relkind', c.relkind,
      'owner', pg_catalog.pg_get_userbyid(c.relowner),
      'rls_habilitado', c.relrowsecurity,
      'definicion_vista', CASE WHEN c.relkind = 'v' THEN pg_catalog.pg_get_viewdef(c.oid, true) END,
      'columnas', (
        SELECT jsonb_agg(jsonb_build_object(
          'pos', a.attnum, 'nombre', a.attname, 'tipo', pg_catalog.format_type(a.atttypid, a.atttypmod), 'notnull', a.attnotnull
        ) ORDER BY a.attnum)
        FROM pg_catalog.pg_attribute a
        WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
      ),
      'restricciones', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'nombre', con.conname, 'tipo', con.contype, 'def', pg_catalog.pg_get_constraintdef(con.oid, true)
        ) ORDER BY con.conname), '[]'::jsonb)
        FROM pg_catalog.pg_constraint con
        WHERE con.conrelid = c.oid
      ),
      'indices', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'nombre', ci.relname, 'unico', idx.indisunique, 'def', pg_catalog.pg_get_indexdef(idx.indexrelid)
        ) ORDER BY ci.relname), '[]'::jsonb)
        FROM pg_catalog.pg_index idx
        JOIN pg_catalog.pg_class ci ON ci.oid = idx.indexrelid
        WHERE idx.indrelid = c.oid
      )
    ) AS detalle
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE (n.nspname = 'public' AND c.relname IN ('solicitudes_contacto', 'chat03_tarjetas_solicitud'))
     OR (n.nspname = 'private' AND c.relname IN ('fase021_reglas', 'fase023_propuestas'))
),
fases_codificacion AS (
  SELECT
    '05_inconsistencia_organicos'::text AS seccion,
    'fases_comercializacion'::text AS clave,
    'OK'::text AS estado,
    coalesce(jsonb_agg(jsonb_build_object(
      'id_fase', f.id_fase,
      'nombre_fase', f.nombre_fase,
      'hex_utf8', encode(convert_to(f.nombre_fase, 'UTF8'), 'hex'),
      'coincide_literal_utf8', (lower(btrim(f.nombre_fase)) = E'aprovechamiento org\u00e1nico'),
      'coincide_sin_tilde', (translate(lower(btrim(f.nombre_fase)), E'\u00e1\u00e9\u00ed\u00f3\u00fa\u00c1\u00c9\u00cd\u00d3\u00da', 'aeiouaeiou') = 'aprovechamiento organico'),
      'total_productos', (SELECT count(*) FROM public.productos p WHERE p.id_fase_actual = f.id_fase)
    ) ORDER BY f.id_fase), '[]'::jsonb) AS detalle
  FROM public.fases_comercializacion f
),
resumen_organicos AS (
  SELECT
    '05_inconsistencia_organicos'::text AS seccion,
    'lotes_en_fase_organica'::text AS clave,
    CASE WHEN count(*) = 0 THEN 'CERO_LOTES' ELSE 'CON_LOTES' END AS estado,
    jsonb_build_object(
      'total', count(*),
      'detalle_lotes', coalesce(jsonb_agg(jsonb_build_object(
        'unidad_medida', p.unidad_medida,
        'cantidad_disponible', p.cantidad_disponible,
        'estado_publicacion', p.estado_publicacion,
        'tiene_productor', (p.id_productor IS NOT NULL),
        'tiene_ubicacion_publica', EXISTS (
          SELECT 1 FROM public.ubicaciones_productores_publicas z WHERE z.id_productor = p.id_productor
        ),
        'movimientos_total', (SELECT count(*) FROM public.movimientos_inventario m WHERE m.id_producto = p.id_producto),
        'ultimo_movimiento_tipo', (
          SELECT m.tipo FROM public.movimientos_inventario m
          WHERE m.id_producto = p.id_producto ORDER BY m.id_movimiento DESC LIMIT 1
        ),
        'ultimo_saldo_posterior', (
          SELECT m.saldo_posterior FROM public.movimientos_inventario m
          WHERE m.id_producto = p.id_producto ORDER BY m.id_movimiento DESC LIMIT 1
        ),
        'pedidos_asociados', (SELECT count(*) FROM public.detalles_pedido d WHERE d.id_producto = p.id_producto),
        'reservas_asociadas', (SELECT count(*) FROM private.reservas_pedido r WHERE r.id_producto = p.id_producto),
        'historial_fases', (SELECT count(*) FROM public.historial_fases_producto h WHERE h.id_producto = p.id_producto),
        'propuestas_activas', (
          SELECT count(*) FROM private.fase023_propuestas pr
          WHERE pr.id_producto = p.id_producto AND pr.estado IN ('pendiente', 'pospuesta')
        )
      )), '[]'::jsonb)
    ) AS detalle
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  WHERE translate(lower(btrim(f.nombre_fase)), E'\u00e1\u00e9\u00ed\u00f3\u00fa\u00c1\u00c9\u00cd\u00d3\u00da', 'aeiouaeiou') = 'aprovechamiento organico'
),
auditoria_fotos AS (
  SELECT
    '06_inconsistencia_fotos'::text AS seccion,
    'estructura_url_sin_pii'::text AS clave,
    'RESUMEN'::text AS estado,
    jsonb_build_object(
      'total_fotografias', count(*),
      'regex_org03_estricta_ok', count(*) FILTER (
        WHERE url_fotografia ~ '^https://res[.]cloudinary[.]com/[a-zA-Z0-9_-]+/image/upload/v[0-9]+/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+[.](jpg|jpeg|png|webp)$'
      ),
      'host_cloudinary_image_upload', count(*) FILTER (
        WHERE url_fotografia ~ '^https://res[.]cloudinary[.]com/[^/]+/image/upload/'
      ),
      'tiene_segmento_version_v', count(*) FILTER (
        WHERE url_fotografia ~ '^https://res[.]cloudinary[.]com/[^/]+/image/upload/v[0-9]+/'
      ),
      'tiene_query_o_fragmento', count(*) FILTER (
        WHERE url_fotografia ~ '[?#]'
      ),
      'patrones_estructurales', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'cantidad', q.cantidad,
          'esquema_host', q.esquema_host,
          'tiene_image_upload', q.tiene_image_upload,
          'primero_tras_upload_es_v', q.primero_tras_upload_es_v,
          'tiene_version_v', q.tiene_version_v,
          'tiene_ruta_anidada', q.tiene_ruta_anidada,
          'extension', q.extension,
          'caracteres_nombre_no_estrictos', q.caracteres_nombre_no_estrictos
        ) ORDER BY q.cantidad DESC), '[]'::jsonb)
        FROM (
          SELECT
            count(*)::bigint AS cantidad,
            b.esquema_host,
            b.tiene_image_upload,
            b.primero_tras_upload_es_v,
            b.tiene_version_v,
            b.tiene_ruta_anidada,
            b.extension,
            b.caracteres_nombre_no_estrictos
          FROM (
            SELECT
              coalesce((regexp_match(url_fotografia, '^(https?://[^/]+)'))[1], 'sin_esquema_http') AS esquema_host,
              (url_fotografia ~ '/image/upload/') AS tiene_image_upload,
              (url_fotografia ~ '/image/upload/v[0-9]+/') AS primero_tras_upload_es_v,
              (url_fotografia ~ '/image/upload/([^/]+/)*v[0-9]+/') AS tiene_version_v,
              (url_fotografia ~ '/image/upload/[^/]+/[^/]+/') AS tiene_ruta_anidada,
              lower(coalesce((regexp_match(split_part(url_fotografia, '?', 1), '[.]([a-zA-Z0-9]+)$'))[1], 'sin_extension')) AS extension,
              (split_part(url_fotografia, '?', 1) ~ '[^a-zA-Z0-9_/:.-]') AS caracteres_nombre_no_estrictos
            FROM public.fotografias_producto
          ) b
          GROUP BY
            b.esquema_host,
            b.tiene_image_upload,
            b.primero_tras_upload_es_v,
            b.tiene_version_v,
            b.tiene_ruta_anidada,
            b.extension,
            b.caracteres_nombre_no_estrictos
        ) q
      )
    ) AS detalle
  FROM public.fotografias_producto
),
estado_operativo AS (
  SELECT
    '07_operacion_reglas_cron'::text AS seccion,
    'resumen_operativo'::text AS clave,
    'OK'::text AS estado,
    jsonb_build_object(
      'reglas_fase021', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id_regla', r.id_regla,
          'ambito', CASE WHEN r.id_producto IS NOT NULL THEN 'producto' WHEN r.id_categoria IS NOT NULL THEN 'categoria' ELSE 'otro' END,
          'vigente_desde', r.vigente_desde,
          'dias_venta_directa', r.dias_alternativos,
          'dias_canales_alternativos', r.dias_revision_organica - r.dias_alternativos,
          'dias_acumulados_internos', r.dias_revision_organica
        ) ORDER BY r.id_regla), '[]'::jsonb)
        FROM private.fase021_reglas r
      ),
      'propuestas_por_estado', (
        SELECT coalesce(jsonb_object_agg(estado, cantidad), '{}'::jsonb)
        FROM (SELECT estado, count(*) AS cantidad FROM private.fase023_propuestas GROUP BY estado) s
      ),
      'solicitudes_contacto', (
        SELECT jsonb_build_object(
          'total', count(*),
          'por_estado', (
            SELECT coalesce(jsonb_object_agg(estado_solicitud, c), '{}'::jsonb)
            FROM (SELECT estado_solicitud, count(*) AS c FROM public.solicitudes_contacto GROUP BY estado_solicitud) se
          ),
          'con_id_chat_legacy', count(*) FILTER (WHERE id_chat IS NOT NULL),
          'con_id_conversacion', count(*) FILTER (WHERE id_conversacion IS NOT NULL),
          'con_id_destinatario', count(*) FILTER (WHERE id_destinatario IS NOT NULL)
        )
        FROM public.solicitudes_contacto
      ),
      'productos_sin_fecha_estimada', (
        SELECT coalesce(jsonb_object_agg(fase, total), '{}'::jsonb)
        FROM (
          SELECT lower(btrim(f.nombre_fase)) AS fase, count(*) AS total
          FROM public.productos p
          JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
          WHERE p.fecha_estimada_cosecha IS NULL
          GROUP BY 1
        ) x
      ),
      'alternativas_aprovechamiento_total', (SELECT count(*) FROM public.alternativas_aprovechamiento),
      'alternativas_rls_politicas', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'policyname', pol.policyname, 'cmd', pol.cmd, 'roles', pol.roles
        ) ORDER BY pol.policyname), '[]'::jsonb)
        FROM pg_catalog.pg_policies pol
        WHERE pol.schemaname = 'public' AND pol.tablename = 'alternativas_aprovechamiento'
      ),
      'cron_config_fase024', (SELECT to_jsonb(c) FROM private.fase024_configuracion c WHERE c.id IS TRUE),
      'cron_config_push', (
        SELECT jsonb_build_object(
          'habilitado', habilitado, 'nombre_tarea', nombre_tarea,
          'cron_expresion', cron_expresion, 'fallos_consecutivos', fallos_consecutivos
        )
        FROM private.fase025_push_config WHERE id IS TRUE
      ),
      'cron_jobs', CASE
        WHEN to_regclass('cron.job') IS NULL THEN '[]'::jsonb
        ELSE (
          SELECT coalesce(jsonb_agg(jsonb_build_object(
            'jobid', j.jobid, 'jobname', j.jobname, 'schedule', j.schedule,
            'active', j.active
          ) ORDER BY j.jobid), '[]'::jsonb)
          FROM cron.job j
        )
      END,
      'cron_ultimas_ejecuciones', CASE
        WHEN to_regclass('cron.job_run_details') IS NULL THEN '[]'::jsonb
        ELSE (
          SELECT coalesce(jsonb_agg(jsonb_build_object(
            'jobid', r.jobid, 'status', r.status,
            'start_time', r.start_time, 'end_time', r.end_time
          ) ORDER BY r.start_time DESC), '[]'::jsonb)
          FROM (SELECT jobid, status, start_time, end_time FROM cron.job_run_details ORDER BY start_time DESC LIMIT 6) r
        )
      END
    ) AS detalle
)
SELECT seccion, clave, estado, detalle FROM entorno
UNION ALL
SELECT seccion, clave, estado, detalle FROM firmas_reales
UNION ALL
SELECT seccion, clave, estado, detalle FROM definiciones_criticas
UNION ALL
SELECT seccion, clave, estado, detalle FROM triggers_tablas
UNION ALL
SELECT seccion, clave, estado, detalle FROM esquema_objetos_modificables
UNION ALL
SELECT seccion, clave, estado, detalle FROM fases_codificacion
UNION ALL
SELECT seccion, clave, estado, detalle FROM resumen_organicos
UNION ALL
SELECT seccion, clave, estado, detalle FROM auditoria_fotos
UNION ALL
SELECT seccion, clave, estado, detalle FROM estado_operativo
ORDER BY seccion, clave;

ROLLBACK;
