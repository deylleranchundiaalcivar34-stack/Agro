-- Inspección de solo lectura para ejecutar manualmente en el proyecto correcto.
-- Utilizar una sesión con acceso a catálogos y tablas; RLS o privilegios insuficientes
-- pueden ocultar filas o metadatos. No presenta usuarios, tokens ni datos de productos.
-- Algunas consultas de datos requieren las tablas y columnas utilizadas por Flutter.

-- Contexto y propiedades de la tabla: contrastar identidad, propietario y RLS.
SELECT pg_catalog.current_database() AS base, current_user AS rol_actual,
       session_user AS rol_sesion, pg_catalog.version() AS version_postgresql;
SELECT n.nspname AS esquema, c.relname AS tabla, c.relkind AS tipo_relacion,
       pg_catalog.pg_get_userbyid(c.relowner) AS propietario,
       c.relrowsecurity AS rls_habilitada, c.relforcerowsecurity AS rls_forzada,
       c.relacl AS acl_explicita
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relname IN ('categorias_agricolas', 'productos', 'alternativas_aprovechamiento')
ORDER BY c.relname;

-- Columnas, tipos exactos, nulabilidad, identidad, valores generados y valores por defecto.
SELECT c.table_name, c.ordinal_position, c.column_name, c.data_type, c.udt_schema,
       c.udt_name, c.character_maximum_length, c.numeric_precision, c.numeric_scale,
       c.is_nullable, c.column_default, c.is_identity, c.identity_generation,
       c.is_generated, c.generation_expression, c.collation_name
FROM information_schema.columns c
WHERE c.table_schema = 'public'
  AND c.table_name IN ('categorias_agricolas', 'productos', 'alternativas_aprovechamiento')
ORDER BY c.table_name, c.ordinal_position;

-- Claves, restricciones, validación y acciones de referencias entrantes y salientes.
SELECT con.conname AS restriccion, con.contype AS tipo, con.convalidated AS validada,
       con.condeferrable AS diferible, con.condeferred AS inicialmente_diferida,
       con.conrelid::regclass AS tabla_origen,
       CASE WHEN con.confrelid = 0 THEN NULL ELSE con.confrelid::regclass::text END AS tabla_referenciada,
       pg_catalog.pg_get_constraintdef(con.oid, true) AS definicion
FROM pg_catalog.pg_constraint con
WHERE con.conrelid = pg_catalog.to_regclass('public.categorias_agricolas')
   OR con.confrelid = pg_catalog.to_regclass('public.categorias_agricolas')
ORDER BY con.conrelid::regclass::text, con.conname;

-- Incluye índices únicos por expresión o parciales que no sean restricciones UNIQUE.
SELECT t.relname AS tabla, i.relname AS indice, ix.indisprimary AS primario,
       ix.indisunique AS unico, ix.indisvalid AS valido,
       pg_catalog.pg_get_indexdef(ix.indexrelid) AS definicion
FROM pg_catalog.pg_index ix
JOIN pg_catalog.pg_class t ON t.oid = ix.indrelid
JOIN pg_catalog.pg_class i ON i.oid = ix.indexrelid
WHERE t.oid = pg_catalog.to_regclass('public.categorias_agricolas')
ORDER BY i.relname;

-- Políticas vigentes en las tres tablas y otras políticas que mencionen categorías.
SELECT p.schemaname, p.tablename, p.policyname, p.permissive, p.roles, p.cmd, p.qual, p.with_check
FROM pg_catalog.pg_policies p
WHERE (p.schemaname = 'public' AND p.tablename IN ('categorias_agricolas', 'productos', 'alternativas_aprovechamiento'))
   OR COALESCE(p.qual, '') ILIKE '%categorias_agricolas%'
   OR COALESCE(p.with_check, '') ILIKE '%categorias_agricolas%'
ORDER BY p.schemaname, p.tablename, p.policyname;

-- ACL explícita, incluido PUBLIC: una ACL nula emplea los valores predeterminados.
SELECT c.relname AS tabla, CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(a.grantee) END AS beneficiario,
       pg_catalog.pg_get_userbyid(a.grantor) AS otorgante, a.privilege_type AS privilegio, a.is_grantable
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl, pg_catalog.acldefault('r', c.relowner))) a
WHERE n.nspname = 'public' AND c.relname IN ('categorias_agricolas', 'productos', 'alternativas_aprovechamiento')
ORDER BY c.relname, beneficiario, privilegio;

-- Privilegios efectivos por rol existente; no sustituyen la evaluación de RLS.
SELECT c.relname AS tabla, r.rolname AS rol, r.rolbypassrls, r.rolsuper,
       pg_catalog.has_schema_privilege(r.oid, n.oid, 'USAGE') AS uso_esquema,
       pg_catalog.has_table_privilege(r.oid, c.oid, 'SELECT') AS puede_select,
       pg_catalog.has_table_privilege(r.oid, c.oid, 'INSERT') AS puede_insert,
       pg_catalog.has_table_privilege(r.oid, c.oid, 'UPDATE') AS puede_update,
       pg_catalog.has_table_privilege(r.oid, c.oid, 'DELETE') AS puede_delete
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN pg_catalog.pg_roles r
WHERE n.nspname = 'public' AND c.relname IN ('categorias_agricolas', 'productos', 'alternativas_aprovechamiento')
  AND r.rolname IN ('anon', 'authenticated', 'postgres')
ORDER BY c.relname, r.rolname;

-- Permisos por columna, incluidas concesiones heredadas y de PUBLIC.
SELECT c.relname AS tabla, a.attname AS columna, r.rolname AS rol,
       pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'SELECT') AS puede_select,
       pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'INSERT') AS puede_insert,
       pg_catalog.has_column_privilege(r.oid, c.oid, a.attnum, 'UPDATE') AS puede_update
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
CROSS JOIN pg_catalog.pg_roles r
WHERE n.nspname = 'public' AND c.relname = 'categorias_agricolas'
  AND r.rolname IN ('anon', 'authenticated', 'postgres')
ORDER BY a.attnum, r.rolname;

-- Secuencias dependientes, identidad, ACL y permisos efectivos para insertar.
SELECT seq.oid::regclass AS secuencia, a.attname AS columna,
       pg_catalog.pg_get_userbyid(seq.relowner) AS propietario, seq.relacl AS acl_explicita,
       r.rolname AS rol, pg_catalog.has_sequence_privilege(r.oid, seq.oid, 'USAGE') AS puede_uso,
       pg_catalog.has_sequence_privilege(r.oid, seq.oid, 'SELECT') AS puede_select,
       pg_catalog.has_sequence_privilege(r.oid, seq.oid, 'UPDATE') AS puede_update
FROM pg_catalog.pg_class seq
JOIN pg_catalog.pg_depend d ON d.classid = 'pg_catalog.pg_class'::regclass AND d.objid = seq.oid
JOIN pg_catalog.pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid
CROSS JOIN pg_catalog.pg_roles r
WHERE seq.relkind = 'S' AND d.refobjid = pg_catalog.to_regclass('public.categorias_agricolas')
  AND d.deptype IN ('a', 'i') AND r.rolname IN ('anon', 'authenticated', 'postgres')
ORDER BY seq.oid::regclass::text, r.rolname;

-- Disparadores definidos sobre las tablas relacionadas, sin modificarlos.
SELECT t.tgrelid::regclass AS tabla, t.tgname AS disparador, t.tgenabled AS habilitado,
       t.tgisinternal AS interno, t.tgfoid::regprocedure AS funcion,
       pg_catalog.pg_get_triggerdef(t.oid, true) AS definicion
FROM pg_catalog.pg_trigger t
WHERE t.tgrelid IN (pg_catalog.to_regclass('public.categorias_agricolas'),
                    pg_catalog.to_regclass('public.productos'),
                    pg_catalog.to_regclass('public.alternativas_aprovechamiento'))
ORDER BY t.tgrelid::regclass::text, t.tgname;

-- Detecta referencias textuales en funciones y vistas; SQL dinámico u otros objetos pueden no aparecer.
SELECT n.nspname AS esquema, p.oid::regprocedure AS funcion,
       pg_catalog.pg_get_userbyid(p.proowner) AS propietario, p.prosecdef AS security_definer,
       p.proconfig AS configuracion, p.proacl AS acl
FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public', 'private') AND p.prokind = 'f'
  AND (p.prosrc ILIKE '%categorias_agricolas%' OR p.prosrc ILIKE '%id_categoria%')
ORDER BY n.nspname, p.proname;
SELECT schemaname, viewname, definition FROM pg_catalog.pg_views
WHERE schemaname IN ('public', 'private')
  AND (definition ILIKE '%categorias_agricolas%' OR definition ILIKE '%id_categoria%')
ORDER BY schemaname, viewname;

-- Busca nombres vacíos o duplicados según una normalización propuesta, sin asumir que exista unicidad.
SELECT count(*) AS total, count(*) FILTER (WHERE nombre_categoria IS NULL) AS nombres_nulos,
       count(*) FILTER (WHERE pg_catalog.btrim(nombre_categoria) = '') AS nombres_vacios
FROM public.categorias_agricolas;
SELECT pg_catalog.lower(pg_catalog.btrim(nombre_categoria)) AS nombre_normalizado,
       count(*) AS repeticiones, pg_catalog.array_agg(id_categoria ORDER BY id_categoria) AS ids
FROM public.categorias_agricolas
WHERE nombre_categoria IS NOT NULL
GROUP BY pg_catalog.lower(pg_catalog.btrim(nombre_categoria)) HAVING count(*) > 1
ORDER BY nombre_normalizado;

-- Conteos independientes evitan multiplicar filas entre productos y recomendaciones.
SELECT c.id_categoria, c.nombre_categoria,
       (SELECT count(*) FROM public.productos p WHERE p.id_categoria = c.id_categoria) AS productos_asociados,
       (SELECT count(*) FROM public.alternativas_aprovechamiento a WHERE a.id_categoria = c.id_categoria) AS recomendaciones_especificas
FROM public.categorias_agricolas c ORDER BY c.nombre_categoria, c.id_categoria;
SELECT count(*) AS recomendaciones_generales
FROM public.alternativas_aprovechamiento WHERE id_categoria IS NULL;
