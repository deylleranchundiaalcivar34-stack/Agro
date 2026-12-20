-- Ejecutar como postgres antes de instalar la migración 04.2.
-- Comparar la fotografía externa antes y después de confirmar el ROLLBACK.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- MIGRACIÓN INTEGRADA (sin BEGIN ni COMMIT exteriores).
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog, pg_temp;

-- Exige la RPC instalada en 04.1 para conservar su propietario y concesiones al reemplazarla.
DO $listado_previo$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid = pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)')
      AND p.proowner = 'postgres'::regrole AND p.prosecdef AND p.prorettype = 'jsonb'::regtype
  ) THEN
    RAISE EXCEPTION 'Se requiere la RPC de listado de categorías de 04.1 con propietario postgres';
  END IF;
END;
$listado_previo$;

-- Verifica el esquema comunicado y mantiene estable el catálogo hasta crear el índice.
LOCK TABLE public.categorias_agricolas IN ACCESS EXCLUSIVE MODE;
DO $esquema$
DECLARE
  tabla regclass := 'public.categorias_agricolas'::regclass;
  secuencia regclass := 'public.categorias_agricolas_id_categoria_seq'::regclass;
  espacios constant text := U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000';
BEGIN
  IF current_user <> 'postgres' OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class
    WHERE oid = tabla AND relkind = 'r' AND relowner = 'postgres'::regrole
      AND relrowsecurity AND NOT relforcerowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class
    WHERE oid = secuencia AND relkind = 'S' AND relowner = 'postgres'::regrole
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policy
    WHERE polrelid = tabla AND polname = 'categorias_select_authenticated'
      AND polcmd = 'r' AND polpermissive AND 'authenticated'::regrole::oid = ANY(polroles)
  ) THEN
    RAISE EXCEPTION 'Revisar propietario, RLS, política de lectura y secuencia de categorías antes de instalar';
  END IF;

  IF pg_catalog.pg_get_serial_sequence('public.categorias_agricolas', 'id_categoria')::regclass
       IS DISTINCT FROM secuencia
    OR (SELECT pg_catalog.count(*) FROM pg_catalog.pg_attribute
        WHERE attrelid = tabla AND attnum > 0 AND NOT attisdropped) <> 2
    OR NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_attribute a
      JOIN pg_catalog.pg_constraint c ON c.conrelid = a.attrelid AND c.conkey = ARRAY[a.attnum]
      WHERE a.attrelid = tabla AND a.attname = 'id_categoria' AND a.atttypid = 'integer'::regtype
        AND NOT a.attisdropped AND c.contype = 'p'
        AND (a.attidentity IN ('a','d') OR EXISTS (
          SELECT 1 FROM pg_catalog.pg_attrdef d
          JOIN pg_catalog.pg_depend dep ON dep.classid = 'pg_catalog.pg_attrdef'::regclass AND dep.objid = d.oid
          WHERE d.adrelid = tabla AND d.adnum = a.attnum
            AND dep.refclassid = 'pg_catalog.pg_class'::regclass AND dep.refobjid = secuencia
        ))
    ) OR NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_attribute a
      JOIN pg_catalog.pg_constraint c ON c.conrelid = a.attrelid AND c.conkey = ARRAY[a.attnum]
      WHERE a.attrelid = tabla AND a.attname = 'nombre_categoria' AND a.atttypid = 'varchar'::regtype
        AND a.atttypmod = 104 AND a.attnotnull AND NOT a.attisdropped AND c.contype = 'u'
    ) THEN
    RAISE EXCEPTION 'La PK con secuencia o la columna varchar(100) NOT NULL UNIQUE de categorías difieren del esquema esperado';
  END IF;

  -- Usa la misma lista Unicode White_Space que las RPC y Flutter, sin depender de la colación.
  IF EXISTS (
    SELECT 1 FROM public.categorias_agricolas WHERE pg_catalog.length(pg_catalog.btrim(nombre_categoria, espacios)) = 0
  ) THEN
    RAISE EXCEPTION 'Existen nombres de categoría vacíos o compuestos solo por espacios. Revisar los datos antes de instalar';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.categorias_agricolas
    GROUP BY pg_catalog.lower(pg_catalog.btrim(nombre_categoria, espacios)) HAVING pg_catalog.count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Existen nombres de categoría duplicados al normalizar. Resolverlos manualmente antes de instalar';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.categorias_agricolas
    WHERE pg_catalog.length(nombre_categoria) <> pg_catalog.length(pg_catalog.btrim(nombre_categoria, espacios))
  ) THEN
    RAISE EXCEPTION 'Existen nombres de categoría con espacios exteriores. Revisarlos manualmente antes de instalar';
  END IF;
END;
$esquema$;

-- Conserva UNIQUE original y protege la unicidad normalizada también con escrituras concurrentes.
ALTER TABLE public.categorias_agricolas
  ADD CONSTRAINT agro_categoria_nombre_no_vacio CHECK (
    pg_catalog.length(nombre_categoria) > 0 AND pg_catalog.length(nombre_categoria) =
      pg_catalog.length(pg_catalog.btrim(nombre_categoria, U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000'))
  );
CREATE UNIQUE INDEX agro_categoria_nombre_normalizado_uidx
  ON public.categorias_agricolas (pg_catalog.lower(pg_catalog.btrim(nombre_categoria, U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000')));

-- La misma matriz captura ACL efectivas antes y después, incluidas concesiones por columna.
CREATE TEMP VIEW agro_categoria_permisos AS
SELECT r.oid AS rol, r.rolname, objeto, columna, permiso,
  CASE objeto
    WHEN 'tabla' THEN pg_catalog.has_table_privilege(r.oid, 'public.categorias_agricolas', permiso)
    WHEN 'columna' THEN pg_catalog.has_column_privilege(r.oid, 'public.categorias_agricolas', columna, permiso)
    ELSE pg_catalog.has_sequence_privilege(r.oid, 'public.categorias_agricolas_id_categoria_seq', permiso)
  END AS permitido
FROM pg_catalog.pg_roles r
CROSS JOIN (
  SELECT 'tabla'::text AS objeto, NULL::text AS columna, p AS permiso
  FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
  UNION ALL
  SELECT 'columna', a.attname::text, p
  FROM pg_catalog.pg_attribute a
  CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
  WHERE a.attrelid = 'public.categorias_agricolas'::regclass AND a.attnum > 0 AND NOT a.attisdropped
  UNION ALL
  SELECT 'secuencia', NULL, p FROM pg_catalog.unnest(ARRAY['SELECT','UPDATE','USAGE']) p
) matriz;

CREATE TEMP TABLE agro_categoria_permisos_antes ON COMMIT DROP AS
SELECT * FROM pg_temp.agro_categoria_permisos;

REVOKE ALL PRIVILEGES ON TABLE public.categorias_agricolas FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON SEQUENCE public.categorias_agricolas_id_categoria_seq FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES (id_categoria, nombre_categoria)
  ON TABLE public.categorias_agricolas FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.categorias_agricolas TO authenticated;

DO $permisos$
DECLARE diferencia record;
BEGIN
  SELECT * INTO diferencia FROM (
    SELECT * FROM pg_temp.agro_categoria_permisos WHERE rolname NOT IN ('anon','authenticated')
    EXCEPT
    SELECT * FROM pg_temp.agro_categoria_permisos_antes
  ) cambios LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Cambiaría un permiso interno de %: % % (%)',
      diferencia.rolname, diferencia.objeto, diferencia.permiso, diferencia.columna;
  END IF;

  -- has_*_privilege cubre herencia efectiva; SET cubre roles asumibles sin herencia.
  IF NOT pg_catalog.has_table_privilege('authenticated', 'public.categorias_agricolas', 'SELECT')
    OR EXISTS (
      SELECT 1 FROM pg_temp.agro_categoria_permisos p
      WHERE p.permitido AND (
        pg_catalog.pg_has_role('anon', p.rol, 'SET') OR
        (pg_catalog.pg_has_role('authenticated', p.rol, 'SET') AND
          (p.objeto = 'secuencia' OR p.permiso <> 'SELECT'))
      )
    ) THEN
    RAISE EXCEPTION 'Permisos efectivos incompatibles de anon o authenticated en categorías o su secuencia';
  END IF;
END;
$permisos$;
DROP VIEW pg_temp.agro_categoria_permisos;

-- Autoriza antes de escribir y deja que la secuencia genere el ID.
CREATE FUNCTION public.agro_admin_crear_categoria(p_nombre text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $crear$
DECLARE
  nombre text;
  categoria public.categorias_agricolas%ROWTYPE;
  restriccion text;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  nombre := pg_catalog.btrim(p_nombre, U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000');
  IF nombre IS NULL OR pg_catalog.length(nombre) NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Nombre de categoría inválido' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.categorias_agricolas (nombre_categoria)
  VALUES (nombre)
  RETURNING * INTO categoria;
  RETURN pg_catalog.jsonb_build_object('id', categoria.id_categoria, 'nombre', categoria.nombre_categoria);
EXCEPTION WHEN unique_violation THEN
  GET STACKED DIAGNOSTICS restriccion = CONSTRAINT_NAME;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.categorias_agricolas'::regclass
      AND contype = 'p' AND conname = restriccion
  ) THEN
    RAISE EXCEPTION 'La secuencia generó un ID de categoría existente' USING ERRCODE = '55000';
  END IF;
  RAISE;
END;
$crear$;

-- Solo cambia el nombre y conserva las relaciones por ID.
CREATE FUNCTION public.agro_admin_editar_categoria(p_id_categoria integer, p_nombre text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $editar$
DECLARE
  nombre text;
  categoria public.categorias_agricolas%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  nombre := pg_catalog.btrim(p_nombre, U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000');
  IF p_id_categoria IS NULL OR nombre IS NULL OR pg_catalog.length(nombre) NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Parámetros de categoría inválidos' USING ERRCODE = '22023';
  END IF;

  UPDATE public.categorias_agricolas c
  SET nombre_categoria = nombre
  WHERE c.id_categoria = p_id_categoria
  RETURNING c.* INTO categoria;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Categoría inexistente' USING ERRCODE = 'P0002';
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', categoria.id_categoria, 'nombre', categoria.nombre_categoria);
END;
$editar$;

-- Solo authenticated recibe EXECUTE entre los roles de API.
ALTER FUNCTION public.agro_admin_crear_categoria(text) OWNER TO postgres;
ALTER FUNCTION public.agro_admin_editar_categoria(integer, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_crear_categoria(text),
  public.agro_admin_editar_categoria(integer, text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_admin_crear_categoria(text),
  public.agro_admin_editar_categoria(integer, text) TO authenticated;

DO $rpc$
DECLARE f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.agro_admin_crear_categoria(text)'::regprocedure,
    'public.agro_admin_editar_categoria(integer,text)'::regprocedure
  ] LOOP
    IF NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
      OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles r
        WHERE (pg_catalog.pg_has_role('anon', r.oid, 'SET') OR pg_catalog.pg_has_role('service_role', r.oid, 'SET'))
          AND pg_catalog.has_function_privilege(r.oid, f, 'EXECUTE')
      ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_proc p
        CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
        WHERE p.oid = f AND a.privilege_type = 'EXECUTE'
          AND (a.grantee NOT IN (p.proowner, 'authenticated'::regrole::oid)
            OR (a.grantee = 'authenticated'::regrole::oid AND a.is_grantable))
      ) THEN
      RAISE EXCEPTION 'EXECUTE incompatible en %: revisar ACL predeterminadas y membresías', f;
    END IF;
  END LOOP;
END;
$rpc$;

-- Normaliza solo la comparación del buscador. El listado devuelve los nombres originales.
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
      (SELECT pg_catalog.count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria) AS recomendaciones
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
      'productos', c.productos, 'recomendaciones', c.recomendaciones
    ) ORDER BY c.nombre_categoria, c.id_categoria) FROM buscadas c), '[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$listado$;

-- SECCIÓN A INTEGRADA (sin BEGIN READ ONLY ni ROLLBACK exteriores).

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
