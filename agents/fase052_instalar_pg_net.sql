-- AGRO+ · FASE-05.2: Instalación segura de pg_net en Supabase.
-- Ejecutar manualmente en Supabase SQL Editor antes de activar el despacho push.
-- Mantiene los controles comerciales, la cola push y la programación de evaluación sin cambios.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_disponible text;
BEGIN
  SELECT default_version INTO v_disponible
  FROM pg_catalog.pg_available_extensions
  WHERE name = 'pg_net';

  IF v_disponible IS NULL THEN
    RAISE EXCEPTION 'La extensión pg_net no está disponible en esta instancia.' USING ERRCODE = '0A000';
  END IF;
END;
$preflight$;

CREATE EXTENSION IF NOT EXISTS pg_net;

DO $postcheck$
BEGIN
  IF pg_catalog.to_regnamespace('net') IS NULL
     OR pg_catalog.to_regclass('net._http_response') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'net' AND p.proname = 'http_post'
     ) THEN
    RAISE EXCEPTION 'pg_net se instaló de forma incompleta (falta esquema net / net.http_post / net._http_response).'
      USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

SELECT
  e.extname AS extension,
  e.extversion AS version,
  n.nspname AS esquema_extension,
  pg_catalog.has_schema_privilege(current_user, 'net', 'USAGE') AS uso_esquema_net,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM pg_catalog.pg_extension e
JOIN pg_catalog.pg_namespace n ON n.oid = e.extnamespace
WHERE e.extname = 'pg_net';

COMMIT;
