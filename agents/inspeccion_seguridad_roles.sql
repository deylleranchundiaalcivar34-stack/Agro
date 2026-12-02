-- Lectura manual como postgres en el proyecto correcto. No muestra filas de usuarios,
-- cuerpos de funciones, claims ni credenciales. La búsqueda textual es incompleta.
BEGIN READ ONLY;

-- Propiedad, RLS y ACL cruda, incluidas concesiones a PUBLIC y opciones de grant.
SELECT n.nspname, c.relname, c.relkind, pg_catalog.pg_get_userbyid(c.relowner) propietario,
       c.relrowsecurity, c.relforcerowsecurity, c.relacl
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname IN ('tipos_usuario','tipos_usuario_id_tipo_usuario_seq','usuarios');

-- ACL explícita por columna de ambas tablas, también cuando no existe ACL por tabla.
SELECT c.relname, a.attname, a.attacl
FROM pg_catalog.pg_attribute a JOIN pg_catalog.pg_class c ON c.oid=a.attrelid
JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname IN ('tipos_usuario','usuarios')
  AND a.attnum>0 AND NOT a.attisdropped ORDER BY c.relname,a.attnum;

-- ACL expandida; PUBLIC se representa con oid cero. Incluye propietario por defecto.
SELECT c.relname, COALESCE(g.rolname,'PUBLIC') beneficiario, grantor.rolname otorgante,
       x.privilege_type, x.is_grantable
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl,pg_catalog.acldefault(CASE WHEN c.relkind='S' THEN 'S'::"char" ELSE 'r'::"char" END,c.relowner))) x
LEFT JOIN pg_catalog.pg_roles g ON g.oid=x.grantee LEFT JOIN pg_catalog.pg_roles grantor ON grantor.oid=x.grantor
WHERE n.nspname='public' AND c.relname IN ('tipos_usuario','tipos_usuario_id_tipo_usuario_seq') ORDER BY 1,2,4;

-- Privilegios efectivos por tabla, columna y secuencia de los roles conocidos.
SELECT r.rolname, p.privilegio, pg_catalog.has_table_privilege(r.oid,'public.tipos_usuario',p.privilegio) permitido
FROM pg_catalog.pg_roles r CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p(privilegio)
WHERE r.rolname IN ('anon','authenticated','postgres','service_role','agro_direct_sale_executor') ORDER BY 1,2;
SELECT r.rolname, a.attname, p.privilegio, pg_catalog.has_column_privilege(r.oid,a.attrelid,a.attnum,p.privilegio) permitido
FROM pg_catalog.pg_roles r CROSS JOIN pg_catalog.pg_attribute a CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p(privilegio)
WHERE r.rolname IN ('anon','authenticated','postgres','service_role','agro_direct_sale_executor')
  AND a.attrelid='public.tipos_usuario'::regclass AND a.attnum>0 AND NOT a.attisdropped ORDER BY 1,2,3;
SELECT r.rolname, p.privilegio, pg_catalog.has_sequence_privilege(r.oid,'public.tipos_usuario_id_tipo_usuario_seq',p.privilegio) permitido
FROM pg_catalog.pg_roles r CROSS JOIN unnest(ARRAY['USAGE','SELECT','UPDATE']) p(privilegio)
WHERE r.rolname IN ('anon','authenticated','postgres','service_role','agro_direct_sale_executor') ORDER BY 1,2;

-- Membresías transitivas: se muestran aun si INHERIT o SET están desactivados.
WITH RECURSIVE rutas(origen, actual, camino) AS (
 SELECT oid,oid,ARRAY[oid] FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated','postgres','service_role','agro_direct_sale_executor')
 UNION ALL SELECT r.origen,m.roleid,r.camino || m.roleid FROM rutas r JOIN pg_catalog.pg_auth_members m ON m.member=r.actual WHERE NOT m.roleid=ANY(r.camino)
)
SELECT o.rolname origen, a.rolname alcanzable, a.rolsuper, a.rolbypassrls, a.rolinherit,
 pg_catalog.pg_has_role(o.oid,a.oid,'USAGE') uso_efectivo, pg_catalog.pg_has_role(o.oid,a.oid,'SET') puede_asumir
FROM rutas r JOIN pg_catalog.pg_roles o ON o.oid=r.origen JOIN pg_catalog.pg_roles a ON a.oid=r.actual ORDER BY 1,2;
SELECT miembro.rolname miembro, rol.rolname rol, m.admin_option, m.inherit_option, m.set_option
FROM pg_catalog.pg_auth_members m JOIN pg_catalog.pg_roles miembro ON miembro.oid=m.member JOIN pg_catalog.pg_roles rol ON rol.oid=m.roleid
WHERE miembro.rolname IN ('anon','authenticated','postgres','service_role','agro_direct_sale_executor') ORDER BY 1,2;

-- Políticas, triggers y funciones relacionadas con registro y autorización: metadatos sin cuerpos.
SELECT n.nspname, c.relname, p.polname, p.polcmd, p.polroles::regrole[], pg_catalog.pg_get_expr(p.polqual,p.polrelid) using_expr, pg_catalog.pg_get_expr(p.polwithcheck,p.polrelid) check_expr
FROM pg_catalog.pg_policy p JOIN pg_catalog.pg_class c ON c.oid=p.polrelid JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
WHERE (n.nspname='public' AND c.relname IN ('tipos_usuario','usuarios')) ORDER BY 1,2,3;
SELECT n.nspname, c.relname, t.tgname, t.tgenabled, pn.nspname funcion_esquema, p.proname funcion,
 pg_catalog.pg_get_function_identity_arguments(p.oid) argumentos, pg_catalog.pg_get_userbyid(p.proowner) propietario, p.prosecdef
FROM pg_catalog.pg_trigger t JOIN pg_catalog.pg_class c ON c.oid=t.tgrelid JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
JOIN pg_catalog.pg_proc p ON p.oid=t.tgfoid JOIN pg_catalog.pg_namespace pn ON pn.oid=p.pronamespace
WHERE NOT t.tgisinternal AND ((n.nspname='auth' AND c.relname='users') OR (n.nspname='public' AND c.relname IN ('usuarios','tipos_usuario'))) ORDER BY 1,2,3;
SELECT n.nspname, p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid) argumentos,
 pg_catalog.pg_get_userbyid(p.proowner) propietario, p.prosecdef, p.provolatile, p.proconfig, p.proacl,
 p.prosrc ILIKE '%tipos_usuario%' menciona_tipos, p.prosrc ILIKE '%id_tipo_usuario%' menciona_id_tipo,
 p.prosrc ILIKE '%raw_user_meta_data%' menciona_metadatos
FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname IN ('public','private','auth') AND (p.proname IN ('has_role','is_assignable_role') OR p.prosrc ILIKE '%tipos_usuario%' OR p.prosrc ILIKE '%id_tipo_usuario%' OR p.prosrc ILIKE '%raw_user_meta_data%') ORDER BY 1,2,3;

-- Dependencias catalogadas: la ausencia de resultados no descarta SQL dinámico ni clientes externos.
SELECT pg_catalog.pg_describe_object(d.classid,d.objid,d.objsubid) dependiente,
       pg_catalog.pg_describe_object(d.refclassid,d.refobjid,d.refobjsubid) referencia, d.deptype
FROM pg_catalog.pg_depend d WHERE d.refclassid='pg_catalog.pg_class'::regclass
 AND d.refobjid IN ('public.tipos_usuario'::regclass,'public.tipos_usuario_id_tipo_usuario_seq'::regclass) ORDER BY 2,1;
COMMIT;
