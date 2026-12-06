BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog, pg_temp;

-- El catálogo administrativo es de solo lectura hasta pasar por la escritura autorizada.
CREATE FUNCTION public.agro_admin_listar_referencias(
  p_busqueda text DEFAULT '',
  p_id_categoria integer DEFAULT NULL,
  p_estado text DEFAULT NULL,
  p_descendente boolean DEFAULT false,
  p_desplazamiento integer DEFAULT 0
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $listado$
DECLARE
  busqueda text;
  resultado jsonb;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF p_busqueda IS NULL OR char_length(p_busqueda) > 120
    OR (p_estado IS NOT NULL AND p_estado NOT IN ('pendiente', 'aprobado', 'rechazado'))
    OR p_descendente IS NULL OR p_desplazamiento IS NULL OR p_desplazamiento < 0
  THEN
    RAISE EXCEPTION 'Filtros inválidos' USING ERRCODE = '22023';
  END IF;

  busqueda := public.agro_normalizar_nombre_referencia(p_busqueda);
  WITH coincidencias AS MATERIALIZED (
    SELECT p.*, p.xmin::text AS version
    FROM public.productos_referencia p
    WHERE (p_id_categoria IS NULL OR p.id_categoria = p_id_categoria)
      AND (p_estado IS NULL OR p.estado = p_estado)
      AND (busqueda = '' OR p.clave_busqueda LIKE '%' || busqueda || '%'
        OR EXISTS (
          SELECT 1 FROM public.alias_producto_referencia a
          WHERE a.id_producto_referencia = p.id AND a.clave_busqueda LIKE '%' || busqueda || '%'
        ))
  ), pagina AS (
    SELECT p.*, row_number() OVER (ORDER BY
      CASE WHEN NOT p_descendente THEN p.clave_busqueda END,
      CASE WHEN p_descendente THEN p.clave_busqueda END DESC, p.id
    ) AS posicion
    FROM coincidencias p
    ORDER BY posicion
    LIMIT 25 OFFSET p_desplazamiento
  )
  SELECT jsonb_build_object(
    'total', (SELECT count(*) FROM coincidencias),
    'categorias', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('id', c.id_categoria, 'nombre', c.nombre_categoria)
        ORDER BY c.nombre_categoria, c.id_categoria)
      FROM public.categorias_agricolas c
    ), '[]'::jsonb),
    'referencias', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'version', p.version, 'nombre', p.nombre, 'id_categoria', p.id_categoria,
        'variedad', p.variedad, 'nombre_cientifico', p.nombre_cientifico,
        'fuente', p.fuente, 'fuente_url', p.fuente_url, 'nombre_en_fuente', p.nombre_en_fuente,
        'estado', p.estado,
        'alias', COALESCE((
          SELECT jsonb_agg(jsonb_build_object(
            'nombre', a.nombre, 'fuente', a.fuente,
            'fuente_url', a.fuente_url, 'nombre_en_fuente', a.nombre_en_fuente
          ) ORDER BY a.clave_busqueda)
          FROM public.alias_producto_referencia a WHERE a.id_producto_referencia = p.id
        ), '[]'::jsonb)
      ) ORDER BY p.posicion) FROM pagina p
    ), '[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$listado$;

-- Una transacción guarda la referencia y su conjunto de alias. El FK y las
-- restricciones de normalización existentes siguen siendo la autoridad.
CREATE FUNCTION public.agro_admin_guardar_referencia(
  p_referencia jsonb, p_id_referencia bigint DEFAULT NULL, p_version text DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $guardar$
DECLARE
  id_guardado bigint;
  version_actual text;
  v_nombre text := btrim(p_referencia->>'nombre');
  v_fuente text := btrim(p_referencia->>'fuente');
  v_fuente_url text := NULLIF(btrim(p_referencia->>'fuente_url'), '');
  v_nombre_en_fuente text := NULLIF(btrim(p_referencia->>'nombre_en_fuente'), '');
  v_variedad text := NULLIF(btrim(p_referencia->>'variedad'), '');
  v_nombre_cientifico text := NULLIF(btrim(p_referencia->>'nombre_cientifico'), '');
  v_estado text := p_referencia->>'estado';
  v_id_categoria integer;
  alias_recibidos jsonb := p_referencia->'alias';
  pattern_url constant text := '^https?://[^[:space:]/?#]+([/?#][^[:space:]]*)?$';
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(p_referencia) IS DISTINCT FROM 'object'
    OR jsonb_typeof(p_referencia->'id_categoria') IS DISTINCT FROM 'number'
    OR jsonb_typeof(alias_recibidos) IS DISTINCT FROM 'array'
    OR EXISTS (
      SELECT 1 FROM unnest(ARRAY['nombre', 'fuente', 'fuente_url', 'nombre_en_fuente',
        'variedad', 'nombre_cientifico', 'estado']) AS t(campo)
      WHERE jsonb_typeof(p_referencia->t.campo) NOT IN ('string', 'null')
    )
    OR char_length(v_nombre) NOT BETWEEN 3 AND 120 OR v_nombre IS NULL
    OR char_length(public.agro_normalizar_nombre_referencia(v_nombre)) < 3
    OR char_length(v_fuente) NOT BETWEEN 1 AND 200 OR v_fuente IS NULL
    OR v_fuente !~ '[^[:space:]]'
    OR char_length(v_fuente_url) > 2048 OR v_fuente_url !~* pattern_url
    OR char_length(v_nombre_en_fuente) > 200 OR char_length(v_variedad) > 120
    OR char_length(v_nombre_cientifico) > 120
    OR v_estado IS NULL OR v_estado NOT IN ('pendiente', 'aprobado', 'rechazado')
  THEN
    RAISE EXCEPTION 'Datos de referencia inválidos' USING ERRCODE = '22023';
  END IF;
  IF (p_referencia->>'id_categoria') !~ '^[1-9][0-9]{0,9}$'
    OR (p_referencia->>'id_categoria')::numeric > 2147483647 THEN
    RAISE EXCEPTION 'Categoría de referencia inválida' USING ERRCODE = '22023';
  END IF;
  v_id_categoria := (p_referencia->>'id_categoria')::integer;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(alias_recibidos) a(elemento)
    WHERE jsonb_typeof(elemento) IS DISTINCT FROM 'object'
      OR EXISTS (
        SELECT 1 FROM unnest(ARRAY['nombre', 'fuente', 'fuente_url', 'nombre_en_fuente']) AS t(campo)
        WHERE jsonb_typeof(elemento->t.campo) NOT IN ('string', 'null')
      )
      OR elemento->>'nombre' IS NULL OR char_length(btrim(elemento->>'nombre')) NOT BETWEEN 3 AND 120
      OR char_length(public.agro_normalizar_nombre_referencia(elemento->>'nombre')) < 3
      OR elemento->>'fuente' IS NULL OR elemento->>'fuente' !~ '[^[:space:]]' OR char_length(btrim(elemento->>'fuente')) NOT BETWEEN 1 AND 200
      OR char_length(btrim(elemento->>'fuente_url')) > 2048
      OR NULLIF(btrim(elemento->>'fuente_url'), '') !~* pattern_url
      OR char_length(btrim(elemento->>'nombre_en_fuente')) > 200
  ) THEN
    RAISE EXCEPTION 'Datos de sinónimos inválidos' USING ERRCODE = '22023';
  END IF;

  IF p_id_referencia IS NULL THEN
    INSERT INTO public.productos_referencia
      (nombre, id_categoria, variedad, nombre_cientifico, fuente, fuente_url, nombre_en_fuente, estado)
    VALUES (v_nombre, v_id_categoria, v_variedad, v_nombre_cientifico, v_fuente, v_fuente_url, v_nombre_en_fuente, v_estado)
    RETURNING id INTO id_guardado;
  ELSE
    SELECT p.xmin::text INTO version_actual
    FROM public.productos_referencia p WHERE p.id = p_id_referencia FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La referencia ya no existe' USING ERRCODE = 'P0002';
    END IF;
    IF p_version IS DISTINCT FROM version_actual THEN
      RAISE EXCEPTION 'La referencia cambió. Vuelve a cargarla antes de editar.' USING ERRCODE = '40001';
    END IF;
    UPDATE public.productos_referencia p SET
      nombre = v_nombre, id_categoria = v_id_categoria, variedad = v_variedad,
      nombre_cientifico = v_nombre_cientifico, fuente = v_fuente, fuente_url = v_fuente_url,
      nombre_en_fuente = v_nombre_en_fuente, estado = v_estado
    WHERE p.id = p_id_referencia RETURNING p.id INTO id_guardado;
    DELETE FROM public.alias_producto_referencia WHERE id_producto_referencia = id_guardado;
  END IF;

  INSERT INTO public.alias_producto_referencia
    (id_producto_referencia, nombre, fuente, fuente_url, nombre_en_fuente)
  SELECT id_guardado, btrim(a.nombre), btrim(a.fuente),
    NULLIF(btrim(a.fuente_url), ''), NULLIF(btrim(a.nombre_en_fuente), '')
  FROM jsonb_to_recordset(alias_recibidos) AS a(nombre text, fuente text, fuente_url text, nombre_en_fuente text);
  RETURN id_guardado;
END;
$guardar$;


CREATE OR REPLACE FUNCTION public.agro_admin_listar_categorias(p_busqueda text DEFAULT '')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $listado$
DECLARE
  resultado jsonb;
  busqueda text;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF p_busqueda IS NULL OR pg_catalog.length(p_busqueda) > 200 THEN
    RAISE EXCEPTION 'Parámetros inválidos' USING ERRCODE = '22023';
  END IF;

  -- NFD separa los diacríticos de las letras latinas y evita depender de la extensión unaccent.
  busqueda := pg_catalog.regexp_replace(
    pg_catalog.normalize(pg_catalog.lower(pg_catalog.btrim(p_busqueda,
      U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000')), 'NFD') COLLATE pg_catalog."C",
    U&'[\0300-\036F]', '', 'g');

  WITH categorias AS (
    SELECT c.id_categoria, c.nombre_categoria,
      (SELECT pg_catalog.count(*) FROM public.productos p WHERE p.id_categoria = c.id_categoria) AS productos,
      (SELECT pg_catalog.count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria) AS recomendaciones,
      (SELECT pg_catalog.count(*) FROM public.productos_referencia p WHERE p.id_categoria = c.id_categoria) AS referencias
    FROM public.categorias_agricolas c
  ), buscadas AS (
    SELECT * FROM categorias c
    WHERE pg_catalog.strpos(
      pg_catalog.regexp_replace(pg_catalog.normalize(pg_catalog.lower(c.nombre_categoria), 'NFD') COLLATE pg_catalog."C",
        U&'[\0300-\036F]', '', 'g'), busqueda) > 0
  )
  SELECT pg_catalog.jsonb_build_object(
    'contadores', (SELECT pg_catalog.jsonb_build_object(
      'total', pg_catalog.count(*),
      'con_productos', pg_catalog.count(*) FILTER (WHERE productos > 0),
      'sin_productos', pg_catalog.count(*) FILTER (WHERE productos = 0)
    ) FROM categorias),
    'categorias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id', c.id_categoria, 'nombre', c.nombre_categoria,
      'productos', c.productos, 'recomendaciones', c.recomendaciones, 'referencias', c.referencias
    ) ORDER BY c.nombre_categoria, c.id_categoria) FROM buscadas c), '[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$listado$;
CREATE OR REPLACE FUNCTION public.agro_admin_eliminar_categoria(p_id_categoria integer)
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
    OR EXISTS (SELECT 1 FROM public.productos_referencia p WHERE p.id_categoria = p_id_categoria)
  THEN
    RAISE foreign_key_violation;
  END IF;

  DELETE FROM public.categorias_agricolas WHERE id_categoria = p_id_categoria;
EXCEPTION WHEN foreign_key_violation THEN
  RAISE EXCEPTION 'No se puede eliminar la categoría porque tiene dependencias'
    USING ERRCODE = '23503';
END;
$eliminar$;


ALTER FUNCTION public.agro_admin_listar_referencias(text, integer, text, boolean, integer) OWNER TO postgres;
ALTER FUNCTION public.agro_admin_guardar_referencia(jsonb, bigint, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_listar_referencias(text, integer, text, boolean, integer),
  public.agro_admin_guardar_referencia(jsonb, bigint, text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_admin_listar_referencias(text, integer, text, boolean, integer),
  public.agro_admin_guardar_referencia(jsonb, bigint, text)
  TO authenticated;

DO $permisos$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.agro_admin_listar_referencias(text, integer, text, boolean, integer)'::regprocedure,
    'public.agro_admin_guardar_referencia(jsonb, bigint, text)'::regprocedure,
    'public.agro_admin_listar_categorias(text)'::regprocedure,
    'public.agro_admin_eliminar_categoria(integer)'::regprocedure
  ] LOOP
    IF NOT has_function_privilege('authenticated', f, 'EXECUTE')
      OR has_function_privilege('anon', f, 'EXECUTE')
      OR has_function_privilege('service_role', f, 'EXECUTE')
      OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_proc p
        CROSS JOIN LATERAL pg_catalog.aclexplode(p.proacl) a
        WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
          AND (a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
            OR (a.grantee = 'authenticated'::regrole::oid AND a.is_grantable))
      )
    THEN
      RAISE EXCEPTION 'Privilegios administrativos inesperados en %', f;
    END IF;
  END LOOP;
END;
$permisos$;

COMMIT;
