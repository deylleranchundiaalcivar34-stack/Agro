-- FASE-07.5.4.C — Verificación posterior a Migración 2 (20261219000002_org03_ofertas_aprovechamiento_organico.sql).
-- Solo lectura. No modifica datos ni activa funcionalidades.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH checks AS (
  SELECT '01_control_pasivo' AS verificacion,
    CASE WHEN to_regclass('private.org03_control') IS NOT NULL
      AND (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.org03_control)
      THEN 'OK' ELSE 'ALERTA' END AS estado,
    COALESCE((SELECT jsonb_agg(to_jsonb(c))::text FROM private.org03_control c), 'tabla_ausente') AS detalle

  UNION ALL
  SELECT '02_tablas_privadas_rls',
    CASE WHEN (
      SELECT count(*) = 4 AND bool_and(c.relrowsecurity)
      FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'private'
        AND c.relname IN ('org03_control', 'org03_lotes', 'org03_recibos', 'org03_historia')
        AND NOT has_table_privilege('public', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
        AND NOT has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
        AND NOT has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
    ) THEN 'OK' ELSE 'ALERTA' END,
    'Esperadas 4 tablas private.org03_* con RLS y sin acceso directo a public/anon/authenticated'

  UNION ALL
  SELECT '03_rpc_5_protegidas',
    CASE WHEN (
      SELECT count(*) = 5
        AND bool_and(
          NOT has_function_privilege('public', p.oid, 'EXECUTE')
          AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
          AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
        )
      FROM pg_catalog.pg_proc p
      WHERE p.oid IN (
        to_regprocedure('public.agro_consultar_mi_disponibilidad_organica(uuid)'),
        to_regprocedure('public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)'),
        to_regprocedure('public.agro_ofrecer_organico(uuid,uuid,bigint)'),
        to_regprocedure('public.agro_retirar_oferta_organica(uuid,uuid,bigint)'),
        to_regprocedure('public.agro_listar_ofertas_organicas(uuid,integer)')
      )
    ) THEN 'OK' ELSE 'ALERTA' END,
    '5 RPC públicas ORG-03 accesibles solo para authenticated'

  UNION ALL
  SELECT '04_lote_historico_pasivo',
    CASE WHEN (
      SELECT count(*) >= 1
        AND bool_and(l.historico = true AND l.confirmada IS NULL AND l.activa = false AND p.estado_publicacion = false)
      FROM private.org03_lotes l
      JOIN public.productos p USING (id_producto)
    ) THEN 'OK' ELSE 'ALERTA' END,
    COALESCE((SELECT jsonb_agg(jsonb_build_object('unidad', l.unidad, 'registrada', l.registrada, 'confirmada', l.confirmada, 'activa', l.activa, 'historico', l.historico, 'estado_publicacion', p.estado_publicacion))::text FROM private.org03_lotes l JOIN public.productos p USING (id_producto)), 'sin_lotes')

  UNION ALL
  SELECT '05_proteccion_organica_comercio_cron',
    CASE WHEN EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = to_regclass('public.productos')
        AND t.tgname = 'agro_impedir_venta_organica' AND t.tgenabled = 'O'
    )
    AND EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = to_regclass('public.productos')
        AND t.tgname = 'org03_proteger' AND t.tgenabled = 'O'
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.movimientos_inventario m
      JOIN private.org03_lotes l ON l.id_producto = m.id_producto
      WHERE l.historico = true
    )
    AND (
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
    'agro_impedir_venta_organica y org03_proteger activos; reservas abiertas=' || (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ) || ', controles y cron intactos'
)
SELECT '00_RESUMEN_GLOBAL' AS verificacion,
  CASE WHEN bool_and(estado = 'OK') THEN 'OK_LISTO' ELSE 'ALERTA_REVISAR' END AS estado,
  jsonb_agg(jsonb_build_object('verificacion', verificacion, 'estado', estado))::text AS detalle
FROM checks
UNION ALL
SELECT verificacion, estado, detalle FROM checks
ORDER BY 1;

ROLLBACK;
