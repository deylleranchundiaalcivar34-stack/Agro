-- AGRO+ · FASE-05.1: Ejecución controlada de prueba del evaluador automático.
-- Verifica que una corrida completa ejecutada por private.fase024_ejecutar_programado
-- deja idénticos productos, fases, precios, cantidades, publicaciones, historial, inventario,
-- ventas externas, reservas, pedidos, negociaciones y controles comerciales.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '45s';

CREATE TEMP TABLE fase051_prueba_ctx (
  huella_antes text NOT NULL,
  resultado jsonb
) ON COMMIT DROP;

DO $prueba$
DECLARE
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_jobs integer := 0;
  v_antes text;
  v_despues text;
  v_res jsonb;
  v_sql_huella constant text := $h$
    SELECT pg_catalog.md5(pg_catalog.jsonb_build_array(
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM public.productos t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM public.historial_fases_producto t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM public.movimientos_inventario t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM private.ventas_externas t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM public.pedidos t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM public.detalles_pedido t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM private.reservas_pedido t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM private.agro_operaciones_comerciales t),
      (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(t) ORDER BY pg_catalog.to_jsonb(t)) FROM private.negociaciones_comerciales t)
    )::text)
  $h$;
BEGIN
  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE;
  IF NOT v_cfg.habilitada THEN
    RAISE EXCEPTION 'La programación está deshabilitada; ejecutar primero fase051_configurar_activar_cron.sql.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('cron.job') IS NOT NULL THEN
    SELECT count(*) INTO v_jobs
    FROM cron.job
    WHERE jobname = v_cfg.nombre_tarea AND active IS TRUE;
    IF v_jobs <> 1 THEN
      RAISE EXCEPTION 'Se esperaba 1 trabajo activo en cron.job y hay %.', v_jobs USING ERRCODE = '55000';
    END IF;
  END IF;

  EXECUTE v_sql_huella INTO v_antes;

  -- Ejecución controlada del mismo evaluador usado por Cron (con origen manual_admin para auditoría).
  v_res := private.fase024_ejecutar_programado('manual_admin', NULL, NULL, false);

  EXECUTE v_sql_huella INTO v_despues;
  IF v_antes IS DISTINCT FROM v_despues THEN
    RAISE EXCEPTION 'ALERTA: la evaluación modificó tablas comerciales (% vs %). Se revierte.', v_antes, v_despues
      USING ERRCODE = '55000';
  END IF;

  IF (v_res ->> 'estado') NOT IN ('completado', 'omitido_solapamiento') THEN
    RAISE EXCEPTION 'La corrida controlada terminó en estado inesperado: %', v_res USING ERRCODE = '55000';
  END IF;

  INSERT INTO fase051_prueba_ctx (huella_antes, resultado) VALUES (v_antes, v_res);
END;
$prueba$;

SELECT
  resultado ->> 'estado' AS estado,
  coalesce(h.origen, 'manual_admin') AS origen,
  (resultado ->> 'id_corrida')::bigint AS id_corrida,
  resultado ->> 'fecha_evaluacion' AS fecha_evaluacion,
  (resultado ->> 'evaluados')::integer AS evaluados,
  (resultado ->> 'generadas')::integer AS generadas,
  (resultado ->> 'reactivadas')::integer AS reactivadas,
  (resultado ->> 'invalidadas')::integer AS invalidadas,
  huella_antes,
  true AS huella_comercial_intacta,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM fase051_prueba_ctx
LEFT JOIN private.fase024_historial_programacion h
  ON h.id_corrida = (resultado ->> 'id_corrida')::bigint;

COMMIT;
