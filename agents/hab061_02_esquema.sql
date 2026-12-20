-- HAB-06.1 · Verificar antes y después de cada paso, sin llamar a RPC ni a triggers.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '45s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

-- Si falta una tabla base, conciliar PED-01 antes de resolver firmas con tipos compuestos.
WITH contratos(paso,reemplaza,firma,parametros,retorno,definidor,huella,base) AS (
  VALUES
    (47,true,'private.agro_inventario_proteger_saldo()',
      '','trigger',true,'08ad22ccf5e2e1c05ae13d2c57593ffd3d1a162e15027292f89f0856bb4c7a49',
      '6dda268668b5a2b278e4a912cf124de8455b9df85ceeed448d090366eb3cfa62'),
    (48,false,'private.agro_rechazar_operacion(text,text)',
      'p_motivo,p_codigo','void',false,'cbfada4637948611e7a31cf46ad8f7a86d479cc1dd953b5d64704229fefd2de6',
      NULL),
    (48,false,'private.agro_operacion_habilitada(text)',
      'p_operacion','boolean',false,'111e17bcbb985cd35e3c12aea074efe08634fa81702d21ed38fa5fbbeafb8f5c',
      NULL),
    (48,false,'private.agro_exigir_operacion_habilitada(text)',
      'p_operacion','void',false,'2ed58d4ed3fd220ee625be2bbf3c5691fdc6ec7a47cb3534ef2b5db345b49c92',
      NULL),
    (48,false,'private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)',
      'p_producto,p_fase,p_ultimo','text',false,'ba3b17a00c4ebb015e0c5210c5b1da123748dd26982f23f675244b6f083b3f41',
      NULL),
    (48,false,'private.agro_contexto_pedido_valido(private.negociaciones_comerciales)',
      'p_acuerdo','boolean',false,'d2a7870e892b0dc3cfc461ee2b7b1e3b0d4e57257ea54421c7009bb583982df7',
      NULL),
    (48,false,'private.agro_motivo_confirmacion(private.negociaciones_comerciales,private.propuestas_comerciales,public.productos,text,public.movimientos_inventario)',
      'p_acuerdo,p_propuesta,p_producto,p_fase,p_ultimo','text',false,'60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5',
      NULL),
    (48,true,'private.agro_inventario_mover(uuid,text,numeric,text,uuid)',
      'p_producto,p_tipo,p_cantidad,p_motivo,p_clave','public.movimientos_inventario',true,'6d88719f47fa42b211c7d5d3446b86645ca302bef25b6b8bc1a5a655a5a6ace1',
      '2d479401573010b1ccef2b23deceed6ef014ea2b5edcbe1ecf3352d07a3b73b1'),
    (48,true,'private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean)',
      'p_producto,p_clave,p_cantidad,p_unidad,p_fecha,p_precio,p_importe,p_canal,p_observacion,p_original,p_motivo,p_recuperado','jsonb',false,'9bcfb689273cf4193d17f6f2756713a08511a169a268738d11ef46ae73bd0e71',
      'f17fe2e2d0090661ccfcd1af171957ab1f92a4f10a33e53c36f9e5e46229886b'),
    (48,true,'public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)',
      'p_producto,p_cantidad,p_motivo,p_clave','jsonb',true,'b48f27d96851101e0a503fd680b979636370f43d6ee27e488e33331a7b943c80',
      '848f4339c4726dc51560ace80c7306f5f8b81efd889f411684af9a30d6eb3eec'),
    (48,true,'public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)',
      'p_producto,p_delta,p_motivo,p_clave','jsonb',true,'ef9f6695ab9d72bb13369feb818fc2009d446c20e7ab5afe664b20f6de326abd',
      'a3c219399548b58f912a399daa76da1cbda838253b3eb9a12d7a2543a3f484c4'),
    (48,true,'public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)',
      'p_producto,p_cantidad,p_motivo,p_clave','jsonb',true,'35e1319c61f28a6b4c2db3ed65bdcf0d5c5f48fc73307f1d6362d93dbb9b2c42',
      'fc5c9b57a2c03f00f1f87ca44938aa337f817fcf935dd485bbfbcecc4f2ce14f'),
    (48,true,'public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)',
      'p_producto,p_cantidad,p_unidad,p_canal,p_clave,p_fecha_efectiva,p_precio_unitario,p_importe_declarado,p_observacion','jsonb',true,'afff90fe39fe727ab382ad0b7142c318f3a0d7e1d1ccf24ce2e351abeb0db00f',
      '9d2cbc0e5da25f1539d86bcfce05f2de1f84d148881fd3511bd58104873fc7f9'),
    (48,true,'public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)',
      'p_producto,p_original,p_cantidad,p_motivo,p_stock_recuperado,p_clave','jsonb',true,'6a49ff49382c7d7b06b5aa0114342c7f3cf5002d83231911b0a726282fac2c4b',
      '523b2c1e41fe5f459adbe5942ff18f36c69da439a5a86a9132b8cd55a7152f5e'),
    (48,true,'public.agro_confirmar_pedido(uuid,uuid,integer,uuid)',
      'p_negociacion,p_propuesta,p_version,p_clave','jsonb',true,'ef7621ed6aec9f2d9be6043cf10c2de7e0472baeb848f20fd184e61c44b1f958',
      '392eb8070868fc5b99be073906afc582e1d1ca36d125b27dd6c9315998e5b691'),
    (48,true,'public.agro_consultar_pedido_acuerdo(uuid)',
      'p_negociacion','jsonb',true,'da11d679a60c74f5ccd486c71fe9b326037dbcbce6f53269baa4044c8ca12745',
      '8ab201b6231ed5d3ff550aa9c3247aee7cafaba6699d78786486e1abd6717a95'),
    (48,true,'public.agro_consultar_inventario(uuid)',
      'p_producto','jsonb',true,'0c78953a5260fe19ecbf6c690ae24e26f8a72ab5f85031641129d4f4c195eb05',
      'db310d2e01c657489d2236b14839ce108529138269c0949afa6e1b980df8e465'),
    (49,false,'public.agro_resumir_mis_publicaciones(uuid[])',
      'p_productos','jsonb',true,'61f9e690aa77d36d47edd86f8754a061df530253e268f3360db87f5396c3b6c3',
      NULL)
), roles_api AS (
  SELECT DISTINCT r.oid,r.rolname FROM pg_roles c JOIN pg_roles r
    ON c.oid=r.oid OR pg_has_role(c.oid,r.oid,'SET')
  WHERE c.rolname IN ('anon','authenticated','service_role','authenticator')
), rutinas AS (
  SELECT c.*, p.oid, p.proowner, p.proacl, p.proconfig,
    encode(sha256(convert_to(replace(p.prosrc,E'\r\n',E'\n'),'UTF8')),'hex') AS actual,
    p.prosecdef=c.definidor AND p.prorettype=to_regtype(c.retorno)
      AND coalesce(array_to_string(p.proargnames,','),'')=c.parametros
      AND p.pronargdefaults=CASE WHEN c.firma LIKE 'public.agro_registrar_venta_externa(%' THEN 4
        WHEN c.firma='private.agro_rechazar_operacion(text,text)' THEN 1 ELSE 0 END
      AND p.prokind='f' AND NOT p.proretset AS compatible,
    (SELECT count(*) FROM pg_proc q JOIN pg_namespace n ON n.oid=q.pronamespace
      WHERE n.nspname||'.'||q.proname=split_part(c.firma,'(',1)) AS variantes
  FROM contratos c LEFT JOIN pg_proc p ON p.oid=to_regprocedure(c.firma)
), comprobaciones AS (
  -- Las huellas son SHA-256 del cuerpo prosrc en UTF-8 con finales LF.
  SELECT paso,firma AS objeto,CASE
    WHEN variantes>1 OR (variantes=1 AND oid IS NULL) THEN 'REVISAR SOBRECARGA'
    WHEN oid IS NULL THEN CASE WHEN reemplaza THEN 'FALTA BASE' ELSE 'POR CREAR' END
    WHEN compatible IS NOT TRUE THEN 'FIRMA O SEGURIDAD DISTINTA'
    WHEN NOT pg_has_role(current_user,proowner,'USAGE') THEN 'REVISAR PROPIETARIO'
    WHEN firma LIKE 'public.%' AND (NOT has_function_privilege('authenticated',oid,'EXECUTE')
       OR has_function_privilege('anon',oid,'EXECUTE')) THEN 'REVISAR EXECUTE'
    WHEN firma LIKE 'private.%' AND EXISTS (SELECT FROM roles_api r
       WHERE has_function_privilege(r.oid,rutinas.oid,'EXECUTE')) THEN 'REVISAR EXECUTE PRIVADO'
    WHEN actual=huella AND coalesce(proconfig @> ARRAY['search_path=""'],false) THEN 'CUERPO HAB'
    WHEN actual=huella THEN 'REVISAR SEARCH_PATH'
    WHEN reemplaza AND actual=base THEN 'BASE COINCIDE'
    WHEN reemplaza THEN 'REVISAR CUERPO PREVIO'
    ELSE 'COLISION' END AS estado,
    jsonb_build_object('dueno',pg_get_userbyid(proowner),'acl',proacl,'sha256',actual,
      'config',proconfig,'argumentos',pg_get_function_arguments(oid)) AS detalle
  FROM rutinas
  UNION ALL
  -- Los cinco disparadores deben ejecutarse en la tabla y momento previstos.
  SELECT 47,v.nombre,CASE WHEN EXISTS (SELECT FROM pg_trigger t WHERE
    t.tgrelid=to_regclass(v.tabla) AND t.tgname=v.nombre AND t.tgfoid=to_regprocedure(v.rutina)
    AND t.tgtype=v.tipo AND t.tgenabled IN ('O','A')) THEN 'OK' ELSE 'REVISAR TRIGGER' END,NULL
  FROM (VALUES
    ('public.productos','agro_inventario_alta','private.agro_inventario_alta()',5),
    ('public.productos','agro_inventario_cambio_fase','private.agro_inventario_cambio_fase()',17),
    ('public.productos','agro_inventario_proteger_saldo','private.agro_inventario_proteger_saldo()',21),
    ('public.productos','ped01_proteger_producto_edicion','private.ped01_proteger_producto()',19),
    ('public.movimientos_inventario','ped01_guardar_capacidad','private.ped01_guardar_capacidad()',7)
  ) v(tabla,nombre,rutina,tipo)
  UNION ALL
  SELECT 47,'apertura única',CASE WHEN EXISTS (
    SELECT FROM pg_index i JOIN pg_attribute a ON a.attrelid=i.indrelid
      AND a.attname='id_producto' AND NOT a.attisdropped
    WHERE i.indexrelid=to_regclass('public.movimientos_inventario_apertura_unica')
      AND i.indrelid=to_regclass('public.movimientos_inventario')
      AND i.indisunique AND i.indisvalid AND i.indisready AND i.indnkeyatts=1
      AND i.indkey[0]=a.attnum AND pg_get_expr(i.indpred,i.indrelid)='(tipo = ''apertura''::text)'
  ) THEN 'OK' ELSE 'REVISAR INDICE' END,NULL
  UNION ALL
  SELECT 47,'integrador de fase',CASE WHEN EXISTS (
    SELECT FROM pg_proc WHERE oid=to_regprocedure('agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)')
    AND encode(sha256(convert_to(replace(prosrc,E'\r\n',E'\n'),'UTF8')),'hex')
      ='8f7fe2534326c9efebdd6ced2d652f074b49d84c2908da9d2951320f93c464f6'
  ) THEN 'OK' ELSE 'REVISAR HUELLA' END,NULL
  UNION ALL
  -- Replicar la barrera de escritura de la 47 para roles directos y alcanzables.
  SELECT 47,'ACL '||r.rolname,CASE WHEN EXISTS (
    SELECT FROM (VALUES ('public.movimientos_inventario'),('private.agro_inventario_corte')) v(tabla)
    WHERE has_table_privilege(r.oid,to_regclass(tabla),'DELETE,TRUNCATE')
      OR has_any_column_privilege(r.oid,to_regclass(tabla),'INSERT,UPDATE')
      OR has_function_privilege(r.oid,to_regprocedure('private.agro_inventario_abrir(uuid,uuid,text,uuid)'),'EXECUTE')
      OR has_function_privilege(r.oid,to_regprocedure('agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)'),'EXECUTE')
  ) THEN 'ESCRITURA DIRECTA' ELSE 'OK' END,NULL FROM roles_api r
  UNION ALL
  SELECT 47,'rol '||nombre,CASE WHEN to_regrole(nombre) IS NULL THEN 'FALTA ROL' ELSE 'OK' END,NULL
  FROM unnest(ARRAY['anon','authenticated','authenticator','service_role','agro_direct_sale_executor']) nombre
  UNION ALL
  SELECT 47,'instalador',CASE WHEN has_schema_privilege('private','CREATE')
    AND has_schema_privilege('public','CREATE') AND has_table_privilege('private.agro_inventario_corte','INSERT')
    AND has_function_privilege(to_regprocedure('private.agro_inventario_abrir(uuid,uuid,text,uuid)'),'EXECUTE')
    THEN 'OK' ELSE 'REVISAR PERMISOS' END,to_jsonb(current_user)
  UNION ALL
  SELECT 48,'private.agro_operaciones_comerciales',CASE
    WHEN to_regclass('private.agro_operaciones_comerciales') IS NULL THEN 'POR CREAR'
    ELSE 'EXISTE' END,NULL
  UNION ALL
  SELECT paso,nombre,CASE WHEN to_regclass(nombre) IS NULL THEN 'FALTA TABLA' ELSE 'OK' END,NULL
  FROM (VALUES (47,'public.productos'),(47,'public.fases_comercializacion'),(47,'public.usuarios'),
    (47,'public.tipos_usuario'),(47,'public.movimientos_inventario'),(47,'private.agro_inventario_corte'),
    (47,'public.pedidos'),(47,'public.detalles_pedido'),(47,'private.reservas_pedido'),
    (48,'private.ventas_externas'),(48,'private.recibos_pedido'),(48,'private.eventos_pedido'),
    (48,'private.negociaciones_comerciales'),(48,'private.propuestas_comerciales'),
    (48,'public.conversaciones_privadas'),(48,'public.neg01_actualizaciones'),(48,'public.solicitudes_contacto')) v(paso,nombre)
  UNION ALL
  -- Comprobar las columnas de enlace usadas por las RPC antes de compilar sus cuerpos.
  SELECT paso,tabla||' (columnas)',CASE WHEN faltan='{}' THEN 'OK' ELSE 'FALTAN COLUMNAS' END,to_jsonb(faltan)
  FROM (VALUES
    (47,'public.productos','id_producto id_productor id_fase_actual estado_publicacion unidad_medida cantidad_disponible nombre_producto'),
    (47,'public.movimientos_inventario','id_producto id_movimiento id_reserva saldo_anterior saldo_posterior tipo cantidad unidad_medida id_responsable motivo clave_operacion'),
    (47,'private.reservas_pedido','id_pedido id_detalle id_producto id_reserva'),
    (48,'public.pedidos','id_pedido id_comprador id_productor monto_total estado_pedido id_negociacion id_propuesta version_propuesta estado_propuesta id_conversacion origen confirmado_en moneda id_detalle_canonico revision_ciclo despachado_en cancelacion_autorizada_en etapa_previa_incidencia'),
    (48,'public.detalles_pedido','id_detalle id_pedido id_producto id_negociacion cantidad_solicitada precio_unitario_congelado subtotal nombre_producto_historico unidad_pactada'),
    (48,'private.negociaciones_comerciales','id_negociacion id_propuesta_actual id_comprador id_productor id_producto id_conversacion id_solicitud origen estado nombre_producto_publicado'),
    (48,'private.propuestas_comerciales','id_propuesta id_negociacion id_autor id_responde estado version unidad cantidad precio_unitario total moneda'),
    (48,'private.ventas_externas','id_movimiento id_original fecha_efectiva canal precio_unitario importe origen_importe observacion solicitud'),
    (48,'private.recibos_pedido','id_actor clave_operacion id_pedido argumentos recibo'),
    (48,'private.eventos_pedido','id_pedido accion estado_anterior estado_nuevo ocurrido_en motivo categoria_incidencia id_actor revision'),
    (48,'public.neg01_actualizaciones','id_conversacion revision'),
    (48,'public.conversaciones_privadas','id_conversacion habilitada_en usuario_menor usuario_mayor'),
    (48,'public.solicitudes_contacto','id_solicitud estado_solicitud id_conversacion id_producto id_comprador id_destinatario')
  ) v(paso,tabla,campos)
  CROSS JOIN LATERAL (SELECT ARRAY(SELECT campo FROM unnest(string_to_array(campos,' ')) campo
    WHERE NOT EXISTS (SELECT FROM pg_attribute a WHERE a.attrelid=to_regclass(tabla)
      AND a.attname=campo AND a.attnum>0 AND NOT a.attisdropped)) AS faltan) c
  UNION ALL
  SELECT paso,firma,CASE WHEN p.oid IS NULL THEN 'FALTA FUNCION'
    WHEN firma LIKE 'private.ped01_comprometido%' AND p.pronargdefaults<1 THEN 'FALTA DEFAULT'
    WHEN NOT has_function_privilege(p.oid,'EXECUTE') THEN 'REVISAR EXECUTE'
    ELSE 'OK' END,to_jsonb(pg_get_function_arguments(p.oid))
  FROM (VALUES (47,'public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)'),
    (47,'private.agro_inventario_abrir(uuid,uuid,text,uuid)'),(47,'private.ped01_comprometido(uuid,uuid)'),
    (48,'private.agro_negociacion_elegible(public.productos,text,text,numeric)'),
    (48,'private.agro_venta_externa_detalle(public.movimientos_inventario,private.ventas_externas)'),
    (48,'auth.uid()'),(48,'private.has_role(text)'),
    (48,'public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)')) v(paso,firma)
  LEFT JOIN pg_proc p ON p.oid=to_regprocedure(v.firma)
)
SELECT * FROM comprobaciones ORDER BY paso,objeto;
ROLLBACK;
