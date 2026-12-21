-- FASE-04.2.1 · Consulta READ ONLY compacta para confirmar observaciones en Supabase.
-- Verifica: 1) agro_inventario_cambio_fase(), 2) reservas PED01 (abiertas vs cerradas), 3) alertas_notificaciones.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

WITH
reservas_eval AS (
  SELECT
    o.estado_pedido,
    private.ped01_comprometido(r.id_producto, r.id_reserva) AS saldo_comprometido
  FROM private.reservas_pedido r
  LEFT JOIN public.pedidos o ON o.id_pedido = r.id_pedido
),
alertas_cols AS (
  SELECT
    a.attname AS columna,
    has_column_privilege('authenticated', 'public.alertas_notificaciones', a.attname, 'SELECT') AS auth_select,
    has_column_privilege('authenticated', 'public.alertas_notificaciones', a.attname, 'UPDATE') AS auth_update,
    has_column_privilege('authenticated', 'public.alertas_notificaciones', a.attname, 'INSERT') AS auth_insert,
    has_column_privilege('anon', 'public.alertas_notificaciones', a.attname, 'UPDATE') AS anon_update
  FROM pg_attribute a
  WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
    AND a.attnum > 0 AND NOT a.attisdropped
  ORDER BY a.attnum
),
informe(seccion, objeto, estado, detalle) AS (
  -- 1. Función de inventario y ausencia de colisiones con FASE-02.x
  SELECT '01_inventario_funcion', 'private.agro_inventario_cambio_fase()',
    CASE
      WHEN p.oid IS NULL THEN 'FALTANTE'
      WHEN p.prosecdef IS FALSE AND pg_get_userbyid(p.proowner) = 'postgres' THEN 'OK_DEPENDENCIA_INVENTARIO'
      ELSE 'REVISAR'
    END,
    jsonb_build_object(
      'owner', pg_get_userbyid(p.proowner),
      'security_definer', p.prosecdef,
      'search_path', p.proconfig,
      'exec_anon', has_function_privilege('anon', p.oid, 'EXECUTE'),
      'exec_authenticated', has_function_privilege('authenticated', p.oid, 'EXECUTE'),
      'triggers_en_productos', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'trigger', t.tgname, 'habilitado', t.tgenabled
        ) ORDER BY t.tgname), '[]'::jsonb)
        FROM pg_trigger t
        WHERE t.tgrelid = 'public.productos'::regclass AND t.tgfoid = p.oid AND NOT t.tgisinternal
      ),
      'colisiones_reales_fase02', (
        SELECT count(*)
        FROM pg_proc x
        JOIN pg_namespace n ON n.oid = x.pronamespace
        WHERE (n.nspname IN ('public', 'private') AND x.proname ~ '^fase02[1-5]_')
           OR (n.nspname = 'public' AND x.proname = ANY(ARRAY[
             'agro_evaluar_mis_fases','agro_consultar_cosecha','agro_confirmar_cosecha',
             'agro_admin_configurar_periodos','agro_admin_listar_periodos',
             'agro_sincronizar_mis_propuestas_fase','agro_listar_mis_propuestas_fase',
             'agro_consultar_propuesta_fase','agro_posponer_propuesta_fase',
             'agro_rechazar_propuesta_fase','agro_aceptar_propuesta_fase',
             'agro_admin_consultar_programacion_fases','agro_admin_configurar_programacion_fases',
             'agro_admin_activar_programacion_fases','agro_admin_recuperar_evaluacion_fases',
             'agro_contar_notificaciones_fase','agro_listar_notificaciones_fase',
             'agro_marcar_notificaciones_fase_leidas','agro_resolver_notificacion_fase'
           ]))
      )
    )
  FROM (SELECT to_regprocedure('private.agro_inventario_cambio_fase()') AS oid) r
  LEFT JOIN pg_proc p ON p.oid = r.oid

  UNION ALL
  -- 2. Reservas canónicas PED01 (abiertas vs cerradas y compromiso real)
  SELECT '02_reservas_ped01', 'private.reservas_pedido',
    CASE
      WHEN count(*) FILTER (WHERE saldo_comprometido < 0 OR (saldo_comprometido = 0) IS DISTINCT FROM (estado_pedido IN ('entregado','cancelado'))) > 0
        THEN 'ANOMALA_REVISAR'
      ELSE 'OK_CONCILIADO'
    END,
    jsonb_build_object(
      'totales', count(*),
      'abiertas', count(*) FILTER (WHERE saldo_comprometido > 0),
      'cerradas', count(*) FILTER (WHERE saldo_comprometido = 0),
      'anomalas', count(*) FILTER (
        WHERE saldo_comprometido < 0 OR (saldo_comprometido = 0) IS DISTINCT FROM (estado_pedido IN ('entregado','cancelado'))
      ),
      'cantidad_comprometida_abierta', coalesce(sum(saldo_comprometido) FILTER (WHERE saldo_comprometido > 0), 0),
      'por_estado_pedido', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'estado_pedido', x.estado_pedido,
          'reservas', x.cnt,
          'comprometido_total', x.comp
        ) ORDER BY x.estado_pedido), '[]'::jsonb)
        FROM (
          SELECT coalesce(estado_pedido, 'sin_pedido') AS estado_pedido, count(*) AS cnt, coalesce(sum(saldo_comprometido), 0) AS comp
          FROM reservas_eval
          GROUP BY 1
        ) x
      )
    )
  FROM reservas_eval

  UNION ALL
  -- 3. Privilegios granulares de public.alertas_notificaciones
  SELECT '03_alertas_privilegios', 'public.alertas_notificaciones', 'VERIFICACION',
    jsonb_build_object(
      'rls', (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.alertas_notificaciones'::regclass),
      'auth_tabla_select', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'SELECT'),
      'auth_tabla_insert', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'INSERT'),
      'auth_tabla_update', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'UPDATE'),
      'auth_tabla_delete', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'DELETE'),
      'auth_tabla_truncate', has_table_privilege('authenticated', 'public.alertas_notificaciones', 'TRUNCATE'),
      'anon_tabla_select', has_table_privilege('anon', 'public.alertas_notificaciones', 'SELECT'),
      'anon_tabla_update', has_table_privilege('anon', 'public.alertas_notificaciones', 'UPDATE'),
      'columnas', (SELECT jsonb_agg(to_jsonb(c)) FROM alertas_cols c),
      'politicas', (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'nombre', policyname, 'cmd', cmd, 'roles', roles
        ) ORDER BY policyname), '[]'::jsonb)
        FROM pg_policies
        WHERE schemaname = 'public' AND tablename = 'alertas_notificaciones'
      )
    )
)
SELECT seccion, objeto, estado, detalle
FROM informe
ORDER BY seccion;

ROLLBACK;
