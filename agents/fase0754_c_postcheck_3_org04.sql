-- FASE-07.5.4.C — Verificación posterior a Migración 3 (20261219000003_org04_chat_consultas_organicas.sql).
-- Solo lectura. No modifica datos ni activa funcionalidades.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH checks AS (
  SELECT '01_solicitudes_historicas_comerciales' AS verificacion,
    CASE WHEN EXISTS (
      SELECT 1 FROM pg_catalog.pg_attribute a
      WHERE a.attrelid = to_regclass('public.solicitudes_contacto') AND a.attname = 'contexto' AND NOT a.attisdropped
    )
    AND EXISTS (
      SELECT 1 FROM pg_catalog.pg_attribute a
      WHERE a.attrelid = to_regclass('public.solicitudes_contacto') AND a.attname = 'ciclo_organico' AND NOT a.attisdropped
    )
    AND (SELECT count(*) >= 1 AND count(*) FILTER (WHERE contexto <> 'comercial') = 0 FROM public.solicitudes_contacto)
    THEN 'OK' ELSE 'ALERTA' END AS estado,
    (SELECT jsonb_build_object('total', count(*), 'comerciales', count(*) FILTER (WHERE contexto = 'comercial'), 'no_comerciales', count(*) FILTER (WHERE contexto <> 'comercial'))::text FROM public.solicitudes_contacto) AS detalle

  UNION ALL
  SELECT '02_indices_solicitudes_contacto',
    CASE WHEN to_regclass('public.solicitudes_contacto_unica_pendiente_idx') IS NULL
      AND to_regclass('public.org04_pendiente_comercial') IS NOT NULL
      AND to_regclass('public.org04_consulta_vigente') IS NOT NULL
      AND to_regclass('private.org04_retiros') IS NOT NULL
    THEN 'OK' ELSE 'ALERTA' END,
    'solicitudes_contacto_unica_pendiente_idx reemplazado por org04_pendiente_comercial, org04_consulta_vigente y org04_retiros'

  UNION ALL
  SELECT '03_triggers_solicitudes_contacto',
    CASE WHEN EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = to_regclass('public.solicitudes_contacto')
        AND t.tgname = 'agro_inventario_validar_solicitud' AND t.tgenabled = 'O'
        AND pg_catalog.pg_get_triggerdef(t.oid, true) LIKE '%WHEN%'
        AND pg_catalog.pg_get_triggerdef(t.oid, true) LIKE '%comercial%'
    )
    AND EXISTS (
      SELECT 1 FROM pg_catalog.pg_trigger t
      WHERE t.tgrelid = to_regclass('public.solicitudes_contacto')
        AND t.tgname = 'org04_validar' AND t.tgenabled = 'O'
    )
    THEN 'OK' ELSE 'ALERTA' END,
    COALESCE((SELECT pg_catalog.pg_get_triggerdef(t.oid, true) FROM pg_catalog.pg_trigger t WHERE t.tgrelid = to_regclass('public.solicitudes_contacto') AND t.tgname = 'agro_inventario_validar_solicitud'), 'trigger_ausente')

  UNION ALL
  SELECT '04_vista_chat03_invoker_14_cols',
    CASE WHEN EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
      WHERE c.oid = to_regclass('public.chat03_tarjetas_solicitud')
        AND 'security_invoker=true' = ANY(c.reloptions)
        AND NOT has_table_privilege('public', c.oid, 'SELECT')
        AND NOT has_table_privilege('anon', c.oid, 'SELECT')
        AND has_table_privilege('authenticated', c.oid, 'SELECT')
        AND (SELECT count(*) = 14 FROM pg_catalog.pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped)
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_attribute a WHERE a.attrelid = c.oid AND a.attnum = 14 AND a.attname = 'contexto' AND NOT a.attisdropped)
    ) THEN 'OK' ELSE 'ALERTA' END,
    'Vista security_invoker=true con 14 columnas (contexto al final) y SELECT solo para authenticated'

  UNION ALL
  SELECT '05_rpc_y_permisos_chat',
    CASE WHEN has_function_privilege('authenticated', to_regprocedure('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)'), 'EXECUTE')
      AND NOT has_function_privilege('anon', to_regprocedure('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)'), 'EXECUTE')
      AND has_function_privilege('authenticated', to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)'), 'EXECUTE')
      AND NOT has_function_privilege('anon', to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)'), 'EXECUTE')
      AND has_function_privilege('authenticated', to_regprocedure('public.agro_contexto_consulta(uuid)'), 'EXECUTE')
      AND NOT has_function_privilege('anon', to_regprocedure('public.agro_contexto_consulta(uuid)'), 'EXECUTE')
      AND NOT has_function_privilege('authenticated', to_regprocedure('private.neg01_contexto(uuid)'), 'EXECUTE')
      AND NOT has_function_privilege('authenticated', to_regprocedure('private.notify_contact_request()'), 'EXECUTE')
    THEN 'OK' ELSE 'ALERTA' END,
    'Permisos de chat03_enviar_solicitud, agro_consultar_oferta_organica, agro_contexto_consulta, neg01_contexto y notify_contact_request verificados'

  UNION ALL
  SELECT '06_controles_pasivos_comercio_y_cron',
    CASE WHEN (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.fase073_control)
      AND (SELECT count(*) = 1 AND bool_and(habilitada = false) FROM private.org03_control)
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
    'Controles FASE073/ORG03=false, comercio=true, reservas abiertas=' || (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ) || ' y 2 cron jobs activos'
)
SELECT '00_RESUMEN_GLOBAL' AS verificacion,
  CASE WHEN bool_and(estado = 'OK') THEN 'OK_LISTO' ELSE 'ALERTA_REVISAR' END AS estado,
  jsonb_agg(jsonb_build_object('verificacion', verificacion, 'estado', estado))::text AS detalle
FROM checks
UNION ALL
SELECT verificacion, estado, detalle FROM checks
ORDER BY 1;

ROLLBACK;
