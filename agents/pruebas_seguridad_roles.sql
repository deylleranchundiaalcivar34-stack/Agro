-- Ejecutar manualmente como postgres en una sola sesión de prueba, después de la migración.
-- Claims simulados: no sustituyen sesiones ni JWT reales. No imprime UUID ni datos personales.
-- El UPDATE de perfiles se omite hasta auditar los triggers remotos y sus efectos.
-- Ante un error, ejecutar ROLLBACK y verificar que la transacción terminó.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- Registra cada comprobación y sus omisiones sin exponer identidades.
CREATE TEMP TABLE agro_resultados_rol (prueba text, estado text) ON COMMIT DROP;
GRANT INSERT, SELECT ON agro_resultados_rol TO authenticated;

-- Comprobar privilegios y roles existentes sin alterar datos.
DO $prueba$
DECLARE p text; r record;
BEGIN
  IF current_user <> 'postgres' THEN RAISE EXCEPTION 'Ejecutar como postgres en entorno de pruebas'; END IF;
  IF NOT pg_catalog.pg_has_role(session_user, 'postgres', 'SET') THEN
    RAISE EXCEPTION 'La sesión no puede restaurar el rol postgres después de SET ROLE';
  END IF;
  IF (SELECT count(DISTINCT nombre_tipo) FROM public.tipos_usuario WHERE nombre_tipo IN ('producer','buyer','admin')) <> 3 OR
     EXISTS (SELECT nombre_tipo FROM public.tipos_usuario WHERE nombre_tipo IN ('producer','buyer','admin') GROUP BY nombre_tipo HAVING count(*) <> 1) THEN
    RAISE EXCEPTION 'Faltan roles esperados o existen duplicados';
  END IF;
  IF NOT pg_catalog.has_table_privilege('authenticated','public.tipos_usuario','SELECT') OR
     pg_catalog.has_any_column_privilege('anon','public.tipos_usuario','SELECT') THEN
    RAISE EXCEPTION 'Permisos de lectura inesperados';
  END IF;
  FOR r IN WITH RECURSIVE alcanzables(oid) AS (
    SELECT oid FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated')
    UNION SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid=m.member
  ) SELECT oid,rolname,rolsuper,rolbypassrls FROM pg_catalog.pg_roles WHERE oid IN (SELECT oid FROM alcanzables)
  LOOP
    IF r.rolsuper OR r.rolbypassrls OR r.oid IN (SELECT relowner FROM pg_catalog.pg_class WHERE oid IN ('public.tipos_usuario'::regclass,'public.tipos_usuario_id_tipo_usuario_seq'::regclass)) THEN
      RAISE EXCEPTION 'Rol cliente con facultades excesivas: %',r.rolname;
    END IF;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN'] LOOP
      IF pg_catalog.has_table_privilege(r.oid,'public.tipos_usuario',p) THEN RAISE EXCEPTION 'Permiso de tabla inesperado: % %',r.rolname,p; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','REFERENCES'] LOOP
      IF pg_catalog.has_any_column_privilege(r.oid,'public.tipos_usuario',p) THEN RAISE EXCEPTION 'Permiso de columna inesperado: % %',r.rolname,p; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['USAGE','SELECT','UPDATE'] LOOP
      IF pg_catalog.has_sequence_privilege(r.oid,'public.tipos_usuario_id_tipo_usuario_seq',p) THEN RAISE EXCEPTION 'Permiso de secuencia inesperado: % %',r.rolname,p; END IF;
    END LOOP;
  END LOOP;
  IF NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','id_tipo_usuario','SELECT') OR
     NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','nombre_tipo','SELECT') THEN
    RAISE EXCEPTION 'El ejecutor perdió lectura de columnas necesarias';
  END IF;
  IF NOT pg_catalog.has_column_privilege('authenticated','public.usuarios','id_tipo_usuario','UPDATE') THEN
    RAISE EXCEPTION 'Falta UPDATE de perfil: no se puede probar la política WITH CHECK';
  END IF;
  INSERT INTO agro_resultados_rol VALUES ('Permisos efectivos, herencias y tres roles', 'APROBADA');
END $prueba$;

-- Selecciona cuentas por nombre de rol, sin UUID fijos ni publicación de identidades.
DO $identidades$
DECLARE tipo text; identidad text; firma text;
BEGIN
  FOREACH tipo IN ARRAY ARRAY['buyer','producer','admin'] LOOP
    SELECT u.id_usuario::text INTO identidad FROM public.usuarios u JOIN public.tipos_usuario t ON t.id_tipo_usuario=u.id_tipo_usuario
    WHERE t.nombre_tipo=tipo ORDER BY u.id_usuario LIMIT 1;
    PERFORM pg_catalog.set_config('agro.test.' || tipo,COALESCE(identidad,''),true);
    IF identidad IS NULL THEN
      RAISE NOTICE 'SIN DATOS: no existe identidad %', tipo;
      INSERT INTO agro_resultados_rol VALUES ('Identidad simulada ' || tipo, 'OMITIDA: SIN DATOS');
      FOREACH firma IN ARRAY ARRAY['usuarios','productos','categorias'] LOOP
        INSERT INTO agro_resultados_rol VALUES ('RPC ' || firma || ', identidad ' || tipo, 'OMITIDA: SIN DATOS');
      END LOOP;
      IF tipo <> 'admin' THEN
        INSERT INTO agro_resultados_rol VALUES ('Intentos DML directos: ' || tipo, 'OMITIDA: SIN DATOS');
        INSERT INTO agro_resultados_rol VALUES ('Asignación admin desde ' || tipo, 'OMITIDA: SIN DATOS');
      END IF;
    END IF;
  END LOOP;
END $identidades$;

-- Ensaya lectura y denegaciones con el rol de API y claims simulados.
SET LOCAL ROLE authenticated;
DO $sesiones$
DECLARE tipo text; identidad text; admin_id integer; rechazado boolean; firma text; resultado jsonb; mensaje text; funcion oid;
BEGIN
  SELECT id_tipo_usuario INTO STRICT admin_id FROM public.tipos_usuario WHERE nombre_tipo='admin';
  IF (SELECT count(*) FROM public.tipos_usuario WHERE nombre_tipo IN ('buyer','producer','admin')) <> 3 THEN
    RAISE EXCEPTION 'SELECT autenticado no devuelve los tres roles esperados';
  END IF;
  INSERT INTO agro_resultados_rol VALUES ('SELECT autenticado de los tres roles', 'APROBADA');
  FOREACH tipo IN ARRAY ARRAY['buyer','producer','admin'] LOOP
    identidad := pg_catalog.current_setting('agro.test.' || tipo);
    IF identidad = '' THEN CONTINUE; END IF;
    PERFORM pg_catalog.set_config('request.jwt.claim.sub',identidad,true);
    PERFORM pg_catalog.set_config('request.jwt.claims',pg_catalog.json_build_object('sub',identidad,'role','authenticated')::text,true);
    IF auth.uid()::text IS DISTINCT FROM identidad OR private.has_role(tipo) IS NOT TRUE THEN RAISE EXCEPTION 'No coincide la identidad simulada %',tipo; END IF;
    IF tipo <> 'admin' THEN
      -- Aun sin filas, las sentencias pueden disparar triggers por sentencia o reglas.
      INSERT INTO agro_resultados_rol VALUES ('Intentos DML directos: ' || tipo, 'OMITIDA: auditar triggers y reglas');
      -- La definición remota de triggers y sus efectos no se conoce: no ejecutar UPDATE.
      INSERT INTO agro_resultados_rol VALUES ('Asignación admin desde ' || tipo, 'OMITIDA: auditar triggers y probar en entorno aislado');
    END IF;
    -- Las tres RPC existentes deben aceptar admin y rechazar los otros roles.
    FOREACH firma IN ARRAY ARRAY['usuarios','productos','categorias'] LOOP
      IF (firma='usuarios' AND pg_catalog.to_regprocedure('public.agro_admin_listar_usuarios(text,text,integer,integer)') IS NULL) OR
         (firma='productos' AND pg_catalog.to_regprocedure('public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer)') IS NULL) OR
         (firma='categorias' AND pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)') IS NULL) THEN
        RAISE NOTICE 'SIN DATOS: RPC % no instalada',firma;
        INSERT INTO agro_resultados_rol VALUES ('RPC ' || firma || ', identidad ' || tipo, 'OMITIDA: RPC ausente');
        CONTINUE;
      END IF;
      funcion := CASE firma WHEN 'usuarios' THEN pg_catalog.to_regprocedure('public.agro_admin_listar_usuarios(text,text,integer,integer)')
        WHEN 'productos' THEN pg_catalog.to_regprocedure('public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer)')
        ELSE pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)') END;
      IF NOT pg_catalog.has_function_privilege('authenticated',funcion,'EXECUTE') THEN
        RAISE EXCEPTION 'Falta EXECUTE autenticado para RPC %: no se probó su autorización interna',firma;
      END IF;
      rechazado := false;
      resultado := NULL;
      mensaje := NULL;
      BEGIN
        CASE firma
          WHEN 'usuarios' THEN resultado := public.agro_admin_listar_usuarios('',NULL,1,0);
          WHEN 'productos' THEN resultado := public.agro_admin_listar_productos('',NULL,NULL,NULL,1,0);
          ELSE resultado := public.agro_admin_listar_categorias('');
        END CASE;
      EXCEPTION WHEN insufficient_privilege THEN
        GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
        IF mensaje <> 'Acceso administrativo requerido' THEN RAISE; END IF;
        rechazado := true;
      END;
      IF tipo='admin' AND (rechazado OR pg_catalog.jsonb_typeof(resultado) IS DISTINCT FROM 'object') THEN RAISE EXCEPTION 'RPC % no accesible al admin',firma; END IF;
      IF tipo<>'admin' AND NOT rechazado THEN RAISE EXCEPTION 'RPC % permitió %',firma,tipo; END IF;
      INSERT INTO agro_resultados_rol VALUES ('RPC ' || firma || ', identidad ' || tipo, 'APROBADA');
    END LOOP;
    RAISE NOTICE 'Identidad simulada % verificada',tipo;
  END LOOP;
END $sesiones$;
SET LOCAL ROLE postgres;

-- Solo se asume el ejecutor si la sesión original puede hacerlo efectivamente.
DO $venta$
DECLARE cantidad bigint;
BEGIN
  IF pg_catalog.pg_has_role('postgres', 'agro_direct_sale_executor', 'SET')
     AND pg_catalog.pg_has_role(session_user, 'agro_direct_sale_executor', 'SET') THEN
    EXECUTE 'SET LOCAL ROLE agro_direct_sale_executor';
    SELECT count(*) INTO cantidad FROM public.tipos_usuario WHERE nombre_tipo IN ('buyer','producer','admin') AND id_tipo_usuario IS NOT NULL;
    IF cantidad <> 3 THEN RAISE EXCEPTION 'RLS o permisos impiden al ejecutor leer los tres roles'; END IF;
    EXECUTE 'SET LOCAL ROLE postgres';
    INSERT INTO agro_resultados_rol VALUES ('SELECT con rol ejecutor y RLS', 'APROBADA');
  ELSE
    INSERT INTO agro_resultados_rol VALUES ('SELECT con rol ejecutor y RLS', 'OMITIDA: sesión sin SET ROLE');
  END IF;
  INSERT INTO agro_resultados_rol VALUES ('Transiciones comerciales reales', 'OMITIDA: requieren prueba funcional separada');
END $venta$;
-- Informa permisos efectivos; no equivale a ejecutar transiciones comerciales.
SELECT 'tabla' AS objeto, p AS privilegio, pg_catalog.has_table_privilege('agro_direct_sale_executor','public.tipos_usuario',p) AS permitido
FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
UNION ALL SELECT 'columna:' || a.attname, p, pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario',a.attname,p)
FROM pg_catalog.pg_attribute a CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
WHERE a.attrelid='public.tipos_usuario'::regclass AND a.attnum>0 AND NOT a.attisdropped
UNION ALL SELECT 'secuencia', p, pg_catalog.has_sequence_privilege('agro_direct_sale_executor','public.tipos_usuario_id_tipo_usuario_seq',p)
FROM pg_catalog.unnest(ARRAY['USAGE','SELECT','UPDATE']) p ORDER BY 1,2;
-- El resumen solo comprende comprobaciones que llegaron a este punto.
SELECT prueba, estado FROM agro_resultados_rol ORDER BY prueba;
SELECT count(*) FILTER (WHERE estado='APROBADA') AS realizadas_y_aprobadas,
       count(*) FILTER (WHERE estado LIKE 'OMITIDA%') AS omitidas,
       count(*) AS total_registradas FROM agro_resultados_rol;
RESET ROLE;
-- El éxito anterior precede al rollback y no acredita por sí mismo su finalización.
ROLLBACK;
