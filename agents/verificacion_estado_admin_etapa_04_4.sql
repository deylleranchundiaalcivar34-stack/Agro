-- Ejecutar como postgres en consultas separadas antes y después de confirmar el ROLLBACK.
-- Las listas de permisos efectivos enumeran los permisos concedidos de cada rol.
WITH objetos AS (
  SELECT 'public.categorias_agricolas'::regclass AS tabla,
    'public.categorias_agricolas_id_categoria_seq'::regclass AS secuencia
), columnas AS (
  SELECT a.attname, a.attnum, a.attacl
  FROM pg_catalog.pg_attribute a, objetos o
  WHERE a.attrelid = o.tabla AND a.attnum > 0 AND NOT a.attisdropped
), restricciones AS (
  -- Incluye referencias tanto entrantes como salientes y su definición completa.
  SELECT c.oid, c.conname, c.contype,
    pg_catalog.jsonb_build_object(
      'nombre', c.conname, 'tabla', c.conrelid::regclass::text,
      'referencia', CASE WHEN c.contype = 'f' THEN c.confrelid::regclass::text END,
      'definicion', pg_catalog.pg_get_constraintdef(c.oid), 'validada', c.convalidated,
      'diferible', c.condeferrable, 'inicialmente_diferida', c.condeferred) AS detalle
  FROM pg_catalog.pg_constraint c, objetos o
  WHERE c.conrelid = o.tabla OR c.confrelid = o.tabla
), permisos AS (
  SELECT r.rolname,
    ARRAY(SELECT p FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']) p
      WHERE pg_catalog.has_table_privilege(r.oid, o.tabla, p) ORDER BY p) AS tabla,
    (SELECT pg_catalog.jsonb_object_agg(c.attname,
      ARRAY(SELECT p FROM pg_catalog.unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) p
        WHERE pg_catalog.has_column_privilege(r.oid, o.tabla, c.attnum, p) ORDER BY p))
      FROM columnas c) AS columnas,
    ARRAY(SELECT p FROM pg_catalog.unnest(ARRAY['SELECT','UPDATE','USAGE']) p
      WHERE pg_catalog.has_sequence_privilege(r.oid, o.secuencia, p) ORDER BY p) AS secuencia
  FROM pg_catalog.pg_roles r CROSS JOIN objetos o
), eliminar AS (
  -- Conserva la ausencia de la RPC como un estado comparable antes y después.
  SELECT pg_catalog.to_regprocedure('public.agro_admin_eliminar_categoria(integer)') AS oid
), estado AS (
  SELECT pg_catalog.jsonb_build_object(
    'categorias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(c) ORDER BY c.id_categoria)
      FROM public.categorias_agricolas c), '[]'::jsonb),
    'acl', pg_catalog.jsonb_build_object(
      'tabla', (SELECT pg_catalog.to_jsonb(c.relacl) FROM pg_catalog.pg_class c WHERE c.oid = o.tabla),
      'columnas', (SELECT pg_catalog.jsonb_object_agg(c.attname, pg_catalog.to_jsonb(c.attacl)) FROM columnas c),
      'secuencia', (SELECT pg_catalog.to_jsonb(c.relacl) FROM pg_catalog.pg_class c WHERE c.oid = o.secuencia)),
    'permisos_efectivos', (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(p) ORDER BY p.rolname COLLATE "C") FROM permisos p),
    'estado_secuencia', (SELECT pg_catalog.jsonb_build_object('last_value', s.last_value, 'is_called', s.is_called)
      FROM public.categorias_agricolas_id_categoria_seq s),
    'rls', (SELECT pg_catalog.jsonb_build_object('habilitado', c.relrowsecurity, 'forzado', c.relforcerowsecurity)
      FROM pg_catalog.pg_class c WHERE c.oid = o.tabla),
    'politicas', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'nombre', p.polname, 'comando', p.polcmd, 'permisiva', p.polpermissive,
        'roles', p.polroles, 'using', pg_catalog.pg_get_expr(p.polqual, p.polrelid),
        'with_check', pg_catalog.pg_get_expr(p.polwithcheck, p.polrelid)) ORDER BY p.polname COLLATE "C")
      FROM pg_catalog.pg_policy p WHERE p.polrelid = o.tabla), '[]'::jsonb),
    'restricciones', COALESCE((SELECT pg_catalog.jsonb_agg(c.detalle ORDER BY c.conname COLLATE "C", c.oid)
      FROM restricciones c), '[]'::jsonb),
    'claves_foraneas', COALESCE((SELECT pg_catalog.jsonb_agg(c.detalle ORDER BY c.conname COLLATE "C", c.oid)
      FROM restricciones c WHERE c.contype = 'f'), '[]'::jsonb),
    'triggers', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'nombre', t.tgname, 'definicion', pg_catalog.pg_get_triggerdef(t.oid),
        'habilitacion', t.tgenabled, 'interno', t.tgisinternal) ORDER BY t.tgname COLLATE "C")
      FROM pg_catalog.pg_trigger t WHERE t.tgrelid = o.tabla), '[]'::jsonb),
    'reglas', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'nombre', r.rulename, 'definicion', pg_catalog.pg_get_ruledef(r.oid),
        'habilitacion', r.ev_enabled) ORDER BY r.rulename COLLATE "C")
      FROM pg_catalog.pg_rewrite r WHERE r.ev_class = o.tabla), '[]'::jsonb),
    'indices', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'definicion', pg_catalog.pg_get_indexdef(i.indexrelid), 'valido', i.indisvalid, 'listo', i.indisready)
        ORDER BY c.relname COLLATE "C")
      FROM pg_catalog.pg_index i JOIN pg_catalog.pg_class c ON c.oid = i.indexrelid
      WHERE i.indrelid = o.tabla), '[]'::jsonb),
    'rpc', pg_catalog.jsonb_build_object(
      'listar', (SELECT pg_catalog.jsonb_build_object(
          'definicion', pg_catalog.pg_get_functiondef(p.oid), 'acl', pg_catalog.to_jsonb(p.proacl),
          'propietario', pg_catalog.pg_get_userbyid(p.proowner))
        FROM pg_catalog.pg_proc p WHERE p.oid = pg_catalog.to_regprocedure('public.agro_admin_listar_categorias(text)')),
      'crear', pg_catalog.to_regprocedure('public.agro_admin_crear_categoria(text)') IS NOT NULL,
      'editar', pg_catalog.to_regprocedure('public.agro_admin_editar_categoria(integer,text)') IS NOT NULL,
      'eliminar', pg_catalog.jsonb_build_object(
        'existe', p.oid IS NOT NULL,
        'definicion', pg_catalog.pg_get_functiondef(p.oid),
        'propietario', pg_catalog.pg_get_userbyid(p.proowner),
        'acl', pg_catalog.to_jsonb(p.proacl),
        'execute_efectivo', CASE WHEN p.oid IS NOT NULL THEN (
          SELECT pg_catalog.jsonb_object_agg(r.rolname,
            pg_catalog.has_function_privilege(r.oid, p.oid, 'EXECUTE'))
          FROM pg_catalog.pg_roles r
        ) END))
  ) AS fotografia
  FROM objetos o CROSS JOIN eliminar e
  LEFT JOIN pg_catalog.pg_proc p ON p.oid = e.oid
)
SELECT fotografia, pg_catalog.md5(fotografia::text) AS huella_estado
FROM estado;
