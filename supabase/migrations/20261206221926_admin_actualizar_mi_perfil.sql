-- Edición de los datos básicos de la cuenta administrativa autenticada.
BEGIN;

CREATE FUNCTION private.agro_admin_actualizar_mi_perfil(
  p_nombres text,
  p_apellidos text,
  p_avatar_url text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $perfil$
DECLARE
  usuario_id uuid := auth.uid();
  espacios CONSTANT text :=
    U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000';
  nombres_guardados text := pg_catalog.btrim(p_nombres, espacios);
  apellidos_guardados text := pg_catalog.btrim(p_apellidos, espacios);
  foto_guardada text := pg_catalog.btrim(p_avatar_url, espacios);
  correo_guardado text;
  empresa_guardada text;
BEGIN
  IF usuario_id IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;

  IF nombres_guardados IS NULL OR nombres_guardados = ''
     OR apellidos_guardados IS NULL OR apellidos_guardados = ''
     OR pg_catalog.length(nombres_guardados || ' ' || apellidos_guardados) > 80 THEN
    RAISE EXCEPTION 'Nombres y apellidos inválidos' USING ERRCODE = '22023';
  END IF;

  IF foto_guardada IS NOT NULL AND
     (pg_catalog.length(foto_guardada) > 2048 OR
      foto_guardada !~ '^https://[^[:space:]/?#]+([/?#][^[:space:]]*)?$') THEN
    RAISE EXCEPTION 'La foto requiere una dirección HTTPS válida' USING ERRCODE = '22023';
  END IF;

  UPDATE public.usuarios AS u
  SET nombres = nombres_guardados, apellidos = apellidos_guardados
  WHERE u.id_usuario = usuario_id
  RETURNING u.nombres, u.apellidos, u.correo_electronico, u.nombre_empresa
  INTO nombres_guardados, apellidos_guardados, correo_guardado, empresa_guardada;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El perfil de la cuenta no existe' USING ERRCODE = 'P0002';
  END IF;

  -- La fila de la cuenta ya está bloqueada. Revalida el rol si cambió
  -- mientras se esperaba el UPDATE.
  IF private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;

  IF foto_guardada IS NOT NULL THEN
    INSERT INTO public.perfiles_contacto_publicos (id_usuario, nombre_publico, avatar_url)
    VALUES (usuario_id, nombres_guardados || ' ' || apellidos_guardados, foto_guardada)
    ON CONFLICT (id_usuario) DO UPDATE
    SET avatar_url = EXCLUDED.avatar_url, updated_at = pg_catalog.now()
    RETURNING avatar_url INTO foto_guardada;
  ELSE
    SELECT p.avatar_url INTO foto_guardada
    FROM public.perfiles_contacto_publicos AS p
    WHERE p.id_usuario = usuario_id;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'id_usuario', usuario_id,
    'nombres', nombres_guardados,
    'apellidos', apellidos_guardados,
    'correo_electronico', correo_guardado,
    'nombre_empresa', empresa_guardada,
    'avatar_url', foto_guardada,
    'tipos_usuario', pg_catalog.jsonb_build_object('nombre_tipo', 'admin')
  );
END;
$perfil$;

-- La API pública delega la operación restringida en el esquema privado.
CREATE FUNCTION public.agro_admin_actualizar_mi_perfil(
  p_nombres text,
  p_apellidos text,
  p_avatar_url text
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $perfil$
  SELECT private.agro_admin_actualizar_mi_perfil(p_nombres, p_apellidos, p_avatar_url);
$perfil$;

ALTER FUNCTION private.agro_admin_actualizar_mi_perfil(text, text, text) OWNER TO postgres;
ALTER FUNCTION public.agro_admin_actualizar_mi_perfil(text, text, text) OWNER TO postgres;

REVOKE ALL ON FUNCTION
  private.agro_admin_actualizar_mi_perfil(text, text, text),
  public.agro_admin_actualizar_mi_perfil(text, text, text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  private.agro_admin_actualizar_mi_perfil(text, text, text),
  public.agro_admin_actualizar_mi_perfil(text, text, text)
TO authenticated;

COMMIT;
