-- Propuesta no ejecutada: instalar solo después de revisar las dependencias remotas.
BEGIN;
SET LOCAL lock_timeout = '5s';

-- Exige los objetos y la política de lectura comunicados; no cambia RLS.
DO $control$
BEGIN
  IF current_user <> 'postgres' OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE oid = 'public.tipos_usuario'::regclass AND relowner = 'postgres'::regrole AND relrowsecurity) OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE oid = 'public.tipos_usuario_id_tipo_usuario_seq'::regclass AND relkind = 'S') OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policy WHERE polrelid = 'public.tipos_usuario'::regclass AND polname = 'tipos_usuario_select_authenticated' AND polcmd = 'r' AND 'authenticated'::regrole::oid = ANY(polroles)) OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policy WHERE polrelid = 'public.tipos_usuario'::regclass AND polname = 'agro_rpc_tipo_select' AND polcmd = 'r' AND 'agro_direct_sale_executor'::regrole::oid = ANY(polroles)) THEN
    RAISE EXCEPTION 'Objetos, propietario, RLS o políticas distintas de las esperadas; inspeccionar antes de instalar';
  END IF;
  IF NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','id_tipo_usuario','SELECT') OR
     NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','nombre_tipo','SELECT') THEN
    RAISE EXCEPTION 'Falta lectura de tipos para el ejecutor de venta directa';
  END IF;
END $control$;

-- Conserva los permisos efectivos actuales de los roles internos en ambos objetos.
CREATE TEMP TABLE agro_permiso_interno ON COMMIT DROP AS
SELECT rol, objeto, columna, permiso,
  CASE WHEN objeto = 'tabla' AND columna IS NULL THEN pg_catalog.has_table_privilege(rol, 'public.tipos_usuario', permiso)
       WHEN objeto = 'tabla' THEN pg_catalog.has_column_privilege(rol, 'public.tipos_usuario', columna, permiso)
       ELSE pg_catalog.has_sequence_privilege(rol, 'public.tipos_usuario_id_tipo_usuario_seq', permiso) END AS permitido
FROM (VALUES ('postgres'), ('service_role'), ('agro_direct_sale_executor')) r(rol)
CROSS JOIN LATERAL (
  SELECT 'tabla'::text objeto, NULL::text columna, p permiso FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
  UNION ALL SELECT 'tabla', a.attname::text, p FROM pg_catalog.pg_attribute a CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
    WHERE a.attrelid = 'public.tipos_usuario'::regclass AND a.attnum > 0 AND NOT a.attisdropped
  UNION ALL SELECT 'secuencia', NULL::text, p FROM pg_catalog.unnest(ARRAY['USAGE','SELECT','UPDATE']) p
) matriz;

-- Revoca solo en los dos objetos; las concesiones por columna son independientes.
REVOKE ALL PRIVILEGES ON TABLE public.tipos_usuario FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON SEQUENCE public.tipos_usuario_id_tipo_usuario_seq FROM PUBLIC, anon, authenticated;
DO $columnas$
DECLARE columnas text; privilegio text;
BEGIN
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(attname), ', ' ORDER BY attnum) INTO columnas
  FROM pg_catalog.pg_attribute WHERE attrelid = 'public.tipos_usuario'::regclass AND attnum > 0 AND NOT attisdropped;
  IF columnas IS NULL THEN RAISE EXCEPTION 'No se encontraron columnas en tipos_usuario'; END IF;
  FOREACH privilegio IN ARRAY ARRAY['SELECT','INSERT','UPDATE','REFERENCES'] LOOP
    EXECUTE pg_catalog.format('REVOKE %s (%s) ON TABLE public.tipos_usuario FROM PUBLIC, anon, authenticated', privilegio, columnas);
  END LOOP;
END $columnas$;
GRANT SELECT ON TABLE public.tipos_usuario TO authenticated;

-- Aborta ante permisos por membresía, incluso en roles que puedan asumirse con SET ROLE.
DO $verificacion$
DECLARE r record; p text; c record;
BEGIN
  FOR r IN WITH RECURSIVE alcanzables(oid) AS (
    SELECT oid FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated')
    UNION SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
  ) SELECT oid, rolname, rolsuper, rolbypassrls FROM pg_catalog.pg_roles WHERE oid IN (SELECT oid FROM alcanzables)
  LOOP
    IF r.rolsuper OR r.rolbypassrls OR r.oid = (SELECT relowner FROM pg_catalog.pg_class WHERE oid='public.tipos_usuario'::regclass) OR r.oid = (SELECT relowner FROM pg_catalog.pg_class WHERE oid='public.tipos_usuario_id_tipo_usuario_seq'::regclass) THEN
      RAISE EXCEPTION 'Rol cliente alcanzable con facultades excesivas: %', r.rolname;
    END IF;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN'] LOOP
      IF pg_catalog.has_table_privilege(r.oid, 'public.tipos_usuario', p) THEN RAISE EXCEPTION 'Permiso % heredado por %', p, r.rolname; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','REFERENCES'] LOOP
      IF pg_catalog.has_any_column_privilege(r.oid, 'public.tipos_usuario', p) THEN RAISE EXCEPTION 'Permiso de columna % heredado por %', p, r.rolname; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['USAGE','SELECT','UPDATE'] LOOP
      IF pg_catalog.has_sequence_privilege(r.oid, 'public.tipos_usuario_id_tipo_usuario_seq', p) THEN RAISE EXCEPTION 'Permiso de secuencia % heredado por %', p, r.rolname; END IF;
    END LOOP;
  END LOOP;
  IF NOT pg_catalog.has_table_privilege('authenticated','public.tipos_usuario','SELECT') OR
     pg_catalog.has_any_column_privilege('anon','public.tipos_usuario','SELECT') THEN
    RAISE EXCEPTION 'SELECT de clientes inesperado';
  END IF;
  -- También se rechaza acceso de lectura que anon pueda obtener mediante SET ROLE.
  FOR r IN WITH RECURSIVE alcanzables(oid) AS (
    SELECT oid FROM pg_catalog.pg_roles WHERE rolname = 'anon'
    UNION SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
  ) SELECT oid, rolname FROM pg_catalog.pg_roles WHERE oid IN (SELECT oid FROM alcanzables) LOOP
    IF pg_catalog.has_any_column_privilege(r.oid,'public.tipos_usuario','SELECT') THEN RAISE EXCEPTION 'SELECT accesible desde anon mediante %', r.rolname; END IF;
  END LOOP;
  FOR c IN SELECT * FROM agro_permiso_interno LOOP
    IF c.permitido IS DISTINCT FROM (CASE WHEN c.objeto = 'tabla' AND c.columna IS NULL THEN pg_catalog.has_table_privilege(c.rol,'public.tipos_usuario',c.permiso)
      WHEN c.objeto = 'tabla' THEN pg_catalog.has_column_privilege(c.rol,'public.tipos_usuario',c.columna,c.permiso)
      ELSE pg_catalog.has_sequence_privilege(c.rol,'public.tipos_usuario_id_tipo_usuario_seq',c.permiso) END) THEN
      RAISE EXCEPTION 'Cambiaría un permiso interno de % en %: %', c.rol, c.objeto, c.permiso;
    END IF;
  END LOOP;
END $verificacion$;
COMMIT;
