-- FASE-07.5.4.C — Verificación posterior a Migración 1 (20261219000001_fase073_tipos_agricolas_relojes.sql).
-- Solo lectura. No modifica datos ni activa funcionalidades.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH checks AS (
  SELECT '01_control_pasivo' AS verificacion,
    CASE WHEN to_regclass('private.fase073_control') IS NOT NULL
      AND (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.fase073_control)
      THEN 'OK' ELSE 'ALERTA' END AS estado,
    COALESCE((SELECT jsonb_agg(to_jsonb(c))::text FROM private.fase073_control c), 'tabla_ausente') AS detalle

  UNION ALL
  SELECT '02_tablas_privadas_rls',
    CASE WHEN (
      SELECT count(*) = 5 AND bool_and(c.relrowsecurity)
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'private'
        AND c.relname IN ('fase073_control', 'fase073_mapa', 'fase073_clasificacion', 'fase073_recibos', 'fase073_historia')
        AND NOT has_table_privilege('public', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
        AND NOT has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
        AND NOT has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    ) THEN 'OK' ELSE 'ALERTA' END,
    'Esperadas 5 tablas private.fase073_* con RLS y sin acceso directo a public/anon/authenticated'

  UNION ALL
  SELECT '03_rpc_6_y_legado',
    CASE WHEN (
      SELECT count(*) = 6
        AND bool_and(
          NOT has_function_privilege('public', p.oid, 'EXECUTE')
          AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
          AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
        )
      FROM pg_catalog.pg_proc p
      WHERE p.oid IN (
        to_regprocedure('public.agro_admin_agrupar_referencia(uuid,bigint,bigint,boolean,bigint)'),
        to_regprocedure('public.agro_clasificar_publicacion(uuid,uuid,bigint,bigint)'),
        to_regprocedure('public.agro_listar_tipos_agricolas(integer)'),
        to_regprocedure('public.agro_admin_configurar_periodos_tipo(uuid,bigint,date,integer,integer,bigint,boolean)'),
        to_regprocedure('public.agro_admin_listar_periodos_tipo(bigint)'),
        to_regprocedure('public.agro_consultar_periodo_publicacion(uuid)')
      )
    )
    AND to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)') IS NOT NULL
    AND to_regprocedure('private.fase073_evaluar_legado(date,uuid,uuid,integer)') IS NOT NULL
    AND NOT has_function_privilege('authenticated', to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)'), 'EXECUTE')
    THEN 'OK' ELSE 'ALERTA' END,
    '6 RPC públicas solo para authenticated; private.fase021_evaluar y legado presentes sin EXECUTE a authenticated'

  UNION ALL
  SELECT '04_regla_1_y_id_tipo',
    CASE WHEN EXISTS (
      SELECT 1 FROM pg_catalog.pg_attribute a
      WHERE a.attrelid = to_regclass('private.fase021_reglas')
        AND a.attname = 'id_tipo' AND NOT a.attisdropped
    )
    AND EXISTS (
      SELECT 1 FROM private.fase021_reglas
      WHERE id_regla = 1 AND id_tipo IS NULL AND dias_alternativos = 120 AND dias_revision_organica >= 120
    )
    THEN 'OK' ELSE 'ALERTA' END,
    COALESCE((SELECT to_jsonb(r)::text FROM private.fase021_reglas r WHERE r.id_regla = 1), 'regla_1_ausente')

  UNION ALL
  SELECT '05_comercio_y_cron_intactos',
    CASE WHEN (
      SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')
    )
    AND (
      SELECT count(*) >= 1 FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    )
    AND NOT EXISTS (
      SELECT 1 FROM private.reservas_pedido r
      LEFT JOIN public.pedidos p USING (id_pedido)
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) < 0 OR p.estado_pedido IS NULL
    )
    AND (SELECT count(*) = 2 FROM cron.job WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push'))
    THEN 'OK' ELSE 'ALERTA' END,
    'Controles comerciales=true, reservas abiertas=' || (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ) || ' (sin anomalías) y 2 cron jobs activos'
)
SELECT '00_RESUMEN_GLOBAL' AS verificacion,
  CASE WHEN bool_and(estado = 'OK') THEN 'OK_LISTO' ELSE 'ALERTA_REVISAR' END AS estado,
  jsonb_agg(jsonb_build_object('verificacion', verificacion, 'estado', estado))::text AS detalle
FROM checks
UNION ALL
SELECT verificacion, estado, detalle FROM checks
ORDER BY 1;

ROLLBACK;
