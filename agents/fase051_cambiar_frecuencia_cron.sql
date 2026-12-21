-- AGRO+ · FASE-05.1: Reconfiguración segura de frecuencia sin duplicar trabajos en pg_cron.
-- Ejemplo por defecto: cada 60 minutos ('0 * * * *').
-- Para volver a cada 6 horas Ecuador (00, 06, 12, 18 America/Guayaquil en UTC/GMT): cambiar v_nueva_cron a '0 5,11,17,23 * * *'.
-- Otras frecuencias válidas (>= 15 min): '*/30 * * * *', '0 */2 * * *', '0 5,11,17,23 * * *'.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $reconfig$
DECLARE
  -- Modificar únicamente esta constante según la frecuencia deseada antes de ejecutar:
  v_nueva_cron text := '0 * * * *';
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_sync jsonb;
  v_total_jobs integer;
BEGIN
  IF pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NULL
     OR pg_catalog.to_regclass('cron.job') IS NULL THEN
    RAISE EXCEPTION 'pg_cron no está instalada.' USING ERRCODE = '55000';
  END IF;

  IF NOT private.fase024_cron_valido(v_nueva_cron) THEN
    RAISE EXCEPTION 'Expresión cron inválida o menor a 15 minutos: %', v_nueva_cron USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;

  UPDATE private.fase024_configuracion
  SET cron_expresion = v_nueva_cron,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE;

  -- cron.schedule actualiza el mismo jobname sin crear duplicados.
  v_sync := private.fase024_sincronizar_pg_cron();

  SELECT count(*) INTO v_total_jobs
  FROM cron.job
  WHERE jobname = v_cfg.nombre_tarea OR command ILIKE '%fase024_ejecutar_programado%';

  IF v_total_jobs > 1 THEN
    RAISE EXCEPTION 'Se detectaron % trabajos asociados a FASE-02.4; abortando.', v_total_jobs USING ERRCODE = '55000';
  END IF;

  IF v_cfg.habilitada AND v_total_jobs <> 1 THEN
    RAISE EXCEPTION 'La programación está habilitada pero cron.job tiene % trabajos.', v_total_jobs USING ERRCODE = '55000';
  END IF;
END;
$reconfig$;

SELECT
  c.habilitada,
  c.cron_expresion,
  j.jobid,
  j.jobname,
  j.schedule,
  j.active
FROM private.fase024_configuracion c
LEFT JOIN cron.job j ON j.jobname = c.nombre_tarea
WHERE c.id IS TRUE;

COMMIT;
