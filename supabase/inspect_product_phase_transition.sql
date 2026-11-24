-- INSPECCIÓN DE SOLO LECTURA. NO EJECUTADA. Revisar manualmente antes de la migración.
SELECT table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name IN
  ('productos', 'fases_comercializacion', 'historial_fases_producto')
ORDER BY table_name, ordinal_position;
SELECT id_fase, nombre_fase FROM public.fases_comercializacion ORDER BY id_fase;
SELECT t.tgname, t.tgenabled, pg_get_triggerdef(t.oid),
       n.nspname AS function_schema, p.proname, pg_get_functiondef(p.oid)
FROM pg_catalog.pg_trigger t
JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE t.tgrelid IN ('public.productos'::regclass, 'public.historial_fases_producto'::regclass)
  AND NOT t.tgisinternal;
SELECT schemaname, tablename, policyname, roles, cmd, qual, with_check
FROM pg_catalog.pg_policies
WHERE schemaname = 'public' AND tablename IN
  ('productos', 'fases_comercializacion', 'historial_fases_producto', 'usuarios', 'tipos_usuario');
-- Fotos y perfiles: confirmar tipos, restricciones y efectos indirectos de los triggers.
SELECT table_name, column_name, data_type, udt_name, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name IN
  ('usuarios', 'tipos_usuario', 'fotografias_producto')
ORDER BY table_name, ordinal_position;

SELECT c.relname AS tabla, con.conname, pg_catalog.pg_get_constraintdef(con.oid) AS definicion
FROM pg_catalog.pg_constraint con
JOIN pg_catalog.pg_class c ON c.oid = con.conrelid
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relname IN
  ('productos', 'fases_comercializacion', 'historial_fases_producto', 'fotografias_producto');

-- RLS activa y propietario real; una política aislada no prueba acceso efectivo.
SELECT n.nspname AS esquema, c.relname AS tabla, c.relrowsecurity AS rls,
       c.relforcerowsecurity AS rls_forzada, r.rolname AS propietario
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
WHERE n.nspname = 'public' AND c.relname IN
  ('productos', 'fases_comercializacion', 'historial_fases_producto',
   'usuarios', 'tipos_usuario', 'fotografias_producto');

SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_catalog.pg_policies
WHERE schemaname = 'public' AND tablename = 'fotografias_producto';

-- Incluir permisos por columna, que pueden existir sin UPDATE general de tabla.
SELECT role_name, c.relname AS tabla,
       pg_catalog.has_table_privilege(role_name, c.oid, 'SELECT') AS puede_leer,
       pg_catalog.has_table_privilege(role_name, c.oid, 'UPDATE') AS puede_actualizar,
       pg_catalog.has_table_privilege(role_name, c.oid, 'INSERT') AS puede_insertar,
       pg_catalog.has_table_privilege(role_name, c.oid, 'DELETE') AS puede_borrar
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN (VALUES ('anon'), ('authenticated')) AS roles(role_name)
WHERE n.nspname = 'public' AND c.relname IN
  ('productos', 'fases_comercializacion', 'historial_fases_producto',
   'usuarios', 'tipos_usuario', 'fotografias_producto');

SELECT role_name, a.attname AS columna,
       pg_catalog.has_column_privilege(role_name, c.oid, a.attnum, 'UPDATE') AS puede_actualizar
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
CROSS JOIN (VALUES ('anon'), ('authenticated')) AS roles(role_name)
WHERE n.nspname = 'public' AND c.relname = 'productos';

-- Mostrar la RPC instalada, sobrecargas y privilegios sin invocar ninguna función de negocio.
SELECT n.nspname AS esquema, p.proname,
       pg_catalog.pg_get_function_identity_arguments(p.oid) AS firma,
       pg_catalog.pg_get_function_result(p.oid) AS resultado,
       p.prosecdef AS security_definer, p.proconfig, p.proacl,
       r.rolname AS propietario, r.rolsuper, r.rolbypassrls,
       pg_catalog.has_schema_privilege('authenticated', n.oid, 'USAGE') AS uso_esquema,
       pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') AS ejecuta_authenticated,
       pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE') AS ejecuta_anon,
       pg_catalog.pg_get_functiondef(p.oid) AS definicion
FROM pg_catalog.pg_proc p
JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
JOIN pg_catalog.pg_roles r ON r.oid = p.proowner
WHERE (n.nspname = 'public' AND p.proname = 'agro_pasar_a_venta_directa')
   OR n.nspname = 'agro_products_private';

-- También inspeccionar triggers de fotos y privilegios de los dueños de triggers existentes.
SELECT c.relname AS tabla, t.tgname, t.tgenabled, t.tgdeferrable, t.tginitdeferred,
       pg_catalog.pg_get_triggerdef(t.oid) AS trigger_def,
       r.rolname AS propietario_funcion, r.rolsuper, r.rolbypassrls,
       p.prosecdef AS security_definer, p.proconfig,
       pg_catalog.pg_get_functiondef(p.oid) AS funcion_def
FROM pg_catalog.pg_trigger t
JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
JOIN pg_catalog.pg_roles r ON r.oid = p.proowner
WHERE n.nspname = 'public' AND c.relname IN
  ('productos', 'historial_fases_producto', 'fotografias_producto')
  AND NOT t.tgisinternal
ORDER BY c.relname, t.tgname;

-- Origen de permisos heredados, incluido PUBLIC. No revoca membresías ni grants.
WITH RECURSIVE alcanzables(oid) AS (
  SELECT oid FROM pg_catalog.pg_roles WHERE rolname IN ('anon', 'authenticated')
  UNION
  SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
), permisos AS (
  SELECT c.relname AS tabla, NULL::text AS columna, a.*
  FROM pg_catalog.pg_class c
  CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl, pg_catalog.acldefault('r', c.relowner))) a
  WHERE c.oid IN ('public.productos'::regclass, 'public.historial_fases_producto'::regclass)
  UNION ALL
  SELECT c.relname, att.attname::text, a.*
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_attribute att ON att.attrelid = c.oid AND att.attnum > 0 AND NOT att.attisdropped
  CROSS JOIN LATERAL pg_catalog.aclexplode(att.attacl) a
  WHERE c.oid IN ('public.productos'::regclass, 'public.historial_fases_producto'::regclass)
)
SELECT tabla, columna, COALESCE(r.rolname, 'PUBLIC') AS receptor,
       g.rolname AS otorgante, privilege_type, is_grantable
FROM permisos p
LEFT JOIN pg_catalog.pg_roles r ON r.oid = p.grantee
LEFT JOIN pg_catalog.pg_roles g ON g.oid = p.grantor
WHERE p.grantee = 0 OR p.grantee IN (SELECT oid FROM alcanzables)
ORDER BY tabla, columna NULLS FIRST, receptor, privilege_type;

WITH RECURSIVE alcanzables(oid) AS (
  SELECT oid FROM pg_catalog.pg_roles WHERE rolname IN ('anon', 'authenticated')
  UNION
  SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
)
SELECT miembro.rolname AS miembro, padre.rolname AS rol_padre, m.admin_option
FROM pg_catalog.pg_auth_members m
JOIN pg_catalog.pg_roles miembro ON miembro.oid = m.member
JOIN pg_catalog.pg_roles padre ON padre.oid = m.roleid
WHERE m.member IN (SELECT oid FROM alcanzables);
