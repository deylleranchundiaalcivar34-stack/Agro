-- FASE-07.6 · Verificación remota READ ONLY previa al cierre del flujo principal
-- Lote de ensayo: Papa (UUID 871968d4-ce9b-4249-aef6-1e882f5b7acd).
-- Verifica sin modificar datos, sin ejecutar RPC de escritura y sin exponer PII ni secretos:
--   1. Propuesta de fase aceptada y sin duplicados activos.
--   2. Historial de transición (Preventa -> Venta directa, sin empates ni inconsistencias).
--   3. Cosecha real, clasificación agrícola y contador de Venta directa.
--   4. Inventario (apertura +4 kg, venta externa -1 kg por $1, reserva 1 kg).
--   5. Saldo disponible de 2 kg (producto y último movimiento conciliados).
--   6. Consulta comercial, negociación (1 kg x $1), pedido confirmado y reserva activa.
--   7. Restricciones comerciales por pedido abierto y reserva abierta.
--   8. Integridad de Cebada (3 kg disp. / 4 kg res.) y regla histórica id_regla = 1.
--   9. Trabajos Cron activos y sin errores.
--  10. FASE073 = true, ORG03 = false y controles comerciales activos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH reloj AS (
  SELECT
    (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date AS hoy_ec,
    pg_catalog.statement_timestamp() AS ahora_utc,
    (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil') AS ahora_ec
),
lote_papa AS (
  SELECT
    p.id_producto,
    p.id_productor,
    p.nombre_producto,
    p.id_categoria,
    c.nombre_categoria,
    p.id_fase_actual,
    pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase_actual,
    p.estado_publicacion,
    p.cantidad_disponible,
    p.precio_unitario,
    p.unidad_medida::text AS unidad_medida,
    p.fecha_estimada_cosecha::date AS fecha_estimada_cosecha,
    cl.referencia AS id_referencia,
    ref.nombre AS referencia_nombre,
    m.tipo AS id_tipo_agricola,
    COALESCE(tc.nombre, ref.nombre) AS tipo_nombre
  FROM public.productos p
  JOIN public.categorias_agricolas c ON c.id_categoria = p.id_categoria
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  LEFT JOIN private.fase073_clasificacion cl ON cl.producto = p.id_producto
  LEFT JOIN public.productos_referencia ref ON ref.id = cl.referencia
  LEFT JOIN private.fase073_mapa m ON m.referencia = cl.referencia
  LEFT JOIN public.productos_referencia tc ON tc.id = m.tipo
  WHERE p.id_producto = '871968d4-ce9b-4249-aef6-1e882f5b7acd'::uuid
),
propuestas_papa AS (
  SELECT
    pr.id_propuesta,
    pr.fase_origen,
    pr.fase_destino,
    pr.estado,
    pr.motivo,
    pr.generada_por,
    (pr.generada_en AT TIME ZONE 'America/Guayaquil') AS generada_en_ec,
    (pr.resuelta_en AT TIME ZONE 'America/Guayaquil') AS resuelta_en_ec,
    pr.revision_cosecha,
    pr.fecha_real_cosecha,
    pr.id_historial_origen,
    pr.cantidad_estimada_evaluada,
    pr.datos_resolucion,
    pr.resultado_transicion,
    (SELECT count(*)::integer FROM private.fase023_operaciones op WHERE op.id_propuesta = pr.id_propuesta) AS operaciones_recibo,
    (SELECT count(*)::integer FROM private.fase023_eventos_aviso ea WHERE ea.id_propuesta = pr.id_propuesta) AS eventos_aviso
  FROM lote_papa l
  JOIN private.fase023_propuestas pr ON pr.id_producto = l.id_producto
  ORDER BY pr.generada_en DESC, pr.id_propuesta DESC
),
resumen_propuestas AS (
  SELECT
    count(*)::integer AS total_propuestas,
    count(*) FILTER (WHERE estado = 'aceptada' AND fase_origen = 'preventa' AND fase_destino = 'venta directa')::integer AS aceptadas_preventa_venta_directa,
    count(*) FILTER (WHERE estado IN ('pendiente', 'pospuesta'))::integer AS activas_pendientes_o_pospuestas,
    count(*) FILTER (WHERE estado = 'obsoleta')::integer AS obsoletas,
    count(*) FILTER (WHERE estado = 'rechazada')::integer AS rechazadas
  FROM propuestas_papa
),
historial_papa AS (
  SELECT
    hp.id_historial,
    hp.id_fase_nueva,
    pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase_nueva,
    hp.fecha_transicion AS fecha_transicion_utc,
    (hp.fecha_transicion AT TIME ZONE 'UTC' AT TIME ZONE 'America/Guayaquil') AS fecha_transicion_ec,
    count(*) OVER (PARTITION BY hp.fecha_transicion)::integer AS empates_mismo_instante
  FROM lote_papa l
  JOIN public.historial_fases_producto hp ON hp.id_producto = l.id_producto
  LEFT JOIN public.fases_comercializacion f ON f.id_fase = hp.id_fase_nueva
  ORDER BY hp.fecha_transicion ASC NULLS FIRST, hp.id_historial ASC
),
cosecha_papa AS (
  SELECT
    l.id_producto,
    l.fase_actual,
    l.estado_publicacion,
    l.cantidad_disponible,
    l.precio_unitario,
    l.unidad_medida,
    l.fecha_estimada_cosecha,
    l.id_referencia,
    l.referencia_nombre,
    l.id_tipo_agricola,
    l.tipo_nombre,
    cos.fecha_real_cosecha,
    cos.revision AS revision_cosecha,
    (cos.confirmado_en AT TIME ZONE 'America/Guayaquil') AS confirmado_en_ec
  FROM lote_papa l
  LEFT JOIN private.fase021_cosechas cos
    ON cos.id_producto = l.id_producto AND cos.confirmado_por = l.id_productor
),
movimientos_papa AS (
  SELECT
    mi.id_movimiento,
    mi.tipo,
    mi.unidad_medida::text AS unidad_medida,
    mi.cantidad,
    mi.saldo_anterior,
    mi.saldo_posterior,
    (mi.saldo_posterior - mi.saldo_anterior) AS variacion_saldo,
    mi.motivo,
    mi.id_reserva,
    (mi.registrado_en AT TIME ZONE 'America/Guayaquil') AS registrado_en_ec,
    ve.fecha_efectiva AS venta_ext_fecha,
    ve.canal AS venta_ext_canal,
    ve.precio_unitario AS venta_ext_precio_unitario,
    ve.importe AS venta_ext_importe,
    ve.origen_importe AS venta_ext_origen_importe
  FROM lote_papa l
  JOIN public.movimientos_inventario mi ON mi.id_producto = l.id_producto
  LEFT JOIN private.ventas_externas ve ON ve.id_movimiento = mi.id_movimiento
  ORDER BY mi.id_movimiento ASC
),
resumen_inventario_papa AS (
  SELECT
    count(*)::integer AS total_movimientos,
    count(*) FILTER (WHERE tipo = 'apertura' AND variacion_saldo = 4)::integer AS aperturas_mas_4,
    count(*) FILTER (WHERE tipo = 'venta_externa' AND variacion_saldo = -1 AND venta_ext_importe = 1)::integer AS ventas_externas_menos_1_por_1usd,
    count(*) FILTER (WHERE tipo = 'reserva' AND variacion_saldo = -1)::integer AS reservas_menos_1,
    (SELECT saldo_posterior FROM movimientos_papa ORDER BY id_movimiento DESC LIMIT 1) AS ultimo_saldo_posterior,
    private.ped01_comprometido((SELECT id_producto FROM lote_papa)) AS total_comprometido_kg
  FROM movimientos_papa
),
comercio_papa AS (
  SELECT
    sc.id_solicitud,
    sc.contexto AS contexto_solicitud,
    sc.estado_solicitud,
    sc.cantidad_solicitada AS cantidad_consulta,
    ng.id_negociacion,
    ng.estado AS estado_negociacion,
    pc.id_propuesta AS id_propuesta_comercial,
    pc.version AS version_propuesta_comercial,
    pc.estado AS estado_propuesta_comercial,
    pc.cantidad AS cantidad_negociada,
    pc.precio_unitario AS precio_negociado,
    pc.total AS total_negociado,
    pc.unidad AS unidad_negociada,
    pe.id_pedido,
    pe.estado_pedido,
    pe.monto_total,
    pe.moneda,
    (pe.confirmado_en AT TIME ZONE 'America/Guayaquil') AS confirmado_en_ec,
    dp.id_detalle,
    dp.cantidad_solicitada AS cantidad_pedido,
    dp.precio_unitario_congelado,
    dp.subtotal,
    dp.unidad_pactada,
    rp.id_reserva,
    private.ped01_comprometido(l.id_producto, rp.id_reserva) AS comprometido_reserva
  FROM lote_papa l
  LEFT JOIN public.solicitudes_contacto sc ON sc.id_producto = l.id_producto
  LEFT JOIN private.negociaciones_comerciales ng ON ng.id_solicitud = sc.id_solicitud
  LEFT JOIN private.propuestas_comerciales pc
    ON pc.id_negociacion = ng.id_negociacion AND pc.id_propuesta = ng.id_propuesta_actual
  LEFT JOIN public.detalles_pedido dp
    ON dp.id_negociacion = ng.id_negociacion AND dp.id_producto = l.id_producto
  LEFT JOIN public.pedidos pe ON pe.id_pedido = dp.id_pedido
  LEFT JOIN private.reservas_pedido rp
    ON rp.id_pedido = pe.id_pedido AND rp.id_detalle = dp.id_detalle AND rp.id_producto = l.id_producto
),
evaluacion_papa AS MATERIALIZED (
  SELECT
    l.id_producto,
    l.id_productor,
    ev.fase_actual,
    ev.fase_sugerida,
    ev.es_candidato,
    ev.motivo,
    ev.bloqueos,
    ev.fecha_evaluacion,
    ev.dias_umbral,
    ev.id_regla,
    ev.id_historial
  FROM lote_papa l
  CROSS JOIN reloj r
  LEFT JOIN LATERAL private.fase023_evaluar_producto(r.hoy_ec, l.id_producto) ev ON true
),
rpc_periodo_papa AS MATERIALIZED (
  SELECT
    e.id_producto,
    c._claims,
    public.agro_consultar_periodo_publicacion(e.id_producto) AS payload_periodo
  FROM evaluacion_papa e
  CROSS JOIN LATERAL (
    SELECT pg_catalog.set_config(
      'request.jwt.claims',
      jsonb_build_object('sub', e.id_productor::text, 'role', 'authenticated')::text,
      true
    ) AS _claims
  ) c
),
cebada_integridad AS (
  SELECT
    p.id_producto,
    p.nombre_producto,
    pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase_actual,
    p.estado_publicacion,
    p.cantidad_disponible,
    p.unidad_medida::text AS unidad_medida,
    p.precio_unitario,
    private.ped01_comprometido(p.id_producto) AS cantidad_reservada,
    (SELECT count(*)::integer FROM private.reservas_pedido rp
     WHERE rp.id_producto = p.id_producto
       AND private.ped01_comprometido(rp.id_producto, rp.id_reserva) > 0) AS reservas_abiertas,
    (SELECT count(*)::integer FROM public.movimientos_inventario mi
     WHERE mi.id_producto = p.id_producto) AS total_movimientos
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  WHERE public.agro_normalizar_nombre_referencia(p.nombre_producto) = 'cebada'
),
regla_historica AS (
  SELECT to_jsonb(r) AS regla_1
  FROM private.fase021_reglas r
  WHERE r.id_regla = 1
),
cron_jobs_xml AS (
  SELECT CASE
    WHEN pg_catalog.to_regclass('cron.job') IS NOT NULL
     AND pg_catalog.has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT jobid::text, jobname::text, schedule::text, active::text '
      'FROM cron.job '
      'WHERE jobname IN (''agro_fase024_evaluacion_periodica'', ''agro_fase025_despacho_push'') '
      'ORDER BY jobname',
      false, false, ''
    )
  END AS doc
),
cron_jobs AS (
  SELECT
    x.jobid,
    x.jobname,
    x.schedule,
    (x.active = 'true') AS active
  FROM cron_jobs_xml cj,
    xmltable('//row' PASSING cj.doc COLUMNS
      jobid text PATH 'jobid',
      jobname text PATH 'jobname',
      schedule text PATH 'schedule',
      active text PATH 'active'
    ) x
),
cron_runs_xml AS (
  SELECT CASE
    WHEN pg_catalog.to_regclass('cron.job_run_details') IS NOT NULL
     AND pg_catalog.has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
     AND pg_catalog.to_regclass('cron.job') IS NOT NULL
     AND pg_catalog.has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT d.runid::text, j.jobname::text, d.status::text, '
      '(d.start_time AT TIME ZONE ''America/Guayaquil'')::text AS start_ec, '
      '(d.end_time AT TIME ZONE ''America/Guayaquil'')::text AS end_ec, '
      'CASE WHEN d.status = ''succeeded'' THEN ''ok'' ELSE left(COALESCE(d.return_message, ''''), 160) END AS resumen '
      'FROM cron.job_run_details d JOIN cron.job j ON j.jobid = d.jobid '
      'WHERE j.jobname IN (''agro_fase024_evaluacion_periodica'', ''agro_fase025_despacho_push'') '
      'ORDER BY d.start_time DESC, d.runid DESC LIMIT 12',
      false, false, ''
    )
  END AS doc
),
cron_runs AS (
  SELECT
    x.runid,
    x.jobname,
    x.status,
    x.start_ec,
    x.end_ec,
    x.resumen
  FROM cron_runs_xml cr,
    xmltable('//row' PASSING cr.doc COLUMNS
      runid text PATH 'runid',
      jobname text PATH 'jobname',
      status text PATH 'status',
      start_ec text PATH 'start_ec',
      end_ec text PATH 'end_ec',
      resumen text PATH 'resumen'
    ) x
),
controles_e_invariantes AS (
  SELECT
    r.hoy_ec,
    r.ahora_ec,
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073_activa,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03_activa,
    (SELECT jsonb_object_agg(operacion, habilitada ORDER BY operacion)
     FROM private.agro_operaciones_comerciales
     WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) AS controles_comerciales,
    (SELECT count(*)::integer FROM public.solicitudes_contacto WHERE contexto IS DISTINCT FROM 'comercial') AS solicitudes_no_comerciales,
    (SELECT jsonb_build_object(
       'habilitada', cfg.habilitada,
       'cron_expresion', cfg.cron_expresion,
       'nombre_tarea', cfg.nombre_tarea,
       'ultimo_estado', cfg.ultimo_estado,
       'fallos_consecutivos', cfg.fallos_consecutivos,
       'ultimo_error_codigo', cfg.ultimo_error_codigo,
       'ultima_ejecucion_ec', (cfg.ultima_ejecucion_en AT TIME ZONE 'America/Guayaquil')
     ) FROM private.fase024_configuracion cfg WHERE cfg.id IS TRUE) AS fase024_prog,
    (SELECT jsonb_build_object(
       'push_config_presente', pg_catalog.to_regclass('private.fase025_push_config') IS NOT NULL,
       'cola_push_fallos_temporales', (SELECT count(*)::integer FROM private.fase025_cola_push WHERE estado = 'fallo_temporal')
     )) AS push_estado,
    (SELECT count(*)::integer FROM public.productos p
     JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
     WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = 'aprovechamiento orgánico') AS productos_organicos_totales
  FROM reloj r
),
checks AS (
  SELECT
    EXISTS (
      SELECT 1 FROM resumen_propuestas rp
      WHERE rp.aceptadas_preventa_venta_directa = 1
        AND rp.activas_pendientes_o_pospuestas = 0
    ) AS ok_propuesta_aceptada_sin_duplicados,
    EXISTS (
      SELECT 1 FROM cosecha_papa c
      WHERE c.fase_actual = 'venta directa'
        AND c.fecha_real_cosecha IS NOT NULL
        AND c.id_tipo_agricola IS NOT NULL
        AND (SELECT count(*) FROM historial_papa) >= 2
        AND (SELECT coalesce(max(empates_mismo_instante), 0) FROM historial_papa) = 1
        AND (SELECT fase_nueva FROM historial_papa ORDER BY fecha_transicion_utc DESC NULLS FIRST, id_historial DESC LIMIT 1) = 'venta directa'
    ) AS ok_historial_cosecha_y_clasificacion,
    EXISTS (
      SELECT 1 FROM resumen_inventario_papa ri
      WHERE ri.aperturas_mas_4 = 1
        AND ri.ventas_externas_menos_1_por_1usd = 1
        AND ri.reservas_menos_1 = 1
        AND ri.ultimo_saldo_posterior = 2
        AND ri.total_comprometido_kg = 1
    ) AND EXISTS (
      SELECT 1 FROM cosecha_papa c WHERE c.cantidad_disponible = 2 AND c.precio_unitario = 1 AND c.unidad_medida = 'kg'
    ) AS ok_inventario_y_saldo_2kg,
    EXISTS (
      SELECT 1 FROM comercio_papa cp
      WHERE cp.contexto_solicitud = 'comercial'
        AND cp.estado_solicitud = 'aceptada'
        AND cp.estado_negociacion = 'aceptada'
        AND cp.estado_propuesta_comercial = 'aceptada'
        AND cp.cantidad_negociada = 1
        AND cp.precio_negociado = 1
        AND cp.estado_pedido = 'confirmado'
        AND cp.monto_total = 1
        AND cp.cantidad_pedido = 1
        AND cp.precio_unitario_congelado = 1
        AND cp.unidad_pactada = 'kg'
        AND cp.comprometido_reserva = 1
    ) AS ok_pedido_confirmado_y_reserva_1kg,
    EXISTS (
      SELECT 1 FROM evaluacion_papa ev
      WHERE ev.es_candidato IS FALSE
        AND ev.bloqueos @> ARRAY['pedido_abierto', 'reserva_abierta']::text[]
    ) AS ok_bloqueos_pedido_y_reserva,
    EXISTS (
      SELECT 1 FROM cebada_integridad cb
      WHERE cb.fase_actual = 'venta directa'
        AND cb.cantidad_disponible = 3
        AND cb.unidad_medida = 'kg'
        AND cb.cantidad_reservada = 4
        AND cb.reservas_abiertas = 1
    ) AND EXISTS (
      SELECT 1 FROM regla_historica rh
      WHERE (rh.regla_1->>'id_regla')::bigint = 1
        AND (rh.regla_1->>'id_categoria')::integer = 3
    ) AS ok_cebada_y_regla_1,
    EXISTS (
      SELECT 1 FROM cron_jobs cj WHERE cj.jobname = 'agro_fase024_evaluacion_periodica' AND cj.active IS TRUE
    ) AND NOT EXISTS (
      SELECT 1 FROM cron_runs cr WHERE cr.status NOT IN ('succeeded', 'running', 'starting')
    ) AS ok_cron_activo_sin_errores,
    EXISTS (
      SELECT 1 FROM controles_e_invariantes ci
      WHERE ci.fase073_activa IS TRUE
        AND ci.org03_activa IS FALSE
        AND (ci.controles_comerciales->>'inventario')::boolean IS TRUE
        AND (ci.controles_comerciales->>'ventas_externas')::boolean IS TRUE
        AND (ci.controles_comerciales->>'confirmar_pedidos')::boolean IS TRUE
        AND COALESCE((ci.fase024_prog->>'fallos_consecutivos')::integer, 0) = 0
        AND ci.solicitudes_no_comerciales = 0
    ) AS ok_controles_activos_y_org03_apagado
)
SELECT
  '00_RESUMEN_GLOBAL' AS seccion,
  CASE
    WHEN ch.ok_propuesta_aceptada_sin_duplicados
     AND ch.ok_historial_cosecha_y_clasificacion
     AND ch.ok_inventario_y_saldo_2kg
     AND ch.ok_pedido_confirmado_y_reserva_1kg
     AND ch.ok_bloqueos_pedido_y_reserva
     AND ch.ok_cebada_y_regla_1
     AND ch.ok_cron_activo_sin_errores
     AND ch.ok_controles_activos_y_org03_apagado
    THEN 'OK_VERIFICADO'
    ELSE 'REVISAR'
  END AS estado,
  to_jsonb(ch) AS detalle
FROM checks ch
UNION ALL
SELECT '01_papa_propuestas_y_resumen', CASE WHEN rp.aceptadas_preventa_venta_directa = 1 AND rp.activas_pendientes_o_pospuestas = 0 THEN 'OK' ELSE 'REVISAR' END,
  jsonb_build_object('resumen', to_jsonb(rp), 'propuestas', COALESCE((SELECT jsonb_agg(to_jsonb(p)) FROM propuestas_papa p), '[]'::jsonb))
FROM resumen_propuestas rp
UNION ALL
SELECT '02_papa_historial_transicion', CASE WHEN count(*) >= 2 THEN 'OK' ELSE 'REVISAR' END,
  COALESCE(jsonb_agg(to_jsonb(h) ORDER BY h.fecha_transicion_utc ASC), '[]'::jsonb)
FROM historial_papa h
UNION ALL
SELECT '03_papa_cosecha_clasificacion_y_reloj',
  CASE WHEN c.fase_actual = 'venta directa' AND c.fecha_real_cosecha IS NOT NULL AND c.id_tipo_agricola IS NOT NULL THEN 'OK' ELSE 'REVISAR' END,
  jsonb_build_object('lote', to_jsonb(c), 'rpc_periodo', rp.payload_periodo)
FROM cosecha_papa c
CROSS JOIN rpc_periodo_papa rp
UNION ALL
SELECT '04_papa_inventario_movimientos',
  CASE WHEN ri.aperturas_mas_4 = 1 AND ri.ventas_externas_menos_1_por_1usd = 1 AND ri.reservas_menos_1 = 1 AND ri.ultimo_saldo_posterior = 2 THEN 'OK' ELSE 'REVISAR' END,
  jsonb_build_object('resumen', to_jsonb(ri), 'movimientos', COALESCE((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id_movimiento ASC) FROM movimientos_papa m), '[]'::jsonb))
FROM resumen_inventario_papa ri
UNION ALL
SELECT '05_papa_comercio_pedido_y_reserva',
  CASE WHEN EXISTS (SELECT 1 FROM comercio_papa cp WHERE cp.estado_pedido = 'confirmado' AND cp.comprometido_reserva = 1) THEN 'OK' ELSE 'REVISAR' END,
  COALESCE(jsonb_agg(to_jsonb(cp)), '[]'::jsonb)
FROM comercio_papa cp
UNION ALL
SELECT '06_papa_restricciones_en_vivo',
  CASE WHEN ev.es_candidato IS FALSE AND ev.bloqueos @> ARRAY['pedido_abierto', 'reserva_abierta']::text[] THEN 'OK' ELSE 'REVISAR' END,
  to_jsonb(ev) - 'id_productor'
FROM evaluacion_papa ev
UNION ALL
SELECT '07_cebada_y_regla_historica_1',
  CASE WHEN cb.cantidad_disponible = 3 AND cb.cantidad_reservada = 4 AND cb.reservas_abiertas = 1 THEN 'OK' ELSE 'REVISAR' END,
  jsonb_build_object('cebada', to_jsonb(cb), 'regla_1', rh.regla_1)
FROM cebada_integridad cb
CROSS JOIN regla_historica rh
UNION ALL
SELECT '08_cron_trabajos_y_corridas',
  CASE WHEN EXISTS (SELECT 1 FROM cron_jobs cj WHERE cj.active IS TRUE) AND NOT EXISTS (SELECT 1 FROM cron_runs cr WHERE cr.status NOT IN ('succeeded', 'running', 'starting')) THEN 'OK' ELSE 'REVISAR' END,
  jsonb_build_object(
    'jobs', COALESCE((SELECT jsonb_agg(to_jsonb(j)) FROM cron_jobs j), '[]'::jsonb),
    'ultimas_corridas', COALESCE((SELECT jsonb_agg(to_jsonb(r)) FROM cron_runs r), '[]'::jsonb)
  )
FROM (SELECT 1) _u
UNION ALL
SELECT '09_controles_e_invariantes',
  CASE WHEN ci.fase073_activa IS TRUE AND ci.org03_activa IS FALSE AND ci.solicitudes_no_comerciales = 0 THEN 'OK' ELSE 'REVISAR' END,
  to_jsonb(ci)
FROM controles_e_invariantes ci
ORDER BY 1;

ROLLBACK;
