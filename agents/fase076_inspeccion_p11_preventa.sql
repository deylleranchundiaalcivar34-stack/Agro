-- FASE-07.6 · P11 — Inspección remota READ ONLY para diagnosticar el lote de ensayo en Preventa
-- (categoría Tubérculos / Papa, cosecha real 19/12/2026, estimada 21/12/2026):
-- verifica clasificación, historial, cosecha, evaluación en vivo (motivos/es_candidato),
-- propuestas en private.fase023_propuestas, última ejecución del evaluador/pg_cron e invariantes,
-- sin modificar datos, sin forzar evaluaciones ni transiciones y sin exponer PII.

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
titulares AS (
  SELECT
    p.id_productor,
    'PRODUCTOR_' || dense_rank() OVER (ORDER BY p.id_productor)::text AS alias_productor
  FROM (SELECT DISTINCT id_productor FROM public.productos) p
),
lotes_objetivo AS (
  SELECT
    p.id_producto,
    p.id_productor,
    t.alias_productor,
    p.nombre_producto,
    p.id_categoria,
    c.nombre_categoria,
    p.id_fase_actual,
    pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase,
    p.estado_publicacion,
    p.cantidad_disponible,
    p.unidad_medida::text AS unidad_medida,
    p.fecha_estimada_cosecha::date AS fecha_estimada_cosecha,
    cl.referencia AS id_referencia_clasificada,
    cl.revision AS revision_clasificacion,
    ref.nombre AS referencia_nombre,
    m.tipo AS id_tipo_agricola
  FROM public.productos p
  JOIN titulares t ON t.id_productor = p.id_productor
  JOIN public.categorias_agricolas c ON c.id_categoria = p.id_categoria
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  LEFT JOIN private.fase073_clasificacion cl ON cl.producto = p.id_producto
  LEFT JOIN public.productos_referencia ref ON ref.id = cl.referencia
  LEFT JOIN private.fase073_mapa m ON m.referencia = cl.referencia
  WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = 'preventa'
    AND (
      public.agro_normalizar_nombre_referencia(c.nombre_categoria) LIKE '%tuberculo%'
      OR public.agro_normalizar_nombre_referencia(p.nombre_producto) LIKE '%papa%'
      OR public.agro_normalizar_nombre_referencia(COALESCE(ref.nombre, '')) LIKE '%papa%'
    )
),
cosecha_e_historial AS (
  SELECT
    l.id_producto,
    l.nombre_producto,
    l.alias_productor,
    l.fase,
    l.estado_publicacion,
    l.cantidad_disponible,
    l.unidad_medida,
    l.fecha_estimada_cosecha,
    l.referencia_nombre,
    l.id_tipo_agricola,
    cos.fecha_real_cosecha,
    cos.revision AS revision_cosecha,
    (cos.confirmado_en AT TIME ZONE 'America/Guayaquil') AS confirmado_en_ec,
    h.id_historial,
    (h.fecha_transicion AT TIME ZONE 'UTC' AT TIME ZONE 'America/Guayaquil') AS ingreso_ec,
    h.empates_fecha_transicion,
    (SELECT count(*)::integer FROM public.movimientos_inventario mi WHERE mi.id_producto = l.id_producto) AS movimientos_inv,
    private.ped01_comprometido(l.id_producto) AS comprometido
  FROM lotes_objetivo l
  LEFT JOIN private.fase021_cosechas cos
    ON cos.id_producto = l.id_producto AND cos.confirmado_por = l.id_productor
  LEFT JOIN LATERAL (
    SELECT
      hp.id_historial,
      hp.fecha_transicion,
      count(*) OVER (PARTITION BY hp.fecha_transicion)::integer AS empates_fecha_transicion
    FROM public.historial_fases_producto hp
    WHERE hp.id_producto = l.id_producto
    ORDER BY hp.fecha_transicion DESC NULLS FIRST, hp.id_historial DESC
    LIMIT 1
  ) h ON true
),
eval_en_vivo AS MATERIALIZED (
  SELECT
    l.id_producto,
    l.id_productor,
    l.nombre_producto,
    ev.fase_actual,
    ev.fase_sugerida,
    ev.es_candidato,
    ev.motivo,
    ev.bloqueos,
    ev.fecha_evaluacion,
    ev.fecha_estimada_cosecha,
    ev.fecha_real_cosecha,
    ev.dias_umbral,
    ev.id_regla,
    ev.id_historial
  FROM lotes_objetivo l
  CROSS JOIN reloj r
  LEFT JOIN LATERAL private.fase023_evaluar_producto(r.hoy_ec, l.id_producto) ev ON true
),
rpc_periodo AS MATERIALIZED (
  SELECT
    e.id_producto,
    c._claims,
    public.agro_consultar_periodo_publicacion(e.id_producto) AS payload_periodo
  FROM eval_en_vivo e
  CROSS JOIN LATERAL (
    SELECT pg_catalog.set_config(
      'request.jwt.claims',
      jsonb_build_object('sub', e.id_productor::text, 'role', 'authenticated')::text,
      true
    ) AS _claims
  ) c
),
propuestas_y_avisos AS (
  SELECT
    l.id_producto,
    l.nombre_producto,
    pr.id_propuesta,
    pr.fase_origen,
    pr.fase_destino,
    pr.estado,
    pr.motivo,
    pr.generada_por,
    pr.generada_en,
    (pr.generada_en AT TIME ZONE 'America/Guayaquil') AS generada_en_ec,
    pr.fecha_evaluacion,
    pr.proxima_evaluacion_en,
    pr.motivo_invalidacion,
    ea.id_evento AS id_evento_aviso,
    ea.procesado_en AS evento_procesado_en
  FROM lotes_objetivo l
  LEFT JOIN private.fase023_propuestas pr ON pr.id_producto = l.id_producto
  LEFT JOIN private.fase023_eventos_aviso ea ON ea.id_propuesta = pr.id_propuesta
),
prog_cfg AS (
  SELECT
    c.habilitada,
    c.cron_expresion,
    c.nombre_tarea,
    c.ultima_ejecucion_en,
    (c.ultima_ejecucion_en AT TIME ZONE 'America/Guayaquil') AS ultima_ejecucion_ec,
    c.ultimo_estado,
    c.ultimo_resumen,
    c.fallos_consecutivos,
    c.ultimo_error_codigo
  FROM private.fase024_configuracion c
  WHERE c.id IS TRUE
),
prog_historial AS (
  SELECT
    hp.id_corrida,
    hp.origen,
    hp.estado,
    hp.fecha_evaluacion,
    (hp.iniciado_en AT TIME ZONE 'America/Guayaquil') AS iniciado_ec,
    (hp.finalizado_en AT TIME ZONE 'America/Guayaquil') AS finalizado_ec,
    hp.evaluados,
    hp.generadas,
    hp.reactivadas,
    hp.invalidadas,
    hp.omitidas_rechazo,
    hp.omitidas_pospuestas,
    hp.duracion_ms,
    hp.codigo_error
  FROM private.fase024_historial_programacion hp
  ORDER BY hp.iniciado_en DESC, hp.id_corrida DESC
  LIMIT 10
),
lotes_eval AS (
  SELECT
    el.id_ejecucion,
    el.fecha_evaluacion,
    (el.ejecutado_en AT TIME ZONE 'America/Guayaquil') AS ejecutado_ec,
    el.evaluados,
    el.generadas,
    el.reactivadas,
    el.invalidadas,
    el.estado
  FROM private.fase023_ejecuciones_lote el
  ORDER BY el.ejecutado_en DESC, el.id_ejecucion DESC
  LIMIT 10
),
cron_runs_xml AS (
  SELECT CASE
    WHEN pg_catalog.to_regclass('cron.job_run_details') IS NOT NULL
     AND pg_catalog.has_table_privilege(current_user, 'cron.job_run_details', 'SELECT')
     AND pg_catalog.to_regclass('cron.job') IS NOT NULL
     AND pg_catalog.has_table_privilege(current_user, 'cron.job', 'SELECT')
    THEN query_to_xml(
      'SELECT d.runid::text, j.jobname::text, j.schedule::text, j.active::text, d.status::text, '
      '(d.start_time AT TIME ZONE ''America/Guayaquil'')::text AS start_ec, '
      '(d.end_time AT TIME ZONE ''America/Guayaquil'')::text AS end_ec '
      'FROM cron.job_run_details d JOIN cron.job j ON j.jobid = d.jobid '
      'WHERE j.jobname = ''agro_fase024_evaluacion_periodica'' '
      'ORDER BY d.start_time DESC, d.runid DESC LIMIT 10',
      false, false, ''
    )
  END AS doc
),
cron_runs AS (
  SELECT
    x.runid,
    x.jobname,
    x.schedule,
    x.active,
    x.status,
    x.start_ec,
    x.end_ec
  FROM cron_runs_xml cx,
    xmltable('//row' PASSING cx.doc COLUMNS
      runid text PATH 'runid',
      jobname text PATH 'jobname',
      schedule text PATH 'schedule',
      active text PATH 'active',
      status text PATH 'status',
      start_ec text PATH 'start_ec',
      end_ec text PATH 'end_ec'
    ) x
),
invariantes AS (
  SELECT
    r.hoy_ec,
    r.ahora_utc,
    r.ahora_ec,
    (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073_activa,
    (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03_activa,
    (SELECT jsonb_object_agg(operacion, habilitada)
     FROM private.agro_operaciones_comerciales
     WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) AS controles_comerciales,
    EXISTS (
      SELECT 1 FROM private.fase021_reglas WHERE id_regla = 1 AND id_categoria = 3
    ) AS regla_historica_1_intacta,
    (SELECT count(*)::integer FROM private.reservas_pedido rp
     WHERE private.ped01_comprometido(rp.id_producto, rp.id_reserva) > 0) AS reservas_abiertas
  FROM reloj r
)
SELECT '01_lote_ensayo_preventa_cosecha' AS seccion, to_jsonb(ch) AS detalle
FROM cosecha_e_historial ch
UNION ALL
SELECT '02_evaluacion_en_vivo_elegibilidad', to_jsonb(ev) - 'id_productor'
FROM eval_en_vivo ev
UNION ALL
SELECT '03_rpc_periodo_publicacion', to_jsonb(rp) - '_claims'
FROM rpc_periodo rp
UNION ALL
SELECT '04_propuestas_y_avisos_lote', to_jsonb(pa)
FROM propuestas_y_avisos pa
UNION ALL
SELECT '05_cron_configuracion_actual', to_jsonb(pc)
FROM prog_cfg pc
UNION ALL
SELECT '06_historial_programacion_cron', to_jsonb(ph)
FROM prog_historial ph
UNION ALL
SELECT '07_ejecuciones_lote_evaluador', to_jsonb(le)
FROM lotes_eval le
UNION ALL
SELECT '08_pg_cron_ultimas_corridas', to_jsonb(cr)
FROM cron_runs cr
UNION ALL
SELECT '09_invariantes_y_reloj', to_jsonb(inv)
FROM invariantes inv
ORDER BY 1, 2;

ROLLBACK;
