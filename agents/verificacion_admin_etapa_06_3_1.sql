-- Solo lectura. Guardar resultados antes y después en el ambiente de pruebas.
BEGIN READ ONLY;

-- Una sola tabla de resultados permite exportar todas las secciones juntas.
WITH tablas AS (
SELECT cls.oid::regclass AS tabla, cls.relrowsecurity, cls.relforcerowsecurity,
       pg_get_userbyid(cls.relowner) AS propietario, cls.relacl
FROM pg_class AS cls
WHERE cls.oid IN ('public.usuarios'::regclass, 'public.tipos_usuario'::regclass)
), columnas AS (

SELECT roles.rolname, a.attname, a.attacl,
       has_table_privilege(roles.oid, a.attrelid, 'UPDATE') AS update_tabla,
       has_column_privilege(roles.oid, a.attrelid, a.attnum, 'UPDATE') AS update_efectivo
FROM pg_roles AS roles
CROSS JOIN pg_attribute AS a
WHERE a.attrelid = 'public.usuarios'::regclass AND a.attnum > 0 AND NOT a.attisdropped
  AND (roles.rolname IN ('anon', 'authenticated', 'postgres', 'service_role')
       OR pg_has_role('authenticated', roles.oid, 'MEMBER')
       OR pg_has_role('anon', roles.oid, 'MEMBER'))
ORDER BY roles.rolname, a.attnum
), politicas AS (

SELECT tablename, policyname, permissive, roles, cmd,
       md5(qual) AS huella_using, md5(with_check) AS huella_with_check
FROM pg_policies
WHERE schemaname = 'public' AND tablename IN ('usuarios', 'tipos_usuario')
ORDER BY tablename, policyname
), rutinas AS (

SELECT p.oid::regprocedure AS rutina, p.proconfig, p.prosecdef, p.proacl,
       pg_get_userbyid(p.proowner) AS propietario,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
       has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
       has_function_privilege('service_role', p.oid, 'EXECUTE') AS service_role_execute
FROM pg_proc AS p
WHERE p.oid IN (to_regprocedure('public.agro_cambiar_tipo_propio(text)'),
                to_regprocedure('private.is_assignable_role(integer)'),
                to_regprocedure('private.has_role(text)'))
ORDER BY p.oid::regprocedure::text
), triggers AS (

SELECT tgrelid::regclass AS tabla, tgname, tgenabled,
       tgfoid::regprocedure AS rutina, md5(pg_get_triggerdef(oid)) AS huella_trigger,
       md5(pg_get_functiondef(tgfoid)) AS huella_funcion
FROM pg_trigger
WHERE tgrelid IN ('public.usuarios'::regclass, 'auth.users'::regclass)
  AND NOT tgisinternal ORDER BY tgrelid::regclass::text, tgname
), reglas AS (
SELECT ev_class::regclass AS tabla, rulename, ev_enabled,
       md5(pg_get_ruledef(oid)) AS huella_regla
FROM pg_rewrite
WHERE ev_class IN ('public.usuarios'::regclass, 'auth.users'::regclass)
), tipos AS (
SELECT id_tipo_usuario, nombre_tipo FROM public.tipos_usuario
)
SELECT seccion, dato
FROM (
  SELECT 'tablas' AS seccion, to_jsonb(t) AS dato FROM tablas t
  UNION ALL SELECT 'columnas', to_jsonb(t) FROM columnas t
  UNION ALL SELECT 'politicas', to_jsonb(t) FROM politicas t
  UNION ALL SELECT 'rutinas', to_jsonb(t) FROM rutinas t
  UNION ALL SELECT 'triggers', to_jsonb(t) FROM triggers t
  UNION ALL SELECT 'reglas', to_jsonb(t) FROM reglas t
  UNION ALL SELECT 'tipos', to_jsonb(t) FROM tipos t
) AS evidencia
ORDER BY seccion, dato;

ROLLBACK;
