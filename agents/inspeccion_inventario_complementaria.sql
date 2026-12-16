-- AGRO+ · Etapa 02.2.1. Inspección dirigida de rutinas relacionadas con inventario.
-- Ejecutar el archivo completo manualmente, solo con autorización.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;

-- Búsqueda por esquema y nombre exactos, incluyendo todas las sobrecargas.
WITH objetivos(esquema, nombre) AS (
  VALUES
    ('public','agro_pasar_a_venta_directa'),
    ('public','agro_pasar_a_canales_alternativos'),
    ('public','agro_pasar_a_aprovechamiento_organico'),
    ('public','agro_impedir_venta_organica'),
    ('public','agro_proteger_producto_antes_delete'),
    ('public','agro_producto_delete_estado'),
    ('public','agro_eliminar_producto_definitivo'),
    ('private','proteger_eliminacion_producto'),
    ('private','record_initial_product_phase'),
    ('private','can_access_order'),
    ('private','notify_contact_request'),
    ('private','notify_new_chat_message'),
    ('public','respond_to_contact_request'),
    ('private','respond_to_contact_request')
),
rutinas AS (
  SELECT o.esquema, o.nombre, p.oid, p.prokind, p.proowner, p.prosecdef,
         p.provolatile, p.proconfig, p.proacl, n.oid AS esquema_oid,
         p.prosrc AS cuerpo
  FROM objetivos o
  LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = o.esquema
  LEFT JOIN pg_catalog.pg_proc p ON p.pronamespace = n.oid AND p.proname = o.nombre
    AND p.prokind IN ('f','p')
),
roles AS (
  SELECT oid, rolname FROM pg_catalog.pg_roles
  WHERE rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor')
),
-- Las huellas y señales léxicas permiten orientar la revisión sin devolver ni
-- ejecutar cuerpos SQL. Las coincidencias pueden estar en comentarios o texto.
firmas AS (
  SELECT r.esquema, r.nombre, pg_catalog.jsonb_build_object(
    'argumentos_identidad',pg_catalog.pg_get_function_identity_arguments(r.oid),
    'retorno',pg_catalog.pg_get_function_result(r.oid),
    'clase',r.prokind,'propietario',pg_catalog.pg_get_userbyid(r.proowner),
    'security_definer',r.prosecdef,'volatilidad',r.provolatile,
    'search_path', (SELECT pg_catalog.substr(x.ajuste,13)
                    FROM pg_catalog.unnest(r.proconfig) AS x(ajuste)
                    WHERE x.ajuste LIKE 'search_path=%'),
    'huella_definicion',pg_catalog.md5(pg_catalog.pg_get_functiondef(r.oid)),
    'huella_cuerpo_lf',pg_catalog.md5(pg_catalog.replace(r.cuerpo,E'\r\n',E'\n')),
    'execute_public',EXISTS (
      SELECT 1 FROM pg_catalog.aclexplode(COALESCE(r.proacl,pg_catalog.acldefault('f',r.proowner))) a
      WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
    ),
    'accesos',COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'rol',a.rolname,'execute',pg_catalog.has_function_privilege(a.oid,r.oid,'EXECUTE'),
        'uso_esquema',pg_catalog.has_schema_privilege(a.oid,r.esquema_oid,'USAGE')
      ) ORDER BY a.rolname) FROM roles a
    ),'[]'::jsonb),
    'indicios_cuerpo',pg_catalog.jsonb_build_object(
      'menciona_productos',r.cuerpo ~* '\mproductos\M',
      'menciona_cantidad',r.cuerpo ~* '\mcantidad_disponible\M',
      'menciona_unidad',r.cuerpo ~* '\munidad_medida\M',
      'menciona_fase',r.cuerpo ~* '\mid_fase_actual\M',
      'menciona_visibilidad',r.cuerpo ~* '\mestado_publicacion\M',
      'menciona_update',r.cuerpo ~* '\mupdate\M',
      'menciona_insert',r.cuerpo ~* '\minsert\M',
      'menciona_delete',r.cuerpo ~* '\mdelete\M',
      'menciona_bloqueo_fila',r.cuerpo ~* '\mfor[[:space:]]+update\M',
      'menciona_alertas',r.cuerpo ~* '\malertas_notificaciones\M',
      'menciona_historial',r.cuerpo ~* '\mhistorial_fases_producto\M'
    ),
    'dependencias_registradas',COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'clase',i.type,'esquema',i.schema,'identidad',i.identity,'tipo_dependencia',d.deptype
      ) ORDER BY i.type,i.identity,d.deptype)
      FROM pg_catalog.pg_depend d
      CROSS JOIN LATERAL pg_catalog.pg_identify_object(d.refclassid,d.refobjid,d.refobjsubid) i
      WHERE d.classid = 'pg_catalog.pg_proc'::pg_catalog.regclass AND d.objid = r.oid
    ),'[]'::jsonb),
    'politicas_referentes',COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'tabla',p.polrelid::pg_catalog.regclass::text,'politica',p.polname,'comando',p.polcmd
      ) ORDER BY p.polrelid::pg_catalog.regclass::text,p.polname)
      FROM pg_catalog.pg_policy p
      WHERE EXISTS (
        SELECT 1 FROM pg_catalog.pg_depend d
        WHERE d.classid = 'pg_catalog.pg_policy'::pg_catalog.regclass AND d.objid = p.oid
          AND d.refclassid = 'pg_catalog.pg_proc'::pg_catalog.regclass AND d.refobjid = r.oid
      )
    ),'[]'::jsonb),
    'triggers_referentes',COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'tabla',g.tgrelid::pg_catalog.regclass::text,'nombre',g.tgname,
        'habilitacion',g.tgenabled,'eventos',g.tgtype
      ) ORDER BY g.tgrelid::pg_catalog.regclass::text,g.tgname)
      FROM pg_catalog.pg_trigger g WHERE g.tgfoid = r.oid AND NOT g.tgisinternal
    ),'[]'::jsonb)
  ) AS datos
  FROM rutinas r WHERE r.oid IS NOT NULL
),
resultado AS (
  SELECT o.esquema,o.nombre,COALESCE((
    SELECT pg_catalog.jsonb_agg(f.datos ORDER BY f.datos->>'argumentos_identidad')
    FROM firmas f WHERE f.esquema = o.esquema AND f.nombre = o.nombre
  ),'[]'::jsonb) AS firmas
  FROM objetivos o
)
-- La lista de nombres conserva los objetivos sin coincidencias en el catálogo.
SELECT pg_catalog.jsonb_build_object(
  'solo_lectura',pg_catalog.current_setting('transaction_read_only'),
  'version_servidor',pg_catalog.current_setting('server_version'),
  'captura',pg_catalog.transaction_timestamp(),
  'rutinas',pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'esquema',esquema,'nombre',nombre,'existe',pg_catalog.jsonb_array_length(firmas) > 0,
    'firmas',firmas) ORDER BY esquema,nombre)
) AS inspeccion_inventario_complementaria
FROM resultado
WHERE pg_catalog.current_setting('transaction_read_only') = 'on'
HAVING pg_catalog.count(*) > 0;

ROLLBACK;
