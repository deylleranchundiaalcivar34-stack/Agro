-- FASE-07.5.4.D — Registro transaccional e idempotente de las migraciones instaladas manualmente.
-- Registra EXCLUSIVAMENTE:
--   * 20261219000001 (fase073_tipos_agricolas_relojes)
--   * 20261219000002 (org03_ofertas_aprovechamiento_organico)
--   * 20261219000003 (org04_chat_consultas_organicas)
-- NO vuelve a ejecutar las migraciones. NO modifica ni repara las 64 migraciones previas.
-- Aborta ante cualquier incompatibilidad estructural, historial distinto o ausencia de objetos instalados.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_rel oid;
  v_col_version smallint;
  v_col_name smallint;
  v_uniq_version boolean;
  v_col_extra_obligatoria text;
  v_prev_count bigint;
  v_prev_md5 text;
  v_ajenas text;
  v_con_conflicto text;
  v_f073 boolean;
  v_org03 boolean;
BEGIN
  -- 1. Verificar tabla supabase_migrations.schema_migrations y su estructura real esperada.
  v_rel := pg_catalog.to_regclass('supabase_migrations.schema_migrations');
  IF v_rel IS NULL THEN
    RAISE EXCEPTION 'Tabla supabase_migrations.schema_migrations no encontrada.' USING ERRCODE = '42P01';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_class c
    WHERE c.oid = v_rel AND c.relkind IS DISTINCT FROM 'r'
  ) THEN
    RAISE EXCEPTION 'supabase_migrations.schema_migrations debe ser una tabla ordinaria.' USING ERRCODE = '55000';
  END IF;

  SELECT a.attnum INTO v_col_version
  FROM pg_catalog.pg_attribute a
  WHERE a.attrelid = v_rel AND a.attname = 'version' AND a.attnum > 0 AND NOT a.attisdropped
    AND a.atttypid IN ('text'::regtype, 'character varying'::regtype);

  SELECT a.attnum INTO v_col_name
  FROM pg_catalog.pg_attribute a
  WHERE a.attrelid = v_rel AND a.attname = 'name' AND a.attnum > 0 AND NOT a.attisdropped
    AND a.atttypid IN ('text'::regtype, 'character varying'::regtype);

  IF v_col_version IS NULL OR v_col_name IS NULL THEN
    RAISE EXCEPTION 'Estructura incompatible en supabase_migrations.schema_migrations (faltan version o name tipo text/varchar).'
      USING ERRCODE = '55000';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_index i
    WHERE i.indrelid = v_rel
      AND i.indisunique
      AND i.indisvalid
      AND i.indpred IS NULL
      AND i.indnkeyatts = 1
      AND v_col_version = ANY (i.indkey::smallint[])
  ) INTO v_uniq_version;

  IF NOT v_uniq_version THEN
    RAISE EXCEPTION 'La columna version de supabase_migrations.schema_migrations carece de índice/PK único requerido.'
      USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.string_agg(a.attname::text, ', ' ORDER BY a.attnum) INTO v_col_extra_obligatoria
  FROM pg_catalog.pg_attribute a
  WHERE a.attrelid = v_rel
    AND a.attnum > 0
    AND NOT a.attisdropped
    AND a.attname NOT IN ('version', 'name')
    AND a.attnotnull
    AND NOT a.atthasdef
    AND a.attgenerated = '';

  IF v_col_extra_obligatoria IS NOT NULL THEN
    RAISE EXCEPTION 'Columna obligatoria inesperada en supabase_migrations.schema_migrations: %',
      v_col_extra_obligatoria USING ERRCODE = '55000';
  END IF;

  -- Serializar modificaciones de historial sin tocar filas ajenas.
  LOCK TABLE supabase_migrations.schema_migrations IN SHARE ROW EXCLUSIVE MODE;

  -- 2. Proteger las 64 migraciones previas y detectar cambios recientes del equipo.
  SELECT count(*), pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text))
  INTO v_prev_count, v_prev_md5
  FROM supabase_migrations.schema_migrations
  WHERE version::text <= '20261218000005';

  IF v_prev_count IS DISTINCT FROM 64 OR v_prev_md5 IS DISTINCT FROM '91ed275c37adf1b6e1d72e0c5d36daf1' THEN
    RAISE EXCEPTION 'El historial previo (<= 20261218000005) cambió (total=%, md5=%). Abortando para proteger al equipo.',
      v_prev_count, v_prev_md5 USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.string_agg(version::text, ', ' ORDER BY version::text) INTO v_ajenas
  FROM supabase_migrations.schema_migrations
  WHERE version::text > '20261218000005'
    AND version::text NOT IN ('20261219000001', '20261219000002', '20261219000003');

  IF v_ajenas IS NOT NULL THEN
    RAISE EXCEPTION 'Existen migraciones posteriores no previstas en historial: %. Abortando.', v_ajenas USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.string_agg(m.version::text, ', ' ORDER BY m.version::text) INTO v_con_conflicto
  FROM supabase_migrations.schema_migrations m
  JOIN (VALUES
    ('20261219000001', 'fase073_tipos_agricolas_relojes'),
    ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
    ('20261219000003', 'org04_chat_consultas_organicas')
  ) AS e(ver, nom) ON e.ver = m.version::text
  WHERE m.name::text IS DISTINCT FROM e.nom;

  IF v_con_conflicto IS NOT NULL THEN
    RAISE EXCEPTION 'Conflicto de nombre en versión ya registrada: %. Abortando sin sobrescribir.',
      v_con_conflicto USING ERRCODE = '55000';
  END IF;

  -- 3. Confirmar que las 3 migraciones ya fueron instaladas y permanecen pasivas.
  IF pg_catalog.to_regclass('private.fase073_control') IS NULL
     OR pg_catalog.to_regclass('private.fase073_mapa') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_admin_listar_periodos_tipo(bigint)') IS NULL
     OR pg_catalog.to_regclass('private.org03_control') IS NULL
     OR pg_catalog.to_regclass('private.org03_lotes') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_ofrecer_organico(uuid,uuid,bigint)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_contexto_consulta(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Faltan objetos de 20261219000001..000003 en la base; no se registrarán versiones incompletas.'
      USING ERRCODE = '55000';
  END IF;

  SELECT habilitada INTO v_f073 FROM private.fase073_control WHERE id IS TRUE;
  SELECT habilitada INTO v_org03 FROM private.org03_control WHERE id IS TRUE;
  IF v_f073 IS DISTINCT FROM false OR v_org03 IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Los controles FASE073/ORG03 deben permanecer en false al registrar (fase073=%, org03=%).',
      v_f073, v_org03 USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- 4. Inserción idempotente exclusiva de las tres versiones instaladas manualmente.
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES
  ('20261219000001', 'fase073_tipos_agricolas_relojes'),
  ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
  ('20261219000003', 'org04_chat_consultas_organicas')
ON CONFLICT (version) DO NOTHING;

-- 5. Comprobación posterior dentro de la misma transacción.
DO $postcheck$
DECLARE
  v_total bigint;
  v_ultima text;
  v_prev_count bigint;
  v_prev_md5 text;
  v_nuevas bigint;
BEGIN
  SELECT count(*), max(version::text) INTO STRICT v_total, v_ultima
  FROM supabase_migrations.schema_migrations;

  SELECT count(*), pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text))
  INTO STRICT v_prev_count, v_prev_md5
  FROM supabase_migrations.schema_migrations
  WHERE version::text <= '20261218000005';

  SELECT count(*) INTO STRICT v_nuevas
  FROM supabase_migrations.schema_migrations m
  JOIN (VALUES
    ('20261219000001', 'fase073_tipos_agricolas_relojes'),
    ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
    ('20261219000003', 'org04_chat_consultas_organicas')
  ) AS e(ver, nom) ON e.ver = m.version::text AND e.nom = m.name::text;

  IF v_total <> 67 OR v_ultima IS DISTINCT FROM '20261219000003'
     OR v_prev_count <> 64 OR v_prev_md5 IS DISTINCT FROM '91ed275c37adf1b6e1d72e0c5d36daf1'
     OR v_nuevas <> 3 THEN
    RAISE EXCEPTION 'Inconsistencia tras registrar (total=%, ultima=%, prev=%, md5=%, nuevas=%).',
      v_total, v_ultima, v_prev_count, v_prev_md5, v_nuevas USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
