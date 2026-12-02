-- INSPECCIÓN Y PRUEBAS MANUALES: no ejecutar automáticamente.
-- Ejecutar los bloques de inspección con una cuenta autorizada y revisar salida sin divulgar datos personales.
SELECT n.nspname, c.relname, pg_catalog.pg_get_userbyid(c.relowner) AS propietario, c.relrowsecurity, c.relforcerowsecurity FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname IN ('usuarios','tipos_usuario');
SELECT schemaname, tablename, policyname, roles, cmd, qual, with_check FROM pg_catalog.pg_policies WHERE schemaname='public' AND tablename IN ('usuarios','tipos_usuario');
SELECT grantee, table_name, column_name, privilege_type FROM information_schema.column_privileges WHERE table_schema='public' AND table_name IN ('usuarios','tipos_usuario') ORDER BY table_name, grantee, column_name;
SELECT n.nspname, c.relname, t.tgname, pg_catalog.pg_get_triggerdef(t.oid) FROM pg_catalog.pg_trigger t JOIN pg_catalog.pg_class c ON c.oid=t.tgrelid JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname='public' AND c.relname='usuarios';
SELECT n.nspname, p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid), pg_catalog.pg_get_userbyid(p.proowner), p.prosecdef, p.proconfig, p.proacl FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname='public' AND p.proname='agro_admin_listar_usuarios') OR (n.nspname='private' AND p.proname='is_assignable_role');
-- Tras instalar, probar mediante sesiones reales separadas (no falsear auth.uid()):
-- admin: SELECT public.agro_admin_listar_usuarios('',NULL,25,0); verificar datos, totales, orden y página siguiente.
-- admin: SELECT public.agro_admin_listar_usuarios('texto','buyer',25,0); comparar recuentos con búsqueda completa.
-- producer y buyer: SELECT public.agro_admin_listar_usuarios('',NULL,25,0); debe fallar 42501, sin filas.
-- anónimo: SELECT public.agro_admin_listar_usuarios('',NULL,25,0); debe fallar por permiso de ejecución.
-- Confirmar ACL con has_function_privilege para anon y authenticated; inspeccionar también otras funciones, triggers y grants que puedan cambiar roles.
