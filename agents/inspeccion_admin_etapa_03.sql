-- Inspección de solo lectura; ejecutar únicamente con autorización en el destino.
SELECT current_user, session_user, pg_catalog.version();
SELECT rolname, rolbypassrls, rolsuper FROM pg_catalog.pg_roles WHERE rolname IN ('postgres','anon','authenticated');

-- Revisar la firma existente, el guardián y la RPC de referencia.
SELECT n.nspname, p.oid::regprocedure AS rutina, pg_catalog.pg_get_userbyid(p.proowner) AS propietario,
       p.prosecdef, p.proconfig, p.proacl, pg_catalog.pg_get_functiondef(p.oid) AS definicion
FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace
WHERE (n.nspname='public' AND p.proname IN ('agro_admin_listar_productos','agro_admin_listar_usuarios'))
   OR (n.nspname='private' AND p.proname='has_role')
   OR (n.nspname='auth' AND p.proname='uid');

-- Confirmar tipos, columnas y políticas existentes sin modificarlas.
SELECT table_name, column_name, data_type, is_nullable FROM information_schema.columns
WHERE table_schema='public' AND table_name IN ('productos','usuarios','categorias_agricolas','fases_comercializacion','fotografias_producto','alternativas_aprovechamiento') ORDER BY table_name, ordinal_position;
SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check FROM pg_catalog.pg_policies
WHERE schemaname='public' AND tablename IN ('productos','usuarios','categorias_agricolas','fases_comercializacion','fotografias_producto','alternativas_aprovechamiento');
SELECT id_fase, nombre_fase FROM public.fases_comercializacion ORDER BY id_fase;

-- Después de instalar: revisar propiedad, SECURITY DEFINER, search_path y ACL.
SELECT pg_catalog.to_regprocedure('public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer)') AS firma;
