-- ORG-06.3 · Registro transaccional e idempotente de la migración 69 tras instalarla manualmente:
--   * 20261220050000 (ped01_compatibilidad_contraofertas_comp01)
-- NO vuelve a ejecutar la migración ni modifica las 68 migraciones anteriores.
-- Aborta si private.agro_motivo_confirmacion no tiene la huella nueva o si el historial previo diverge.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $registro$
DECLARE
  v_rel oid := pg_catalog.to_regclass('supabase_migrations.schema_migrations');
  v_oid regprocedure :=
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::pg_catalog.regprocedure;
  v_sha_fn text;
  v_n68 bigint;
  v_h68 text;
  v_extras text;
  v_ya_esta boolean;
  v_n69 bigint;
  v_h69 text;
BEGIN
  IF v_rel IS NULL THEN
    RAISE EXCEPTION 'Tabla supabase_migrations.schema_migrations no encontrada.' USING ERRCODE = '42P01';
  END IF;

  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'Falta private.agro_motivo_confirmacion.' USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.encode(
    pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')),
    'hex'
  ) INTO STRICT v_sha_fn
  FROM pg_catalog.pg_proc p WHERE p.oid = v_oid;

  IF v_sha_fn IS DISTINCT FROM '3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95' THEN
    RAISE EXCEPTION 'Debe instalarse primero 20261220050000_ped01_compatibilidad_contraofertas_comp01.sql (sha actual=%).',
      v_sha_fn USING ERRCODE = '55000';
  END IF;

  SELECT count(*),
         pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version))
  INTO STRICT v_n68, v_h68
  FROM supabase_migrations.schema_migrations
  WHERE version::text <= '20261220045051';

  IF v_n68 <> 68 OR v_h68 IS DISTINCT FROM '8b262902c2ef9c8b22c898818c83bfdd' THEN
    RAISE EXCEPTION 'El historial base de 68 migraciones no coincide (n=%, md5=%).', v_n68, v_h68 USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.string_agg(version::text, ', ' ORDER BY version)
  INTO v_extras
  FROM supabase_migrations.schema_migrations
  WHERE version::text > '20261220045051' AND version::text <> '20261220050000';

  IF v_extras IS NOT NULL THEN
    RAISE EXCEPTION 'Existen migraciones posteriores inesperadas: %', v_extras USING ERRCODE = '55000';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM supabase_migrations.schema_migrations WHERE version::text = '20261220050000'
  ) INTO v_ya_esta;

  IF v_ya_esta THEN
    IF NOT EXISTS (
      SELECT 1 FROM supabase_migrations.schema_migrations
      WHERE version::text = '20261220050000'
        AND COALESCE(name::text, '') = 'ped01_compatibilidad_contraofertas_comp01'
    ) THEN
      RAISE EXCEPTION 'Colisión en versión 20261220050000 con otro nombre.' USING ERRCODE = '23505';
    END IF;
    RAISE NOTICE 'La migración 20261220050000 ya estaba registrada (idempotente).';
  ELSE
    INSERT INTO supabase_migrations.schema_migrations (version, statements, name)
    VALUES (
      '20261220050000',
      ARRAY['-- Registrada tras despliegue SQL manual verificado (ORG-06.3)'],
      'ped01_compatibilidad_contraofertas_comp01'
    );
  END IF;

  SELECT count(*),
         pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version))
  INTO STRICT v_n69, v_h69
  FROM supabase_migrations.schema_migrations;

  IF v_n69 <> 69 OR v_h69 IS DISTINCT FROM 'e6b6c344a8249eff07755ae64296166d' THEN
    RAISE EXCEPTION 'Error al verificar las 69 migraciones registradas (n=%, md5=%).', v_n69, v_h69 USING ERRCODE = '55000';
  END IF;
END;
$registro$;

SELECT count(*) AS total_migraciones,
       max(version::text) AS ultima_migracion,
       (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073,
       (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03
FROM supabase_migrations.schema_migrations;

COMMIT;
