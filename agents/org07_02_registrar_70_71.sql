-- FASE-07.6 + ORG-07 · Registro transaccional e idempotente de las migraciones 70 y 71:
--   * 20261221000001 (fase076_fecha_cosecha_publica)
--   * 20261221000002 (org07_entregas_organicas)
-- NO vuelve a ejecutar las migraciones ni altera las 69 migraciones anteriores.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $registro$
DECLARE
  v_rel oid := pg_catalog.to_regclass('supabase_migrations.schema_migrations');
  v_n69 bigint;
  v_h69 text;
  v_extras text;
  v_n71 bigint;
  v_h71 text;
BEGIN
  IF v_rel IS NULL THEN
    RAISE EXCEPTION 'Tabla supabase_migrations.schema_migrations no encontrada.' USING ERRCODE = '42P01';
  END IF;

  IF to_regprocedure('public.agro_consultar_fecha_cosecha_publica(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Debe instalarse primero 20261221000001_fase076_fecha_cosecha_publica.sql.' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('public.agro_organico_entrega_operar(text,uuid,uuid,bigint,numeric,text)') IS NULL
     OR to_regprocedure('public.agro_listar_entregas_organicas(uuid,uuid)') IS NULL
     OR to_regclass('private.org07_control') IS NULL
     OR to_regclass('private.org07_entregas') IS NULL
     OR to_regclass('public.org07_actualizaciones') IS NULL THEN
    RAISE EXCEPTION 'Debe instalarse primero 20261221000002_org07_entregas_organicas.sql.' USING ERRCODE = '55000';
  END IF;

  IF private.org07_habilitada() IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'La instalación pasiva exige private.org07_habilitada() = false.' USING ERRCODE = '55000';
  END IF;

  SELECT count(*),
         pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version))
  INTO STRICT v_n69, v_h69
  FROM supabase_migrations.schema_migrations
  WHERE version::text <= '20261220050000';

  IF v_n69 <> 69 OR v_h69 IS DISTINCT FROM 'e6b6c344a8249eff07755ae64296166d' THEN
    RAISE EXCEPTION 'El historial base de 69 migraciones no coincide (n=%, md5=%).', v_n69, v_h69 USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.string_agg(version::text, ', ' ORDER BY version)
  INTO v_extras
  FROM supabase_migrations.schema_migrations
  WHERE version::text > '20261220050000'
    AND version::text NOT IN ('20261221000001', '20261221000002');

  IF v_extras IS NOT NULL THEN
    RAISE EXCEPTION 'Existen migraciones posteriores inesperadas: %', v_extras USING ERRCODE = '55000';
  END IF;

  INSERT INTO supabase_migrations.schema_migrations (version, statements, name)
  VALUES
    ('20261221000001', ARRAY['-- Registrada tras despliegue SQL manual verificado (FASE-07.6)'], 'fase076_fecha_cosecha_publica'),
    ('20261221000002', ARRAY['-- Registrada tras despliegue SQL manual verificado (ORG-07.2)'], 'org07_entregas_organicas')
  ON CONFLICT (version) DO NOTHING;

  IF NOT EXISTS (
    SELECT 1 FROM supabase_migrations.schema_migrations
    WHERE version::text = '20261221000001' AND COALESCE(name::text, '') = 'fase076_fecha_cosecha_publica'
  ) OR NOT EXISTS (
    SELECT 1 FROM supabase_migrations.schema_migrations
    WHERE version::text = '20261221000002' AND COALESCE(name::text, '') = 'org07_entregas_organicas'
  ) THEN
    RAISE EXCEPTION 'Colisión de nombre en 20261221000001 o 20261221000002.' USING ERRCODE = '23505';
  END IF;

  SELECT count(*),
         pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version))
  INTO STRICT v_n71, v_h71
  FROM supabase_migrations.schema_migrations;

  IF v_n71 <> 71 OR v_h71 IS DISTINCT FROM '333cf66f3a1a35fae4f53e1505163e41' THEN
    RAISE EXCEPTION 'Error al verificar las 71 migraciones registradas (n=%, md5=%).', v_n71, v_h71 USING ERRCODE = '55000';
  END IF;
END;
$registro$;

SELECT
  count(*) AS total_migraciones,
  max(version::text) AS ultima_migracion,
  pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version)) AS huella_71,
  private.org07_habilitada() AS org07_activa
FROM supabase_migrations.schema_migrations;

COMMIT;
