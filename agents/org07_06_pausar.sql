-- ORG-07 · Pausa controlada de emergencia. No borra entregas ni chats y conserva FASE073, ORG03 y comercio.
-- Cambiar confirmacion a 'PAUSAR_SOLO_ORG07' solo en copia de ejecución tras autorización.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

DO $control$
DECLARE
  confirmacion CONSTANT text := 'PENDIENTE';
  anterior boolean;
  evento_previo bigint;
BEGIN
  IF confirmacion <> 'PAUSAR_SOLO_ORG07' THEN
    RAISE EXCEPTION 'Falta confirmación expresa';
  END IF;

  SELECT habilitada INTO STRICT anterior FROM private.org07_control WHERE id IS TRUE FOR UPDATE;
  IF anterior IS FALSE THEN
    RAISE NOTICE 'ORG07 ya estaba pausada. Sin cambios.';
    RETURN;
  END IF;

  SELECT coalesce(max(evento), 0) INTO evento_previo FROM private.org03_historia;

  UPDATE private.org07_control
  SET habilitada = false,
      actualizado_en = statement_timestamp(),
      actualizado_por = auth.uid()
  WHERE id IS TRUE AND habilitada IS true;

  IF NOT FOUND
     OR NOT EXISTS (SELECT 1 FROM private.org07_control WHERE id AND habilitada IS false)
     OR NOT EXISTS (
       SELECT 1 FROM private.org03_historia
       WHERE evento > evento_previo AND entidad = 'org07_control' AND operacion = 'UPDATE'
         AND posterior->>'habilitada' = 'false'
     ) THEN
    RAISE EXCEPTION 'No se confirmó la pausa auditada de ORG07.';
  END IF;
END;
$control$;

SELECT habilitada AS org07, actualizado_en FROM private.org07_control WHERE id;

COMMIT;
