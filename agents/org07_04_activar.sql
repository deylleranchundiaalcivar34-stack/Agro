-- ORG-07 · Activación exclusiva de ORG07 después de verificar OK_PASIVA_71.
-- Requiere autorización expresa. Cambiar solo confirmacion a 'ACTIVAR_SOLO_ORG07' en copia de ejecución.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

DO $control$
DECLARE
  confirmacion CONSTANT text := 'PENDIENTE';
  anterior boolean;
  evento_previo bigint;
  v_n71 bigint;
  v_h71 text;
BEGIN
  IF confirmacion <> 'ACTIVAR_SOLO_ORG07' THEN
    RAISE EXCEPTION 'Falta confirmación expresa';
  END IF;

  SELECT habilitada INTO STRICT anterior FROM private.org07_control WHERE id IS TRUE FOR UPDATE;
  IF anterior IS TRUE THEN
    RAISE NOTICE 'ORG07 ya está activada. Sin cambios.';
    RETURN;
  END IF;

  PERFORM 1 FROM private.fase073_control WHERE id FOR SHARE;
  PERFORM 1 FROM private.org03_control WHERE id FOR SHARE;
  PERFORM 1 FROM private.agro_operaciones_comerciales ORDER BY operacion FOR SHARE;

  IF (SELECT habilitada FROM private.fase073_control WHERE id) IS DISTINCT FROM true
     OR (SELECT habilitada FROM private.org03_control WHERE id) IS DISTINCT FROM true
     OR (SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
         WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Precondiciones de módulos previos incumplidas.' USING ERRCODE = '55000';
  END IF;

  SELECT count(*),
         pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version))
  INTO STRICT v_n71, v_h71
  FROM supabase_migrations.schema_migrations;

  IF v_n71 <> 71 OR v_h71 IS DISTINCT FROM '333cf66f3a1a35fae4f53e1505163e41' THEN
    RAISE EXCEPTION 'Registro esperado de 71 migraciones incumplido (n=%, h71=%).', v_n71, v_h71 USING ERRCODE = '55000';
  END IF;

  SELECT coalesce(max(evento), 0) INTO evento_previo FROM private.org03_historia;

  UPDATE private.org07_control
  SET habilitada = true,
      actualizado_en = statement_timestamp(),
      actualizado_por = auth.uid()
  WHERE id IS TRUE AND habilitada IS false;

  IF NOT FOUND
     OR NOT EXISTS (SELECT 1 FROM private.org07_control WHERE id AND habilitada IS true)
     OR NOT EXISTS (
       SELECT 1 FROM private.org03_historia
       WHERE evento > evento_previo AND entidad = 'org07_control' AND operacion = 'UPDATE'
         AND posterior->>'habilitada' = 'true'
     ) THEN
    RAISE EXCEPTION 'No se confirmó la activación auditada de ORG07.';
  END IF;
END;
$control$;

SELECT habilitada AS org07, actualizado_en FROM private.org07_control WHERE id;

COMMIT;
