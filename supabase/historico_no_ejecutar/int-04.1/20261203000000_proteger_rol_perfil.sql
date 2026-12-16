BEGIN;

-- Los clientes solo escriben datos personales mediante privilegios de columna.
REVOKE UPDATE ON public.usuarios FROM PUBLIC, anon, authenticated;
DO $$
DECLARE
  columnas text;
BEGIN
  SELECT string_agg(quote_ident(attname), ', ') INTO columnas
  FROM pg_catalog.pg_attribute
  WHERE attrelid = 'public.usuarios'::regclass AND attnum > 0 AND NOT attisdropped;

  EXECUTE format(
    'REVOKE UPDATE (%s) ON public.usuarios FROM PUBLIC, anon, authenticated', columnas
  );
END;
$$;
GRANT UPDATE (nombres, apellidos, nombre_empresa) ON public.usuarios TO authenticated;

-- La política de perfil controla la propiedad con independencia del tipo persistido.
ALTER POLICY usuarios_update_self ON public.usuarios TO authenticated
  USING (id_usuario = (SELECT auth.uid()))
  WITH CHECK (id_usuario = (SELECT auth.uid()));

CREATE POLICY usuarios_update_perfil_propio_guardia ON public.usuarios
  AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (id_usuario = (SELECT auth.uid()))
  WITH CHECK (id_usuario = (SELECT auth.uid()));

-- El tipo de destino es el único argumento. El UPDATE bloquea la fila y
-- vuelve a evaluar su tipo si otra transacción la modifica antes.
CREATE FUNCTION public.agro_cambiar_tipo_propio(p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  usuario uuid := auth.uid();
  destino integer;
  perfil public.usuarios%ROWTYPE;
BEGIN
  IF usuario IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada' USING ERRCODE = '42501';
  END IF;

  SELECT t.id_tipo_usuario INTO destino
  FROM public.tipos_usuario AS t
  WHERE (t.id_tipo_usuario, t.nombre_tipo) IN ((1, 'producer'), (2, 'buyer'))
    AND t.nombre_tipo = p_tipo;

  IF destino IS NULL OR private.is_assignable_role(destino) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Tipo de cuenta inválido' USING ERRCODE = '22023';
  END IF;

  UPDATE public.usuarios AS u
  SET id_tipo_usuario = destino
  WHERE u.id_usuario = usuario
    AND u.id_tipo_usuario IN (1, 2)
    AND private.is_assignable_role(u.id_tipo_usuario)
  RETURNING u.* INTO perfil;

  IF NOT FOUND OR perfil.id_tipo_usuario IS DISTINCT FROM destino THEN
    RAISE EXCEPTION 'Cambio de tipo de cuenta no autorizado' USING ERRCODE = '42501';
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'id_usuario', perfil.id_usuario,
    'nombres', perfil.nombres,
    'apellidos', perfil.apellidos,
    'correo_electronico', perfil.correo_electronico,
    'nombre_empresa', perfil.nombre_empresa,
    'tipos_usuario', pg_catalog.jsonb_build_object('nombre_tipo', p_tipo)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.agro_cambiar_tipo_propio(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_cambiar_tipo_propio(text) TO authenticated;

-- Aborta si el despliegue tiene permisos heredados o vías de acceso incompatibles.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class
    WHERE oid = 'public.usuarios'::regclass AND relrowsecurity
      AND NOT relforcerowsecurity AND relowner = current_user::regrole
  ) OR EXISTS (
    -- Una ACL predeterminada personalizada no debe abrir el EXECUTE a terceros.
    SELECT 1
    FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(p.proacl) AS permiso
    WHERE p.oid = 'public.agro_cambiar_tipo_propio(text)'::regprocedure
      AND permiso.privilege_type = 'EXECUTE'
      AND permiso.grantee NOT IN (p.proowner, 'authenticated'::regrole)
  ) OR pg_catalog.has_function_privilege(
    'service_role', 'public.agro_cambiar_tipo_propio(text)', 'EXECUTE'
  ) OR EXISTS (
    SELECT 1
    FROM pg_catalog.pg_roles AS cliente
    CROSS JOIN pg_catalog.pg_roles AS acceso
    WHERE cliente.rolname IN ('anon', 'authenticated')
      AND pg_catalog.pg_has_role(cliente.oid, acceso.oid, 'MEMBER')
      AND (
        acceso.rolbypassrls OR acceso.rolsuper
        OR pg_catalog.has_table_privilege(acceso.oid, 'public.usuarios', 'UPDATE')
        OR EXISTS (
          SELECT 1 FROM pg_catalog.pg_attribute AS a
          WHERE a.attrelid = 'public.usuarios'::regclass AND a.attnum > 0 AND NOT a.attisdropped
            AND (cliente.rolname = 'anon' OR a.attname NOT IN ('nombres', 'apellidos', 'nombre_empresa'))
            AND pg_catalog.has_column_privilege(acceso.oid, a.attrelid, a.attnum, 'UPDATE')
        )
        OR (cliente.rolname = 'anon' AND pg_catalog.has_function_privilege(
          acceso.oid, 'public.agro_cambiar_tipo_propio(text)', 'EXECUTE'
        ))
      )
  ) THEN
    RAISE EXCEPTION 'Propietario, RLS o permisos efectivos incompatibles con la protección del perfil';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
COMMIT;
