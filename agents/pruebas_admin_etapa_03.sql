-- Selecciona identidades existentes por rol; ejecutar como postgres en un entorno de pruebas.
-- CREATE FUNCTION requiere que la firma no exista en el entorno elegido.
-- Se simulan claims locales: esto no sustituye sesiones reales ni valida JWT o RLS.
-- Ejecutar el archivo completo en una sola sesión; ante cualquier error, hacer ROLLBACK.
BEGIN;

-- La creación temporal se incorpora aquí antes de las pruebas.
-- Lectura administrativa con el mismo propietario que la RPC de usuarios.
-- postgres dispone de BYPASSRLS: esta alternativa ofrece menos aislamiento que un ejecutor independiente.
DO $$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Instalar como postgres tras revisar esquema y privilegios';
  END IF;
END $$;
CREATE FUNCTION public.agro_admin_listar_productos(p_busqueda text DEFAULT '', p_categoria bigint DEFAULT NULL, p_fase text DEFAULT NULL, p_visible boolean DEFAULT NULL, p_limite integer DEFAULT 25, p_desplazamiento integer DEFAULT 0)
-- Limita la resolución implícita a objetos del sistema y sitúa los temporales al final.
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE resultado jsonb;
BEGIN
  -- El rol se comprueba en datos del servidor y nunca en metadatos del cliente.
  -- La función existente debe negar una identidad ausente; false y NULL se rechazan.
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE='42501';
  END IF;
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_desplazamiento IS NULL OR p_desplazamiento < 0 OR pg_catalog.length(COALESCE(p_busqueda,'')) > 200 OR (p_categoria IS NOT NULL AND p_categoria < 1) OR (p_fase IS NOT NULL AND p_fase NOT IN ('Preventa','Venta directa','Canales alternativos','Aprovechamiento orgánico')) THEN
    RAISE EXCEPTION 'Parámetros inválidos' USING ERRCODE='22023';
  END IF;
  -- Los contadores aplican búsqueda, categoría y visibilidad antes del filtro de fase.
  WITH base AS (
    SELECT p.id_producto, p.nombre_producto, p.cantidad_disponible, p.unidad_medida, p.precio_unitario, p.fecha_estimada_cosecha, p.created_at, p.estado_publicacion, p.id_categoria,
      p.descripcion AS descripcion,
      COALESCE(c.nombre_categoria,'Sin categoría') AS categoria, COALESCE(f.nombre_fase,'Sin fase') AS fase,
      pg_catalog.btrim(pg_catalog.concat_ws(' ',u.nombres,u.apellidos)) AS productor
    FROM public.productos p LEFT JOIN public.usuarios u ON u.id_usuario=p.id_productor
    LEFT JOIN public.categorias_agricolas c ON c.id_categoria=p.id_categoria
    LEFT JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
    WHERE (p_categoria IS NULL OR p.id_categoria=p_categoria) AND (p_visible IS NULL OR p.estado_publicacion=p_visible)
      AND pg_catalog.strpos(pg_catalog.lower(pg_catalog.concat_ws(' ',p.nombre_producto,u.nombres,u.apellidos)),pg_catalog.lower(pg_catalog.btrim(COALESCE(p_busqueda,''))))>0
  ), filtrados AS (SELECT * FROM base WHERE p_fase IS NULL OR pg_catalog.lower(pg_catalog.btrim(fase))=pg_catalog.lower(p_fase)),
  pagina AS (SELECT * FROM filtrados ORDER BY created_at DESC NULLS LAST, id_producto DESC LIMIT p_limite OFFSET p_desplazamiento)
  SELECT pg_catalog.jsonb_build_object(
    'total',(SELECT pg_catalog.count(*) FROM filtrados),
    'contadores',(SELECT pg_catalog.jsonb_build_object('Preventa',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='preventa'),'Venta directa',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='venta directa'),'Canales alternativos',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='canales alternativos'),'Aprovechamiento orgánico',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='aprovechamiento orgánico')) FROM base),
    'categorias',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',c.id_categoria,'nombre',c.nombre_categoria) ORDER BY c.nombre_categoria,c.id_categoria) FROM public.categorias_agricolas c),'[]'::jsonb),
    'productos',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',p.id_producto,'nombre',p.nombre_producto,'productor',p.productor,'categoria',p.categoria,'fase',p.fase,'cantidad',p.cantidad_disponible,'unidad',p.unidad_medida,'precio',CASE WHEN pg_catalog.lower(pg_catalog.btrim(p.fase))='aprovechamiento orgánico' THEN NULL ELSE p.precio_unitario END,'visible',p.estado_publicacion,'cosecha',p.fecha_estimada_cosecha,'registro',p.created_at,'descripcion',p.descripcion,'recomendaciones',CASE WHEN pg_catalog.lower(pg_catalog.btrim(p.fase))='aprovechamiento orgánico' THEN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('titulo',r.titulo_recomendacion,'descripcion',r.descripcion_proceso) ORDER BY r.titulo_recomendacion,r.id_alternativa) FROM (SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a WHERE a.id_categoria=p.id_categoria UNION ALL SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a WHERE a.id_categoria IS NULL AND NOT EXISTS (SELECT 1 FROM public.alternativas_aprovechamiento x WHERE x.id_categoria=p.id_categoria) AND a.id_alternativa=(SELECT g.id_alternativa FROM public.alternativas_aprovechamiento g WHERE g.id_categoria IS NULL ORDER BY g.titulo_recomendacion,g.id_alternativa LIMIT 1)) r),'[]'::jsonb) ELSE '[]'::jsonb END,'fotos',COALESCE((SELECT pg_catalog.jsonb_agg(foto.url_fotografia ORDER BY foto.id_fotografia::text) FROM public.fotografias_producto foto WHERE foto.id_producto=p.id_producto AND foto.url_fotografia IS NOT NULL),'[]'::jsonb)) ORDER BY p.created_at DESC NULLS LAST,p.id_producto DESC) FROM pagina p),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END $$;
-- Solo authenticated puede invocar la RPC; la función verifica identidad y rol.
ALTER FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) TO authenticated;

-- Selecciona identidades existentes sin fijar nombres ni UUID y valida después sus roles.
-- Seleccionar un administrador existente.
SELECT pg_catalog.set_config(
    'agro.test.admin',
    (SELECT id_usuario::text
     FROM public.usuarios
     WHERE id_tipo_usuario = 3
     ORDER BY id_usuario
     LIMIT 1),
    true
);

-- Seleccionar un comprador existente.
SELECT pg_catalog.set_config(
    'agro.test.buyer',
    (SELECT id_usuario::text
     FROM public.usuarios
     WHERE id_tipo_usuario = 2
     ORDER BY id_usuario
     LIMIT 1),
    true
);

-- Seleccionar un productor existente.
SELECT pg_catalog.set_config(
    'agro.test.producer',
    (SELECT id_usuario::text
     FROM public.usuarios
     WHERE id_tipo_usuario = 1
     ORDER BY id_usuario
     LIMIT 1),
    true
);

-- Verifica las propiedades efectivas de la función y su ACL.
DO $test$
DECLARE f oid := pg_catalog.to_regprocedure('public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer)');
BEGIN
  IF f IS NULL OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_proc p WHERE p.oid=f AND p.proowner='postgres'::regrole AND p.prosecdef AND p.proconfig @> ARRAY['search_path=pg_catalog, pg_temp']) THEN
    RAISE EXCEPTION 'Propietario, SECURITY DEFINER o search_path incorrectos';
  END IF;
  IF pg_catalog.has_function_privilege('anon',f,'EXECUTE') OR NOT pg_catalog.has_function_privilege('authenticated',f,'EXECUTE') OR EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl,pg_catalog.acldefault('f',p.proowner))) a
    WHERE p.oid=f AND a.grantee=0 AND a.privilege_type='EXECUTE'
  ) THEN RAISE EXCEPTION 'ACL de ejecución incorrecta'; END IF;
END $test$;

-- Comprueba las identidades con la función real de roles y evita falsos positivos.
DO $test$
DECLARE tipo text; identidad text;
BEGIN
  FOREACH tipo IN ARRAY ARRAY['admin','buyer','producer'] LOOP
    identidad := pg_catalog.current_setting('agro.test.' || tipo);
    IF identidad = '' THEN RAISE EXCEPTION 'Falta UUID real para %', tipo; END IF;
    PERFORM identidad::uuid;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claims', pg_catalog.json_build_object('sub',identidad,'role','authenticated')::text, true);
    IF auth.uid()::text IS DISTINCT FROM identidad OR private.has_role(tipo) IS NOT TRUE THEN
      RAISE EXCEPTION 'Identidad o rol % no verificado', tipo;
    END IF;
    IF tipo <> 'admin' AND private.has_role('admin') IS TRUE THEN
      RAISE EXCEPTION 'La identidad % también es administradora', tipo;
    END IF;
  END LOOP;
END $test$;

-- Reproduce llamadas con el rol authenticated; cada denegación esperada se captura.
SET LOCAL ROLE authenticated;
DO $test$
DECLARE tipo text; identidad text; rechazado boolean; respuesta jsonb; caso integer;
BEGIN
  FOREACH tipo IN ARRAY ARRAY['buyer','producer','sin_identidad'] LOOP
    identidad := CASE WHEN tipo='sin_identidad' THEN '' ELSE pg_catalog.current_setting('agro.test.' || tipo) END;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claims', CASE WHEN identidad='' THEN '{}' ELSE pg_catalog.json_build_object('sub',identidad,'role','authenticated')::text END, true);
    rechazado := false;
    BEGIN
      PERFORM public.agro_admin_listar_productos();
    EXCEPTION WHEN SQLSTATE '42501' THEN rechazado := true;
    END;
    IF NOT rechazado THEN RAISE EXCEPTION 'Acceso inesperado: %', tipo; END IF;
    RAISE NOTICE 'Denegación esperada: %', tipo;
  END LOOP;
  identidad := pg_catalog.current_setting('agro.test.admin');
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
  PERFORM pg_catalog.set_config('request.jwt.claims', pg_catalog.json_build_object('sub',identidad,'role','authenticated')::text, true);
  respuesta := public.agro_admin_listar_productos();
  IF pg_catalog.jsonb_typeof(respuesta) <> 'object' OR NOT (respuesta ?& ARRAY['total','contadores','categorias','productos']) THEN
    RAISE EXCEPTION 'Respuesta administrativa inválida';
  END IF;
  FOR caso IN 1..8 LOOP
    rechazado := false;
    BEGIN
      CASE caso
        WHEN 1 THEN PERFORM public.agro_admin_listar_productos(p_limite => 0);
        WHEN 2 THEN PERFORM public.agro_admin_listar_productos(p_limite => 101);
        WHEN 3 THEN PERFORM public.agro_admin_listar_productos(p_limite => NULL);
        WHEN 4 THEN PERFORM public.agro_admin_listar_productos(p_desplazamiento => -1);
        WHEN 5 THEN PERFORM public.agro_admin_listar_productos(p_desplazamiento => NULL);
        WHEN 6 THEN PERFORM public.agro_admin_listar_productos(p_categoria => 0);
        WHEN 7 THEN PERFORM public.agro_admin_listar_productos(p_fase => 'fase inválida');
        WHEN 8 THEN PERFORM public.agro_admin_listar_productos(p_busqueda => pg_catalog.repeat('x',201));
      END CASE;
    EXCEPTION WHEN SQLSTATE '22023' THEN rechazado := true;
    END;
    IF NOT rechazado THEN RAISE EXCEPTION 'Parámetro inválido aceptado: caso %', caso; END IF;
  END LOOP;
  RAISE NOTICE 'Administrador y parámetros inválidos: comprobaciones superadas';
END $test$;
RESET ROLE;

-- El rol anon debe fallar por privilegio incluso si se suministra un claim de admin.
SET LOCAL ROLE anon;
DO $test$
DECLARE rechazado boolean := false;
BEGIN
  BEGIN
    PERFORM public.agro_admin_listar_productos();
  EXCEPTION WHEN SQLSTATE '42501' THEN rechazado := true;
  END;
  IF NOT rechazado THEN RAISE EXCEPTION 'anon pudo ejecutar la función'; END IF;
  RAISE NOTICE 'anon: denegación esperada';
END $test$;
RESET ROLE;

-- Contrasta la respuesta con los datos existentes sin crear productos ni alterar filas.
DO $test$
DECLARE respuesta jsonb; pagina jsonb; item jsonb; esperado bigint; total bigint; desplazamiento integer := 0;
  fase text; vis boolean; cat bigint; nombre text; fotos jsonb; recomendaciones jsonb; descripcion text; ids jsonb;
BEGIN
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', pg_catalog.current_setting('agro.test.admin'), true);
  PERFORM pg_catalog.set_config('request.jwt.claims', pg_catalog.json_build_object('sub',pg_catalog.current_setting('agro.test.admin'),'role','authenticated')::text, true);
  respuesta := public.agro_admin_listar_productos();
  SELECT count(*) INTO esperado FROM public.productos;
  total := (respuesta->>'total')::bigint;
  IF total <> esperado THEN RAISE EXCEPTION 'Total incorrecto: % frente a %', total, esperado; END IF;
  FOREACH fase IN ARRAY ARRAY['Preventa','Venta directa','Canales alternativos','Aprovechamiento orgánico'] LOOP
    SELECT count(*) INTO esperado FROM public.productos p LEFT JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase))=pg_catalog.lower(fase);
    IF (respuesta->'contadores'->>fase)::bigint IS DISTINCT FROM esperado OR (public.agro_admin_listar_productos(p_fase => fase)->>'total')::bigint IS DISTINCT FROM esperado THEN
      RAISE EXCEPTION 'Contador o filtro de fase incorrecto: %', fase;
    END IF;
    IF public.agro_admin_listar_productos(p_fase => fase)->'contadores' IS DISTINCT FROM respuesta->'contadores' THEN RAISE EXCEPTION 'Los contadores cambiaron con el filtro de fase'; END IF;
  END LOOP;
  FOREACH vis IN ARRAY ARRAY[true,false] LOOP
    SELECT count(*) INTO esperado FROM public.productos WHERE estado_publicacion=vis;
    IF (public.agro_admin_listar_productos(p_visible => vis)->>'total')::bigint IS DISTINCT FROM esperado THEN RAISE EXCEPTION 'Filtro de visibilidad incorrecto: %', vis; END IF;
  END LOOP;
  SELECT id_categoria, nombre_producto INTO cat, nombre FROM public.productos ORDER BY id_producto LIMIT 1;
  IF NOT FOUND THEN RAISE NOTICE 'SIN DATOS: búsqueda, categoría, fotos, descripciones y orgánicos requieren productos';
  ELSE
    IF cat IS NOT NULL THEN
      SELECT count(*) INTO esperado FROM public.productos WHERE id_categoria=cat;
      IF (public.agro_admin_listar_productos(p_categoria => cat)->>'total')::bigint IS DISTINCT FROM esperado THEN RAISE EXCEPTION 'Filtro de categoría incorrecto'; END IF;
    ELSE RAISE NOTICE 'SIN DATOS: primer producto sin categoría'; END IF;
    SELECT count(*) INTO esperado FROM public.productos p LEFT JOIN public.usuarios u ON u.id_usuario=p.id_productor WHERE pg_catalog.strpos(pg_catalog.lower(pg_catalog.concat_ws(' ',p.nombre_producto,u.nombres,u.apellidos)),pg_catalog.lower(pg_catalog.btrim(COALESCE(nombre,''))))>0;
    IF (public.agro_admin_listar_productos(p_busqueda => nombre)->>'total')::bigint IS DISTINCT FROM esperado THEN RAISE EXCEPTION 'Búsqueda incorrecta'; END IF;
  END IF;
  -- Recorre todas las páginas y compara sus elementos con las tablas fuente.
  WHILE desplazamiento < total LOOP
    pagina := public.agro_admin_listar_productos(p_limite => 100,p_desplazamiento => desplazamiento)->'productos';
    IF pg_catalog.jsonb_array_length(pagina) <> LEAST(100,total-desplazamiento) THEN RAISE EXCEPTION 'Longitud de página incorrecta'; END IF;
    SELECT COALESCE(pg_catalog.jsonb_agg(q.id_producto ORDER BY q.created_at DESC NULLS LAST,q.id_producto DESC),'[]'::jsonb) INTO ids
      FROM (SELECT p.id_producto,p.created_at FROM public.productos p ORDER BY p.created_at DESC NULLS LAST,p.id_producto DESC LIMIT 100 OFFSET desplazamiento) q;
    IF (SELECT COALESCE(pg_catalog.jsonb_agg(e.value->'id' ORDER BY e.ordinality),'[]'::jsonb) FROM pg_catalog.jsonb_array_elements(pagina) WITH ORDINALITY e(value,ordinality)) IS DISTINCT FROM ids THEN RAISE EXCEPTION 'Orden o contenido de página incorrecto'; END IF;
    FOR item IN SELECT value FROM pg_catalog.jsonb_array_elements(pagina) LOOP
      SELECT p.descripcion, COALESCE((SELECT pg_catalog.jsonb_agg(f.url_fotografia ORDER BY f.id_fotografia::text) FROM public.fotografias_producto f WHERE f.id_producto=p.id_producto AND f.url_fotografia IS NOT NULL),'[]'::jsonb),
        pg_catalog.lower(pg_catalog.btrim(COALESCE(fc.nombre_fase,'Sin fase'))), p.precio_unitario::text
      INTO descripcion, fotos, fase, nombre FROM public.productos p LEFT JOIN public.fases_comercializacion fc ON fc.id_fase=p.id_fase_actual WHERE p.id_producto::text=item->>'id';
      IF NOT FOUND OR item->>'descripcion' IS DISTINCT FROM descripcion OR item->'fotos' IS DISTINCT FROM fotos THEN RAISE EXCEPTION 'Producto, descripción o fotos incorrectos: %', item->>'id'; END IF;
      IF fase='aprovechamiento orgánico' THEN
        IF item->'precio' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'Precio orgánico no es nulo'; END IF;
        SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('titulo',r.titulo_recomendacion,'descripcion',r.descripcion_proceso) ORDER BY r.titulo_recomendacion,r.id_alternativa),'[]'::jsonb) INTO recomendaciones
        FROM (SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a JOIN public.productos p ON p.id_categoria=a.id_categoria WHERE p.id_producto::text=item->>'id'
          UNION ALL SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a JOIN public.productos p ON p.id_producto::text=item->>'id' WHERE a.id_categoria IS NULL AND NOT EXISTS (SELECT 1 FROM public.alternativas_aprovechamiento x WHERE x.id_categoria=p.id_categoria) AND a.id_alternativa=(SELECT g.id_alternativa FROM public.alternativas_aprovechamiento g WHERE g.id_categoria IS NULL ORDER BY g.titulo_recomendacion,g.id_alternativa LIMIT 1)) r;
        IF item->'recomendaciones' IS DISTINCT FROM recomendaciones THEN RAISE EXCEPTION 'Recomendaciones incorrectas'; END IF;
      END IF;
    END LOOP;
    desplazamiento := desplazamiento + 100;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase))='aprovechamiento orgánico') THEN RAISE NOTICE 'SIN DATOS: productos orgánicos'; END IF;
  RAISE NOTICE 'Comprobaciones sobre datos existentes terminadas; revisar avisos SIN DATOS';
END $test$;

-- El éxito indica que las comprobaciones alcanzadas pasaron; revisar avisos SIN DATOS.
DO $test$
BEGIN
  RAISE NOTICE 'ÉXITO: comprobaciones alcanzadas aprobadas; se ejecutará ROLLBACK. Revisar avisos SIN DATOS.';
END $test$;

-- La función y todos los cambios de configuración locales se descartan.
ROLLBACK;
