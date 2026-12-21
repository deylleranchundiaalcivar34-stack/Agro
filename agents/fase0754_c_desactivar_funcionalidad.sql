-- FASE-07.5.4.C — NIVEL 1: Desactivación funcional inmediata (NO destructiva).
-- Propósito: desactivar FASE-07.3 y ORG-03 en servidor manteniendo intactos:
--   * Conversaciones aceptadas y mensajes históricos/recientes.
--   * Reserva abierta, pedidos, movimientos de inventario y controles comerciales.
--   * Trabajos pg_cron existentes (el evaluador vuelve automáticamente al motor legado).
--   * Datos nuevos (reglas por tipo, clasificaciones, lotes orgánicos, solicitudes).
-- Idempotente y seguro incluso si solo se instaló una parte de las migraciones.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $desactivar$
BEGIN
  IF pg_catalog.to_regclass('private.fase073_control') IS NOT NULL THEN
    UPDATE private.fase073_control
    SET habilitada = false,
        actualizado_en = statement_timestamp()
    WHERE id IS TRUE
      AND habilitada IS DISTINCT FROM false;
  END IF;

  IF pg_catalog.to_regclass('private.org03_control') IS NOT NULL THEN
    UPDATE private.org03_control
    SET habilitada = false,
        actualizado_en = statement_timestamp()
    WHERE id IS TRUE
      AND habilitada IS DISTINCT FROM false;
  END IF;
END;
$desactivar$;

COMMIT;
