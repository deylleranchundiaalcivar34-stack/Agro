-- FASE-07.5.5.A — Inspección remota previa de solo lectura antes de activar FASE-07.3.
-- Compara el evaluador legado (FASE-02.1) frente al evaluador nuevo (FASE-07.3) sobre los
-- productos actuales SIN modificar fases, stock, propuestas, notificaciones ni controles.
-- No expone nombres de productos, productores, mensajes ni comandos Cron crudos.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH hoy_ec AS (
  SELECT (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date AS hoy
),
hist AS (
  SELECT
    count(*) AS total,
    max(version::text) AS ultima,
    count(*) FILTER (WHERE version::text <= '20261218000005') AS prev_total,
    pg_catalog.md5(
      pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text)
      FILTER (WHERE version::text <= '20261218000005')
    ) AS prev_md5
  FROM supabase_migrations.schema_migrations
),
leg AS (
  SELECT e.* FROM hoy_ec h, private.fase073_evaluar_legado(h.hoy, NULL, NULL, 100) e
),
nue AS (
  SELECT e.* FROM hoy_ec h, private.fase073_evaluar_nuevo(h.hoy, NULL, NULL, 100) e
),
comp AS (
  SELECT
    COALESCE(l.id_producto, n.id_producto) AS id_producto,
    COALESCE(l.fase_actual, n.fase_actual) AS fase_actual,
    COALESCE(l.es_candidato, false) AS cand_legado,
    COALESCE(n.es_candidato, false) AS cand_nuevo,
    l.fase_sugerida AS sug_legado,
    n.fase_sugerida AS sug_nuevo,
    l.motivo AS mot_legado,
    n.motivo AS mot_nuevo,
    l.dias_umbral AS umbral_legado,
    n.dias_umbral AS umbral_nuevo,
    l.bloqueos AS bloq_legado,
    n.bloqueos AS bloq_nuevo
  FROM leg l
  FULL JOIN nue n USING (id_producto)
),
diff_eval AS (
  SELECT jsonb_build_object(
    'fecha_ecuador', (SELECT hoy FROM hoy_ec),
    'total_evaluados_legado', (SELECT count(*) FROM leg),
    'total_evaluados_nuevo', (SELECT count(*) FROM nue),
    'candidatos_legado', count(*) FILTER (WHERE cand_legado),
    'candidatos_nuevo', count(*) FILTER (WHERE cand_nuevo),
    'nuevos_candidatos_al_activar', COALESCE(jsonb_agg(jsonb_build_object(
      'id_producto', id_producto,
      'fase_actual', fase_actual,
      'fase_sugerida', sug_nuevo,
      'umbral_nuevo', umbral_nuevo
    ) ORDER BY id_producto) FILTER (WHERE NOT cand_legado AND cand_nuevo), '[]'::jsonb),
    'diferencias_evaluacion', COALESCE(jsonb_agg(jsonb_build_object(
      'id_producto', id_producto,
      'fase_actual', fase_actual,
      'cand_legado', cand_legado,
      'cand_nuevo', cand_nuevo,
      'mot_legado', mot_legado,
      'mot_nuevo', mot_nuevo,
      'umbral_legado', umbral_legado,
      'umbral_nuevo', umbral_nuevo,
      'bloq_legado', bloq_legado,
      'bloq_nuevo', bloq_nuevo
    ) ORDER BY id_producto) FILTER (
      WHERE (cand_legado, sug_legado, mot_legado, umbral_legado, bloq_legado)
         IS DISTINCT FROM (cand_nuevo, sug_nuevo, mot_nuevo, umbral_nuevo, bloq_nuevo)
    ), '[]'::jsonb),
    'reservas_abiertas_bloqueadas_en_nuevo', count(*) FILTER (WHERE 'reserva_abierta' = ANY(COALESCE(bloq_nuevo, ARRAY[]::text[])) AND NOT cand_nuevo)
  ) AS detalle
  FROM comp
),
estado_previo AS (
  SELECT jsonb_build_object(
    'migrations_total', (SELECT total FROM hist),
    'migrations_ultima', (SELECT ultima FROM hist),
    'prev_total', (SELECT prev_total FROM hist),
    'prev_md5', (SELECT prev_md5 FROM hist),
    'fase073_habilitada', (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE),
    'org03_habilitada', (SELECT habilitada FROM private.org03_control WHERE id IS TRUE),
    'tipos_agrupados', (SELECT count(*) FROM private.fase073_mapa),
    'publicaciones_clasificadas', (SELECT count(*) FROM private.fase073_clasificacion),
    'reglas_por_tipo', (SELECT count(*) FROM private.fase021_reglas WHERE id_tipo IS NOT NULL),
    'regla_1', (SELECT to_jsonb(r) FROM private.fase021_reglas r WHERE r.id_regla = 1),
    'cosechas_confirmadas', (SELECT count(*) FROM private.fase021_cosechas),
    'propuestas_activas', (SELECT count(*) FROM private.fase023_propuestas WHERE estado IN ('pendiente', 'pospuesta')),
    'solicitudes_no_comerciales', (SELECT count(*) FROM public.solicitudes_contacto WHERE contexto IS DISTINCT FROM 'comercial'),
    'controles_comerciales', (SELECT jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales),
    'reservas_abiertas', (
      SELECT count(*) FROM private.reservas_pedido r
      WHERE COALESCE((
        SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
        FROM public.movimientos_inventario m
        WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
      ), 0) > 0
    ),
    'cron_activos', (SELECT count(*) FROM cron.job WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push'))
  ) AS detalle
)
SELECT '01_estado_remoto_previo' AS seccion, detalle FROM estado_previo
UNION ALL
SELECT '02_simulacion_legado_vs_nuevo', detalle FROM diff_eval
ORDER BY 1;

ROLLBACK;
