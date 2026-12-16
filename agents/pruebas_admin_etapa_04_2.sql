-- Ejecutar por secciones como postgres tras instalar ambas migraciones de categorías.
-- A. Permisos, lectura y denegaciones. No modifica registros ni consume secuencias.
BEGIN READ ONLY;

DO $acl$
DECLARE
  rol text;
  permiso text;
  objeto text;
  f regprocedure;
  evaluado record;
BEGIN
  FOREACH rol IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOR evaluado IN SELECT r.oid FROM pg_catalog.pg_roles r WHERE pg_catalog.pg_has_role(rol, r.oid, 'SET') LOOP
      FOREACH permiso IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN'] LOOP
        IF (rol = 'anon' OR permiso <> 'SELECT') AND (
          pg_catalog.has_table_privilege(evaluado.oid, 'public.categorias_agricolas', permiso)
          OR (permiso IN ('SELECT','INSERT','UPDATE','REFERENCES')
            AND pg_catalog.has_any_column_privilege(evaluado.oid, 'public.categorias_agricolas', permiso))
        ) THEN
          RAISE EXCEPTION '% tiene % efectivo o asumible en categorías', rol, permiso;
        END IF;
      END LOOP;
      IF pg_catalog.has_sequence_privilege(evaluado.oid, 'public.categorias_agricolas_id_categoria_seq', 'SELECT,UPDATE,USAGE') THEN
        RAISE EXCEPTION '% conserva permisos efectivos o asumibles en la secuencia', rol;
      END IF;
    END LOOP;
  END LOOP;

  IF NOT pg_catalog.has_table_privilege('authenticated', 'public.categorias_agricolas', 'SELECT') OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_policy p ON p.polrelid = c.oid
    WHERE c.oid = 'public.categorias_agricolas'::regclass AND c.relrowsecurity
      AND p.polname = 'categorias_select_authenticated' AND p.polcmd = 'r'
      AND 'authenticated'::regrole::oid = ANY(p.polroles)
  ) THEN
    RAISE EXCEPTION 'Falta SELECT autenticado con RLS en categorías';
  END IF;

  FOREACH objeto IN ARRAY ARRAY['agro_admin_listar_categorias(text)', 'agro_admin_crear_categoria(text)',
    'agro_admin_editar_categoria(integer,text)'] LOOP
    f := pg_catalog.to_regprocedure('public.' || objeto);
    IF f IS NULL OR NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc p
      WHERE p.oid = f AND p.proowner = 'postgres'::regrole AND p.prosecdef
        AND 'search_path=pg_catalog, pg_temp' = ANY(p.proconfig)
    ) OR NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
      OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles r
        WHERE (pg_catalog.pg_has_role('anon', r.oid, 'SET') OR pg_catalog.pg_has_role('service_role', r.oid, 'SET'))
          AND pg_catalog.has_function_privilege(r.oid, f, 'EXECUTE')
      ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_proc p
        CROSS JOIN LATERAL pg_catalog.aclexplode(p.proacl) a
        WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
          AND (a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
            OR (a.grantee = 'authenticated'::regrole::oid AND a.is_grantable))
      ) THEN
      RAISE EXCEPTION 'Configuración o EXECUTE incompatible en %', objeto;
    END IF;
  END LOOP;
  RAISE NOTICE 'APROBADA: ACL de tabla, columnas, secuencia y configuración de las RPC de categorías';
END;
$acl$;

-- Usa identidades existentes sin imprimir UUID. La ausencia de un rol deja cobertura pendiente.
SELECT rol.tipo, pg_catalog.set_config('agro.test_04_2.' || rol.tipo, COALESCE((
  SELECT u.id_usuario::text FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
  WHERE t.nombre_tipo = rol.tipo ORDER BY u.id_usuario LIMIT 1
), ''), true) <> '' AS identidad_disponible
FROM (VALUES ('admin'), ('buyer'), ('producer')) rol(tipo);

SET LOCAL ROLE authenticated;
DO $lectura$
DECLARE
  tipo text;
  identidad text;
  operacion text;
  mensaje text;
  listado jsonb;
  filtrado jsonb;
  objetivo jsonb;
  caso record;
  consulta text;
  aprobadas integer := 1; -- La comprobación de ACL anterior terminó sin excepción.
  omitidas integer := 0;
  sin_datos text[] := ARRAY[]::text[];
  categorias_sin_datos text[] := ARRAY[]::text[];
BEGIN
  FOREACH tipo IN ARRAY ARRAY['sin_identidad','buyer','producer','admin'] LOOP
    identidad := COALESCE(pg_catalog.current_setting('agro.test_04_2.' || tipo, true), '');
    IF tipo <> 'sin_identidad' AND identidad = '' THEN
      omitidas := omitidas + (CASE WHEN tipo = 'admin' THEN 6 ELSE 4 END);
      sin_datos := pg_catalog.array_append(sin_datos, tipo);
      RAISE NOTICE 'OMITIDA: SIN DATOS para %', tipo;
      CONTINUE;
    END IF;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', identidad, true);
    PERFORM pg_catalog.set_config('request.jwt.claims',
      pg_catalog.jsonb_build_object('sub', NULLIF(identidad, ''), 'role', 'authenticated')::text, true);
    IF auth.uid()::text IS DISTINCT FROM NULLIF(identidad, '') THEN
      RAISE EXCEPTION 'La identidad simulada no coincide para %', tipo;
    END IF;
    IF tipo <> 'sin_identidad' AND private.has_role(tipo) IS NOT TRUE THEN
      RAISE EXCEPTION 'El rol de la identidad simulada no coincide para %', tipo;
    END IF;
    aprobadas := aprobadas + 1;
    IF tipo = 'admin' THEN
      listado := public.agro_admin_listar_categorias('');
      IF (listado #>> '{contadores,total}')::bigint IS DISTINCT FROM
        (SELECT pg_catalog.count(*) FROM public.categorias_agricolas) THEN
        RAISE EXCEPTION 'El contador global no coincide con SELECT autenticado';
      END IF;
      RAISE NOTICE 'APROBADA: listado y contador global con identidad admin simulada';
      aprobadas := aprobadas + 1;

      -- Una búsqueda de solo espacios conserva exactamente el listado y los contadores.
      IF public.agro_admin_listar_categorias(U&'\0009\00A0\2029') IS DISTINCT FROM listado THEN
        RAISE EXCEPTION 'La búsqueda en blanco cambió el listado de categorías';
      END IF;
      filtrado := public.agro_admin_listar_categorias(pg_catalog.repeat('x', 101));
      IF filtrado -> 'categorias' IS DISTINCT FROM '[]'::jsonb
        OR filtrado -> 'contadores' IS DISTINCT FROM listado -> 'contadores' THEN
        RAISE EXCEPTION 'La búsqueda sin coincidencias cambió los contadores o devolvió categorías';
      END IF;
      aprobadas := aprobadas + 1;

      -- Compara contra el registro original, con sus relaciones y contadores intactos.
      FOR caso IN SELECT * FROM (VALUES
        ('Café y cacao', ARRAY['cafe', 'café', U&'CAFE\0301', U&'\0009\00A0CAFE\2029']),
        ('Tubérculos', ARRAY['tuberculos', 'TUBERCULOS', ' tubérculos ']),
        ('Legumbres', ARRAY['legum', ' LEGUM '])
      ) AS casos(nombre, consultas) LOOP
        SELECT c.item INTO objetivo
        FROM pg_catalog.jsonb_array_elements(listado -> 'categorias') AS c(item)
        WHERE c.item ->> 'nombre' = caso.nombre;
        IF NOT FOUND THEN
          omitidas := omitidas + 1;
          categorias_sin_datos := pg_catalog.array_append(categorias_sin_datos, caso.nombre);
          RAISE NOTICE 'OMITIDA: SIN DATOS para búsqueda de %', caso.nombre;
          CONTINUE;
        END IF;
        FOREACH consulta IN ARRAY caso.consultas LOOP
          filtrado := public.agro_admin_listar_categorias(consulta);
          IF filtrado -> 'contadores' IS DISTINCT FROM listado -> 'contadores'
            OR (filtrado -> 'categorias') @> pg_catalog.jsonb_build_array(objetivo) IS NOT TRUE THEN
            RAISE EXCEPTION 'La búsqueda % no conservó el registro de % y los contadores', consulta, caso.nombre;
          END IF;
        END LOOP;
        aprobadas := aprobadas + 1;
        RAISE NOTICE 'APROBADA: variantes de búsqueda de %', caso.nombre;
      END LOOP;
      CONTINUE;
    END IF;
    -- Las escrituras reciben parámetros nulos para comprobar que la autorización ocurre primero.
    FOREACH operacion IN ARRAY ARRAY['listar','crear','editar'] LOOP
      BEGIN
        IF operacion = 'listar' THEN
          PERFORM public.agro_admin_listar_categorias('cafe');
        ELSIF operacion = 'crear' THEN
          PERFORM public.agro_admin_crear_categoria(NULL);
        ELSE
          PERFORM public.agro_admin_editar_categoria(NULL, NULL);
        END IF;
        RAISE EXCEPTION 'La RPC permitió % a %', operacion, tipo;
      EXCEPTION WHEN insufficient_privilege THEN
        GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
        IF mensaje <> 'Acceso administrativo requerido' THEN RAISE; END IF;
      END;
      RAISE NOTICE 'APROBADA: denegación de % para %', operacion, tipo;
      aprobadas := aprobadas + 1;
    END LOOP;
  END LOOP;
  PERFORM pg_catalog.set_config('agro.test_04_2.resumen',
    pg_catalog.jsonb_build_object('aprobadas', aprobadas, 'omitidas', omitidas,
      'registradas', aprobadas + omitidas, 'roles_sin_datos', sin_datos,
      'categorias_sin_datos', categorias_sin_datos)::text, true);
END;
$lectura$;
RESET ROLE;

-- Devuelve el resumen antes del rollback. Los roles ausentes conservan sus omisiones.
SELECT resumen.*
FROM pg_catalog.jsonb_to_record(pg_catalog.current_setting('agro.test_04_2.resumen')::jsonb)
  AS resumen(aprobadas integer, omitidas integer, registradas integer, roles_sin_datos jsonb,
    categorias_sin_datos jsonb);
ROLLBACK;

-- B. Escritura solo en una base aislada. ROLLBACK revierte filas, pero los IDs consumidos
-- al crear (incluso ante conflicto) quedan consumidos. No restablecer la secuencia compartida.
BEGIN ISOLATION LEVEL REPEATABLE READ;
-- Descomentar únicamente en la base aislada que se puede descartar:
-- SET LOCAL agro.test_04_2_base_aislada = 'confirmada';

DO $preparacion$
DECLARE
  administrador text;
  categoria record;
BEGIN
  IF pg_catalog.current_setting('agro.test_04_2_base_aislada', true) IS DISTINCT FROM 'confirmada' THEN
    RAISE EXCEPTION 'Sección de escritura bloqueada: requiere una base aislada';
  END IF;
  SELECT u.id_usuario::text INTO administrador
  FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
  WHERE t.nombre_tipo = 'admin' ORDER BY u.id_usuario LIMIT 1;
  IF administrador IS NULL THEN
    RAISE EXCEPTION 'SIN DATOS: se requiere un administrador para ejecutar la sección de escritura';
  END IF;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub', administrador, true);
  PERFORM pg_catalog.set_config('request.jwt.claims',
    pg_catalog.jsonb_build_object('sub', administrador, 'role', 'authenticated')::text, true);

  -- Guarda una fotografía de las relaciones para categorías existentes.
  CREATE TEMP TABLE agro_test_04_2_relaciones ON COMMIT DROP AS
  WITH dependencias AS (
    SELECT c.id_categoria,
      (SELECT pg_catalog.count(*) FROM public.productos p WHERE p.id_categoria = c.id_categoria) AS productos,
      (SELECT pg_catalog.count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria) AS recomendaciones
    FROM public.categorias_agricolas c
  )
  SELECT * FROM dependencias WHERE productos > 0 OR recomendaciones > 0;
  GRANT SELECT ON pg_temp.agro_test_04_2_relaciones TO authenticated;
  FOR categoria IN SELECT * FROM pg_temp.agro_test_04_2_relaciones LOOP
    RAISE NOTICE 'Caso de relaciones preparado para categoría %', categoria.id_categoria;
  END LOOP;
END;
$preparacion$;

SET LOCAL ROLE authenticated;
DO $escritura$
DECLARE
  nombre text := 'Prueba RF-ADM04.2 ' || pg_catalog.md5(pg_catalog.clock_timestamp()::text);
  nombre_largo text;
  invalido text;
  duplicado text;
  existente integer;
  ausente integer;
  categoria record;
  creada jsonb;
  editada jsonb;
  inicial jsonb;
  despues jsonb;
BEGIN
  inicial := public.agro_admin_listar_categorias('');
  creada := public.agro_admin_crear_categoria(U&'\0009\00A0' || nombre || U&'\2028\000D\000A');
  existente := (creada ->> 'id')::integer;
  IF existente IS NULL OR creada ->> 'nombre' IS DISTINCT FROM nombre THEN
    RAISE EXCEPTION 'La creación no devolvió ID y nombre normalizado';
  END IF;

  nombre_largo := pg_catalog.rpad(nombre, 100, 'x');
  editada := public.agro_admin_editar_categoria(existente, U&'\202F' || nombre_largo || U&'\3000');
  IF editada IS DISTINCT FROM pg_catalog.jsonb_build_object('id', existente, 'nombre', nombre_largo)
    OR public.agro_admin_editar_categoria(existente, nombre_largo) IS DISTINCT FROM editada THEN
    RAISE EXCEPTION 'Fallaron el límite de 100 caracteres, la edición o el mismo nombre';
  END IF;

  FOREACH invalido IN ARRAY ARRAY[NULL::text, '', '   ', E'\t\n', U&'\00A0\0085\2003\2029\3000', pg_catalog.repeat('x', 101)] LOOP
    BEGIN
      PERFORM public.agro_admin_crear_categoria(invalido);
      RAISE EXCEPTION 'La creación aceptó un nombre inválido';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
      PERFORM public.agro_admin_editar_categoria(existente, invalido);
      RAISE EXCEPTION 'La edición aceptó un nombre inválido';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
  END LOOP;

  FOREACH duplicado IN ARRAY ARRAY[nombre_largo, pg_catalog.upper(nombre_largo),
    U&'\0009\00A0' || pg_catalog.lower(nombre_largo) || U&'\202F\000A'] LOOP
    BEGIN
      PERFORM public.agro_admin_crear_categoria(duplicado);
      RAISE EXCEPTION 'La creación aceptó un duplicado';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
  END LOOP;
  creada := public.agro_admin_crear_categoria(nombre || ' segunda');
  BEGIN
    PERFORM public.agro_admin_editar_categoria((creada ->> 'id')::integer,
      U&'\2003' || pg_catalog.upper(nombre_largo) || U&'\2029');
    RAISE EXCEPTION 'La edición aceptó un nombre de otra categoría';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  SELECT n INTO STRICT ausente
  FROM pg_catalog.generate_series(-1, -1000, -1) n
  WHERE NOT EXISTS (SELECT 1 FROM public.categorias_agricolas WHERE id_categoria = n)
  LIMIT 1;
  BEGIN
    PERFORM public.agro_admin_editar_categoria(ausente, nombre);
    RAISE EXCEPTION 'La edición aceptó un ID inexistente';
  EXCEPTION WHEN no_data_found THEN NULL;
  END;

  -- Renombra hasta dos categorías reales del entorno aislado para verificar ambas relaciones.
  FOR categoria IN
    (SELECT * FROM pg_temp.agro_test_04_2_relaciones WHERE productos > 0 ORDER BY id_categoria LIMIT 1)
    UNION
    (SELECT * FROM pg_temp.agro_test_04_2_relaciones WHERE recomendaciones > 0 ORDER BY id_categoria LIMIT 1)
  LOOP
    editada := public.agro_admin_editar_categoria(categoria.id_categoria, nombre || ' ' || categoria.id_categoria);
    IF (editada ->> 'id')::integer IS DISTINCT FROM categoria.id_categoria THEN
      RAISE EXCEPTION 'Cambió el ID de una categoría relacionada';
    END IF;
    despues := public.agro_admin_listar_categorias(editada ->> 'nombre') -> 'categorias' -> 0;
    IF (despues ->> 'productos')::bigint IS DISTINCT FROM categoria.productos
      OR (despues ->> 'recomendaciones')::bigint IS DISTINCT FROM categoria.recomendaciones THEN
      RAISE EXCEPTION 'Cambió el conteo de dependencias al editar';
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM pg_temp.agro_test_04_2_relaciones WHERE productos > 0) THEN
    RAISE NOTICE 'OMITIDA: SIN DATOS para comprobar relaciones de productos';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_temp.agro_test_04_2_relaciones WHERE recomendaciones > 0) THEN
    RAISE NOTICE 'OMITIDA: SIN DATOS para comprobar relaciones de recomendaciones';
  END IF;

  despues := public.agro_admin_listar_categorias(nombre);
  IF (despues #>> '{contadores,total}')::bigint IS DISTINCT FROM (inicial #>> '{contadores,total}')::bigint + 2
    OR (despues #>> '{contadores,sin_productos}')::bigint IS DISTINCT FROM (inicial #>> '{contadores,sin_productos}')::bigint + 2
    OR despues #>> '{contadores,con_productos}' IS DISTINCT FROM inicial #>> '{contadores,con_productos}' THEN
    RAISE EXCEPTION 'Los contadores globales no coinciden después de las escrituras';
  END IF;
  RAISE NOTICE 'APROBADA: creación, edición, validación, duplicados, ID inexistente y contadores';
END;
$escritura$;
ROLLBACK;
