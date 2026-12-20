-- FASE-07.5.5.A — Desactivación exclusiva e idempotente de FASE073 sin pérdida de datos.
-- Devuelve private.fase021_evaluar al motor legado FASE-02.1 y bloquea las 6 RPC nuevas,
-- conservando reglas por tipo, clasificaciones, agrupaciones, propuestas, inventario,
-- reserva abierta, pedidos y Cron. No modifica ORG03.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase073_control') IS NULL THEN
    RAISE EXCEPTION 'Tabla private.fase073_control no encontrada.' USING ERRCODE = '42P01';
  END IF;
END;
$preflight$;

UPDATE private.fase073_control
SET habilitada = false,
    actualizado_en = statement_timestamp()
WHERE id IS TRUE
  AND habilitada IS DISTINCT FROM false;

DO $postcheck$
DECLARE
  v_f073 boolean;
BEGIN
  SELECT habilitada INTO STRICT v_f073 FROM private.fase073_control WHERE id IS TRUE;
  IF v_f073 IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'No se pudo confirmar fase073_control.habilitada = false.' USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
