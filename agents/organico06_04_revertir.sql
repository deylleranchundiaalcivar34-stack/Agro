-- ORG-06 · Pausa de emergencia. No deshace datos, conciliaciones ni chats.
-- Requiere autorización expresa. Cambiar solo la confirmación en una copia de ejecución.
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
  IF confirmacion <> 'PAUSAR_SOLO_ORG03' THEN
    RAISE EXCEPTION 'Falta confirmación expresa';
  END IF;
  -- Serializar cambios del único control y evitar eventos duplicados.
  SELECT habilitada INTO STRICT anterior FROM private.org03_control WHERE id IS TRUE FOR UPDATE;
  IF anterior IS false THEN
    RAISE NOTICE 'Control ya en el estado solicitado. Sin cambios.';
    RETURN;
  END IF;
  -- La pausa no depende del estado de Cron ni de otros módulos y nunca los modifica.
  SELECT coalesce(max(evento),0) INTO evento_previo FROM private.org03_historia;
  UPDATE private.org03_control SET habilitada=false,actualizado_en=statement_timestamp(),actualizado_por=auth.uid()
  WHERE id IS TRUE AND habilitada IS true;
  IF NOT FOUND OR NOT EXISTS (SELECT FROM private.org03_control WHERE id AND habilitada IS false)
     OR NOT EXISTS (SELECT FROM private.org03_historia WHERE evento>evento_previo
       AND entidad='org03_control' AND operacion='UPDATE' AND posterior->>'habilitada'='false') THEN
    RAISE EXCEPTION 'No se confirmó el cambio auditado de ORG03';
  END IF;
END;
$control$;
-- Leer el estado resultante sin cambiar FASE073, comercio ni programación.
SELECT habilitada AS org03, actualizado_en FROM private.org03_control WHERE id;
COMMIT;
