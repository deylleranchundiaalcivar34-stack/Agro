-- AGRO+ · FASE-05.1: Pausa segura y no destructiva de pg_cron y del evaluador automático.
-- Desactiva habilitada = false y desprograma la tarea en cron.job mediante private.fase024_sincronizar_pg_cron().
-- Conserva íntegros el historial de corridas, propuestas, avisos, notificaciones, reglas y controles comerciales.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $pausa$
DECLARE
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_sync jsonb;
  v_extra record;
  v_restantes integer := 0;
BEGIN
  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;

  UPDATE private.fase024_configuracion
  SET habilitada = false,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE;

  v_sync := private.fase024_sincronizar_pg_cron();

  IF pg_catalog.to_regclass('cron.job') IS NOT NULL THEN
    -- Si quedara algún trabajo previo con distinto jobname apuntando a fase024, retirarlo también.
    FOR v_extra IN
      SELECT jobid FROM cron.job
      WHERE jobname = v_cfg.nombre_tarea OR command ILIKE '%fase024_ejecutar_programado%'
    LOOP
      PERFORM cron.unschedule(v_extra.jobid);
    END LOOP;

    SELECT count(*) INTO v_restantes
    FROM cron.job
    WHERE jobname = v_cfg.nombre_tarea OR command ILIKE '%fase024_ejecutar_programado%';

    IF v_restantes <> 0 THEN
      RAISE EXCEPTION 'No se pudieron retirar todas las tareas cron de FASE-02.4 (%).', v_restantes USING ERRCODE = '55000';
    END IF;
  END IF;
END;
$pausa$;

SELECT
  c.habilitada,
  c.cron_expresion,
  c.ultima_ejecucion_en,
  c.ultimo_estado,
  c.fallos_consecutivos,
  c.cursor_pendiente,
  CASE
    WHEN pg_catalog.to_regclass('cron.job') IS NULL THEN 0
    ELSE (SELECT count(*) FROM cron.job WHERE jobname = c.nombre_tarea OR command ILIKE '%fase024_ejecutar_programado%')
  END AS trabajos_cron_activos,
  (SELECT count(*) FROM private.fase024_historial_programacion) AS historial_preservado,
  (SELECT count(*) FROM private.fase023_propuestas) AS propuestas_preservadas,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM private.fase024_configuracion c
WHERE c.id IS TRUE;

COMMIT;
