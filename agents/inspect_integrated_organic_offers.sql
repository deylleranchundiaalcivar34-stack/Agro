-- Solo lectura de metadatos: no llama RPC, no lee registros personales ni altera permisos.
-- Comprueba las firmas requeridas por las dos migraciones y sus permisos efectivos.
WITH firmas(firma) AS (
  VALUES ('public.agro_ofrecer_organico(uuid,boolean)'),
    ('public.agro_listar_ofertas_organicas()'),
    ('private.can_view_product(uuid)'),
    ('private.can_view_organic_offer(uuid)'),
    ('private.is_organic_chat_participant(uuid)'),
    ('private.can_read_organic_chat_product(uuid)')
)
SELECT f.firma, p.oid IS NOT NULL AS existe,
  pg_get_function_result(p.oid) AS resultado, p.prosecdef AS security_definer,
  pg_get_userbyid(p.proowner) AS propietario,
  CASE WHEN p.oid IS NOT NULL THEN has_function_privilege('authenticated', p.oid, 'EXECUTE') END AS authenticated_execute,
  CASE WHEN p.oid IS NOT NULL THEN has_function_privilege('anon', p.oid, 'EXECUTE') END AS anon_execute
FROM firmas f LEFT JOIN pg_proc p ON p.oid = to_regprocedure(f.firma)
ORDER BY f.firma;

-- Permite contrastar autorizacion, filtros, firma y proteccion de escrituras con el codigo local.
SELECT n.nspname AS esquema, p.proname AS funcion,
  pg_get_function_identity_arguments(p.oid) AS argumentos,
  pg_get_functiondef(p.oid) AS definicion
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE (n.nspname = 'public' AND p.proname IN (
    'agro_listar_ofertas_organicas', 'agro_ofrecer_organico', 'agro_validar_oferta_organica'))
  OR (n.nspname = 'private' AND p.proname IN (
    'can_view_product', 'has_role', 'can_view_organic_offer',
    'is_organic_chat_participant', 'can_read_organic_chat_product'))
ORDER BY n.nspname, p.proname, p.oid;

-- Revisa todas las politicas relevantes; una politica permisiva adicional tambien afecta el acceso.
SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname = 'public' AND tablename IN ('productos', 'chats_negociacion', 'mensajes')
ORDER BY tablename, policyname;

-- Confirma RLS activo y privilegios de tabla, sin depender de datos concretos del usuario.
SELECT c.relname AS tabla, c.relrowsecurity AS rls_activo,
  has_table_privilege('authenticated', c.oid, 'SELECT') AS authenticated_select,
  has_table_privilege('authenticated', c.oid, 'INSERT') AS authenticated_insert
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relname IN ('productos', 'chats_negociacion', 'mensajes');

-- Una bandera ausente confirma que falta al menos la parte base de ofertas organicas.
SELECT table_name, column_name, data_type, column_default, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name = 'productos'
  AND column_name IN ('oferta_organica_activa', 'estado_publicacion', 'unidad_medida')
ORDER BY column_name;
