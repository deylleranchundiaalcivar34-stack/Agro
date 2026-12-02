-- Prueba integrada para revisi?n manual; no ejecutada. Guardar BASE ORIGINAL fuera de la transacci?n.
-- Ejecutar completa en una sola sesi?n como postgres; ante error ejecutar ROLLBACK y verificar su cierre.
-- Claims simulados; no se realizan actualizaciones de perfiles ni transiciones comerciales.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- BASE ORIGINAL: conservar todos los resultados para compararlos tras el ROLLBACK.
-- INICIO FOTOGRAFIA COMPARABLE
-- ACL cruda, propiedad, RLS y concesiones por columna de los dos objetos.
SELECT 'objeto' AS clase, c.relname AS objeto, NULL::text AS detalle,
       pg_catalog.pg_get_userbyid(c.relowner) AS propietario, c.relacl::text AS acl,
       c.relrowsecurity::text AS rls, c.relforcerowsecurity::text AS forzada
FROM pg_catalog.pg_class c WHERE c.oid IN ('public.tipos_usuario'::regclass,'public.tipos_usuario_id_tipo_usuario_seq'::regclass)
UNION ALL
SELECT 'columna', c.relname, a.attname::text, NULL, a.attacl::text, NULL, NULL
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_attribute a ON a.attrelid=c.oid
WHERE c.oid='public.tipos_usuario'::regclass AND a.attnum>0 AND NOT a.attisdropped
ORDER BY 1,2,3;

-- Permisos efectivos de roles relevantes, con herencia y PUBLIC incluidos.
SELECT r.rol, m.objeto, m.columna, m.privilegio,
 CASE WHEN m.objeto='tabla' AND m.columna IS NULL THEN pg_catalog.has_table_privilege(r.rol,'public.tipos_usuario',m.privilegio)
      WHEN m.objeto='tabla' THEN pg_catalog.has_column_privilege(r.rol,'public.tipos_usuario',m.columna,m.privilegio)
      ELSE pg_catalog.has_sequence_privilege(r.rol,'public.tipos_usuario_id_tipo_usuario_seq',m.privilegio) END AS permitido
FROM (VALUES ('postgres'),('service_role'),('anon'),('authenticated'),('agro_direct_sale_executor')) r(rol)
CROSS JOIN LATERAL (
 SELECT 'tabla'::text objeto, NULL::text columna, p privilegio FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
 UNION ALL SELECT 'tabla', a.attname::text, p FROM pg_catalog.pg_attribute a CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
 WHERE a.attrelid='public.tipos_usuario'::regclass AND a.attnum>0 AND NOT a.attisdropped
 UNION ALL SELECT 'secuencia', NULL::text, p FROM pg_catalog.unnest(ARRAY['USAGE','SELECT','UPDATE']) p
) m ORDER BY 1,2,3,4;

-- Políticas completas de ambas tablas; las expresiones no contienen filas personales.
SELECT c.relname, p.polname, p.polcmd, p.polpermissive,
 ARRAY(SELECT CASE WHEN x=0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(x) END FROM pg_catalog.unnest(p.polroles) x ORDER BY 1) AS roles,
 pg_catalog.pg_get_expr(p.polqual,p.polrelid) AS condicion,
 pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid) AS comprobacion
FROM pg_catalog.pg_policy p JOIN pg_catalog.pg_class c ON c.oid=p.polrelid
WHERE c.oid IN ('public.tipos_usuario'::regclass,'public.usuarios'::regclass) ORDER BY 1,2;

-- Solo se leen los nombres e identificadores de los tres tipos, no perfiles.
SELECT id_tipo_usuario, nombre_tipo FROM public.tipos_usuario
WHERE nombre_tipo IN ('producer','buyer','admin') ORDER BY nombre_tipo,id_tipo_usuario;
-- FIN FOTOGRAFIA COMPARABLE

-- MIGRACI?N: copia exacta sin BEGIN y COMMIT exteriores.
-- Propuesta no ejecutada: instalar solo después de revisar las dependencias remotas.

SET LOCAL lock_timeout = '5s';

-- Exige los objetos y la política de lectura comunicados; no cambia RLS.
DO $control$
BEGIN
  IF current_user <> 'postgres' OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE oid = 'public.tipos_usuario'::regclass AND relowner = 'postgres'::regrole AND relrowsecurity) OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE oid = 'public.tipos_usuario_id_tipo_usuario_seq'::regclass AND relkind = 'S') OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policy WHERE polrelid = 'public.tipos_usuario'::regclass AND polname = 'tipos_usuario_select_authenticated' AND polcmd = 'r' AND 'authenticated'::regrole::oid = ANY(polroles)) OR
     NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policy WHERE polrelid = 'public.tipos_usuario'::regclass AND polname = 'agro_rpc_tipo_select' AND polcmd = 'r' AND 'agro_direct_sale_executor'::regrole::oid = ANY(polroles)) THEN
    RAISE EXCEPTION 'Objetos, propietario, RLS o políticas distintas de las esperadas; inspeccionar antes de instalar';
  END IF;
  IF NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','id_tipo_usuario','SELECT') OR
     NOT pg_catalog.has_column_privilege('agro_direct_sale_executor','public.tipos_usuario','nombre_tipo','SELECT') THEN
    RAISE EXCEPTION 'Falta lectura de tipos para el ejecutor de venta directa';
  END IF;
END $control$;

-- Conserva los permisos efectivos actuales de los roles internos en ambos objetos.
CREATE TEMP TABLE agro_permiso_interno ON COMMIT DROP AS
SELECT rol, objeto, columna, permiso,
  CASE WHEN objeto = 'tabla' AND columna IS NULL THEN pg_catalog.has_table_privilege(rol, 'public.tipos_usuario', permiso)
       WHEN objeto = 'tabla' THEN pg_catalog.has_column_privilege(rol, 'public.tipos_usuario', columna, permiso)
       ELSE pg_catalog.has_sequence_privilege(rol, 'public.tipos_usuario_id_tipo_usuario_seq', permiso) END AS permitido
FROM (VALUES ('postgres'), ('service_role'), ('agro_direct_sale_executor')) r(rol)
CROSS JOIN LATERAL (
  SELECT 'tabla'::text objeto, NULL::text columna, p permiso FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
  UNION ALL SELECT 'tabla', a.attname::text, p FROM pg_catalog.pg_attribute a CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
    WHERE a.attrelid = 'public.tipos_usuario'::regclass AND a.attnum > 0 AND NOT a.attisdropped
  UNION ALL SELECT 'secuencia', NULL::text, p FROM pg_catalog.unnest(ARRAY['USAGE','SELECT','UPDATE']) p
) matriz;

-- Revoca solo en los dos objetos; las concesiones por columna son independientes.
REVOKE ALL PRIVILEGES ON TABLE public.tipos_usuario FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON SEQUENCE public.tipos_usuario_id_tipo_usuario_seq FROM PUBLIC, anon, authenticated;
DO $columnas$
DECLARE columnas text; privilegio text;
BEGIN
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(attname), ', ' ORDER BY attnum) INTO columnas
  FROM pg_catalog.pg_attribute WHERE attrelid = 'public.tipos_usuario'::regclass AND attnum > 0 AND NOT attisdropped;
  IF columnas IS NULL THEN RAISE EXCEPTION 'No se encontraron columnas en tipos_usuario'; END IF;
  FOREACH privilegio IN ARRAY ARRAY['SELECT','INSERT','UPDATE','REFERENCES'] LOOP
    EXECUTE pg_catalog.format('REVOKE %s (%s) ON TABLE public.tipos_usuario FROM PUBLIC, anon, authenticated', privilegio, columnas);
  END LOOP;
END $columnas$;
GRANT SELECT ON TABLE public.tipos_usuario TO authenticated;

-- Aborta ante permisos por membresía, incluso en roles que puedan asumirse con SET ROLE.
DO $verificacion$
DECLARE r record; p text; c record;
BEGIN
  FOR r IN WITH RECURSIVE alcanzables(oid) AS (
    SELECT oid FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated')
    UNION SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
  ) SELECT oid, rolname, rolsuper, rolbypassrls FROM pg_catalog.pg_roles WHERE oid IN (SELECT oid FROM alcanzables)
  LOOP
    IF r.rolsuper OR r.rolbypassrls OR r.oid = (SELECT relowner FROM pg_catalog.pg_class WHERE oid='public.tipos_usuario'::regclass) OR r.oid = (SELECT relowner FROM pg_catalog.pg_class WHERE oid='public.tipos_usuario_id_tipo_usuario_seq'::regclass) THEN
      RAISE EXCEPTION 'Rol cliente alcanzable con facultades excesivas: %', r.rolname;
    END IF;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN'] LOOP
      IF pg_catalog.has_table_privilege(r.oid, 'public.tipos_usuario', p) THEN RAISE EXCEPTION 'Permiso % heredado por %', p, r.rolname; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['INSERT','UPDATE','REFERENCES'] LOOP
      IF pg_catalog.has_any_column_privilege(r.oid, 'public.tipos_usuario', p) THEN RAISE EXCEPTION 'Permiso de columna % heredado por %', p, r.rolname; END IF;
    END LOOP;
    FOREACH p IN ARRAY ARRAY['USAGE','SELECT','UPDATE'] LOOP
      IF pg_catalog.has_sequence_privilege(r.oid, 'public.tipos_usuario_id_tipo_usuario_seq', p) THEN RAISE EXCEPTION 'Permiso de secuencia % heredado por %', p, r.rolname; END IF;
    END LOOP;
  END LOOP;
  IF NOT pg_catalog.has_table_privilege('authenticated','public.tipos_usuario','SELECT') OR
     pg_catalog.has_any_column_privilege('anon','public.tipos_usuario','SELECT') THEN
    RAISE EXCEPTION 'SELECT de clientes inesperado';
  END IF;
  -- También se rechaza acceso de lectura que anon pueda obtener mediante SET ROLE.
  FOR r IN WITH RECURSIVE alcanzables(oid) AS (
    SELECT oid FROM pg_catalog.pg_roles WHERE rolname = 'anon'
    UNION SELECT m.roleid FROM pg_catalog.pg_auth_members m JOIN alcanzables a ON a.oid = m.member
  ) SELECT oid, rolname FROM pg_catalog.pg_roles WHERE oid IN (SELECT oid FROM alcanzables) LOOP
    IF pg_catalog.has_any_column_privilege(r.oid,'public.tipos_usuario','SELECT') THEN RAISE EXCEPTION 'SELECT accesible desde anon mediante %', r.rolname; END IF;
  END LOOP;
  FOR c IN SELECT * FROM agro_permiso_interno LOOP
    IF c.permitido IS DISTINCT FROM CASE WHEN c.objeto = 'tabla' AND c.columna IS NULL THEN pg_catalog.has_table_privilege(c.rol,'public.tipos_usuario',c.permiso)
      WHEN c.objeto = 'tabla' THEN pg_catalog.has_column_privilege(c.rol,'public.tipos_usuario',c.columna,c.permiso)
      ELSE pg_catalog.has_sequence_privilege(c.rol,'public.tipos_usuario_id_tipo_usuario_seq',c.permiso) END THEN
      RAISE EXCEPTION 'Cambiaría un permiso interno de % en %: %', c.rol, c.objeto, c.permiso;
    END IF;
  END LOOP;
END $verificacion$;

-- PRUEBAS: copia exacta sin transacci?n exterior.
-- Ejecutar manualmente como postgres en una sola sesión de prueba, después de la migración.
-- Claims simulados: no sustituyen sesiones ni JWT reales. No imprime UUID ni datos personales.
-- El UPDATE de perfiles se omite hasta auditar los triggers remotos y sus efectos.
-- Ante un error, ejecutar ROLLBACK y verificar que la transacción terminó.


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

-- ROLLBACK debe confirmarse por separado y no puede inferirse del resumen anterior.
ROLLBACK;
