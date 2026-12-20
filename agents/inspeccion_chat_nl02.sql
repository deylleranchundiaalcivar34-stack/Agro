-- CHAT-NL02 · Inspección de catálogos para exportar un solo resultado CSV.
-- Ejecutar el bloque entero. No lee filas de Agro+, cuerpos en claro ni valores de configuración.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

WITH
-- Contrato mínimo por objeto. Las ausencias se informan incluso sin los esquemas de Supabase.
objetivos(esquema,nombre,campos,canal) AS (VALUES
 ('public','conversaciones_privadas','id_conversacion usuario_menor usuario_mayor creada_en habilitada_en','chat'),
 ('public','conversaciones_chats_historicos','id_chat id_conversacion',NULL),
 ('public','chats_negociacion','id_chat id_comprador id_producto',NULL),
 ('public','perfiles_contacto_publicos','id_usuario nombre_publico avatar_url',NULL),
 ('public','mensajes','id_mensaje id_conversacion id_chat id_remitente fecha_hora_envio tipo_contenido contenido adjunto_ruta','chat'),
 ('public','chats_lecturas','id_chat id_usuario leido_hasta updated_at','chat'),
 ('public','chat04_lecturas','id_conversacion id_usuario leido_hasta','chat'),
 ('public','solicitudes_contacto','id_solicitud id_conversacion id_producto id_comprador id_destinatario estado_solicitud created_at responded_at mensaje_inicial cantidad_solicitada','chat'),
 ('public','chat03_tarjetas_solicitud','id_solicitud id_conversacion id_chat_historico estado_solicitud id_destinatario id_comprador id_producto',NULL),
 ('public','neg01_actualizaciones','id_conversacion revision','comercial'),
 ('public','alertas_notificaciones','id_notificacion id_usuario_receptor titulo mensaje_cuerpo leida creada_en referencia_tipo referencia_id','perfil'),
 ('public','dispositivos_fcm','id_usuario token',NULL),
 ('public','productos','id_producto id_productor estado_publicacion id_fase_actual unidad_medida cantidad_disponible precio_unitario',NULL),
 ('public','fases_comercializacion','id_fase nombre_fase',NULL),
 ('public','fotografias_producto','id_producto url_fotografia',NULL),
 ('public','movimientos_inventario','id_movimiento id_producto id_reserva id_evento_pedido tipo saldo_anterior saldo_posterior',NULL),
 ('public','pedidos','id_pedido id_conversacion id_negociacion id_comprador id_productor estado_pedido revision_ciclo confirmado_en origen',NULL),
 ('public','detalles_pedido','id_detalle id_pedido id_producto cantidad_solicitada unidad_pactada',NULL),
 ('private','chat03_hilos_aislados','id_chat aislado_en',NULL),
 ('private','chat05_push_emitidos','evento referencia',NULL),
 ('private','chat05_entregas_v2','evento referencia dispositivo_hash aceptado_en',NULL),
 ('private','negociaciones_comerciales','id_negociacion id_conversacion id_solicitud id_comprador id_productor id_producto id_propuesta_actual origen estado',NULL),
 ('private','propuestas_comerciales','id_propuesta id_negociacion version id_autor id_responde estado cantidad unidad fase',NULL),
 ('private','eventos_negociacion','id_actor clave_operacion id_negociacion accion creado_en',NULL),
 ('private','eventos_pedido','id_evento id_actor id_pedido revision accion estado_anterior estado_nuevo ocurrido_en clave_operacion',NULL),
 ('private','reservas_pedido','id_reserva id_pedido id_producto',NULL),
 ('private','recibos_pedido','id_actor clave_operacion id_pedido',NULL),
 ('private','ventas_externas','id_producto',NULL),
 ('private','agro_operaciones_comerciales','operacion habilitada',NULL),
 ('storage','objects','bucket_id name',NULL),
 ('realtime','messages','',NULL)
),
rel AS (
 SELECT o.*, o.esquema||'.'||o.nombre AS objeto, c.oid, c.relkind, c.relrowsecurity,
        c.relforcerowsecurity, c.relreplident, c.reloptions, c.relowner, c.relacl, n.oid AS ns
 FROM objetivos o LEFT JOIN pg_namespace n ON n.nspname=o.esquema
 LEFT JOIN pg_class c ON c.relnamespace=n.oid AND c.relname=o.nombre AND c.relkind IN ('r','p','v','m','f')
),
cols AS (
 SELECT r.oid AS tabla,a.attnum,a.attname,a.atttypid,a.atttypmod,a.attnotnull,a.atthasdef,a.attacl
 FROM rel r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped
),
-- Comprobar específicamente la firma invocada, aunque exista otra sobrecarga del mismo nombre.
firmas(firma) AS (VALUES
 ('public.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
 ('public.chat03_responder_solicitud(uuid,boolean)'),
 ('public.chat04_marcar_lectura(uuid,timestamptz)'),
 ('private.chat03_acceso(uuid,boolean)'), ('private.can_access_chat(uuid)'),
 ('private.chat03_puede_ver_adjunto(text)'), ('private.chat03_prefijo_aislado(text)'),
 ('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)'),
 ('private.chat03_responder_solicitud(uuid,boolean)'),
 ('private.chat04_marcar_lectura(uuid,timestamptz)'), ('private.chat04_puede_escribir(text)'),
 ('private.notify_new_chat_message()'), ('private.notify_contact_request()'),
 ('private.chat06_notificar_evento_comercial()'),
 ('public.chat05_autorizar_push_v2(uuid,text,uuid)'),
 ('public.chat05_reservar_dispositivo_v2(text,uuid,text)'),
 ('public.chat05_finalizar_dispositivo_v2(text,uuid,text,uuid,boolean)'),
 ('public.chat06_resolver_aviso(text,uuid)'), ('public.chat06_autorizar_push(uuid,text,uuid)'),
 ('public.neg01_consultar(uuid)'),
 ('public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)'),
 ('public.comp01_listar(uuid,integer,timestamptz,uuid)'),
 ('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'),
 ('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'),
 ('public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)'),
 ('public.agro_consultar_pedido_acuerdo(uuid)'), ('public.agro_consultar_recibo_pedido(uuid,uuid)'),
 ('public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)'),
 ('public.agro_consultar_inventario(uuid)'),
 ('private.agro_negociacion_elegible(public.productos,text,text,numeric)')
),
-- Resolver las firmas compuestas solo si existe su tipo. No ejecutar ninguna RPC.
esperadas AS (
 SELECT firma, CASE WHEN firma NOT LIKE '%(public.productos,%' OR to_regtype('public.productos') IS NOT NULL
                     THEN to_regprocedure(firma)::oid END AS oid FROM firmas
),
-- tgtype 5 y 17 identifican AFTER INSERT y AFTER UPDATE por fila, respectivamente.
enlaces(tabla,nombre,funcion,tipo) AS (VALUES
 ('public.mensajes','mensajes_notify_chat_participant','private.notify_new_chat_message',5),
 ('public.solicitudes_contacto','solicitudes_contacto_notify_insert','private.notify_contact_request',5),
 ('public.solicitudes_contacto','solicitudes_contacto_notify_response','private.notify_contact_request',17),
 ('private.eventos_negociacion','chat06_aviso_comercial','private.chat06_notificar_evento_comercial',5)
),
trg AS (
 SELECT r.objeto,t.tgname,t.tgfoid,t.tgenabled,t.tgtype,
        n.nspname||'.'||p.proname AS funcion,md5(pg_get_triggerdef(t.oid)) AS huella
 FROM rel r JOIN pg_trigger t ON t.tgrelid=r.oid AND NOT t.tgisinternal
 JOIN pg_proc p ON p.oid=t.tgfoid JOIN pg_namespace n ON n.oid=p.pronamespace
),
rut AS (
 SELECT p.*, n.nspname AS esquema,
        format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes)) AS objeto
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE p.prokind='f' AND (p.oid IN (SELECT tgfoid FROM trg) OR
   (n.nspname IN ('public','private') AND
     (p.proname ~ '^(chat0[3-6]_|comp01_|neg01_|ped01_|agro_(inventario_|venta_externa_|motivo_|contexto_pedido|operacion_|exigir_operacion|negociacion_|pasar_a_))'
       OR n.nspname||'.'||p.proname IN (SELECT split_part(firma,'(',1) FROM firmas))))
),
-- Roles técnicos conocidos. Las demás identidades no se exportan por nombre.
roles AS (
 SELECT v.rol,p.oid,p.rolsuper,p.rolbypassrls FROM (VALUES
   ('anon'),('authenticated'),('authenticator'),('service_role'),('agro_direct_sale_executor')
 ) v(rol) LEFT JOIN pg_roles p ON p.rolname=v.rol
),
-- Separar concesiones declaradas y permisos efectivos, incluidos los de columna.
acl AS (
 SELECT r.objeto,'tabla' AS clase,x.* FROM rel r
 CROSS JOIN LATERAL aclexplode(coalesce(r.relacl,acldefault('r',r.relowner))) x WHERE r.oid IS NOT NULL
 UNION ALL
 SELECT r.objeto,'columna.'||c.attname,x.* FROM rel r JOIN cols c ON c.tabla=r.oid
 CROSS JOIN LATERAL aclexplode(c.attacl) x
 UNION ALL
 SELECT f.objeto,'función',x.* FROM rut f
 CROSS JOIN LATERAL aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) x
),
permisos AS (
 SELECT r.objeto,u.rol,has_schema_privilege(u.oid,r.ns,'USAGE') AS uso,
   ARRAY(SELECT priv FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) priv
         WHERE has_table_privilege(u.oid,r.oid,priv)) AS tabla,
   (SELECT jsonb_object_agg(priv,campos) FROM (
      SELECT priv,array_agg(c.attname ORDER BY c.attnum) AS campos
      FROM unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) priv
      JOIN cols c ON c.tabla=r.oid
      WHERE NOT has_table_privilege(u.oid,r.oid,priv)
        AND has_column_privilege(u.oid,r.oid,c.attnum,priv) GROUP BY priv
   ) excepciones) AS solo_columnas
 FROM rel r CROSS JOIN roles u WHERE r.oid IS NOT NULL AND u.oid IS NOT NULL
),
-- Un registro por sección y objeto. Solo metadatos, sin definiciones, condiciones ni argumentos en claro.
informe(seccion,objeto,estado,detalle) AS (
 SELECT '00_sesion','CHAT-NL02','CONTEXTO',jsonb_build_object(
   'aislamiento',current_setting('transaction_isolation'),'solo_lectura',current_setting('transaction_read_only'),
   'postgres',current_setting('server_version_num'),'fecha_utc',transaction_timestamp() AT TIME ZONE 'UTC')
 UNION ALL
 SELECT '01_rol',u.rol,CASE WHEN u.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END,
   jsonb_build_object('superusuario',u.rolsuper,'omite_rls',u.rolbypassrls,
    'otros_roles_asumibles', (SELECT count(*) FROM pg_roles g WHERE u.oid IS NOT NULL AND g.oid<>u.oid
        AND pg_has_role(u.oid,g.oid,'SET') AND NOT EXISTS (SELECT FROM roles v WHERE v.oid=g.oid)),
    'puede_asumir',ARRAY(SELECT v.rol FROM roles v WHERE v.oid<>u.oid AND pg_has_role(u.oid,v.oid,'SET') ORDER BY 1))
 FROM roles u
 UNION ALL
 SELECT '02_relacion',r.objeto,CASE WHEN r.oid IS NULL THEN 'AUSENTE'
   WHEN r.relkind<>CASE WHEN r.nombre='chat03_tarjetas_solicitud' THEN 'v' ELSE 'r' END
     AND NOT (r.relkind='p' AND r.nombre<>'chat03_tarjetas_solicitud') THEN 'REVISAR TIPO'
   WHEN cardinality(faltan)>0 THEN 'FALTAN COLUMNAS'
   WHEN r.relkind='v' AND NOT coalesce(r.reloptions && ARRAY['security_invoker=true','security_invoker=on'],false) THEN 'REVISAR VISTA'
   WHEN r.relkind IN ('r','p') AND NOT r.relrowsecurity THEN 'REVISAR RLS' ELSE 'PRESENTE' END,
   jsonb_build_object('tipo',r.relkind,'rls',r.relrowsecurity,'rls_forzada',r.relforcerowsecurity,
     'identidad_replica',r.relreplident,'faltan',faltan,
     'vista_invocador',CASE WHEN r.relkind='v' THEN coalesce(r.reloptions && ARRAY['security_invoker=true','security_invoker=on'],false) END,
     'columnas',(SELECT jsonb_agg(jsonb_build_object('nombre',c.attname,
       'tipo',format_type(c.atttypid,c.atttypmod),'no_nula',c.attnotnull,'con_default',c.atthasdef)
       ORDER BY c.attnum) FROM cols c WHERE c.tabla=r.oid))
 FROM rel r CROSS JOIN LATERAL (SELECT ARRAY(
   SELECT campo FROM unnest(string_to_array(r.campos,' ')) campo
   WHERE NOT EXISTS (SELECT FROM cols c WHERE c.tabla=r.oid AND c.attname=campo)
 ) AS faltan) revision
 UNION ALL
 SELECT '03_indices',r.objeto,CASE WHEN count(i.indexrelid)=0 THEN 'SIN INDICES'
   WHEN bool_and(i.indisvalid AND i.indisready) THEN 'INVENTARIO' ELSE 'REVISAR' END,
   coalesce(jsonb_agg(jsonb_build_object('nombre',ic.relname,'metodo',m.amname,'unico',i.indisunique,
    'primario',i.indisprimary,'valido',i.indisvalid,'listo',i.indisready,'parcial',i.indpred IS NOT NULL,
    'claves',ARRAY(SELECT coalesce(a.attname::text,'<expresion>') FROM unnest(i.indkey) WITH ORDINALITY k(num,pos)
      LEFT JOIN cols a ON a.tabla=r.oid AND a.attnum=k.num WHERE k.pos<=i.indnkeyatts ORDER BY k.pos),
    'huella',md5(pg_get_indexdef(i.indexrelid))) ORDER BY ic.relname) FILTER (WHERE i.indexrelid IS NOT NULL),'[]')
 FROM rel r LEFT JOIN pg_index i ON i.indrelid=r.oid LEFT JOIN pg_class ic ON ic.oid=i.indexrelid
 LEFT JOIN pg_am m ON m.oid=ic.relam WHERE r.relkind IN ('r','p') GROUP BY r.objeto
 UNION ALL
 SELECT '04_restricciones',r.objeto,'INVENTARIO',jsonb_agg(jsonb_build_object(
   'nombre',c.conname,'tipo',c.contype,'validada',c.convalidated,'diferible',c.condeferrable,
   'destino',d.objeto,'borrado_fk',c.confdeltype,'huella',md5(pg_get_constraintdef(c.oid))) ORDER BY c.conname)
 FROM rel r JOIN pg_constraint c ON c.conrelid=r.oid LEFT JOIN rel d ON d.oid=c.confrelid GROUP BY r.objeto
 UNION ALL
 SELECT '05_politicas',r.objeto,CASE WHEN count(p.oid)=0 THEN 'SIN POLITICAS' ELSE 'REVISAR ALCANCE' END,
   coalesce(jsonb_agg(jsonb_build_object('nombre',p.polname,'comando',p.polcmd,'permisiva',p.polpermissive,
     'roles',ARRAY(SELECT CASE WHEN x=0 THEN 'PUBLIC' ELSE coalesce(v.rol,'otro') END
        FROM unnest(p.polroles) x LEFT JOIN roles v ON v.oid=x ORDER BY 1),
     'using_md5',md5(exp.uso),'check_md5',md5(exp.control),
     'indicio_uid',concat(exp.uso,exp.control) LIKE '%auth.uid(%',
     'indicio_participante',concat(exp.uso,exp.control) ~ '(chat03_acceso|can_access_chat|usuario_menor|id_destinatario|id_usuario_receptor|id_usuario)')
     ORDER BY p.polname) FILTER (WHERE p.oid IS NOT NULL),'[]')
 FROM rel r LEFT JOIN pg_policy p ON p.polrelid=r.oid
 CROSS JOIN LATERAL (SELECT pg_get_expr(p.polqual,p.polrelid) uso,pg_get_expr(p.polwithcheck,p.polrelid) control) exp
 WHERE r.relkind IN ('r','p') GROUP BY r.objeto
 UNION ALL
 SELECT '06_disparador_esperado',e.tabla||'.'||e.nombre,
   CASE WHEN t.tgname IS NULL THEN 'AUSENTE' WHEN t.funcion<>e.funcion OR t.tgtype<>e.tipo OR t.tgenabled NOT IN ('O','A')
     THEN 'REVISAR' ELSE 'VINCULADO' END,
   jsonb_build_object('esperada',e.funcion,'observada',t.funcion,'habilitacion',t.tgenabled)
 FROM enlaces e LEFT JOIN trg t ON t.objeto=e.tabla AND t.tgname=e.nombre
 UNION ALL
 SELECT '07_disparadores',r.objeto,CASE WHEN count(t.tgname)=0 THEN 'SIN TRIGGERS DE USUARIO' ELSE 'INVENTARIO' END,
   coalesce(jsonb_agg(jsonb_build_object('nombre',t.tgname,'funcion',t.funcion,'habilitacion',t.tgenabled,
     'momento',CASE WHEN t.tgtype&2<>0 THEN 'BEFORE' WHEN t.tgtype&64<>0 THEN 'INSTEAD OF' ELSE 'AFTER' END,
     'por_fila',t.tgtype&1<>0,'insert',t.tgtype&4<>0,'update',t.tgtype&16<>0,
     'delete',t.tgtype&8<>0,'truncate',t.tgtype&32<>0,'huella',t.huella)
     ORDER BY t.tgname) FILTER (WHERE t.tgname IS NOT NULL),'[]')
 FROM rel r LEFT JOIN trg t ON t.objeto=r.objeto WHERE r.oid IS NOT NULL GROUP BY r.objeto
 UNION ALL
 SELECT '08_firma',e.firma,CASE WHEN f.oid IS NULL THEN 'AUSENTE' ELSE 'PRESENTE' END,
   jsonb_build_object('resuelta',f.objeto) FROM esperadas e LEFT JOIN rut f USING(oid)
 UNION ALL
 SELECT '09_funcion',f.objeto,'INVENTARIO',jsonb_build_object(
   'definidor',f.prosecdef,'retorno',format_type(f.prorettype,NULL),'conjunto',f.proretset,
   'search_path_fijado',EXISTS(SELECT FROM unnest(f.proconfig) cfg WHERE cfg LIKE 'search_path=%'),
   'propietario_omite_rls',dueno.rolsuper OR dueno.rolbypassrls,
   'huella',md5(pg_get_functiondef(f.oid)),
   'menciones_orientativas',ARRAY(SELECT r.objeto FROM rel r WHERE strpos(lower(f.prosrc),r.nombre)>0 ORDER BY 1),
   'roles',(SELECT jsonb_object_agg(u.rol,jsonb_build_object('uso_esquema',has_schema_privilege(u.oid,f.pronamespace,'USAGE'),
             'ejecutar',has_function_privilege(u.oid,f.oid,'EXECUTE'))) FROM roles u WHERE u.oid IS NOT NULL))
 FROM rut f LEFT JOIN pg_roles dueno ON dueno.oid=f.proowner
 UNION ALL
 SELECT '10_acl',a.objeto,'DECLARADA O PREDETERMINADA',
   jsonb_agg(jsonb_build_object('ambito',a.clase,'rol',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE coalesce(u.rol,'otro') END,
     'permiso',a.privilege_type,'delegable',a.is_grantable) ORDER BY a.clase,a.grantee,a.privilege_type)
 FROM acl a LEFT JOIN roles u ON u.oid=a.grantee GROUP BY a.objeto
 UNION ALL
 SELECT '11_permisos',p.objeto,'ANTES DE RLS',jsonb_object_agg(p.rol,jsonb_build_object(
   'uso_esquema',p.uso,'tabla',p.tabla,'solo_columnas',coalesce(p.solo_columnas,'{}')))
 FROM permisos p GROUP BY p.objeto
 UNION ALL
 -- Una tabla publicada no garantiza la entrega a un JWT. Los filtros se resumen sin imprimir condiciones.
 SELECT '12_realtime',r.objeto,CASE
   WHEN r.oid IS NULL THEN 'OBJETO AUSENTE'
   WHEN r.canal IS NOT NULL AND pub.oid IS NULL THEN 'PUBLICACION AUSENTE'
   WHEN r.canal IS NOT NULL AND pt.tablename IS NULL THEN 'FALTA MEMBRESIA'
   WHEN r.canal IS NOT NULL AND (NOT pub.pubinsert OR NOT pub.pubupdate OR pt.rowfilter IS NOT NULL
         OR cardinality(pt.attnames)<(SELECT count(*) FROM cols c WHERE c.tabla=r.oid)) THEN 'REVISAR COBERTURA'
   WHEN r.esquema='private' AND pt.tablename IS NOT NULL THEN 'REVISAR EXPOSICION'
   WHEN pt.tablename IS NULL THEN 'NO PUBLICADA' ELSE 'PUBLICADA' END,
   jsonb_build_object('consumidor',r.canal,'publicacion','supabase_realtime','miembro',pt.tablename IS NOT NULL,
     'todas',pub.puballtables,'insert',pub.pubinsert,'update',pub.pubupdate,'delete',pub.pubdelete,
     'columnas',pt.attnames,'filtro',pt.rowfilter IS NOT NULL)
 FROM rel r LEFT JOIN pg_publication pub ON pub.pubname='supabase_realtime'
 LEFT JOIN pg_publication_tables pt ON pt.pubname=pub.pubname AND pt.schemaname=r.esquema AND pt.tablename=r.nombre
 WHERE r.canal IS NOT NULL OR r.esquema='private' OR r.nombre IN ('pedidos','productos','movimientos_inventario')
 UNION ALL
 -- Distinguir la edición de leida de un UPDATE general. RLS por sí sola no limita las columnas.
 SELECT '13_alertas',r.objeto,CASE
   WHEN r.oid IS NULL OR u.oid IS NULL THEN 'SIN DATOS'
   WHEN NOT r.relrowsecurity OR NOT p.uso OR u.rolsuper OR u.rolbypassrls OR r.relowner=u.oid
     OR p.tabla && ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER']
     OR p.solo_columnas ? 'INSERT'
     OR (p.solo_columnas ? 'UPDATE' AND p.solo_columnas->'UPDATE'<>'["leida"]'::jsonb)
     THEN 'REVISAR ESCRITURA'
   WHEN NOT coalesce(p.solo_columnas->'UPDATE' ? 'leida',false) THEN 'REVISAR MARCADO'
   ELSE 'REVISAR POLITICAS Y RETENCION' END,
   jsonb_build_object('rol',u.rol,'tabla',p.tabla,'solo_columnas',p.solo_columnas,
     'politicas_update',(SELECT count(*) FROM pg_policy pol WHERE pol.polrelid=r.oid AND pol.polcmd IN ('w','*')))
 FROM rel r JOIN roles u ON u.rol='authenticated'
 LEFT JOIN permisos p ON p.objeto=r.objeto AND p.rol=u.rol
 WHERE r.objeto='public.alertas_notificaciones'
)
SELECT seccion,objeto,estado,detalle FROM informe ORDER BY seccion,objeto,estado;
ROLLBACK;
