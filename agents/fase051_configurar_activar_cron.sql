-- AGRO+ · FASE-05.1: Configuración y activación de la tarea periódica en pg_cron.
-- Programa la evaluación cada 6 horas a las 00:00, 06:00, 12:00 y 18:00 America/Guayaquil
-- (equivalente en UTC/GMT: '0 5,11,17,23 * * *').
-- Garantiza un único trabajo activo ('agro_fase024_evaluacion_periodica') y deja intactos
-- los controles comerciales, fases, inventario, reservas, pedidos y cola push.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $config$
DECLARE
  v_cron_tz text := coalesce(
    nullif(pg_catalog.current_setting('cron.timezone', true), ''),
    pg_catalog.current_setting('TimeZone', true)
  );
  v_expresion text;
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_controles jsonb;
  v_duplicado record;
  v_sync jsonb;
  v_total_jobs integer;
  v_activos integer;
BEGIN
  IF pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regclass('cron.job') IS NULL
     OR pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NULL
     OR pg_catalog.to_regprocedure('cron.unschedule(bigint)') IS NULL THEN
    RAISE EXCEPTION 'pg_cron no está instalada. Ejecutar primero fase051_instalar_pg_cron.sql.' USING ERRCODE = '55000';
  END IF;

  IF v_cron_tz IN ('GMT', 'UTC') THEN
    -- Ecuador (America/Guayaquil) es UTC-5 todo el año: 00, 06, 12, 18 GYE = 05, 11, 17, 23 UTC/GMT.
    v_expresion := '0 5,11,17,23 * * *';
  ELSIF v_cron_tz = 'America/Guayaquil' THEN
    v_expresion := '0 0,6,12,18 * * *';
  ELSE
    RAISE EXCEPTION 'cron.timezone no reconocido (%). Verificar antes de programar.', v_cron_tz USING ERRCODE = '22023';
  END IF;

  IF NOT private.fase024_cron_valido(v_expresion) THEN
    RAISE EXCEPTION 'Expresión cron rechazada por private.fase024_cron_valido: %', v_expresion USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;

  -- Preservar controles comerciales vigentes (no habilitar confirmar_pedidos).
  SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) INTO v_controles
  FROM private.agro_operaciones_comerciales;
  IF v_controles IS DISTINCT FROM '{"inventario":true,"ventas_externas":true,"confirmar_pedidos":false}'::jsonb THEN
    RAISE EXCEPTION 'Controles comerciales inesperados (%). Detener antes de activar Cron.', v_controles USING ERRCODE = '55000';
  END IF;

  -- Desprogramar trabajos previos ajenos o duplicados que apunten a fase024 antes de sincronizar.
  FOR v_duplicado IN
    SELECT jobid, jobname
    FROM cron.job
    WHERE (command ILIKE '%fase024_ejecutar_programado%' AND jobname IS DISTINCT FROM v_cfg.nombre_tarea)
       OR (jobname = v_cfg.nombre_tarea AND ctid NOT IN (
            SELECT min(ctid) FROM cron.job WHERE jobname = v_cfg.nombre_tarea
          ))
  LOOP
    PERFORM cron.unschedule(v_duplicado.jobid);
  END LOOP;

  -- Configurar frecuencia (cada 6h GYE) y habilitar el evaluador periódico.
  UPDATE private.fase024_configuracion
  SET habilitada = true,
      cron_expresion = v_expresion,
      tamano_lote = 100,
      lock_timeout_ms = 3000,
      statement_timeout_ms = 25000,
      max_fallos_consecutivos = 3,
      fallos_consecutivos = 0,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE;

  -- Sincronizar con cron.schedule (actualiza en sitio por jobname sin duplicar).
  v_sync := private.fase024_sincronizar_pg_cron();
  IF coalesce((v_sync ->> 'pg_cron_disponible')::boolean, false) IS NOT TRUE
     OR (v_sync ->> 'accion') <> 'programada' THEN
    RAISE EXCEPTION 'Fallo al sincronizar pg_cron: %', v_sync USING ERRCODE = '55000';
  END IF;

  -- Confirmar estrictamente un único job activo para FASE-02.4.
  SELECT count(*), count(*) FILTER (WHERE active IS TRUE)
  INTO v_total_jobs, v_activos
  FROM cron.job
  WHERE jobname = v_cfg.nombre_tarea OR command ILIKE '%fase024_ejecutar_programado%';

  IF v_total_jobs <> 1 OR v_activos <> 1 THEN
    RAISE EXCEPTION 'Se esperaba exactamente 1 trabajo activo y hay total=%, activos=%', v_total_jobs, v_activos
      USING ERRCODE = '55000';
  END IF;
END;
$config$;

SELECT
  j.jobid,
  j.jobname,
  j.schedule,
  j.command,
  j.active,
  pg_catalog.current_setting('cron.timezone', true) AS cron_timezone,
  c.habilitada,
  c.cron_expresion,
  c.tamano_lote,
  c.lock_timeout_ms,
  c.statement_timeout_ms,
  c.max_fallos_consecutivos,
  c.fallos_consecutivos,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM private.fase024_configuracion c
JOIN cron.job j ON j.jobname = c.nombre_tarea
WHERE c.id IS TRUE;

COMMIT;
