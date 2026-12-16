-- Complemento de solo lectura para RF-ADM06.1. Ejecutar manualmente con autorización.
-- Ningún bloque lee filas de negocio o invoca funciones de la aplicación.
-- Devuelve una fila JSON con todas las secciones para el editor de Supabase.
BEGIN READ ONLY;

WITH
-- Versión reportada por el servidor y modo de la transacción actual.
entorno AS (
  SELECT pg_catalog.current_setting('server_version') AS version_servidor,
    pg_catalog.current_setting('transaction_read_only') AS solo_lectura),

-- RLS y permisos efectivos. Una relación ausente
-- se incluye explícitamente para distinguir ausencia de esquema y ausencia de políticas.
tablas_rls_acl AS (
  WITH objetivos(tabla) AS (
    VALUES ('intereses_preventa'), ('pedidos'), ('detalles_pedido'),
      ('usuarios'), ('productos'), ('fotografias_producto'), ('historial_fases_producto'),
      ('alternativas_aprovechamiento'), ('chats_negociacion'), ('mensajes'),
      ('productos_favoritos'), ('solicitudes_contacto'), ('chats_lecturas'),
      ('ubicaciones_productores_publicas'), ('perfiles_contacto_publicos'),
      ('perfiles_contacto_privados'), ('alertas_notificaciones'), ('dispositivos_fcm')
  )
  SELECT o.tabla, c.oid IS NOT NULL AS existe, c.relkind, c.relrowsecurity, c.relforcerowsecurity,
    pg_catalog.pg_get_userbyid(c.relowner) AS propietario,
    p.rolname AS rol,
    p.rolbypassrls AS omite_rls,
    pg_catalog.has_table_privilege(p.oid, c.oid, 'SELECT') AS lee,
    pg_catalog.has_table_privilege(p.oid, c.oid, 'INSERT') AS inserta,
    pg_catalog.has_table_privilege(p.oid, c.oid, 'UPDATE') AS actualiza,
    pg_catalog.has_table_privilege(p.oid, c.oid, 'DELETE') AS borra,
    pg_catalog.has_any_column_privilege(p.oid, c.oid, 'INSERT') AS inserta_alguna_columna,
    pg_catalog.has_any_column_privilege(p.oid, c.oid, 'UPDATE') AS actualiza_alguna_columna
  FROM objetivos o
  LEFT JOIN pg_catalog.pg_class c ON c.oid = pg_catalog.to_regclass('public.' || o.tabla)
  CROSS JOIN pg_catalog.pg_roles p
  WHERE p.rolname IN ('anon', 'authenticated', 'service_role', 'agro_direct_sale_executor')),

-- Comprueba permisos por columna en campos de identidad, propiedad y edición.
permisos_por_columna AS (
  SELECT c.relname AS tabla, a.attname AS columna, r.rolname AS rol, a.attnum AS orden_columna,
    pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'SELECT') AS lee,
    pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'INSERT') AS inserta,
    pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'UPDATE') AS actualiza
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
  CROSS JOIN pg_catalog.pg_roles r
  WHERE n.nspname = 'public'
    AND c.relname IN ('usuarios', 'productos', 'fotografias_producto', 'ubicaciones_productores_publicas')
    AND r.rolname IN ('anon', 'authenticated', 'agro_direct_sale_executor')),

-- Busca FK entrantes y salientes y CHECK, incluido el efecto de borrado.
-- Los CHECK se resumen sin imprimir expresiones que puedan contener literales.
restricciones AS (
  WITH objetivos(tabla) AS (
    VALUES ('usuarios'), ('productos'), ('fotografias_producto'), ('historial_fases_producto'),
      ('ubicaciones_productores_publicas'), ('intereses_preventa'),
      ('pedidos'), ('detalles_pedido'), ('solicitudes_contacto'), ('chats_negociacion'),
      ('chats_lecturas'), ('perfiles_contacto_publicos'), ('perfiles_contacto_privados'),
      ('alternativas_aprovechamiento')
  ), relaciones AS (
    SELECT pg_catalog.to_regclass('public.' || tabla) AS oid FROM objetivos
  )
  SELECT c.conrelid::regclass AS tabla, c.conname AS restriccion, c.contype AS clase,
    c.convalidated AS validada,
    CASE WHEN c.contype = 'f' THEN pg_catalog.pg_get_constraintdef(c.oid) END AS definicion_fk,
    CASE WHEN c.contype = 'c'
      THEN pg_catalog.md5(pg_catalog.pg_get_constraintdef(c.oid)) END AS huella_check,
    CASE WHEN c.contype = 'c'
      THEN pg_catalog.pg_get_constraintdef(c.oid) ILIKE '%id_tipo_usuario%' END AS check_menciona_tipo
  FROM pg_catalog.pg_constraint c
  WHERE c.contype IN ('c', 'f')
    AND (c.conrelid IN (SELECT oid FROM relaciones) OR c.confrelid IN (SELECT oid FROM relaciones))),

-- Incluye todas las políticas de objetos porque una regla general también puede
-- afectar al bucket de chat aunque su condición no mencione el bucket.
-- Solo se devuelven indicadores y huellas de predicados, nunca sus literales.
politicas AS (
  SELECT schemaname, tablename, policyname, permissive, roles, cmd,
    pg_catalog.md5(qual) AS huella_using,
    pg_catalog.md5(with_check) AS huella_with_check,
    COALESCE(qual ILIKE '%auth.uid(%', false) AS using_menciona_uid,
    COALESCE(with_check ILIKE '%auth.uid(%', false) AS check_menciona_uid,
    COALESCE(qual ILIKE '%id_productor%', false) AS using_menciona_propietario_producto,
    COALESCE(with_check ILIKE '%id_productor%', false) AS check_menciona_propietario_producto,
    concat_ws(' ', qual, with_check) ILIKE '%has_role%' AS menciona_rol,
    concat_ws(' ', qual, with_check) ILIKE '%is_assignable_role%' AS menciona_tipo_asignable,
    concat_ws(' ', qual, with_check) ILIKE '%can_view_product%' AS menciona_visibilidad
  FROM pg_catalog.pg_policies
  WHERE (schemaname = 'public' AND tablename IN (
      'usuarios', 'productos', 'fotografias_producto', 'historial_fases_producto',
      'alternativas_aprovechamiento', 'chats_negociacion', 'mensajes',
      'intereses_preventa', 'pedidos', 'detalles_pedido', 'productos_favoritos',
      'solicitudes_contacto', 'chats_lecturas', 'ubicaciones_productores_publicas',
      'perfiles_contacto_publicos', 'perfiles_contacto_privados',
      'alertas_notificaciones', 'dispositivos_fcm'))
    OR (schemaname = 'public' AND (qual ILIKE '%can_view_product%' OR with_check ILIKE '%can_view_product%'))
    OR (schemaname = 'storage' AND tablename = 'objects')
    OR (schemaname = 'realtime' AND tablename = 'messages')),

-- Confirma firma y acceso de las funciones complementarias y ubica sus llamadores.
-- Se devuelve la huella de la definición para comparar versiones sin exponer cuerpos.
funciones AS (
  SELECT n.nspname AS esquema, p.proname AS funcion,
    pg_catalog.oidvectortypes(p.proargtypes) AS tipos_argumentos,
    pg_catalog.pg_get_userbyid(p.proowner) AS propietario, p.prosecdef AS security_definer,
    ARRAY(SELECT pg_catalog.split_part(ajuste, '=', 1)
      FROM pg_catalog.unnest(p.proconfig) ajuste
      WHERE ajuste LIKE 'search_path=%' OR ajuste LIKE 'row_security=%') AS ajustes_explicitos,
    pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') AS ejecuta_authenticated,
    pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE') AS ejecuta_anon,
    pg_catalog.has_schema_privilege('authenticated', n.oid, 'USAGE') AS uso_esquema_authenticated,
    p.prosrc ILIKE '%can_view_product%' AS menciona_visibilidad,
    p.prosrc ILIKE '%id_tipo_usuario%' AS menciona_tipo_persistido,
    p.prosrc ILIKE '%id_productor%' AS menciona_propietario_producto,
    p.prosrc ILIKE '%auth.uid(%' AS menciona_uid,
    p.prosrc ILIKE '%jwt_user_id%' AS menciona_identidad_jwt,
    pg_catalog.md5(pg_catalog.pg_get_functiondef(p.oid)) AS huella_definicion
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prokind = 'f' AND (
    (n.nspname = 'agro_direct_sale_private' AND p.proname = 'jwt_user_id')
    OR (n.nspname IN ('public', 'private') AND (
      p.proname IN ('respond_to_contact_request', 'agro_eliminar_producto_definitivo',
        'agro_producto_delete_estado', 'notify_contact_request', 'notify_new_chat_message',
        'has_role', 'is_assignable_role', 'can_view_product',
        'agro_pasar_a_venta_directa', 'agro_pasar_a_canales_alternativos',
        'agro_pasar_a_aprovechamiento_organico')
      OR p.prosrc ILIKE '%can_view_product%')))),

-- Señala triggers de comercio y avisos sin imprimir sus argumentos ni cuerpos.
triggers AS (
  SELECT c.relname AS tabla, t.tgname AS trigger, t.tgenabled AS habilitacion,
    f.nspname AS esquema_funcion, p.proname AS funcion, p.prosecdef AS security_definer
  FROM pg_catalog.pg_trigger t
  JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
  JOIN pg_catalog.pg_namespace f ON f.oid = p.pronamespace
  WHERE NOT t.tgisinternal AND n.nspname = 'public'
    AND c.relname IN ('intereses_preventa', 'pedidos', 'detalles_pedido', 'solicitudes_contacto',
      'usuarios', 'productos', 'fotografias_producto', 'historial_fases_producto',
      'mensajes', 'alertas_notificaciones', 'ubicaciones_productores_publicas',
      'perfiles_contacto_publicos', 'perfiles_contacto_privados', 'dispositivos_fcm')),

-- Inventario de publicaciones de cambios. La configuración de Edge/FCM se valida aparte.
realtime AS (
  SELECT pubname, schemaname, tablename
  FROM pg_catalog.pg_publication_tables
  WHERE schemaname = 'public' AND tablename IN (
    'chats_negociacion', 'mensajes', 'chats_lecturas', 'solicitudes_contacto', 'alertas_notificaciones'))
SELECT pg_catalog.jsonb_build_object(
  'entorno', (SELECT pg_catalog.to_jsonb(s) FROM entorno s),
  'tablas_rls_acl', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY tabla, rol)
    FROM tablas_rls_acl s
  ), '[]'::jsonb),
  'permisos_por_columna', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) - 'orden_columna' ORDER BY tabla, orden_columna, rol)
    FROM permisos_por_columna s
  ), '[]'::jsonb),
  'restricciones', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY tabla, restriccion)
    FROM restricciones s
  ), '[]'::jsonb),
  'politicas', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY schemaname, tablename, policyname)
    FROM politicas s
  ), '[]'::jsonb),
  'funciones', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY esquema, funcion, tipos_argumentos)
    FROM funciones s
  ), '[]'::jsonb),
  'triggers', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY tabla, trigger)
    FROM triggers s
  ), '[]'::jsonb),
  'realtime', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY pubname, schemaname, tablename)
    FROM realtime s
  ), '[]'::jsonb)
) AS inspeccion_admin_etapa_06_1;

ROLLBACK;
