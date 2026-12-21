-- AGRO+ · FASE-05.1: Instalación segura de pg_cron en Supabase.
-- Ejecutar manualmente en Supabase SQL Editor después de verificar fase051_inspeccion_previa.sql.
-- No altera TimeZone global, no activa pg_net ni push, y mantiene habilitada = false hasta configurar.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_disponible text;
BEGIN
  IF pg_catalog.to_regclass('private.fase024_configuracion') IS NULL
     OR pg_catalog.to_regprocedure('private.fase024_sincronizar_pg_cron()') IS NULL THEN
    RAISE EXCEPTION 'Falta instalar las migraciones FASE-02.1..02.5 antes de instalar pg_cron.' USING ERRCODE = '55000';
  END IF;

  SELECT default_version INTO v_disponible
  FROM pg_catalog.pg_available_extensions
  WHERE name = 'pg_cron';

  IF v_disponible IS NULL THEN
    RAISE EXCEPTION 'La extensión pg_cron no está disponible en esta instancia.' USING ERRCODE = '0A000';
  END IF;
END;
$preflight$;

-- En Supabase pg_cron no es reubicable y crea su esquema administrativo "cron".
CREATE EXTENSION IF NOT EXISTS pg_cron;

DO $postcheck$
DECLARE
  v_ext pg_catalog.pg_extension%ROWTYPE;
  v_tz text := pg_catalog.current_setting('TimeZone', true);
  v_cron_tz text := pg_catalog.current_setting('cron.timezone', true);
BEGIN
  SELECT * INTO v_ext FROM pg_catalog.pg_extension WHERE extname = 'pg_cron';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'pg_cron no quedó instalada en pg_extension.' USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regclass('cron.job') IS NULL
     OR pg_catalog.to_regclass('cron.job_run_details') IS NULL
     OR pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NULL
     OR pg_catalog.to_regprocedure('cron.unschedule(bigint)') IS NULL THEN
    RAISE EXCEPTION 'pg_cron se instaló de forma incompleta (faltan cron.job / schedule / unschedule).' USING ERRCODE = '55000';
  END IF;

  IF coalesce(v_tz, '') <> 'UTC' THEN
    RAISE EXCEPTION 'Se esperaba TimeZone=UTC y se encontró: %', v_tz USING ERRCODE = '55000';
  END IF;

  IF coalesce(v_cron_tz, '') NOT IN ('GMT', 'UTC', 'America/Guayaquil') THEN
    RAISE EXCEPTION 'cron.timezone inesperado: %', v_cron_tz USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regnamespace('net') IS NOT NULL THEN
    RAISE NOTICE 'Aviso: esquema net ya existía; este script no habilita pg_net ni envíos push.';
  END IF;
END;
$postcheck$;

SELECT
  e.extname AS extension,
  e.extversion AS version,
  n.nspname AS esquema_extension,
  pg_catalog.current_setting('TimeZone', true) AS timezone_bd,
  pg_catalog.current_setting('cron.timezone', true) AS cron_timezone,
  pg_catalog.has_schema_privilege(current_user, 'cron', 'USAGE') AS uso_esquema_cron,
  (SELECT habilitada FROM private.fase024_configuracion WHERE id IS TRUE) AS programacion_habilitada,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM pg_catalog.pg_extension e
JOIN pg_catalog.pg_namespace n ON n.oid = e.extnamespace
WHERE e.extname = 'pg_cron';

COMMIT;
