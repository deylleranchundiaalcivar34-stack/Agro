-- FASE-07.5.2.D.1: Inspeccion final READ ONLY de pendientes para compatibilidad y seguridad.
-- Cubre exclusivamente los 7 puntos pendientes tras resultados_fase0752.csv sin repetir verificaciones ya resueltas.
-- Transaccion REPEATABLE READ READ ONLY terminada en ROLLBACK; ASCII puro; sin PII, credenciales ni comandos Cron.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

WITH
-- 1. Listado completo de versiones y nombres de migraciones remotas
migraciones_remotas AS (
  SELECT
    '01_migraciones_completas'::text AS seccion,
    'supabase_migrations.schema_migrations'::text AS clave,
    'OK'::text AS estado,
    pg_catalog.jsonb_build_object(
      'total_migraciones', count(*)::bigint,
      'huella_md5', pg_catalog.md5(
        COALESCE(
          pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version),
          ''
        )
      ),
      'migraciones', COALESCE(
        pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object(
            'version', version::text,
            'name', COALESCE(name::text, '')
          )
          ORDER BY version ASC
        ),
        '[]'::jsonb
      )
    ) AS detalle
  FROM supabase_migrations.schema_migrations
),
-- 2. Definicion, propietario y permisos de agro_impedir_venta_organica()
fn_impedir_venta_organica AS (
  SELECT
    '02_agro_impedir_venta_organica'::text AS seccion,
    (n.nspname::text || '.' || p.proname::text) AS clave,
    CASE WHEN p.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END AS estado,
    CASE
      WHEN p.oid IS NULL THEN '{}'::jsonb
      ELSE pg_catalog.jsonb_build_object(
        'esquema', n.nspname::text,
        'firma', p.oid::regprocedure::text,
        'owner', pg_catalog.pg_get_userbyid(p.proowner)::text,
        'security_definer', p.prosecdef,
        'proconfig', COALESCE(pg_catalog.to_jsonb(p.proconfig), '[]'::jsonb),
        'execute_public', pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE'),
        'execute_anon', pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'),
        'execute_authenticated', pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'),
        'execute_service_role', pg_catalog.has_function_privilege('service_role', p.oid, 'EXECUTE'),
        'execute_authenticator', CASE
          WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'authenticator')
          THEN pg_catalog.has_function_privilege('authenticator', p.oid, 'EXECUTE')
        END,
        'execute_direct_sale_exec', CASE
          WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'agro_direct_sale_executor')
          THEN pg_catalog.has_function_privilege('agro_direct_sale_executor', p.oid, 'EXECUTE')
        END,
        'sha256_cuerpo', pg_catalog.encode(
          pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')),
          'hex'
        ),
        'definicion', pg_catalog.pg_get_functiondef(p.oid)::text
      )
    END AS detalle
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE p.proname = 'agro_impedir_venta_organica'
),
-- 3. Definiciones completas de agro_consultar_cosecha, chat03_enviar_solicitud y ped01_comprometido
objetivo_definiciones(esquema, nombre) AS (
  VALUES
    ('public', 'agro_consultar_cosecha'),
    ('public', 'chat03_enviar_solicitud'),
    ('private', 'chat03_enviar_solicitud'),
    ('private', 'ped01_comprometido')
),
definiciones_pendientes AS (
  SELECT
    '03_definiciones_pendientes'::text AS seccion,
    (o.esquema || '.' || o.nombre || ':' || COALESCE(p.oid::regprocedure::text, 'AUSENTE')) AS clave,
    CASE WHEN p.oid IS NULL THEN 'AUSENTE' ELSE 'OK' END AS estado,
    CASE
      WHEN p.oid IS NULL THEN pg_catalog.jsonb_build_object('esquema', o.esquema, 'nombre', o.nombre)
      ELSE pg_catalog.jsonb_build_object(
        'esquema', n.nspname::text,
        'firma', p.oid::regprocedure::text,
        'owner', pg_catalog.pg_get_userbyid(p.proowner)::text,
        'security_definer', p.prosecdef,
        'proconfig', COALESCE(pg_catalog.to_jsonb(p.proconfig), '[]'::jsonb),
        'execute_public', pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE'),
        'execute_anon', pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'),
        'execute_authenticated', pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'),
        'execute_service_role', pg_catalog.has_function_privilege('service_role', p.oid, 'EXECUTE'),
        'definicion', pg_catalog.pg_get_functiondef(p.oid)::text
      )
    END AS detalle
  FROM objetivo_definiciones o
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = o.esquema
  LEFT JOIN pg_catalog.pg_proc p ON p.pronamespace = n.oid AND p.proname = o.nombre
),
-- 4. Nombres, tipos y valores predeterminados de parametros RPC pendientes de confirmar
objetivo_parametros(esquema, nombre) AS (
  VALUES
    ('private', 'fase021_evaluar'),
    ('private', 'fase023_evaluar_producto'),
    ('private', 'fase023_sincronizar_propuestas'),
    ('private', 'chat03_acceso'),
    ('private', 'chat03_responder_solicitud'),
    ('private', 'agro_negociacion_elegible'),
    ('public', 'agro_admin_configurar_periodos'),
    ('public', 'agro_admin_listar_periodos'),
    ('public', 'agro_confirmar_cosecha'),
    ('public', 'agro_ajustar_inventario_libre'),
    ('public', 'agro_registrar_venta_externa'),
    ('public', 'agro_confirmar_pedido'),
    ('public', 'agro_resumir_mis_publicaciones'),
    ('public', 'comp01_operar'),
    ('public', 'neg01_operar'),
    ('public', 'chat03_responder_solicitud'),
    ('public', 'agro_consultar_cosecha'),
    ('public', 'chat03_enviar_solicitud'),
    ('private', 'chat03_enviar_solicitud'),
    ('private', 'ped01_comprometido')
),
parametros_rpc AS (
  SELECT
    '04_parametros_rpc'::text AS seccion,
    (o.esquema || '.' || o.nombre || ':' || COALESCE(p.oid::regprocedure::text, 'AUSENTE')) AS clave,
    CASE WHEN p.oid IS NULL THEN 'AUSENTE' ELSE 'OK' END AS estado,
    CASE
      WHEN p.oid IS NULL THEN pg_catalog.jsonb_build_object('esquema', o.esquema, 'nombre', o.nombre)
      ELSE pg_catalog.jsonb_build_object(
        'firma_identidad', p.oid::regprocedure::text,
        'argumentos_con_defaults', pg_catalog.pg_get_function_arguments(p.oid)::text,
        'nombres_parametros', COALESCE(pg_catalog.to_jsonb(p.proargnames), '[]'::jsonb),
        'num_defaults', p.pronargdefaults,
        'expresion_defaults', pg_catalog.pg_get_expr(p.proargdefaults, 0)::text,
        'retorno', pg_catalog.pg_get_function_result(p.oid)::text
      )
    END AS detalle
  FROM objetivo_parametros o
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = o.esquema
  LEFT JOIN pg_catalog.pg_proc p ON p.pronamespace = n.oid AND p.proname = o.nombre
),
-- 5. Politicas RLS, permisos de tabla y triggers de productos_referencia, fotografias_producto y ubicaciones_productores_publicas
tablas_catalogo_rls(esquema, tabla) AS (
  VALUES
    ('public', 'productos_referencia'),
    ('public', 'fotografias_producto'),
    ('public', 'ubicaciones_productores_publicas')
),
rls_y_triggers_tablas AS (
  SELECT
    '05_rls_triggers_tablas'::text AS seccion,
    (tc.esquema || '.' || tc.tabla) AS clave,
    CASE WHEN c.oid IS NULL THEN 'AUSENTE' ELSE 'OK' END AS estado,
    CASE
      WHEN c.oid IS NULL THEN '{}'::jsonb
      ELSE pg_catalog.jsonb_build_object(
        'owner', pg_catalog.pg_get_userbyid(c.relowner)::text,
        'rls_habilitado', c.relrowsecurity,
        'rls_forzada', c.relforcerowsecurity,
        'privilegios_anon', pg_catalog.jsonb_build_object(
          'select', pg_catalog.has_table_privilege('anon', c.oid, 'SELECT'),
          'insert', pg_catalog.has_table_privilege('anon', c.oid, 'INSERT'),
          'update', pg_catalog.has_table_privilege('anon', c.oid, 'UPDATE'),
          'delete', pg_catalog.has_table_privilege('anon', c.oid, 'DELETE')
        ),
        'privilegios_authenticated', pg_catalog.jsonb_build_object(
          'select', pg_catalog.has_table_privilege('authenticated', c.oid, 'SELECT'),
          'insert', pg_catalog.has_table_privilege('authenticated', c.oid, 'INSERT'),
          'update', pg_catalog.has_table_privilege('authenticated', c.oid, 'UPDATE'),
          'delete', pg_catalog.has_table_privilege('authenticated', c.oid, 'DELETE')
        ),
        'politicas_rls', (
          SELECT COALESCE(
            pg_catalog.jsonb_agg(
              pg_catalog.jsonb_build_object(
                'policyname', pol.policyname::text,
                'permissive', pol.permissive::text,
                'cmd', pol.cmd::text,
                'roles', pg_catalog.to_jsonb(pol.roles),
                'qual', pol.qual::text,
                'with_check', pol.with_check::text
              )
              ORDER BY pol.policyname
            ),
            '[]'::jsonb
          )
          FROM pg_catalog.pg_policies pol
          WHERE pol.schemaname = tc.esquema AND pol.tablename = tc.tabla
        ),
        'triggers', (
          SELECT COALESCE(
            pg_catalog.jsonb_agg(
              pg_catalog.jsonb_build_object(
                'trigger', t.tgname::text,
                'tgenabled', t.tgenabled::text,
                'funcion', t.tgfoid::regprocedure::text,
                'funcion_owner', pg_catalog.pg_get_userbyid(fp.proowner)::text,
                'definicion', pg_catalog.pg_get_triggerdef(t.oid, true)::text
              )
              ORDER BY t.tgname
            ),
            '[]'::jsonb
          )
          FROM pg_catalog.pg_trigger t
          LEFT JOIN pg_catalog.pg_proc fp ON fp.oid = t.tgfoid
          WHERE t.tgrelid = c.oid AND NOT t.tgisinternal
        )
      )
    END AS detalle
  FROM tablas_catalogo_rls tc
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = tc.esquema
  LEFT JOIN pg_catalog.pg_class c ON c.relnamespace = n.oid AND c.relname = tc.tabla
),
-- 6. Opciones de seguridad y permisos de la vista public.chat03_tarjetas_solicitud
vista_seguridad AS (
  SELECT
    '06_vista_chat03_tarjetas'::text AS seccion,
    'public.chat03_tarjetas_solicitud'::text AS clave,
    CASE WHEN c.oid IS NULL THEN 'AUSENTE' ELSE 'OK' END AS estado,
    CASE
      WHEN c.oid IS NULL THEN '{}'::jsonb
      ELSE pg_catalog.jsonb_build_object(
        'relkind', c.relkind::text,
        'owner', pg_catalog.pg_get_userbyid(c.relowner)::text,
        'reloptions', COALESCE(pg_catalog.to_jsonb(c.reloptions), '[]'::jsonb),
        'security_invoker_activo', ('security_invoker=true' = ANY (COALESCE(c.reloptions, ARRAY[]::text[]))),
        'security_barrier_activo', ('security_barrier=true' = ANY (COALESCE(c.reloptions, ARRAY[]::text[]))),
        'privilegios', pg_catalog.jsonb_build_object(
          'public_select', pg_catalog.has_table_privilege('public', c.oid, 'SELECT'),
          'anon_select', pg_catalog.has_table_privilege('anon', c.oid, 'SELECT'),
          'authenticated_select', pg_catalog.has_table_privilege('authenticated', c.oid, 'SELECT'),
          'authenticated_insert', pg_catalog.has_table_privilege('authenticated', c.oid, 'INSERT'),
          'authenticated_update', pg_catalog.has_table_privilege('authenticated', c.oid, 'UPDATE'),
          'authenticated_delete', pg_catalog.has_table_privilege('authenticated', c.oid, 'DELETE'),
          'service_role_select', pg_catalog.has_table_privilege('service_role', c.oid, 'SELECT')
        )
      )
    END AS detalle
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'chat03_tarjetas_solicitud'
),
-- 7. Estado agregado actual de reservas abiertas y controles comerciales (sin PII ni IDs)
reservas_calculadas AS (
  SELECT
    r.id_reserva,
    p.estado_pedido,
    private.ped01_comprometido(r.id_producto, r.id_reserva) AS saldo_comprometido,
    (
      SELECT count(*)
      FROM public.movimientos_inventario m
      WHERE m.id_producto = r.id_producto
        AND m.id_reserva = r.id_reserva
        AND m.tipo = 'reserva'
    ) AS movimientos_apertura_reserva,
    (d.id_detalle IS NULL) AS sin_detalle
  FROM private.reservas_pedido r
  LEFT JOIN public.pedidos p ON p.id_pedido = r.id_pedido
  LEFT JOIN public.detalles_pedido d
    ON d.id_detalle = r.id_detalle
   AND d.id_pedido = r.id_pedido
   AND d.id_producto = r.id_producto
),
estado_reservas_y_controles AS (
  SELECT
    '07_reservas_y_controles'::text AS seccion,
    'estado_agregado'::text AS clave,
    'OK'::text AS estado,
    pg_catalog.jsonb_build_object(
      'controles_comerciales', (
        SELECT COALESCE(
          pg_catalog.jsonb_object_agg(operacion::text, habilitada ORDER BY operacion),
          '{}'::jsonb
        )
        FROM private.agro_operaciones_comerciales
      ),
      'reservas_agregado', (
        SELECT pg_catalog.jsonb_build_object(
          'reservas_totales', count(*)::bigint,
          'reservas_abiertas', count(*) FILTER (WHERE saldo_comprometido > 0)::bigint,
          'reservas_cerradas', count(*) FILTER (WHERE saldo_comprometido = 0)::bigint,
          'cantidad_comprometida_abierta', COALESCE(sum(saldo_comprometido) FILTER (WHERE saldo_comprometido > 0), 0),
          'reservas_anomalas', count(*) FILTER (
            WHERE saldo_comprometido < 0
               OR movimientos_apertura_reserva <> 1
               OR estado_pedido IS NULL
               OR sin_detalle
               OR (saldo_comprometido = 0) IS DISTINCT FROM (estado_pedido IN ('entregado', 'cancelado'))
          )::bigint
        )
        FROM reservas_calculadas
      ),
      'pedidos_por_estado', (
        SELECT COALESCE(
          pg_catalog.jsonb_object_agg(COALESCE(estado_pedido::text, 'sin_estado'), total),
          '{}'::jsonb
        )
        FROM (
          SELECT estado_pedido, count(*)::bigint AS total
          FROM public.pedidos
          GROUP BY estado_pedido
        ) pe
      )
    ) AS detalle
)
SELECT seccion, clave, estado, detalle FROM migraciones_remotas
UNION ALL
SELECT seccion, clave, estado, detalle FROM fn_impedir_venta_organica
UNION ALL
SELECT seccion, clave, estado, detalle FROM definiciones_pendientes
UNION ALL
SELECT seccion, clave, estado, detalle FROM parametros_rpc
UNION ALL
SELECT seccion, clave, estado, detalle FROM rls_y_triggers_tablas
UNION ALL
SELECT seccion, clave, estado, detalle FROM vista_seguridad
UNION ALL
SELECT seccion, clave, estado, detalle FROM estado_reservas_y_controles
ORDER BY seccion, clave;

ROLLBACK;
