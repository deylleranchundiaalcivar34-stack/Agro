-- Inventario y pedidos de AGRO+. Inspección manual actualizada para PED-01.1.
-- Ejecutar el archivo completo. El resultado es una fila con una celda JSON.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;

-- Solo se consultan catálogos de PostgreSQL. Se conserva la lista de objetos
-- esperados incluso cuando algún objeto todavía no existe.
WITH nombres_tabla(nombre) AS (
  VALUES ('productos'), ('pedidos'), ('detalles_pedido'), ('fases_comercializacion'),
         ('solicitudes_contacto'), ('intereses_preventa'), ('chats_negociacion'),
         ('mensajes'), ('historial_fases_producto'), ('alertas_notificaciones'),
         ('ubicaciones_productores_publicas'), ('ubicaciones_geograficas'), ('metodos_pago'),
         ('movimientos_inventario'), ('conversaciones_privadas'), ('neg01_actualizaciones'),
         ('private.negociaciones_comerciales'), ('private.propuestas_comerciales'),
         ('private.eventos_negociacion'), ('private.ventas_externas'),
         ('private.agro_inventario_corte'), ('private.agro_inventario_piloto')
),
tablas AS (
  SELECT t.nombre, c.oid, n.oid AS esquema_oid, c.relkind,
         c.relowner, c.relrowsecurity, c.relforcerowsecurity
  FROM nombres_tabla t
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname =
    CASE WHEN t.nombre LIKE 'private.%' THEN 'private' ELSE 'public' END
  LEFT JOIN pg_catalog.pg_class c ON c.relnamespace = n.oid
    AND c.relname = pg_catalog.regexp_replace(t.nombre, '^private[.]', '')
    AND c.relkind IN ('r','p','v','m','f')
),
nombres_rol(rol) AS (
  VALUES ('anon'), ('authenticated'), ('service_role'), ('agro_direct_sale_executor'), ('authenticator')
),
roles AS (
  SELECT t.rol, r.oid, r.rolbypassrls, r.rolsuper
  FROM nombres_rol t LEFT JOIN pg_catalog.pg_roles r ON r.rolname = t.rol
),
columnas AS (
  SELECT t.nombre, t.oid AS tabla_oid, a.attnum, a.attname,
         a.atttypid, a.atttypmod, a.attnotnull, a.attidentity, a.attgenerated,
         d.adbin
  FROM tablas t
  JOIN pg_catalog.pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
  LEFT JOIN pg_catalog.pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
),
-- Sigue el tipo base de un dominio o el elemento de un arreglo para incluir
-- restricciones de dominio y etiquetas enum que forman parte del esquema.
tipos AS (
  WITH RECURSIVE cadena(oid) AS (
    SELECT DISTINCT atttypid FROM columnas
    UNION
    SELECT CASE WHEN t.typbasetype <> 0 THEN t.typbasetype ELSE t.typelem END
    FROM cadena c JOIN pg_catalog.pg_type t ON t.oid = c.oid
    WHERE t.typbasetype <> 0 OR t.typelem <> 0
  )
  SELECT t.* FROM pg_catalog.pg_type t JOIN cadena c ON c.oid = t.oid
  WHERE t.typtype IN ('d','e')
),
triggers AS (
  SELECT t.nombre, g.tgname, g.tgfoid, g.tgenabled, g.tgtype, g.tgisinternal
  FROM tablas t JOIN pg_catalog.pg_trigger g ON g.tgrelid = t.oid
),
-- Las rutinas se identifican por nombre, dependencia registrada o trigger.
-- Se obtiene una huella de la definición, sin invocar la rutina ni exportar su cuerpo.
rutinas AS (
  SELECT p.oid, n.oid AS esquema_oid, n.nspname, p.proname, p.proowner,
         p.prosecdef, p.provolatile, p.prokind, p.proconfig
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prokind IN ('f','p') AND (
    EXISTS (SELECT 1 FROM triggers t WHERE NOT t.tgisinternal AND t.tgfoid = p.oid)
    OR (
      n.nspname IN ('public','private','agro_direct_sale_private')
      AND (
        p.proname ~ '(pedido|order|inventario|producto|product|preventa|fase|contact_request|chat|mensaje|notificaci|neg01|negociacion|comp01|venta_externa|reserva)'
        OR p.proname IN ('has_role', 'jwt_user_id')
        OR EXISTS (
          SELECT 1 FROM pg_catalog.pg_depend d JOIN tablas t ON t.oid = d.refobjid
          WHERE d.classid = 'pg_catalog.pg_proc'::pg_catalog.regclass
            AND d.objid = p.oid AND d.refclassid = 'pg_catalog.pg_class'::pg_catalog.regclass
        )
      )
    )
  )
),
-- Cada sección es un arreglo JSON ordenado. Las ACL representan privilegios
-- efectivos del rol nombrado; las políticas determinan el acceso por fila.
secciones AS (
  SELECT 'roles' AS seccion, r.rol AS orden,
    pg_catalog.jsonb_build_object('rol',r.rol,'existe',r.oid IS NOT NULL,
      'bypassrls',r.rolbypassrls,'superusuario',r.rolsuper) AS detalle FROM roles r
  UNION ALL
  SELECT 'tablas', t.nombre,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'existe',t.oid IS NOT NULL,
      'clase',t.relkind,'propietario',pg_catalog.pg_get_userbyid(t.relowner),
      'rls',t.relrowsecurity,'rls_forzada',t.relforcerowsecurity) FROM tablas t
  UNION ALL
  SELECT 'columnas', c.nombre || '/' || pg_catalog.lpad(c.attnum::text, 5, '0'),
    pg_catalog.jsonb_build_object('tabla',c.nombre,'columna',c.attname,'posicion',c.attnum,
      'tipo',pg_catalog.format_type(c.atttypid,c.atttypmod),'not_null',c.attnotnull,
      'identidad',c.attidentity,'generada',c.attgenerated,'tiene_default_o_expresion',c.adbin IS NOT NULL,
      'huella_expresion',pg_catalog.md5(c.adbin::text))
  FROM columnas c
  UNION ALL
  SELECT 'restricciones', t.nombre || '/' || k.conname,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'nombre',k.conname,'clase',k.contype,
      'definicion',pg_catalog.pg_get_constraintdef(k.oid),'validada',k.convalidated,
      'diferible',k.condeferrable,'diferida_inicialmente',k.condeferred)
  FROM tablas t JOIN pg_catalog.pg_constraint k ON k.conrelid = t.oid
  UNION ALL
  SELECT 'tipos_enum_dominio', n.nspname || '/' || t.typname,
    pg_catalog.jsonb_build_object('esquema',n.nspname,'tipo',t.typname,'clase',t.typtype,
      'tipo_base',CASE WHEN t.typbasetype <> 0 THEN pg_catalog.format_type(t.typbasetype,t.typtypmod) END,
      'not_null',t.typnotnull,
      'etiquetas',COALESCE((SELECT pg_catalog.jsonb_agg(e.enumlabel ORDER BY e.enumsortorder)
        FROM pg_catalog.pg_enum e WHERE e.enumtypid = t.oid),'[]'::jsonb),
      'restricciones',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'nombre',k.conname,'definicion',pg_catalog.pg_get_constraintdef(k.oid),
        'validada',k.convalidated) ORDER BY k.conname)
        FROM pg_catalog.pg_constraint k WHERE k.contypid = t.oid),'[]'::jsonb))
  FROM tipos t JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
  UNION ALL
  SELECT 'indices', t.nombre || '/' || c.relname,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'nombre',c.relname,'unico',i.indisunique,
      'valido',i.indisvalid,'definicion',pg_catalog.pg_get_indexdef(i.indexrelid))
  FROM tablas t JOIN pg_catalog.pg_index i ON i.indrelid = t.oid
  JOIN pg_catalog.pg_class c ON c.oid = i.indexrelid
  UNION ALL
  SELECT 'politicas', t.nombre || '/' || p.policyname,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'nombre',p.policyname,
      'comando',p.cmd,'roles',p.roles,'tipo',p.permissive,'using',p.qual,'with_check',p.with_check)
  FROM tablas t JOIN pg_catalog.pg_class c ON c.oid = t.oid
  JOIN pg_catalog.pg_namespace ns ON ns.oid = t.esquema_oid
  JOIN pg_catalog.pg_policies p ON p.schemaname = ns.nspname AND p.tablename = c.relname
  UNION ALL
  SELECT 'privilegios_tabla', t.nombre || '/' || r.rol,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'rol',r.rol,
      'uso_esquema',pg_catalog.has_schema_privilege(r.oid,t.esquema_oid,'USAGE'),
      'select',pg_catalog.has_table_privilege(r.oid,t.oid,'SELECT'),
      'insert',pg_catalog.has_table_privilege(r.oid,t.oid,'INSERT'),
      'update',pg_catalog.has_table_privilege(r.oid,t.oid,'UPDATE'),
      'delete',pg_catalog.has_table_privilege(r.oid,t.oid,'DELETE'),
      'truncate',pg_catalog.has_table_privilege(r.oid,t.oid,'TRUNCATE'),
      'references',pg_catalog.has_table_privilege(r.oid,t.oid,'REFERENCES'),
      'trigger',pg_catalog.has_table_privilege(r.oid,t.oid,'TRIGGER'),
      'maintain',pg_catalog.has_table_privilege(r.oid,t.oid,'MAINTAIN'))
  FROM tablas t CROSS JOIN roles r WHERE t.oid IS NOT NULL AND r.oid IS NOT NULL
  UNION ALL
  SELECT 'privilegios_columna', c.nombre || '/' || c.attname || '/' || r.rol,
    pg_catalog.jsonb_build_object('tabla',c.nombre,'columna',c.attname,'rol',r.rol,
      'select',pg_catalog.has_column_privilege(r.oid,c.tabla_oid,c.attnum,'SELECT'),
      'insert',pg_catalog.has_column_privilege(r.oid,c.tabla_oid,c.attnum,'INSERT'),
      'update',pg_catalog.has_column_privilege(r.oid,c.tabla_oid,c.attnum,'UPDATE'),
      'references',pg_catalog.has_column_privilege(r.oid,c.tabla_oid,c.attnum,'REFERENCES'))
  FROM columnas c CROSS JOIN roles r WHERE r.oid IS NOT NULL
  UNION ALL
  SELECT 'triggers', t.nombre || '/' || t.tgname,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'nombre',t.tgname,'habilitacion',t.tgenabled,
      'interno',t.tgisinternal,'mascara_evento',t.tgtype,'rutina',t.tgfoid::pg_catalog.regprocedure::text)
  FROM triggers t
  UNION ALL
  SELECT 'reglas', t.nombre || '/' || r.rulename,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'nombre',r.rulename,
      'evento',r.ev_type,'habilitacion',r.ev_enabled,'instead',r.is_instead,
      'huella',pg_catalog.md5(pg_catalog.pg_get_ruledef(r.oid)))
  FROM tablas t JOIN pg_catalog.pg_rewrite r ON r.ev_class = t.oid
  UNION ALL
  SELECT 'rutinas', p.nspname || '/' || p.oid::pg_catalog.regprocedure::text,
    pg_catalog.jsonb_build_object('esquema',p.nspname,'nombre',p.proname,
      'argumentos_identidad',pg_catalog.pg_get_function_identity_arguments(p.oid),
      'retorno',pg_catalog.pg_get_function_result(p.oid),'clase',p.prokind,
      'propietario',pg_catalog.pg_get_userbyid(p.proowner),
      'security_definer',p.prosecdef,'volatilidad',p.provolatile,
      'search_path_explicito',EXISTS (SELECT 1 FROM pg_catalog.unnest(p.proconfig) AS a(ajuste)
        WHERE a.ajuste LIKE 'search_path=%'),
      'huella',pg_catalog.md5(pg_catalog.pg_get_functiondef(p.oid)),
      'accesos',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'rol',r.rol,'execute',pg_catalog.has_function_privilege(r.oid,p.oid,'EXECUTE'),
        'uso_esquema',pg_catalog.has_schema_privilege(r.oid,p.esquema_oid,'USAGE')) ORDER BY r.rol)
        FROM roles r WHERE r.oid IS NOT NULL),'[]'::jsonb))
  FROM rutinas p
  UNION ALL
  SELECT 'realtime', t.nombre || '/' || p.pubname,
    pg_catalog.jsonb_build_object('tabla',t.nombre,'publicacion',p.pubname,'columnas',p.attnames,
      'tiene_filtro',p.rowfilter IS NOT NULL)
  FROM tablas t JOIN pg_catalog.pg_class c ON c.oid = t.oid
  JOIN pg_catalog.pg_namespace ns ON ns.oid = t.esquema_oid
  JOIN pg_catalog.pg_publication_tables p ON p.schemaname = ns.nspname AND p.tablename = c.relname
),
-- Registrar también las secciones vacías para distinguirlas de una exportación incompleta.
nombres_seccion(nombre) AS (
  VALUES ('roles'), ('tablas'), ('columnas'), ('restricciones'), ('tipos_enum_dominio'),
         ('indices'), ('politicas'), ('privilegios_tabla'), ('privilegios_columna'),
         ('triggers'), ('reglas'), ('rutinas'), ('realtime')
),
resultado AS (
  SELECT n.nombre, COALESCE(
    pg_catalog.jsonb_agg(s.detalle ORDER BY s.orden) FILTER (WHERE s.detalle IS NOT NULL),
    '[]'::jsonb
  ) AS elementos
  FROM nombres_seccion n LEFT JOIN secciones s ON s.seccion = n.nombre
  GROUP BY n.nombre
)
SELECT pg_catalog.jsonb_build_object(
  'version_formato', 3,
  'entorno', pg_catalog.jsonb_build_object(
    'version_servidor',pg_catalog.current_setting('server_version'),
    'solo_lectura',pg_catalog.current_setting('transaction_read_only'),
    'aislamiento',pg_catalog.current_setting('transaction_isolation'),
    'captura',pg_catalog.transaction_timestamp()),
  'metadatos',pg_catalog.jsonb_object_agg(nombre,elementos)
) AS inspeccion_inventario_pedidos
FROM resultado
WHERE pg_catalog.current_setting('transaction_read_only') = 'on'
HAVING pg_catalog.count(*) > 0;

ROLLBACK;
