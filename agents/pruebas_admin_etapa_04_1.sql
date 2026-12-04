-- Ejecutar manualmente como postgres en un entorno de pruebas y en una sola sesión.
-- Requiere que la firma no exista; CREATE FUNCTION fallará si ya está instalada.
-- Los claims locales son simulados: no prueban JWT reales ni el acceso por API.
-- Ante cualquier error, ejecutar ROLLBACK y comprobar el cierre de la transacción.
BEGIN;
-- Una instantánea estable evita que cambios concurrentes alteren las comparaciones.
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- La siguiente sección es una copia de la migración, sin su transacción exterior.
-- Lectura administrativa de categorías; requiere revisión antes de instalarse.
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

-- Comprueba propietario, configuración y concesiones explícitas y efectivas.
DO $prueba$
DECLARE f oid := pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)');
BEGIN
  IF f IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid = f AND p.proowner = 'postgres'::regrole AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=pg_catalog, pg_temp']
  ) THEN RAISE EXCEPTION 'Propietario, SECURITY DEFINER o search_path incorrectos'; END IF;
  IF NOT pg_catalog.has_schema_privilege('authenticated', 'public', 'USAGE')
     OR NOT pg_catalog.has_schema_privilege('anon', 'public', 'USAGE') THEN
    RAISE EXCEPTION 'Falta USAGE de public: no se puede aislar la prueba de EXECUTE';
  END IF;
  IF NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', f, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', f, 'EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
       WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
         AND a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
     ) THEN RAISE EXCEPTION 'Concesiones EXECUTE inesperadas'; END IF;
END $prueba$;

-- Selecciona identidades por rol sin exponer sus UUID en los resultados.
DO $prueba$
DECLARE tipo text; identidad text; identificador integer;
BEGIN
  FOREACH tipo IN ARRAY ARRAY['admin', 'buyer', 'producer'] LOOP
    identificador := CASE tipo WHEN 'admin' THEN 3 WHEN 'buyer' THEN 2 ELSE 1 END;
    SELECT u.id_usuario::text INTO identidad FROM public.usuarios u
    WHERE u.id_tipo_usuario = identificador ORDER BY u.id_usuario LIMIT 1;
    IF identidad IS NULL THEN RAISE EXCEPTION 'No existe una identidad para el rol %', tipo; END IF;
    PERFORM pg_catalog.set_config('agro.test.' || tipo, identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claims', pg_catalog.json_build_object('sub', identidad, 'role', 'authenticated')::text, true);
    IF auth.uid()::text IS DISTINCT FROM identidad OR private.has_role(tipo) IS NOT TRUE THEN
      RAISE EXCEPTION 'La identidad seleccionada no corresponde al rol %', tipo;
    END IF;
    IF tipo <> 'admin' AND private.has_role('admin') IS TRUE THEN
      RAISE EXCEPTION 'La identidad % también tiene rol administrativo', tipo;
    END IF;
  END LOOP;
END $prueba$;

-- Calcula una referencia independiente con los datos visibles para postgres en esta transacción.
DO $prueba$
DECLARE esperado jsonb;
BEGIN
  SELECT pg_catalog.jsonb_build_object(
    'contadores', pg_catalog.jsonb_build_object(
      'total', pg_catalog.count(*),
      'con_productos', pg_catalog.count(*) FILTER (WHERE EXISTS (SELECT 1 FROM public.productos p WHERE p.id_categoria = c.id_categoria)),
      'sin_productos', pg_catalog.count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM public.productos p WHERE p.id_categoria = c.id_categoria))
    ),
    'categorias', COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id', c.id_categoria, 'nombre', c.nombre_categoria,
      'productos', (SELECT pg_catalog.count(*) FROM public.productos p WHERE p.id_categoria = c.id_categoria),
      'recomendaciones', (SELECT pg_catalog.count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria)
    ) ORDER BY c.nombre_categoria, c.id_categoria), '[]'::jsonb)
  ) INTO esperado FROM public.categorias_agricolas c;
  PERFORM pg_catalog.set_config('agro.test.esperado', esperado::text, true);
END $prueba$;

-- Valida los controles de autorización con authenticated y claims simulados.
SET LOCAL ROLE authenticated;
DO $prueba$
DECLARE tipo text; identidad text; rechazado boolean; mensaje text; resultado jsonb;
BEGIN
  FOREACH tipo IN ARRAY ARRAY['buyer', 'producer', 'sin_identidad'] LOOP
    identidad := CASE WHEN tipo = 'sin_identidad' THEN '' ELSE pg_catalog.current_setting('agro.test.' || tipo) END;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claims', CASE WHEN identidad = '' THEN '{}' ELSE pg_catalog.json_build_object('sub', identidad, 'role', 'authenticated')::text END, true);
    rechazado := false;
    BEGIN
      PERFORM public.agro_admin_listar_categorias();
    EXCEPTION WHEN SQLSTATE '42501' THEN
      GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
      IF mensaje <> 'Acceso administrativo requerido' THEN RAISE; END IF;
      rechazado := true;
    END;
    IF NOT rechazado THEN RAISE EXCEPTION 'Acceso inesperado: %', tipo; END IF;
    RAISE NOTICE 'Denegación administrativa esperada: %', tipo;
  END LOOP;
  identidad := pg_catalog.current_setting('agro.test.admin');
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
  PERFORM pg_catalog.set_config('request.jwt.claims', pg_catalog.json_build_object('sub', identidad, 'role', 'authenticated')::text, true);
  resultado := public.agro_admin_listar_categorias();
  IF pg_catalog.jsonb_typeof(resultado) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'El administrador no recibió un objeto JSON';
  END IF;
END $prueba$;

-- Contrasta el contrato completo, los conteos y el orden con la referencia independiente.
DO $prueba$
DECLARE esperado jsonb := pg_catalog.current_setting('agro.test.esperado')::jsonb;
  resultado jsonb; filtrado jsonb; busqueda text; candidato text; caso text;
  rechazado boolean; mensaje text;
BEGIN
  resultado := public.agro_admin_listar_categorias('');
  IF pg_catalog.jsonb_typeof(resultado->'contadores') IS DISTINCT FROM 'object'
     OR pg_catalog.jsonb_typeof(resultado->'categorias') IS DISTINCT FROM 'array'
     OR resultado IS DISTINCT FROM esperado THEN
    RAISE EXCEPTION 'Contrato, identificadores, nombres, conteos u orden incorrectos';
  END IF;
  IF pg_catalog.jsonb_array_length(esperado->'categorias') = 0 THEN
    RAISE NOTICE 'SIN DATOS: no se pueden comparar categorías individuales ni búsquedas con coincidencia';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e WHERE (e->>'productos')::bigint > 0) THEN
    RAISE NOTICE 'SIN DATOS: no hay categorías con productos para comprobar conteos positivos';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e WHERE (e->>'productos')::bigint = 0) THEN
    RAISE NOTICE 'SIN DATOS: no hay categorías sin productos para comprobar ese contador';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e WHERE (e->>'recomendaciones')::bigint > 0) THEN
    RAISE NOTICE 'SIN DATOS: no hay recomendaciones específicas para comprobar conteos positivos';
  END IF;

  -- Selecciona búsquedas representativas de los nombres existentes y una sin coincidencias.
  SELECT pg_catalog.btrim(e->>'nombre') INTO busqueda
  FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e
  WHERE pg_catalog.btrim(e->>'nombre') <> '' ORDER BY e->>'nombre', (e->>'id')::integer LIMIT 1;
  SELECT pg_catalog.md5(g::text) INTO candidato FROM pg_catalog.generate_series(1, 100) g
  WHERE NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e
                    WHERE pg_catalog.strpos(pg_catalog.lower(e->>'nombre'), pg_catalog.md5(g::text)) > 0)
  ORDER BY g LIMIT 1;
  FOREACH caso IN ARRAY ARRAY['vacia', 'nombre', 'espacios', 'mayusculas', 'sin_coincidencias'] LOOP
    IF caso = 'vacia' THEN
      busqueda := '';
    ELSIF caso = 'sin_coincidencias' THEN
      busqueda := candidato;
    ELSIF caso = 'mayusculas' THEN
      SELECT pg_catalog.btrim(e->>'nombre') INTO busqueda
      FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e
      WHERE pg_catalog.btrim(e->>'nombre') <> ''
        AND pg_catalog.upper(pg_catalog.btrim(e->>'nombre')) <> pg_catalog.lower(pg_catalog.btrim(e->>'nombre'))
      ORDER BY e->>'nombre', (e->>'id')::integer LIMIT 1;
      -- Cambia efectivamente las mayúsculas/minúsculas del nombre seleccionado.
      IF busqueda IS NOT NULL THEN
        busqueda := CASE WHEN busqueda = pg_catalog.upper(busqueda)
                         THEN pg_catalog.lower(busqueda) ELSE pg_catalog.upper(busqueda) END;
      END IF;
    ELSE
      SELECT pg_catalog.btrim(e->>'nombre') INTO busqueda
      FROM pg_catalog.jsonb_array_elements(esperado->'categorias') e
      WHERE pg_catalog.btrim(e->>'nombre') <> '' ORDER BY e->>'nombre', (e->>'id')::integer LIMIT 1;
      IF caso = 'espacios' AND busqueda IS NOT NULL THEN busqueda := '  ' || busqueda || '  '; END IF;
    END IF;
    IF busqueda IS NULL OR pg_catalog.length(busqueda) > 200 THEN
      RAISE NOTICE 'SIN DATOS: búsqueda representativa no disponible para %', caso;
      CONTINUE;
    END IF;
    SELECT COALESCE(pg_catalog.jsonb_agg(e.value ORDER BY e.ordinality), '[]'::jsonb) INTO filtrado
    FROM pg_catalog.jsonb_array_elements(esperado->'categorias') WITH ORDINALITY e(value, ordinality)
    WHERE pg_catalog.strpos(pg_catalog.lower(e.value->>'nombre'), pg_catalog.lower(pg_catalog.btrim(busqueda))) > 0;
    resultado := public.agro_admin_listar_categorias(busqueda);
    IF resultado->'contadores' IS DISTINCT FROM esperado->'contadores'
       OR resultado->'categorias' IS DISTINCT FROM filtrado THEN
      RAISE EXCEPTION 'Búsqueda o contadores incorrectos: %', caso;
    END IF;
    IF caso = 'sin_coincidencias' AND pg_catalog.jsonb_array_length(filtrado) <> 0 THEN
      RAISE EXCEPTION 'La búsqueda sin coincidencias devolvió resultados';
    END IF;
    RAISE NOTICE 'Búsqueda comprobada: %', caso;
  END LOOP;

  -- Distingue la validación de parámetros de otros posibles errores 22023.
  FOREACH caso IN ARRAY ARRAY['null', 'larga'] LOOP
    rechazado := false;
    BEGIN
      IF caso = 'null' THEN PERFORM public.agro_admin_listar_categorias(NULL);
      ELSE PERFORM public.agro_admin_listar_categorias(pg_catalog.repeat('x', 201)); END IF;
    EXCEPTION WHEN SQLSTATE '22023' THEN
      GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
      IF mensaje <> 'Parámetros inválidos' THEN RAISE; END IF;
      rechazado := true;
    END;
    IF NOT rechazado THEN RAISE EXCEPTION 'Parámetro inválido aceptado: %', caso; END IF;
  END LOOP;
END $prueba$;
RESET ROLE;

-- Comprueba que anon llega a la función y se rechaza específicamente por EXECUTE.
SET LOCAL ROLE anon;
DO $prueba$
DECLARE rechazado boolean := false; mensaje text;
BEGIN
  BEGIN
    PERFORM public.agro_admin_listar_categorias();
  EXCEPTION WHEN SQLSTATE '42501' THEN
    GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
    IF mensaje NOT LIKE '%agro_admin_listar_categorias%' THEN RAISE; END IF;
    rechazado := true;
  END;
  IF NOT rechazado THEN RAISE EXCEPTION 'anon pudo ejecutar la función'; END IF;
END $prueba$;
RESET ROLE;

-- El mensaje no acredita el ROLLBACK: revisar también su resultado y los avisos SIN DATOS.
SELECT 'Comprobaciones ejecutadas finalizaron sin errores; revisar avisos SIN DATOS antes de ROLLBACK.' AS resultado;
ROLLBACK;
