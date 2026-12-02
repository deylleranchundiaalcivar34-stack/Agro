-- Ejecutar en una NUEVA consulta de solo lectura tras confirmar el ROLLBACK.
-- Comparar todas las filas con la sección BASE ORIGINAL del guion reversible,
-- conservada fuera de la transacción. Una diferencia o falta de referencia queda pendiente.
BEGIN READ ONLY;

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

-- Contrasta únicamente lo comunicado: ACL de secuencia y columna requieren comparación con la fotografía.
SELECT 'ACL de tabla coincide con los cuatro grants comunicados' AS comprobacion,
 NOT EXISTS (
   (SELECT a.grantee, a.privilege_type, a.is_grantable
    FROM pg_catalog.pg_class c CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl,pg_catalog.acldefault('r',c.relowner))) a
    WHERE c.oid='public.tipos_usuario'::regclass
    EXCEPT
    SELECT r.oid, p, false FROM pg_catalog.pg_roles r CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
    WHERE r.rolname IN ('postgres','anon','authenticated','service_role'))
   UNION ALL
   (SELECT r.oid, p, false FROM pg_catalog.pg_roles r CROSS JOIN pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
    WHERE r.rolname IN ('postgres','anon','authenticated','service_role')
    EXCEPT
    SELECT a.grantee, a.privilege_type, a.is_grantable
    FROM pg_catalog.pg_class c CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl,pg_catalog.acldefault('r',c.relowner))) a
    WHERE c.oid='public.tipos_usuario'::regclass)
 ) AS coincide;
SELECT 'Comparar la fotografía completa antes y después; sin ella la restauración queda PENDIENTE' AS instruccion;
COMMIT;
