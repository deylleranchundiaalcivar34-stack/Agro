-- AGRO+ · QA.1. Ejecutar el archivo completo en el proyecto autorizado.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';

-- El historial es opcional. Solo se leen versiones numéricas del registro
-- de infraestructura, sin nombres de migración, sentencias ni filas de negocio.
DO $historial$
DECLARE
  registro oid;
  columna smallint;
  resultado jsonb;
BEGIN
  SELECT c.oid, a.attnum INTO registro, columna
  FROM pg_namespace n
  JOIN pg_class c ON c.relnamespace = n.oid
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'version'
  WHERE n.nspname = 'supabase_migrations' AND c.relname = 'schema_migrations'
    AND c.relkind = 'r' AND NOT c.relrowsecurity
    AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
    AND a.atttypid IN ('text'::regtype, 'varchar'::regtype);

  IF registro IS NULL THEN
    resultado := jsonb_build_object('estado', 'ausente_o_estructura_no_prevista');
  ELSIF NOT has_schema_privilege('supabase_migrations', 'USAGE')
     OR NOT has_column_privilege(registro, columna, 'SELECT') THEN
    resultado := jsonb_build_object('estado', 'sin_acceso');
  ELSE
    SELECT jsonb_build_object(
      'estado', 'consultado',
      'versiones', COALESCE(jsonb_agg(version::text ORDER BY version::text)
        FILTER (WHERE version::text ~ '^[0-9]{1,20}$'), '[]'::jsonb),
      'versiones_fuera_de_formato', count(*) FILTER (WHERE
        version IS NULL OR version::text !~ '^[0-9]{1,20}$'))
    INTO resultado
    FROM ONLY supabase_migrations.schema_migrations;
  END IF;
  PERFORM set_config('agro_qa.historial', resultado::text, true);
EXCEPTION WHEN insufficient_privilege OR undefined_table OR undefined_column
  OR invalid_schema_name OR lock_not_available THEN
  PERFORM set_config('agro_qa.historial',
    jsonb_build_object('estado', 'omitido', 'sqlstate', SQLSTATE)::text, true);
END;
$historial$ LANGUAGE plpgsql;

-- Inventario explícito de objetos esperados, incluidos los que aún no existen.
WITH RECURSIVE objetivos(esquema, nombre) AS (
  VALUES
    ('public','usuarios'), ('public','tipos_usuario'), ('public','categorias_agricolas'),
    ('public','productos'), ('public','fases_comercializacion'),
    ('public','historial_fases_producto'), ('public','intereses_preventa'),
    ('public','movimientos_inventario'), ('public','movimientos_inventario_id_movimiento_seq'),
    ('public','tipos_usuario_id_tipo_usuario_seq'),
    ('public','pedidos'), ('public','detalles_pedido'), ('public','metodos_pago'),
    ('public','ubicaciones_productores_publicas'), ('public','ubicaciones_geograficas'),
    ('public','solicitudes_contacto'), ('public','chats_negociacion'),
    ('public','mensajes'), ('public','alertas_notificaciones'),
    ('public','perfiles_contacto_publicos'),
    ('private','agro_inventario_corte'), ('private','ventas_externas'),
    ('private','negociaciones_comerciales'), ('private','propuestas_comerciales'),
    ('private','eventos_negociacion'), ('auth','users'), ('realtime','messages')
),
tablas_objetivo AS (
  SELECT o.esquema, o.nombre, n.oid AS esquema_oid, c.oid, c.reltype
  FROM objetivos o
  LEFT JOIN pg_namespace n ON n.nspname = o.esquema
  LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = o.nombre
    AND c.relkind IN ('r','p','v','m','f','S')
),
-- Sigue dependientes transitivos por reglas de vistas, incluso en otros esquemas.
ruta_vistas(oid) AS (
  SELECT oid FROM tablas_objetivo WHERE oid IS NOT NULL
  UNION
  SELECT r.ev_class
  FROM ruta_vistas v
  JOIN pg_depend d ON d.refclassid = 'pg_class'::regclass AND d.refobjid = v.oid
    AND d.classid = 'pg_rewrite'::regclass
  JOIN pg_rewrite r ON r.oid = d.objid
  JOIN pg_class c ON c.oid = r.ev_class AND c.relkind IN ('v','m')
),
tablas AS (
  SELECT n.nspname AS esquema, c.relname AS nombre, n.oid AS esquema_oid, c.*
  FROM ruta_vistas v JOIN pg_class c ON c.oid = v.oid
  JOIN pg_namespace n ON n.oid = c.relnamespace
),
columnas AS (
  SELECT t.esquema, t.nombre, a.*, pg_get_expr(d.adbin, d.adrelid) AS expresion
  FROM tablas t JOIN pg_attribute a ON a.attrelid = t.oid
    AND a.attnum > 0 AND NOT a.attisdropped AND t.relkind <> 'S'
  LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
),
tipos(oid) AS (
  SELECT atttypid FROM columnas
  UNION
  SELECT CASE WHEN t.typbasetype <> 0 THEN t.typbasetype ELSE t.typelem END
  FROM tipos b JOIN pg_type t ON t.oid = b.oid
  WHERE t.typbasetype <> 0 OR t.typelem <> 0
),
restricciones AS (
  SELECT k.*, pg_get_constraintdef(k.oid) AS definicion
  FROM pg_constraint k
  WHERE k.conrelid IN (SELECT oid FROM tablas)
    OR (k.contype = 'f' AND k.confrelid IN (SELECT oid FROM tablas))
    OR k.contypid IN (SELECT oid FROM tipos)
),
politicas AS (
  SELECT p.*, pg_get_expr(p.polqual, p.polrelid) AS usando,
    pg_get_expr(p.polwithcheck, p.polrelid) AS comprobar
  FROM pg_policy p JOIN tablas t ON t.oid = p.polrelid
),
triggers AS (
  SELECT g.*, pg_get_triggerdef(g.oid) AS definicion
  FROM pg_trigger g JOIN tablas t ON t.oid = g.tgrelid
),
-- Se detectan referencias catalogadas y menciones en rutinas SQL o PL/pgSQL.
-- Los cuerpos y los valores de argumentos de triggers quedan en el servidor.
patrones AS (
  SELECT '(\m(id_metodo_pago|metodos_pago|metodo_pago|forma_pago|payment_method|payment_method_id)\M)' AS pago,
    '(\m(precio_unitario_congelado|detalles_pedido|subtotal|monto_total|cantidad_solicitada)\M|numeric[[:space:]]*\([[:space:]]*10[[:space:]]*,[[:space:]]*2[[:space:]]*\))' AS precio,
    '\m(pedidos|ubicaciones_geograficas|movimientos_inventario|chats_negociacion|solicitudes_contacto|eventos_negociacion|ventas_externas|usuarios|tipos_usuario)\M' AS negocio
),
rutinas_raiz(oid) AS (
  SELECT p.oid FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  CROSS JOIN patrones b
  WHERE p.prokind IN ('f','p') AND (
    (n.nspname IN ('public','private','agro_direct_sale_private') AND (
      p.proname ~* '(^agro_|admin|pedido|order|pago|payment|ubicaci|entrega|inventario|producto|product|fase|preventa|negociaci|contact_request|chat|mensaje|message|notif|^has_role$|^jwt_user_id$)'
      OR p.prosrc ~* (b.pago || '|' || b.precio || '|' || b.negocio)
    )) OR (n.nspname = 'auth' AND p.proname IN ('uid','role','jwt'))
  )
  UNION
  SELECT tgfoid FROM triggers WHERE NOT tgisinternal
  UNION
  SELECT d.refobjid
  FROM pg_depend d
  WHERE d.refclassid = 'pg_proc'::regclass AND (
    (d.classid = 'pg_policy'::regclass AND d.objid IN (SELECT oid FROM politicas))
    OR (d.classid = 'pg_constraint'::regclass AND d.objid IN (SELECT oid FROM restricciones))
  )
  UNION
  SELECT d.objid
  FROM pg_depend d
  WHERE d.classid = 'pg_proc'::regclass AND (
    (d.refclassid = 'pg_class'::regclass AND d.refobjid IN (SELECT oid FROM tablas))
    OR (d.refclassid = 'pg_type'::regclass AND d.refobjid IN (SELECT reltype FROM tablas))
  )
),
ruta_rutinas(oid) AS (
  SELECT oid FROM rutinas_raiz
  UNION
  SELECT d.refobjid FROM ruta_rutinas r
  JOIN pg_depend d ON d.classid = 'pg_proc'::regclass AND d.objid = r.oid
    AND d.refclassid = 'pg_proc'::regclass
),
rutinas AS (
  SELECT n.nspname AS esquema, p.*, pg_get_functiondef(p.oid) AS definicion
  FROM ruta_rutinas r JOIN pg_proc p ON p.oid = r.oid AND p.prokind IN ('f','p')
  JOIN pg_namespace n ON n.oid = p.pronamespace
),
indices AS (
  SELECT i.*, c.relname AS nombre, pg_get_indexdef(i.indexrelid) AS definicion
  FROM pg_index i JOIN tablas t ON t.oid = i.indrelid
  JOIN pg_class c ON c.oid = i.indexrelid
),
reglas AS (
  SELECT r.*, pg_get_ruledef(r.oid) AS definicion
  FROM pg_rewrite r JOIN tablas t ON t.oid = r.ev_class
),
-- Las señales léxicas son candidatos a revisión. No evalúan predicados,
-- no determinan que una rutina sea alcanzable ni prueban ausencia de obligación.
definiciones(clase, oid, subobjeto, expresion) AS (
  SELECT 'restriccion', oid, '', definicion FROM restricciones
  UNION ALL SELECT 'politica', oid, 'using', usando FROM politicas
  UNION ALL SELECT 'politica', oid, 'with_check', comprobar FROM politicas
  UNION ALL SELECT 'trigger', oid, '', definicion FROM triggers
  UNION ALL SELECT 'rutina', oid, '', definicion FROM rutinas
  UNION ALL SELECT 'indice', indexrelid, '', definicion FROM indices
  UNION ALL SELECT 'regla', oid, '', definicion FROM reglas
  UNION ALL SELECT 'columna', attrelid, attname, expresion FROM columnas
),
indicadores AS (
  SELECT d.clase, d.oid, d.subobjeto, jsonb_build_object(
    'huella', md5(d.expresion),
    'metodo_pago', d.expresion ~* b.pago,
    'metodo_explicito_no_nulo', replace(d.expresion, '"', '') ~*
      '\m(id_metodo_pago|metodo_pago|payment_method|payment_method_id)\M[[:space:])]*(is[[:space:]]+not[[:space:]]+null|notnull)\M',
    'precio_o_escalas', d.expresion ~* b.precio,
    'sql_dinamico_o_externo', d.expresion ~*
      '\m(execute|dblink|http_post|http_get|pg_notify|net|pg_net)\M'
  ) AS datos
  FROM definiciones d CROSS JOIN patrones b WHERE d.expresion IS NOT NULL
),
-- Diferencia concesiones declaradas, privilegios inmediatos y acceso por SET ROLE.
roles_solicitados(nombre) AS (
  VALUES ('anon'), ('authenticated'), ('service_role'), ('authenticator'),
         ('postgres'), ('supabase_auth_admin'), ('agro_direct_sale_executor')
),
roles AS (
  SELECT s.nombre, r.* FROM roles_solicitados s LEFT JOIN pg_roles r ON r.rolname = s.nombre
),
alcance_roles(principal, rol) AS (
  SELECT oid, oid FROM roles WHERE oid IS NOT NULL
  UNION
  SELECT a.principal, m.roleid
  FROM alcance_roles a JOIN pg_auth_members m ON m.member = a.rol
),
esquemas AS (
  SELECT n.* FROM pg_namespace n
  WHERE n.nspname IN ('public','private','agro_direct_sale_private','auth','realtime')
    OR n.oid IN (SELECT esquema_oid FROM tablas UNION SELECT pronamespace FROM rutinas)
),
objetos_acl(tipo, esquema, objeto, columna, oid, numero, acl, permisos) AS (
  SELECT 'esquema', n.nspname, n.nspname, NULL::name, n.oid, 0,
    COALESCE(n.nspacl, acldefault('n', n.nspowner)), ARRAY['USAGE','CREATE']
  FROM esquemas n
  UNION ALL
  SELECT CASE WHEN t.relkind = 'S' THEN 'secuencia' ELSE 'tabla' END, t.esquema,
    t.nombre, NULL, t.oid, 0, COALESCE(t.relacl,
      acldefault(CASE WHEN t.relkind = 'S' THEN 's'::"char" ELSE 'r'::"char" END, t.relowner)),
    CASE WHEN t.relkind = 'S' THEN ARRAY['USAGE','SELECT','UPDATE']
         ELSE ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']
           || CASE WHEN current_setting('server_version_num')::int >= 170000
                   THEN ARRAY['MAINTAIN'] ELSE ARRAY[]::text[] END END
  FROM tablas t
  UNION ALL
  SELECT 'columna', c.esquema, c.nombre, c.attname, c.attrelid, c.attnum,
    c.attacl, ARRAY['SELECT','INSERT','UPDATE','REFERENCES'] FROM columnas c
  UNION ALL
  SELECT 'rutina', p.esquema, p.oid::regprocedure::text, NULL, p.oid, 0,
    COALESCE(p.proacl, acldefault('f', p.proowner)), ARRAY['EXECUTE'] FROM rutinas p
),
accesos AS (
  SELECT o.tipo, o.oid, o.numero, r.rolname AS nombre,
    ARRAY(SELECT a.permiso FROM unnest(o.permisos) AS a(permiso)
      WHERE CASE o.tipo
        WHEN 'esquema' THEN has_schema_privilege(r.oid, o.oid, a.permiso)
        WHEN 'secuencia' THEN has_sequence_privilege(r.oid, o.oid, a.permiso)
        WHEN 'tabla' THEN has_table_privilege(r.oid, o.oid, a.permiso)
        WHEN 'columna' THEN has_column_privilege(r.oid, o.oid, o.numero::smallint, a.permiso)
        WHEN 'rutina' THEN has_function_privilege(r.oid, o.oid, a.permiso)
      END ORDER BY a.permiso) AS permisos
  FROM objetos_acl o CROSS JOIN pg_roles r
  WHERE r.oid IN (SELECT rol FROM alcance_roles)
),
acl_por_objeto AS (
  SELECT tipo, oid, numero, jsonb_object_agg(nombre, permisos ORDER BY nombre) AS datos
  FROM accesos GROUP BY tipo, oid, numero
),
-- Incluye dependientes externos e identifica subobjetos, como columnas y tipos fila.
dependencias AS (
  SELECT d.*
  FROM pg_depend d
  WHERE (d.refclassid = 'pg_class'::regclass AND d.refobjid IN (SELECT oid FROM tablas))
     OR (d.refclassid = 'pg_type'::regclass AND d.refobjid IN (SELECT reltype FROM tablas))
     OR (d.classid = 'pg_proc'::regclass AND d.objid IN (SELECT oid FROM rutinas))
     OR (d.refclassid = 'pg_proc'::regclass AND d.refobjid IN (SELECT oid FROM rutinas))
),
-- Un arreglo ordenado por sección mantiene explícito qué metadatos quedaron vacíos.
secciones(seccion, orden, datos) AS (
  SELECT 'tablas_objetivo', format('%I.%I', o.esquema, o.nombre),
    jsonb_build_object('esquema', o.esquema, 'tabla', o.nombre, 'existe', o.oid IS NOT NULL)
  FROM tablas_objetivo o
  UNION ALL
  SELECT 'tablas', t.oid::regclass::text, jsonb_build_object('esquema', t.esquema,
    'tabla', t.nombre, 'clase', t.relkind, 'propietario', pg_get_userbyid(t.relowner),
    'rls', t.relrowsecurity, 'rls_forzada', t.relforcerowsecurity, 'replica_identity', t.relreplident)
  FROM tablas t
  UNION ALL
  SELECT 'columnas', c.attrelid::regclass::text || '/' || lpad(c.attnum::text, 5, '0'),
    jsonb_build_object('tabla', c.attrelid::regclass::text, 'columna', c.attname,
      'tipo', format_type(c.atttypid, c.atttypmod), 'posicion', c.attnum,
      'not_null', c.attnotnull, 'tiene_default_o_expresion', c.expresion IS NOT NULL,
      'identidad', c.attidentity, 'generada', c.attgenerated, 'indicios', i.datos)
  FROM columnas c LEFT JOIN indicadores i
    ON i.clase = 'columna' AND i.oid = c.attrelid AND i.subobjeto = c.attname
  UNION ALL
  SELECT 'tipos_dominio_enum', t.oid::regtype::text,
    jsonb_build_object('tipo', t.oid::regtype::text, 'clase', t.typtype,
      'base', CASE WHEN t.typbasetype <> 0 THEN format_type(t.typbasetype, t.typtypmod) END,
      'not_null', t.typnotnull, 'propietario', pg_get_userbyid(t.typowner),
      'etiquetas', ARRAY(SELECT e.enumlabel FROM pg_enum e WHERE e.enumtypid = t.oid ORDER BY e.enumsortorder))
  FROM tipos b JOIN pg_type t ON t.oid = b.oid WHERE t.typtype IN ('d','e')
  UNION ALL
  SELECT 'restricciones', format('%s/%s/%s', k.conrelid::regclass, k.contypid::regtype, k.conname),
    jsonb_build_object('tabla', NULLIF(k.conrelid, 0)::regclass::text,
      'dominio', NULLIF(k.contypid, 0)::regtype::text, 'nombre', k.conname,
      'clase', k.contype, 'columnas', k.conkey, 'referencia', NULLIF(k.confrelid, 0)::regclass::text,
      'definicion_clave', CASE WHEN k.contype IN ('p','f','u') THEN k.definicion END,
      'validada', k.convalidated, 'diferible', k.condeferrable, 'inicialmente_diferida', k.condeferred,
      'indicios', i.datos)
  FROM restricciones k LEFT JOIN indicadores i ON i.clase = 'restriccion' AND i.oid = k.oid
  UNION ALL
  SELECT 'indices', a.indexrelid::regclass::text, jsonb_build_object('tabla', a.indrelid::regclass::text,
    'indice', a.indexrelid::regclass::text, 'columnas', a.indkey::text,
    'principal', a.indisprimary, 'unico', a.indisunique, 'valido', a.indisvalid,
    'listo', a.indisready, 'parcial', a.indpred IS NOT NULL, 'expresion', a.indexprs IS NOT NULL,
    'indicios', i.datos)
  FROM indices a LEFT JOIN indicadores i ON i.clase = 'indice' AND i.oid = a.indexrelid
  UNION ALL
  SELECT 'politicas', p.polrelid::regclass::text || '/' || p.polname,
    jsonb_build_object('tabla', p.polrelid::regclass::text, 'nombre', p.polname,
      'comando', p.polcmd, 'permisiva', p.polpermissive,
      'roles', ARRAY(SELECT CASE WHEN r.oid = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(r.oid)::text END
                     FROM unnest(p.polroles) AS r(oid)),
      'using', u.datos, 'with_check', c.datos)
  FROM politicas p
  LEFT JOIN indicadores u ON u.clase = 'politica' AND u.oid = p.oid AND u.subobjeto = 'using'
  LEFT JOIN indicadores c ON c.clase = 'politica' AND c.oid = p.oid AND c.subobjeto = 'with_check'
  UNION ALL
  SELECT 'triggers', g.tgrelid::regclass::text || '/' || g.tgname, jsonb_build_object(
    'tabla', g.tgrelid::regclass::text, 'nombre', g.tgname, 'rutina', g.tgfoid::regprocedure::text,
    'interno', g.tgisinternal, 'habilitacion', g.tgenabled,
    'eventos', ARRAY(SELECT a.evento FROM (VALUES (4,'INSERT'), (8,'DELETE'), (16,'UPDATE'), (32,'TRUNCATE'))
                     a(mascara, evento) WHERE (g.tgtype & a.mascara) <> 0),
    'momento', CASE WHEN (g.tgtype & 2) <> 0 THEN 'BEFORE'
                    WHEN (g.tgtype & 64) <> 0 THEN 'INSTEAD OF' ELSE 'AFTER' END,
    'por_fila', (g.tgtype & 1) <> 0, 'columnas_update', g.tgattr::text, 'indicios', i.datos)
  FROM triggers g LEFT JOIN indicadores i ON i.clase = 'trigger' AND i.oid = g.oid
  UNION ALL
  SELECT 'reglas', r.ev_class::regclass::text || '/' || r.rulename, jsonb_build_object(
    'tabla', r.ev_class::regclass::text, 'nombre', r.rulename, 'evento', r.ev_type,
    'habilitacion', r.ev_enabled, 'instead', r.is_instead, 'indicios', i.datos)
  FROM reglas r LEFT JOIN indicadores i ON i.clase = 'regla' AND i.oid = r.oid
  UNION ALL
  SELECT 'rutinas', p.oid::regprocedure::text, jsonb_build_object('esquema', p.esquema,
    'nombre', p.proname, 'firma', p.oid::regprocedure::text,
    'argumentos_identidad', pg_get_function_identity_arguments(p.oid),
    'argumentos_con_default', p.pronargdefaults, 'retorno', pg_get_function_result(p.oid),
    'propietario', pg_get_userbyid(p.proowner), 'clase', p.prokind,
    'lenguaje', l.lanname, 'security_definer', p.prosecdef, 'volatilidad', p.provolatile,
    'search_path_explicito', EXISTS (SELECT FROM unnest(p.proconfig) a(conf) WHERE a.conf LIKE 'search_path=%'),
    'search_path_vacio', COALESCE('search_path=""' = ANY(p.proconfig), false), 'indicios', i.datos)
  FROM rutinas p JOIN pg_language l ON l.oid = p.prolang
  LEFT JOIN indicadores i ON i.clase = 'rutina' AND i.oid = p.oid
  UNION ALL
  SELECT 'dependencias', format('%s/%s/%s', objeto.identity, referencia.identity, d.deptype),
    jsonb_build_object('objeto', objeto.identity, 'clase_objeto', objeto.type,
      'referencia', referencia.identity, 'clase_referencia', referencia.type,
      'subobjeto', d.objsubid, 'subobjeto_referencia', d.refobjsubid, 'tipo', d.deptype)
  FROM dependencias d
  CROSS JOIN LATERAL pg_identify_object(d.classid, d.objid, d.objsubid) objeto
  CROSS JOIN LATERAL pg_identify_object(d.refclassid, d.refobjid, d.refobjsubid) referencia
  UNION ALL
  SELECT 'roles', r.nombre, jsonb_build_object('rol', r.nombre, 'existe', r.oid IS NOT NULL,
    'superusuario', r.rolsuper, 'bypassrls', r.rolbypassrls, 'inherit', r.rolinherit)
  FROM roles r
  UNION ALL
  SELECT 'alcance_roles', r.rolname || '/' || p.rolname, jsonb_build_object('rol', r.rolname,
    'rol_alcanzable', p.rolname, 'member', pg_has_role(r.oid, p.oid, 'MEMBER'),
    'herencia_inmediata', pg_has_role(r.oid, p.oid, 'USAGE'),
    'puede_set_role', CASE WHEN current_setting('server_version_num')::int >= 160000
                           THEN pg_has_role(r.oid, p.oid, 'SET') END)
  FROM alcance_roles a JOIN pg_roles r ON r.oid = a.principal JOIN pg_roles p ON p.oid = a.rol
  WHERE a.principal <> a.rol
  UNION ALL
  SELECT 'membresias_directas', format('%s/%s/%s', m.member, m.roleid, m.grantor),
    jsonb_build_object('miembro', pg_get_userbyid(m.member), 'rol', pg_get_userbyid(m.roleid),
      'otorgante', pg_get_userbyid(m.grantor), 'admin_option', m.admin_option,
      'inherit_option', to_jsonb(m)->'inherit_option', 'set_option', to_jsonb(m)->'set_option')
  FROM pg_auth_members m WHERE m.member IN (SELECT rol FROM alcance_roles)
  UNION ALL
  SELECT 'privilegios', format('%s/%s/%s/%s', o.tipo, o.esquema, o.objeto, o.columna),
    jsonb_build_object('tipo', o.tipo, 'esquema', o.esquema, 'objeto', o.objeto, 'columna', o.columna,
      'efectivos', e.datos, 'concesiones', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('otorgante', pg_get_userbyid(x.grantor),
          'beneficiario', CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee)::text END,
          'permiso', x.privilege_type, 'delegable', x.is_grantable)
          ORDER BY x.grantee, x.grantor, x.privilege_type) FROM aclexplode(o.acl) x), '[]'::jsonb))
  FROM objetos_acl o LEFT JOIN acl_por_objeto e USING (tipo, oid, numero)
  UNION ALL
  SELECT 'acl_predeterminadas', format('%s/%s/%s', a.defaclrole, a.defaclnamespace, a.defaclobjtype),
    jsonb_build_object('rol_creador', pg_get_userbyid(a.defaclrole), 'esquema', n.nspname,
      'tipo_objeto', a.defaclobjtype, 'concesiones', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('otorgante', pg_get_userbyid(x.grantor),
          'beneficiario', CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee)::text END,
          'permiso', x.privilege_type, 'delegable', x.is_grantable)
          ORDER BY x.grantee, x.grantor, x.privilege_type) FROM aclexplode(a.defaclacl) x), '[]'::jsonb))
  FROM pg_default_acl a LEFT JOIN esquemas n ON n.oid = a.defaclnamespace
  WHERE a.defaclnamespace = 0 OR n.oid IS NOT NULL
  UNION ALL
  SELECT 'realtime', t.oid::regclass::text || '/' || p.pubname, jsonb_build_object(
    'publicacion', p.pubname, 'propietario', pg_get_userbyid(u.pubowner),
    'todas_las_tablas', u.puballtables, 'tabla', t.oid::regclass::text,
    'columnas', to_jsonb(p)->'attnames', 'huella_filtro', md5(to_jsonb(p)->>'rowfilter'),
    'insert', u.pubinsert, 'update', u.pubupdate, 'delete', u.pubdelete, 'truncate', u.pubtruncate)
  FROM tablas t JOIN pg_publication_tables p ON p.schemaname = t.esquema AND p.tablename = t.nombre
  JOIN pg_publication u USING (pubname)
),
nombres_seccion(nombre) AS (
  VALUES ('tablas_objetivo'), ('tablas'), ('columnas'), ('tipos_dominio_enum'), ('restricciones'),
    ('indices'), ('politicas'), ('triggers'), ('reglas'), ('rutinas'), ('dependencias'), ('roles'),
    ('alcance_roles'), ('membresias_directas'), ('privilegios'), ('acl_predeterminadas'), ('realtime')
),
metadatos AS (
  SELECT n.nombre, COALESCE(jsonb_agg(s.datos ORDER BY s.orden, s.datos)
    FILTER (WHERE s.datos IS NOT NULL), '[]'::jsonb) AS elementos
  FROM nombres_seccion n LEFT JOIN secciones s ON s.seccion = n.nombre GROUP BY n.nombre
)
SELECT jsonb_build_object(
  'version_formato', 1,
  'entorno', jsonb_build_object('version_servidor', current_setting('server_version'),
    'solo_lectura', current_setting('transaction_read_only'),
    'aislamiento', current_setting('transaction_isolation'), 'captura', transaction_timestamp()),
  'historial_migraciones', current_setting('agro_qa.historial', true)::jsonb,
  'metadatos', (SELECT jsonb_object_agg(nombre, elementos) FROM metadatos)
) AS inspeccion_pre_despliegue_qa_01
WHERE current_setting('transaction_read_only') = 'on'
  AND current_setting('transaction_isolation') = 'repeatable read';

ROLLBACK;
