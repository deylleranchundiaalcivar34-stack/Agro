-- Solo fixture PGlite aislado. El ejecutor prepara identidades y esquema sintéticos.
BEGIN;

CREATE FUNCTION pg_temp.verificar(p_ok boolean, p_caso text)
RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'Falló: %',p_caso; END IF;
END;
$fn$;

CREATE FUNCTION pg_temp.rechazo(p_sql text, p_estado text)
RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  EXECUTE p_sql;
  RAISE EXCEPTION 'Se esperaba rechazo %, pero se ejecutó: %',p_estado,p_sql USING ERRCODE = 'XX000';
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE <> p_estado THEN
    RAISE EXCEPTION 'Esperado %, recibido %: % al ejecutar %',p_estado,SQLSTATE,SQLERRM,p_sql;
  END IF;
END;
$fn$;

DO $prueba$
DECLARE
  comprador constant uuid := '10000000-0000-0000-0000-000000000004';
  productor constant uuid := '10000000-0000-0000-0000-000000000001';
  tercero constant uuid := '10000000-0000-0000-0000-000000000005';
  admin constant uuid := '10000000-0000-0000-0000-000000000003';
  venta uuid := gen_random_uuid();
  preventa uuid := gen_random_uuid();
  oculto uuid := gen_random_uuid();
  organico uuid := gen_random_uuid();
  agotado uuid := gen_random_uuid();
  alternativo uuid := gen_random_uuid();
  no_elegible uuid;
  chat uuid := gen_random_uuid();
  chat_preventa uuid := gen_random_uuid();
  ajeno uuid := gen_random_uuid();
  otro_chat uuid;
  id_neg uuid;
  id_primera uuid;
  id_segunda uuid;
  id_tercera uuid;
  primera jsonb;
  segunda jsonb;
  tercera jsonb;
  otro jsonb;
  detalle jsonb;
  pagina jsonb;
  cursor jsonb;
  clave uuid := gen_random_uuid();
  clave_aceptar uuid := gen_random_uuid();
  base jsonb;
  invalido record;
  venta_fase integer;
  preventa_fase integer;
  organico_fase integer;
  alternativo_fase integer;
BEGIN
  SELECT id_fase INTO STRICT venta_fase FROM public.fases_comercializacion WHERE lower(nombre_fase) = 'venta directa';
  SELECT id_fase INTO STRICT preventa_fase FROM public.fases_comercializacion WHERE lower(nombre_fase) = 'preventa';
  SELECT id_fase INTO STRICT organico_fase FROM public.fases_comercializacion WHERE lower(nombre_fase) = 'aprovechamiento orgánico';
  SELECT id_fase INTO STRICT alternativo_fase FROM public.fases_comercializacion WHERE lower(nombre_fase) = 'canales alternativos';

  -- Se abre y agota un único fixture antes de capturar la base de comparación.
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion)
  VALUES (venta,productor,venta_fase,'kg',30,true), (preventa,productor,preventa_fase,'unidad',20,true),
    (oculto,productor,venta_fase,'kg',20,false), (organico,productor,organico_fase,'kg',20,false),
    (agotado,productor,venta_fase,'kg',1,true), (alternativo,productor,alternativo_fase,'kg',20,true);
  PERFORM private.agro_inventario_abrir(agotado,productor,'Fixture sintético',gen_random_uuid());
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM public.agro_registrar_perdida_inventario(agotado,1,'Agotar fixture',gen_random_uuid());
  RESET ROLE;
  INSERT INTO public.chats_negociacion VALUES (chat,venta,comprador),(chat_preventa,preventa,comprador),(ajeno,venta,tercero);
  INSERT INTO public.mensajes VALUES (gen_random_uuid(),'texto'),(gen_random_uuid(),'imagen');
  base := jsonb_build_object(
    'productos',(SELECT jsonb_agg(to_jsonb(p) ORDER BY id_producto) FROM public.productos p),
    'libro',(SELECT jsonb_agg(to_jsonb(m) ORDER BY id_movimiento) FROM public.movimientos_inventario m),
    'chat',(SELECT jsonb_agg(to_jsonb(c) ORDER BY id_chat) FROM public.chats_negociacion c),
    'mensajes',(SELECT jsonb_agg(to_jsonb(m) ORDER BY id_mensaje) FROM public.mensajes m));

  -- Los límites se evalúan con identidades simuladas y los grants del rol cliente.
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  primera := public.agro_crear_negociacion(chat,1.25,'kg',2.0120,' Consulta ',clave);
  id_neg := (primera->>'id_negociacion')::uuid;
  id_primera := (primera->>'id_propuesta')::uuid;
  PERFORM pg_temp.verificar(
    public.agro_crear_negociacion(chat,1.250,'kg',2.012,'Consulta',clave) = primera,'reintento canónico');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,2,%L,2,%L,%L)',
    chat,'kg','Consulta',clave),'23505');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',
    id_neg,id_primera),'42501');
  PERFORM pg_temp.rechazo('DELETE FROM private.propuestas_comerciales','42501');
  PERFORM pg_temp.rechazo('TRUNCATE private.eventos_negociacion','42501');
  PERFORM pg_temp.rechazo('SELECT * FROM private.eventos_negociacion','42501');
  detalle := public.agro_consultar_negociacion(id_neg);
  PERFORM pg_temp.verificar(detalle->'propuestas'->0->>'total' = '2.52'
    AND detalle->'propuestas'->0->>'precio_unitario' = '2.012','USD decimal exacto');

  FOR invalido IN SELECT * FROM (VALUES
    ('0','kg','2'),('-1','kg','2'),('0.001','kg','2'),('NaN','kg','2'),
    ('Infinity','kg','2'),('100000000','kg','2'),('1','kg','0'),('1','kg','-1'),
    ('1','kg','NaN'),('1','kg','-Infinity'),('1','kg','0.00001'),('1','kg','100000000'),
    ('2','kg','99999999.99'),('0.01','kg','0.0001'),('1','otro','2')
  ) AS datos(cantidad,unidad,precio)
  LOOP
    PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,%L,%L,%L,NULL,gen_random_uuid())',
      chat,invalido.cantidad,invalido.unidad,invalido.precio),'22023');
  END LOOP;
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,1.5,%L,2,NULL,gen_random_uuid())',
    chat_preventa,'unidad'),'22023');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,1,%L,2,NULL,gen_random_uuid())',
    chat,'lb'),'23514');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,31,%L,2,NULL,gen_random_uuid())',
    chat,'kg'),'23514');

  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  PERFORM pg_temp.verificar(public.agro_consultar_negociacion(id_neg)->>'estado' = 'pendiente','lectura del productor');
  segunda := public.agro_crear_contraoferta(id_neg,id_primera,1,2,'kg',2.1234,NULL,gen_random_uuid());
  id_segunda := (segunda->>'id_propuesta')::uuid;
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_contraoferta(%L,%L,1,3,%L,2,NULL,gen_random_uuid())',
    id_neg,id_primera,'kg'),'P0001');
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',
    id_neg,id_primera),'P0001');
  tercera := public.agro_crear_contraoferta(id_neg,id_segunda,2,3,'kg',2,NULL,gen_random_uuid());
  id_tercera := (tercera->>'id_propuesta')::uuid;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  PERFORM pg_temp.verificar(public.agro_aceptar_propuesta(id_neg,id_tercera,3,clave_aceptar)->>'estado' = 'aceptada',
    'acuerdo vigente');
  PERFORM pg_temp.verificar(public.agro_aceptar_propuesta(id_neg,id_tercera,3,clave_aceptar)->>'estado' = 'aceptada',
    'reintento de aceptación');
  detalle := public.agro_consultar_negociacion(id_neg);
  PERFORM pg_temp.verificar(jsonb_array_length(detalle->'propuestas') = 3
    AND detalle->'propuestas'->0->>'estado' = 'sustituida'
    AND detalle->'propuestas'->1->>'id_anterior' = id_primera::text
    AND detalle->'propuestas'->1->>'precio_unitario' = '2.1234'
    AND detalle->'propuestas'->2->>'estado' = 'aceptada','historial y encadenamiento');
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_cancelar_negociacion(%L,%L,3,gen_random_uuid())',
    id_neg,id_tercera),'P0001');
  PERFORM pg_temp.verificar(public.agro_crear_negociacion(chat,1.25,'kg',2.012,'Consulta',clave) = primera,
    'recibo de creación tras acuerdo');

  otro := public.agro_crear_negociacion(chat,1,'kg',2,NULL,gen_random_uuid());
  PERFORM pg_temp.verificar((otro->>'id_negociacion')::uuid <> id_neg,'varias negociaciones por chat');
  PERFORM pg_temp.verificar(public.agro_cancelar_negociacion((otro->>'id_negociacion')::uuid,
    (otro->>'id_propuesta')::uuid,1,gen_random_uuid())->>'estado' = 'cancelada','cancelación');
  pagina := public.agro_listar_negociaciones_chat(chat,1);
  cursor := pagina->'cursor';
  PERFORM pg_temp.verificar(jsonb_array_length(pagina->'negociaciones') = 1
    AND public.agro_listar_negociaciones_chat(chat,1,(cursor->>'fecha')::timestamptz,
      (cursor->>'id')::uuid)->'negociaciones'->0->>'id_negociacion' = id_neg::text,'paginación del chat');
  otro := public.agro_crear_negociacion(chat_preventa,19,'unidad',2,NULL,gen_random_uuid());
  PERFORM pg_temp.verificar(public.agro_consultar_negociacion((otro->>'id_negociacion')::uuid)
    ->'propuestas'->0->>'fase' = 'preventa','preventa proyectada');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,21,%L,2,NULL,gen_random_uuid())',
    chat_preventa,'unidad'),'23514');
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  PERFORM pg_temp.verificar(public.agro_rechazar_propuesta((otro->>'id_negociacion')::uuid,
    (otro->>'id_propuesta')::uuid,1,gen_random_uuid())->>'estado' = 'rechazada','rechazo');

  PERFORM set_config('request.jwt.claim.sub',tercero::text,true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_consultar_negociacion(%L)',id_neg),'42501');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_listar_negociaciones_chat(%L)',chat),'42501');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_listar_negociaciones_chat(%L,0)',ajeno),'22023');
  PERFORM set_config('request.jwt.claim.sub',admin::text,true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_consultar_negociacion(%L)',id_neg),'42501');
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_consultar_negociacion(%L)',id_neg),'42501');
  RESET ROLE;
  SET LOCAL ROLE anon;
  PERFORM pg_temp.rechazo(format('SELECT public.agro_consultar_negociacion(%L)',id_neg),'42501');
  RESET ROLE;

  PERFORM pg_temp.verificar(base = jsonb_build_object(
    'productos',(SELECT jsonb_agg(to_jsonb(p) ORDER BY id_producto) FROM public.productos p),
    'libro',(SELECT jsonb_agg(to_jsonb(m) ORDER BY id_movimiento) FROM public.movimientos_inventario m),
    'chat',(SELECT jsonb_agg(to_jsonb(c) ORDER BY id_chat) FROM public.chats_negociacion c),
    'mensajes',(SELECT jsonb_agg(to_jsonb(m) ORDER BY id_mensaje) FROM public.mensajes m)),
    'producto, libro, chat y mensajes sin cambios');
  PERFORM pg_temp.verificar(NOT EXISTS (SELECT FROM public.pedidos)
    AND NOT EXISTS (SELECT FROM public.detalles_pedido)
    AND NOT EXISTS (SELECT FROM private.agro_inventario_corte),'sin pedidos ni activación');
  PERFORM pg_temp.verificar((SELECT count(*) FROM private.eventos_negociacion) = 8,'sin eventos duplicados');

  FOREACH no_elegible IN ARRAY ARRAY[oculto,organico,agotado,alternativo] LOOP
    otro_chat := gen_random_uuid();
    INSERT INTO public.chats_negociacion VALUES (otro_chat,no_elegible,comprador);
    PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
    SET LOCAL ROLE authenticated;
    PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,1,%L,2,NULL,gen_random_uuid())',
      otro_chat,'kg'),'23514');
    RESET ROLE;
  END LOOP;

  -- Un efecto que falla al registrar el recibo revierte también cabecera y propuesta.
  ALTER TABLE private.eventos_negociacion ADD CONSTRAINT fallo_controlado CHECK (accion <> 'crear') NOT VALID;
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,1,%L,2,NULL,gen_random_uuid())',
    chat,'kg'),'23514');
  RESET ROLE;
  PERFORM pg_temp.verificar((SELECT count(*) FROM private.negociaciones_comerciales) = 3
    AND (SELECT count(*) FROM private.propuestas_comerciales) = 5,'reversión de escritura parcial');
  ALTER TABLE private.eventos_negociacion DROP CONSTRAINT fallo_controlado;

  -- Las condiciones inválidas conservan la versión y permiten cerrar por rechazo.
  SET LOCAL ROLE authenticated;
  otro := public.agro_crear_negociacion(chat,1,'kg',2,NULL,gen_random_uuid());
  RESET ROLE;
  UPDATE public.productos SET estado_publicacion=false WHERE id_producto=venta;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.verificar(public.agro_consultar_negociacion((otro->>'id_negociacion')::uuid)
    ->>'puede_evaluar_aceptacion' = 'false','producto oculto invalida la aceptación');
  PERFORM pg_temp.rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',
    otro->>'id_negociacion',otro->>'id_propuesta'),'23514');
  PERFORM pg_temp.verificar(public.agro_rechazar_propuesta((otro->>'id_negociacion')::uuid,
    (otro->>'id_propuesta')::uuid,1,gen_random_uuid())->>'estado' = 'rechazada','cierre tras retiro');
  RESET ROLE;

  PERFORM pg_temp.rechazo(format('UPDATE private.propuestas_comerciales SET id_anterior=%L WHERE id_propuesta=%L',
    otro->>'id_propuesta',id_segunda),'23503');
  PERFORM pg_temp.rechazo(format('DELETE FROM public.chats_negociacion WHERE id_chat=%L',chat),'23503');

  -- Una conversación legada consigo mismo o con titular cambiado no concede acceso.
  otro_chat := gen_random_uuid();
  INSERT INTO public.chats_negociacion VALUES (otro_chat,venta,productor);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.rechazo(format('SELECT public.agro_crear_negociacion(%L,1,%L,2,NULL,gen_random_uuid())',
    otro_chat,'kg'),'42501');
  RESET ROLE;
  UPDATE public.productos SET id_productor='10000000-0000-0000-0000-000000000002' WHERE id_producto=venta;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  PERFORM pg_temp.rechazo(format('SELECT public.agro_consultar_negociacion(%L)',id_neg),'42501');
  PERFORM pg_temp.verificar(jsonb_array_length(public.agro_listar_negociaciones_chat(chat)->'negociaciones')=0,
    'el chat no revela negociaciones con titular anterior');
  RESET ROLE;
END;
$prueba$;

SET CONSTRAINTS ALL IMMEDIATE;
SELECT 'Negociación superada' AS resultado;
ROLLBACK;
