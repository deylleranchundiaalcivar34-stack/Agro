-- Lectura administrativa de categorías; requiere revisión antes de instalarse.
BEGIN;
DO $$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Instalar como postgres tras revisar esquema y privilegios';
  END IF;
END $$;

-- Se limita la resolución implícita a objetos del sistema y al esquema temporal.
CREATE FUNCTION public.agro_admin_listar_categorias(p_busqueda text DEFAULT '')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE resultado jsonb;
BEGIN
  -- Solo una identidad autenticada con rol administrativo puede consultar los conteos.
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF p_busqueda IS NULL OR pg_catalog.length(p_busqueda) > 200 THEN
    RAISE EXCEPTION 'Parámetros inválidos' USING ERRCODE = '22023';
  END IF;
  -- Los conteos son independientes y abarcan todos los estados y fases de productos.
  WITH categorias AS (
    SELECT c.id_categoria, c.nombre_categoria,
      (SELECT pg_catalog.count(*) FROM public.productos p WHERE p.id_categoria = c.id_categoria) AS productos,
      (SELECT pg_catalog.count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria) AS recomendaciones
    FROM public.categorias_agricolas c
  ), buscadas AS (
    SELECT * FROM categorias c
    WHERE pg_catalog.strpos(pg_catalog.lower(c.nombre_categoria), pg_catalog.lower(pg_catalog.btrim(p_busqueda))) > 0
  )
  SELECT pg_catalog.jsonb_build_object(
    'contadores', (SELECT pg_catalog.jsonb_build_object(
      'total', pg_catalog.count(*),
      'con_productos', pg_catalog.count(*) FILTER (WHERE productos > 0),
      'sin_productos', pg_catalog.count(*) FILTER (WHERE productos = 0)
    ) FROM categorias),
    'categorias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id', c.id_categoria, 'nombre', c.nombre_categoria,
      'productos', c.productos, 'recomendaciones', c.recomendaciones
    ) ORDER BY c.nombre_categoria, c.id_categoria) FROM buscadas c), '[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END $$;

-- Las concesiones predeterminadas no deben permitir ejecución pública ni de otros roles de API.
ALTER FUNCTION public.agro_admin_listar_categorias(text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_listar_categorias(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_admin_listar_categorias(text) TO authenticated;

-- Detecta concesiones predeterminadas adicionales o permisos efectivos heredados.
DO $$
DECLARE f oid := pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)');
BEGIN
  IF pg_catalog.has_function_privilege('anon', f, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', f, 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
       WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
         AND a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
     ) THEN
    RAISE EXCEPTION 'Privilegios EXECUTE inesperados: revisar concesiones predeterminadas y roles';
  END IF;
END $$;
COMMIT;
