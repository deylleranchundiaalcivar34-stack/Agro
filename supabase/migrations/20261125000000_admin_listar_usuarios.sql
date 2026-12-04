-- Etapa 02: lectura administrativa; revisar propietario, privilegios y esquema antes de instalar.
-- La función usa el propietario de usuarios para evitar recursión de RLS; no modifica políticas.
BEGIN;
DO $$
BEGIN
  IF current_user <> (SELECT pg_catalog.pg_get_userbyid(c.relowner) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = 'usuarios') THEN
    RAISE EXCEPTION 'Ejecutar como propietario de public.usuarios tras revisar sus privilegios y RLS';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname IN ('usuarios', 'tipos_usuario') AND c.relforcerowsecurity) AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = current_user AND (rolbypassrls OR rolsuper)) THEN
    RAISE EXCEPTION 'FORCE RLS requiere revisar un propietario capaz de evitar RLS';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = 'tipos_usuario' AND (c.relowner = (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = current_user) OR EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = current_user AND rolbypassrls))) THEN
    RAISE EXCEPTION 'El propietario debe poder leer tipos_usuario sin recursión RLS';
  END IF;
END $$;

CREATE FUNCTION public.agro_admin_listar_usuarios(p_busqueda text DEFAULT '', p_rol text DEFAULT NULL, p_limite integer DEFAULT 25, p_desplazamiento integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE resultado jsonb;
BEGIN
  -- La identidad y el rol se comprueban en tablas del servidor, nunca en el cliente.
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE u.id_usuario = auth.uid() AND t.nombre_tipo = 'admin'
  ) THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF p_limite IS NULL OR p_limite < 1 OR p_limite > 100 OR p_desplazamiento IS NULL OR p_desplazamiento < 0 OR (p_rol IS NOT NULL AND p_rol NOT IN ('producer','buyer','admin')) OR pg_catalog.length(COALESCE(p_busqueda, '')) > 200 THEN
    RAISE EXCEPTION 'Parámetros inválidos' USING ERRCODE = '22023';
  END IF;
  -- Los contadores abarcan todos los resultados de búsqueda, antes del filtro de rol.
  WITH buscados AS (
    SELECT u.id_usuario, u.nombres, u.apellidos, u.correo_electronico, u.created_at, t.nombre_tipo AS rol
    FROM public.usuarios u JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE t.nombre_tipo IN ('producer','buyer','admin')
      AND pg_catalog.strpos(pg_catalog.lower(pg_catalog.concat_ws(' ', u.nombres, u.apellidos, u.correo_electronico)), pg_catalog.lower(pg_catalog.btrim(COALESCE(p_busqueda, '')))) > 0
  ), filtrados AS (SELECT * FROM buscados WHERE p_rol IS NULL OR rol = p_rol),
  pagina AS (SELECT * FROM filtrados ORDER BY created_at DESC NULLS LAST, id_usuario DESC LIMIT p_limite OFFSET p_desplazamiento)
  SELECT pg_catalog.jsonb_build_object(
    'total', (SELECT pg_catalog.count(*) FROM filtrados),
    'contadores', (SELECT pg_catalog.jsonb_build_object('producer', pg_catalog.count(*) FILTER (WHERE rol = 'producer'), 'buyer', pg_catalog.count(*) FILTER (WHERE rol = 'buyer'), 'admin', pg_catalog.count(*) FILTER (WHERE rol = 'admin')) FROM buscados),
    'usuarios', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id_usuario, 'nombres', nombres, 'apellidos', apellidos, 'correo', correo_electronico, 'rol', rol, 'fecha_registro', created_at) ORDER BY created_at DESC NULLS LAST, id_usuario DESC) FROM pagina), '[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END $$;

-- Sin ejecución pública ni anónima; el control interno también protege llamadas directas.
REVOKE ALL ON FUNCTION public.agro_admin_listar_usuarios(text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_admin_listar_usuarios(text,text,integer,integer) TO authenticated;
COMMIT;
