-- Ejecutar completo como postgres con 04.2 instalada y la RPC 04.4 ausente.
-- La migración y las pruebas se revierten en la misma transacción.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- Toma el bloqueo antes de la primera consulta para estabilizar triggers y reglas.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, pg_temp;
LOCK TABLE ONLY public.categorias_agricolas IN SHARE UPDATE EXCLUSIVE MODE;

-- Inicio del cuerpo de la migración 04.4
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
-- Fin del cuerpo de la migración 04.4

-- Comprueba permisos y ejecuta únicamente las pruebas seguras para el esquema observado.
DO $pruebas$
DECLARE
  tabla regclass := 'public.categorias_agricolas'::regclass;
  f regprocedure := 'public.agro_admin_eliminar_categoria(integer)'::regprocedure;
  puede_authenticated boolean := pg_catalog.pg_has_role(session_user, 'authenticated', 'SET');
  puede_anon boolean := pg_catalog.pg_has_role(session_user, 'anon', 'SET');
  tipo text;
  identidad text;
  admin text;
  mensaje text;
  id_prueba integer;
  antes jsonb;
  despues jsonb;
  efectos text[];
  motivo_escritura text;
  aprobadas integer := 0;
  omitidas integer;
  motivos jsonb := jsonb_build_object(
    'bloqueo_productos', 'Reservada para datos simulados en PGlite',
    'bloqueo_recomendaciones', 'Reservada para datos simulados en PGlite'
  );
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Ejecutar el guion como postgres';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p WHERE p.oid = f
      AND p.proowner = 'postgres'::regrole AND p.prosecdef
      AND 'search_path=pg_catalog, pg_temp' = ANY(p.proconfig)
  ) OR NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
    OR pg_catalog.has_function_privilege('anon', f, 'EXECUTE')
    OR pg_catalog.has_function_privilege('service_role', f, 'EXECUTE')
    OR pg_catalog.has_table_privilege('authenticated', tabla, 'DELETE')
    OR pg_catalog.has_table_privilege('anon', tabla, 'DELETE')
  THEN
    RAISE EXCEPTION 'Configuración o permisos incompatibles';
  END IF;
  aprobadas := aprobadas + 1;
  RAISE NOTICE 'APROBADA: configuración y permisos de la RPC';

  -- Comprueba la autorización sin entregar a la RPC el ID de una categoría real.
  FOREACH tipo IN ARRAY ARRAY['sin_identidad', 'buyer', 'producer'] LOOP
    IF NOT puede_authenticated THEN
      motivos := motivos || jsonb_build_object(tipo, 'SET ROLE authenticated no disponible');
      CONTINUE;
    END IF;
    identidad := NULL;
    IF tipo <> 'sin_identidad' THEN
      SELECT u.id_usuario::text INTO identidad
      FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
      WHERE t.nombre_tipo = tipo ORDER BY u.id_usuario LIMIT 1;
      IF identidad IS NULL THEN
        motivos := motivos || jsonb_build_object(tipo, 'SIN DATOS: identidad de ' || tipo);
        CONTINUE;
      END IF;
    END IF;

    SET LOCAL ROLE authenticated;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', COALESCE(identidad, ''), true);
    PERFORM pg_catalog.set_config('request.jwt.claims',
      pg_catalog.jsonb_build_object('sub', identidad, 'role', 'authenticated')::text, true);
    IF auth.uid()::text IS DISTINCT FROM identidad
      OR (tipo <> 'sin_identidad' AND private.has_role(tipo) IS NOT TRUE) THEN
      RAISE EXCEPTION 'La identidad simulada no coincide para %', tipo;
    END IF;
    BEGIN
      PERFORM public.agro_admin_eliminar_categoria(NULL);
      RAISE EXCEPTION 'La RPC no denegó el acceso a %', tipo;
    EXCEPTION WHEN insufficient_privilege THEN
      GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
      IF mensaje <> 'Acceso administrativo requerido' THEN RAISE; END IF;
    END;
    SET LOCAL ROLE postgres;
    aprobadas := aprobadas + 1;
    RAISE NOTICE 'APROBADA: denegación para %', tipo;
  END LOOP;

  IF puede_anon THEN
    SET LOCAL ROLE anon;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', '', true);
    PERFORM pg_catalog.set_config('request.jwt.claims', '{"role":"anon"}', true);
    BEGIN
      PERFORM public.agro_admin_eliminar_categoria(NULL);
      RAISE EXCEPTION 'anon pudo invocar la RPC';
    EXCEPTION WHEN insufficient_privilege THEN
      -- El rechazo debe provenir de la ACL y ocurrir antes de entrar en la función.
      IF pg_catalog.has_function_privilege(current_user, f, 'EXECUTE') THEN RAISE; END IF;
    END;
    SET LOCAL ROLE postgres;
    aprobadas := aprobadas + 1;
    RAISE NOTICE 'APROBADA: EXECUTE denegado a anon';
  ELSE
    motivos := motivos || jsonb_build_object('anon', 'SET ROLE anon no disponible');
  END IF;

  -- Admite solo triggers internos conocidos de FK que comprueban integridad.
  -- Los demás triggers y todas las reglas se consideran sin auditar, incluso deshabilitados.
  SELECT ARRAY(SELECT efecto FROM (
    SELECT 'trigger ' || quote_ident(t.tgname) AS efecto
    FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = tabla AND NOT (
      t.tgisinternal AND EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint c
        WHERE c.oid = t.tgconstraint AND c.contype = 'f'
      ) AND t.tgfoid IN (
        'pg_catalog."RI_FKey_check_ins"()'::regprocedure,
        'pg_catalog."RI_FKey_check_upd"()'::regprocedure,
        'pg_catalog."RI_FKey_noaction_del"()'::regprocedure,
        'pg_catalog."RI_FKey_noaction_upd"()'::regprocedure,
        'pg_catalog."RI_FKey_restrict_del"()'::regprocedure,
        'pg_catalog."RI_FKey_restrict_upd"()'::regprocedure
      )
    )
    UNION ALL
    SELECT 'regla ' || quote_ident(r.rulename)
    FROM pg_catalog.pg_rewrite r WHERE r.ev_class = tabla
  ) catalogo ORDER BY efecto COLLATE "C") INTO efectos;

  SELECT u.id_usuario::text INTO admin
  FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
  WHERE t.nombre_tipo = 'admin' ORDER BY u.id_usuario LIMIT 1;

  IF cardinality(efectos) > 0 THEN
    motivo_escritura := 'Efectos sin auditar: ' || array_to_string(efectos, ', ');
  ELSIF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class WHERE oid = tabla AND relkind = 'r'
      AND relowner = 'postgres'::regrole AND NOT relforcerowsecurity
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.pg_inherits WHERE inhparent = tabla OR inhrelid = tabla
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute
    WHERE attrelid = tabla AND attnum > 0 AND NOT attisdropped AND attgenerated <> ''
  ) OR (
    SELECT array_agg(a.attname::text ORDER BY a.attname COLLATE "C")
    FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = tabla AND a.attnum > 0 AND NOT a.attisdropped
  ) IS DISTINCT FROM ARRAY['id_categoria', 'nombre_categoria'] THEN
    motivo_escritura := 'Estructura de categorías distinta de la auditada';
  ELSIF NOT puede_authenticated THEN
    motivo_escritura := 'SET ROLE authenticated no disponible';
  ELSIF admin IS NULL THEN
    motivo_escritura := 'SIN DATOS: identidad de admin';
  ELSE
    SELECT candidato INTO id_prueba
    FROM pg_catalog.generate_series(-1000, -1) candidato
    WHERE NOT EXISTS (
      SELECT 1 FROM public.categorias_agricolas WHERE id_categoria = candidato
    )
    ORDER BY candidato LIMIT 1;
    IF id_prueba IS NULL THEN
      motivo_escritura := 'SIN DATOS: no hay un ID negativo libre entre -1000 y -1';
    END IF;
  END IF;

  IF motivo_escritura IS NOT NULL THEN
    motivos := motivos || jsonb_build_object(
      'eliminacion_y_contadores', motivo_escritura,
      'categoria_inexistente', 'Requiere la fila de prueba eliminada');
  ELSE
    -- Ambas columnas reciben valores explícitos. La secuencia queda fuera de la prueba.
    INSERT INTO public.categorias_agricolas (id_categoria, nombre_categoria)
    OVERRIDING SYSTEM VALUE
    VALUES (id_prueba, 'Prueba reversible 04.4 ' || pg_catalog.gen_random_uuid()::text);

    SET LOCAL ROLE authenticated;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub', admin, true);
    PERFORM pg_catalog.set_config('request.jwt.claims',
      pg_catalog.jsonb_build_object('sub', admin, 'role', 'authenticated')::text, true);
    IF auth.uid()::text IS DISTINCT FROM admin OR private.has_role('admin') IS NOT TRUE THEN
      RAISE EXCEPTION 'La identidad simulada no coincide para admin';
    END IF;

    antes := public.agro_admin_listar_categorias('') -> 'contadores';
    PERFORM public.agro_admin_eliminar_categoria(id_prueba);
    despues := public.agro_admin_listar_categorias('') -> 'contadores';
    IF EXISTS (SELECT 1 FROM public.categorias_agricolas WHERE id_categoria = id_prueba)
      OR (despues ->> 'total')::bigint IS DISTINCT FROM (antes ->> 'total')::bigint - 1
      OR despues -> 'con_productos' IS DISTINCT FROM antes -> 'con_productos'
      OR (despues ->> 'sin_productos')::bigint IS DISTINCT FROM (antes ->> 'sin_productos')::bigint - 1
    THEN
      RAISE EXCEPTION 'La eliminación no se reflejó en la fila o los contadores';
    END IF;
    aprobadas := aprobadas + 1;
    RAISE NOTICE 'APROBADA: eliminación de la fila de prueba y actualización de contadores';

    BEGIN
      PERFORM public.agro_admin_eliminar_categoria(id_prueba);
      RAISE EXCEPTION 'La RPC aceptó una categoría inexistente';
    EXCEPTION WHEN no_data_found THEN
      aprobadas := aprobadas + 1;
      RAISE NOTICE 'APROBADA: categoría inexistente';
    END;
    SET LOCAL ROLE postgres;
  END IF;

  -- Registra cada caso omitido, incluido el alcance reservado para el entorno aislado.
  FOR tipo, mensaje IN SELECT key, value FROM pg_catalog.jsonb_each_text(motivos) ORDER BY key LOOP
    RAISE NOTICE 'OMITIDA: % — %', tipo, mensaje;
  END LOOP;
  SELECT count(*) INTO omitidas FROM pg_catalog.jsonb_object_keys(motivos);
  PERFORM pg_catalog.set_config('agro.test_04_4.resumen',
    jsonb_build_object('aprobadas', aprobadas, 'omitidas', omitidas,
      'registradas', aprobadas + omitidas, 'motivos_omision', motivos)::text, true);
END;
$pruebas$;

-- El resumen precede al ROLLBACK. La fotografía posterior se toma en una consulta separada.
SELECT resumen.*
FROM pg_catalog.jsonb_to_record(pg_catalog.current_setting('agro.test_04_4.resumen')::jsonb)
  AS resumen(aprobadas integer, omitidas integer, registradas integer, motivos_omision jsonb);
ROLLBACK;
