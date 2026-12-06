BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog, pg_temp;

-- Comprueba las FK esperadas y rechaza reglas que modificarían filas dependientes.
DO $integridad$
DECLARE
  categoria regclass := 'public.categorias_agricolas'::regclass;
  hija regclass;
  clave smallint;
BEGIN
  SELECT attnum INTO STRICT clave FROM pg_catalog.pg_attribute
  WHERE attrelid = categoria AND attname = 'id_categoria' AND NOT attisdropped;

  FOREACH hija IN ARRAY ARRAY[
    'public.productos'::regclass, 'public.alternativas_aprovechamiento'::regclass
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_constraint c
      JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid
        AND c.conkey = ARRAY[a.attnum]
      WHERE c.contype = 'f' AND c.confrelid = categoria AND c.conrelid = hija
        AND c.confkey = ARRAY[clave] AND a.attname = 'id_categoria'
        AND c.convalidated AND NOT c.condeferrable AND c.confdeltype IN ('a', 'r')
    ) THEN
      RAISE EXCEPTION 'Falta una clave foránea protectora de categorías en %', hija;
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE contype = 'f' AND confrelid = categoria
      AND (confdeltype NOT IN ('a', 'r') OR condeferrable)
  ) THEN
    RAISE EXCEPTION 'Las referencias a categorías deben impedir el borrado de forma inmediata';
  END IF;
END;
$integridad$;

-- Autoriza primero y bloquea la fila frente a nuevas referencias concurrentes.
CREATE FUNCTION public.agro_admin_eliminar_categoria(p_id_categoria integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $eliminar$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;

  PERFORM 1 FROM public.categorias_agricolas c
  WHERE c.id_categoria = p_id_categoria
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La categoría ya no existe' USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (SELECT 1 FROM public.productos p WHERE p.id_categoria = p_id_categoria)
    OR EXISTS (SELECT 1 FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = p_id_categoria)
  THEN
    RAISE foreign_key_violation;
  END IF;

  DELETE FROM public.categorias_agricolas WHERE id_categoria = p_id_categoria;
EXCEPTION WHEN foreign_key_violation THEN
  RAISE EXCEPTION 'No se puede eliminar la categoría porque tiene dependencias'
    USING ERRCODE = '23503';
END;
$eliminar$;

-- Conserva el patrón de permisos de 04.2 y verifica el acceso efectivo.
ALTER FUNCTION public.agro_admin_eliminar_categoria(integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_eliminar_categoria(integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_admin_eliminar_categoria(integer) TO authenticated;

DO $permisos$
DECLARE
  f regprocedure := 'public.agro_admin_eliminar_categoria(integer)'::regprocedure;
BEGIN
  IF NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_roles r
      WHERE (
        (pg_catalog.pg_has_role('anon', r.oid, 'SET') OR pg_catalog.pg_has_role('service_role', r.oid, 'SET'))
        AND pg_catalog.has_function_privilege(r.oid, f, 'EXECUTE')
      ) OR (
        (pg_catalog.pg_has_role('anon', r.oid, 'SET') OR pg_catalog.pg_has_role('authenticated', r.oid, 'SET'))
        AND pg_catalog.has_table_privilege(r.oid, 'public.categorias_agricolas', 'DELETE')
      )
    ) OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc p
      CROSS JOIN LATERAL pg_catalog.aclexplode(p.proacl) a
      WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
        AND (a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
          OR (a.grantee = 'authenticated'::regrole::oid AND a.is_grantable))
    )
  THEN
    RAISE EXCEPTION 'Permisos incompatibles para la eliminación protegida de categorías';
  END IF;
END;
$permisos$;
COMMIT;
