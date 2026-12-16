-- FASE-01.3. Exportar el único resultado como CSV desde SQL Editor.
-- Se consultan catálogos. Las expresiones y los cuerpos solo generan huellas.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '30s';

WITH
-- Inventario explícito para detectar también objetos ausentes.
objetivos(esquema, nombre) AS (
  VALUES
    ('public','productos'), ('public','fases_comercializacion'),
    ('public','historial_fases_producto'), ('public','categorias_agricolas'),
    ('public','alternativas_aprovechamiento'),
    ('public','movimientos_inventario'), ('public','pedidos'), ('public','detalles_pedido'),
    ('public','conversaciones_privadas'), ('public','solicitudes_contacto'),
    ('public','alertas_notificaciones'), ('public','neg01_actualizaciones'),
    -- FASE-01.3.2. Solo metadatos de entrega y autorización, sin tokens ni valores.
    ('public','dispositivos_fcm'), ('private','agro_operaciones_comerciales'),
    ('public','usuarios'), ('public','tipos_usuario'),
    ('private','negociaciones_comerciales'), ('private','propuestas_comerciales'),
    ('private','eventos_negociacion'), ('private','ventas_externas'),
    ('private','reservas_pedido'), ('private','recibos_pedido'), ('private','eventos_pedido'),
    ('private','agro_inventario_corte'), ('private','agro_inventario_piloto'),
    ('private','ped01_confirmacion_piloto'), ('cron','job'), ('cron','job_run_details')
),
relaciones AS (
  SELECT c.*, n.nspname AS esquema, n.nspname || '.' || c.relname AS objeto
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE c.relkind IN ('r','p','v','m','f')
    AND (EXISTS (SELECT FROM objetivos o WHERE o.esquema=n.nspname AND o.nombre=c.relname)
      OR (n.nspname IN ('public','private','agro_direct_sale_private')
          AND c.relname ~ '(fase|organica|push|notifica|catalogo_agricola|vida_util|madura|cosecha|fcm)'))
),
rutinas AS (
  SELECT p.*, n.nspname AS esquema,
         format('%I.%I(%s)', n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)) AS objeto
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE p.prokind IN ('f','p')
    AND ((n.nspname IN ('public','private','agro_direct_sale_private')
          AND p.proname ~ '(fase|venta_directa|alternativos|organico|organica|producto|can_view_product|inventario|pedido|ped01|^neg01_|^comp01_|^chat06_|has_role|jwt_user_id|categoria|estadisticas|^agro_.*venta_externa|push)')
      -- Helpers de autorización general, resumen y entrega de avisos.
      OR (n.nspname IN ('public','private') AND p.proname ~ '(operacion_habilitada|rechazar_operacion|motivo_confirmacion|resumir_mis_publicaciones|notifica|fcm|reserva|vida_util|cosecha)')
      OR (n.nspname='auth' AND p.proname='uid')
      OR (n.nspname='cron' AND p.proname IN ('schedule','schedule_in_database','unschedule','alter_job'))
      OR EXISTS (SELECT FROM pg_trigger t JOIN relaciones r ON r.oid=t.tgrelid
                 WHERE t.tgfoid=p.oid AND NOT t.tgisinternal))
),
roles_cliente AS (
  SELECT oid, rolname FROM pg_roles WHERE rolname IN
    ('anon','authenticated','service_role','agro_direct_sale_executor')
),
extensiones(nombre) AS (
  VALUES ('pg_cron'), ('pg_net'), ('supabase_vault'), ('pgcrypto'), ('pgmq')
),
contratos(esquema,nombre) AS (
  VALUES ('public','agro_pasar_a_venta_directa'),
         ('private','agro_operacion_habilitada'), ('private','agro_exigir_operacion_habilitada'),
         ('private','agro_inventario_proteger_saldo'), ('private','agro_inventario_abrir'),
         ('private','ped01_proteger_producto'), ('private','ped01_guardar_capacidad'),
         ('public','agro_resumir_mis_publicaciones'), ('public','chat06_resolver_aviso'),
         ('public','chat06_autorizar_push'),
         ('public','agro_pasar_a_canales_alternativos'),
         ('public','agro_pasar_a_aprovechamiento_organico'),
         ('public','agro_listar_ofertas_organicas'),
         ('agro_direct_sale_private','jwt_user_id'),
         ('agro_direct_sale_private','agro_inventario_integrar_fase'),
         ('private','agro_inventario_cambio_fase'), ('private','ped01_comprometido'),
         ('private','can_view_product'), ('public','agro_confirmar_pedido'),
         ('public','agro_operar_pedido'), ('private','chat06_notificar_evento_comercial')
),
-- ACL declaradas y acceso efectivo son observaciones distintas de RLS.
acl AS (
  SELECT 'relacion' AS tipo, r.objeto, a.*
  FROM relaciones r CROSS JOIN LATERAL aclexplode(coalesce(r.relacl, acldefault('r',r.relowner))) a
  UNION ALL
  SELECT 'columna', r.objeto || '.' || c.attname, a.*
  FROM relaciones r JOIN pg_attribute c ON c.attrelid=r.oid AND c.attnum>0 AND NOT c.attisdropped
  CROSS JOIN LATERAL aclexplode(c.attacl) a
  UNION ALL
  SELECT 'rutina', p.objeto, a.*
  FROM rutinas p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a
  UNION ALL
  SELECT 'esquema', n.nspname::text, a.*
  FROM pg_namespace n
  CROSS JOIN LATERAL aclexplode(coalesce(n.nspacl, acldefault('n',n.nspowner))) a
  WHERE n.nspname IN ('public','private','agro_direct_sale_private','cron','net','vault')
),
-- Cada fila identifica un objeto y guarda atributos de catálogo en JSON.
resultado(seccion,objeto,elemento,detalle) AS (
  SELECT 'entorno','postgres','inspeccion',
         jsonb_build_object('version',current_setting('server_version'),
                            'solo_lectura',current_setting('transaction_read_only'))
  UNION ALL
  SELECT 'presencia', o.esquema || '.' || o.nombre, 'esperado',
         jsonb_build_object('existe',r.oid IS NOT NULL)
  FROM objetivos o LEFT JOIN relaciones r ON r.esquema=o.esquema AND r.relname=o.nombre
  UNION ALL
  SELECT 'presencia_rutina',c.esquema || '.' || c.nombre,'firmas',
         jsonb_build_object('cantidad',count(p.oid))
  FROM contratos c LEFT JOIN rutinas p ON p.esquema=c.esquema AND p.proname=c.nombre
  GROUP BY c.esquema,c.nombre
  UNION ALL
  SELECT 'relacion',r.objeto,'configuracion',
         jsonb_build_object('tipo',r.relkind,'propietario',pg_get_userbyid(r.relowner),
                            'rls',r.relrowsecurity,'rls_forzada',r.relforcerowsecurity)
  FROM relaciones r
  UNION ALL
  SELECT 'columna',r.objeto,a.attname,
         jsonb_build_object('tipo',format_type(a.atttypid,a.atttypmod),
                            'posicion',a.attnum,'not_null',a.attnotnull,
                            'identidad',a.attidentity,'generada',a.attgenerated,
                            'huella_default_o_generada',md5(pg_get_expr(d.adbin,d.adrelid)))
  FROM relaciones r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped
  LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
  UNION ALL
  SELECT 'restriccion',r.objeto,c.conname,
         jsonb_build_object('tipo',c.contype,'validada',c.convalidated,'diferible',c.condeferrable,
                            'diferida',c.condeferred,'referencia',nullif(c.confrelid,0)::regclass::text,
                            'columnas',ARRAY(SELECT a.attname FROM unnest(c.conkey) WITH ORDINALITY k(num,pos)
                                             JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum=k.num ORDER BY k.pos),
                            'huella',md5(pg_get_constraintdef(c.oid)))
  FROM relaciones r JOIN pg_constraint c ON c.conrelid=r.oid
  UNION ALL
  SELECT 'indice',r.objeto,ci.relname,
         jsonb_build_object('unico',i.indisunique,'valido',i.indisvalid,
                            'parcial',i.indpred IS NOT NULL,'huella',md5(pg_get_indexdef(i.indexrelid)))
  FROM relaciones r JOIN pg_index i ON i.indrelid=r.oid JOIN pg_class ci ON ci.oid=i.indexrelid
  UNION ALL
  SELECT 'rutina',p.objeto,'contrato',
         jsonb_build_object('retorno',pg_get_function_result(p.oid),'propietario',pg_get_userbyid(p.proowner),
                            'security_definer',p.prosecdef,'volatilidad',p.provolatile,
                            'search_path_fijado',EXISTS (SELECT FROM unnest(p.proconfig) x WHERE x LIKE 'search_path=%'),
                            'menciona_auth_uid',p.prosrc ~* 'auth[.]uid[[:space:]]*[(]',
                            'menciona_jwt',p.prosrc ~* '(jwt_user_id|request[.]jwt[.])',
                            'menciona_has_role',p.prosrc ~* 'has_role[[:space:]]*[(]',
                            -- Misma normalización del cuerpo que exige HAB-02.1.
                            'sha256_cuerpo',encode(sha256(convert_to(replace(p.prosrc,E'\r\n',E'\n'),'UTF8')),'hex'),
                            'huella',md5(pg_get_functiondef(p.oid)))
  FROM rutinas p
  UNION ALL
  SELECT 'politica',r.objeto,p.polname,
         jsonb_build_object('comando',p.polcmd,'permisiva',p.polpermissive,
                            'roles',ARRAY(SELECT CASE WHEN rol=0 THEN 'PUBLIC' ELSE pg_get_userbyid(rol)::text END
                                          FROM unnest(p.polroles) AS u(rol) ORDER BY rol),
                            'huella_using',md5(pg_get_expr(p.polqual,p.polrelid)),
                            'huella_with_check',md5(pg_get_expr(p.polwithcheck,p.polrelid)),
                            'menciona_identidad',(coalesce(pg_get_expr(p.polqual,p.polrelid),'') ||
                              ' ' || coalesce(pg_get_expr(p.polwithcheck,p.polrelid),''))
                              ~* '(auth[.]uid|jwt_user_id|has_role|current_user)')
  FROM relaciones r JOIN pg_policy p ON p.polrelid=r.oid
  UNION ALL
  SELECT 'trigger',r.objeto,t.tgname,
         jsonb_build_object('rutina',t.tgfoid::regprocedure::text,'habilitado',t.tgenabled,
                            'diferible',t.tgdeferrable,'diferido',t.tginitdeferred,
                            'huella',md5(pg_get_triggerdef(t.oid)))
  FROM relaciones r JOIN pg_trigger t ON t.tgrelid=r.oid AND NOT t.tgisinternal
  UNION ALL
  SELECT 'publicacion',r.objeto,p.pubname,
         jsonb_build_object('insert',p.pubinsert,'update',p.pubupdate,'delete',p.pubdelete)
  FROM relaciones r JOIN pg_publication_tables pt ON pt.schemaname=r.esquema AND pt.tablename=r.relname
  JOIN pg_publication p ON p.pubname=pt.pubname
  UNION ALL
  SELECT 'realtime',o.esquema || '.' || o.nombre,'supabase_realtime',
         jsonb_build_object('publicada',EXISTS (
           SELECT FROM pg_publication_tables p WHERE p.pubname='supabase_realtime'
             AND p.schemaname=o.esquema AND p.tablename=o.nombre))
  FROM objetivos o
  WHERE o.esquema='public' AND o.nombre IN ('productos','neg01_actualizaciones','alertas_notificaciones')
  UNION ALL
  SELECT 'acl_' || a.tipo,a.objeto,a.privilege_type,
         jsonb_build_object('otorgante',pg_get_userbyid(a.grantor),
                            'receptor',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee)::text END,
                            'delegable',a.is_grantable)
  FROM acl a
  UNION ALL
  SELECT 'permiso_efectivo',r.objeto,c.rolname,
         jsonb_build_object('schema_usage',has_schema_privilege(c.oid,r.relnamespace,'USAGE'),
                            'select',has_table_privilege(c.oid,r.oid,'SELECT'),
                            'insert',has_table_privilege(c.oid,r.oid,'INSERT'),
                            'update',has_table_privilege(c.oid,r.oid,'UPDATE'),
                            'delete',has_table_privilege(c.oid,r.oid,'DELETE'),
                            'truncate',has_table_privilege(c.oid,r.oid,'TRUNCATE'))
  FROM relaciones r CROSS JOIN roles_cliente c
  UNION ALL
  SELECT 'permiso_columna',r.objeto || '.' || a.attname,c.rolname,
         jsonb_build_object('insert',has_column_privilege(c.oid,r.oid,a.attnum,'INSERT'),
                            'update',has_column_privilege(c.oid,r.oid,a.attnum,'UPDATE'))
  FROM relaciones r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped
  CROSS JOIN roles_cliente c
  WHERE r.relname IN ('productos','historial_fases_producto','movimientos_inventario')
  UNION ALL
  SELECT 'permiso_rutina',p.objeto,c.rolname,
         jsonb_build_object('schema_usage',has_schema_privilege(c.oid,p.pronamespace,'USAGE'),
                            'execute',has_function_privilege(c.oid,p.oid,'EXECUTE'))
  FROM rutinas p CROSS JOIN roles_cliente c
  UNION ALL
  SELECT 'rol',r.rolname,'atributos',
         jsonb_build_object('login',r.rolcanlogin,'superusuario',r.rolsuper,
                            'bypassrls',r.rolbypassrls,'hereda',r.rolinherit)
  FROM pg_roles r WHERE r.oid IN (SELECT proowner FROM rutinas UNION SELECT relowner FROM relaciones
                                 UNION SELECT oid FROM roles_cliente)
  UNION ALL
  SELECT 'membresia',c.rolname,r.rolname,
         jsonb_build_object('miembro',pg_has_role(c.oid,r.oid,'MEMBER'),
                            'uso_heredado',pg_has_role(c.oid,r.oid,'USAGE'))
  FROM roles_cliente c CROSS JOIN pg_roles r
  WHERE r.oid <> c.oid AND r.oid IN (SELECT proowner FROM rutinas UNION SELECT relowner FROM relaciones)
  UNION ALL
  SELECT 'extension',x.nombre,'disponibilidad',
         jsonb_build_object('disponible',a.name IS NOT NULL,'version_disponible',a.default_version,
                            'instalada',e.oid IS NOT NULL,'version_instalada',e.extversion,
                            'esquema',n.nspname,'propietario',pg_get_userbyid(e.extowner))
  FROM extensiones x LEFT JOIN pg_available_extensions a ON a.name=x.nombre
  LEFT JOIN pg_extension e ON e.extname=x.nombre LEFT JOIN pg_namespace n ON n.oid=e.extnamespace
  UNION ALL
  -- Dependencias registradas. PostgreSQL puede omitir llamadas dentro de PL/pgSQL.
  SELECT 'dependencia',p.objeto,pg_describe_object(d.refclassid,d.refobjid,d.refobjsubid),
         jsonb_build_object('tipo',d.deptype)
  FROM rutinas p JOIN pg_depend d ON d.classid='pg_proc'::regclass AND d.objid=p.oid
  UNION ALL
  -- Indicios por nombre, sin exportar cuerpos. Revisar sobrecargas y SQL dinámico aparte.
  SELECT DISTINCT 'posible_llamada',p.objeto,q.proname::text,
         jsonb_build_object('fuente','mención textual sin resolver firma')
  FROM rutinas p JOIN rutinas q ON strpos(lower(p.prosrc),lower(q.proname)) > 0
  WHERE p.oid <> q.oid AND p.proname ~ '^(agro_pasar_a_|agro_inventario_|ped01_|agro_confirmar_pedido|chat06_)'
  UNION ALL
  SELECT 'cron','cron.job','inventario',
         jsonb_build_object('catalogo_presente',to_regclass('cron.job') IS NOT NULL,
                            'trabajos_activos','verificar en el panel Cron autorizado')
)
SELECT seccion,objeto,elemento,detalle
FROM resultado
ORDER BY seccion,objeto,elemento,detalle::text;

ROLLBACK;
