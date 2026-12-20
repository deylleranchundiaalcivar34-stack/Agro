-- Matriz reversible sobre el fixture PGlite que incluye ventas externas.
BEGIN;
CREATE FUNCTION pg_temp.compra_comprobar(ok boolean, caso text)
RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'Falló: %',caso; END IF;
END;
$fn$;
CREATE FUNCTION pg_temp.compra_rechazo(sql text, estado text, detalle text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $fn$
DECLARE
  encontrado text;
BEGIN
  EXECUTE sql;
  RAISE EXCEPTION 'Se esperaba rechazo en %',sql USING ERRCODE = 'XX000';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS encontrado = PG_EXCEPTION_DETAIL;
  IF SQLSTATE <> estado OR (detalle IS NOT NULL AND encontrado IS DISTINCT FROM detalle) THEN
    RAISE EXCEPTION 'Esperado %, recibido %: % (%), en %',estado,SQLSTATE,SQLERRM,encontrado,sql;
  END IF;
END;
$fn$;

DO $matriz$
DECLARE
  comprador constant uuid := '10000000-0000-0000-0000-000000000004';
  productor constant uuid := '10000000-0000-0000-0000-000000000001';
  producto uuid := gen_random_uuid();
  previo uuid := gen_random_uuid();
  oculto uuid := gen_random_uuid();
  organico uuid := gen_random_uuid();
  alternativo uuid := gen_random_uuid();
  chat uuid := gen_random_uuid();
  chat_preventa uuid := gen_random_uuid();
  chat_propio uuid := gen_random_uuid();
  clave uuid := gen_random_uuid();
  clave_aceptar uuid := gen_random_uuid();
  clave_precio uuid := gen_random_uuid();
  venta jsonb;
  oferta jsonb;
  propuesta jsonb;
  aceptada jsonb;
  preventa jsonb;
  pendiente jsonb;
  directa jsonb;
  datos jsonb;
  n uuid;
  v uuid;
  actor uuid;
  fila record;
  movimientos_inicio bigint;
  negociaciones_antes bigint;
BEGIN
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
  VALUES (producto,productor,1,'kg',10,true,2.01),(previo,productor,2,'unidad',20,true,1.25),
    (oculto,productor,1,'kg',10,false,2),(organico,productor,4,'kg',10,false,2),
    (alternativo,productor,3,'kg',10,true,2);
  INSERT INTO public.chats_negociacion VALUES
    (chat,producto,comprador),(chat_preventa,previo,comprador),(chat_propio,producto,productor);
  PERFORM private.agro_inventario_abrir(producto,productor,'Fixture',gen_random_uuid());
  SELECT count(*) INTO movimientos_inicio FROM public.movimientos_inventario;

  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  SET LOCAL ROLE authenticated;
  oferta := public.agro_solicitar_compra_directa(producto,chat,1.25,2.01,clave,' Confirmar ');
  n := (oferta->>'id_negociacion')::uuid;
  v := (oferta->>'id_propuesta')::uuid;
  datos := public.agro_consultar_negociacion(n);
  PERFORM pg_temp.compra_comprobar(datos->>'origen'='precio_publicado'
    AND datos->'propuestas'->0->>'precio_unitario'='2.01'
    AND datos->'propuestas'->0->>'total'='2.51'
    AND datos->'propuestas'->0->>'unidad'='kg','copia oficial y total');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1.25,2.01,%L)',
    previo,chat,gen_random_uuid()),'42501');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1.25,2.01,%L)',
    producto,gen_random_uuid(),gen_random_uuid()),'42501');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1.25,2.02,%L,%L)',
    producto,chat,clave,'Confirmar'),'23505');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_crear_negociacion(%L,1.25,%L,2.01,%L,%L)',
    chat,'kg','Confirmar',clave),'23505');
  PERFORM pg_temp.compra_rechazo('UPDATE private.negociaciones_comerciales SET origen=''negociada''','42501');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1.5,1.25,gen_random_uuid())',
    previo,chat_preventa),'22023');
  preventa := public.agro_solicitar_compra_directa(previo,chat_preventa,2,1.25,gen_random_uuid());
  datos := public.agro_consultar_negociacion((preventa->>'id_negociacion')::uuid);
  PERFORM pg_temp.compra_comprobar(datos->'propuestas'->0->>'fase'='preventa'
    AND datos->'propuestas'->0->>'unidad'='unidad','preventa proyectada e integral');
  RESET ROLE;

  UPDATE public.productos SET precio_unitario=3.50 WHERE id_producto=producto;
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.compra_comprobar(public.agro_solicitar_compra_directa(producto,chat,1.250,2.010,clave,'Confirmar')=oferta,
    'reintento posterior al cambio de precio');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1.25,2.01,%L)',
    producto,chat,clave_precio),'P0001','precio_publicado_cambio');
  pendiente := public.agro_solicitar_compra_directa(producto,chat,8,3.50,clave_precio);
  PERFORM pg_temp.compra_comprobar(jsonb_array_length(public.agro_listar_negociaciones_chat(chat)->'negociaciones')=2,
    'varias solicitudes en el mismo chat');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,11,3.50,gen_random_uuid())',
    producto,chat),'23514');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,''NaN'',gen_random_uuid())',
    producto,chat),'22023');
  directa := public.agro_solicitar_compra_directa(producto,chat,1,3.50,gen_random_uuid());

  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  PERFORM pg_temp.compra_comprobar(public.agro_aceptar_propuesta((directa->>'id_negociacion')::uuid,
    (directa->>'id_propuesta')::uuid,1,gen_random_uuid())->>'estado'='aceptada','aceptación al precio publicado');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,3.50,gen_random_uuid())',
    producto,chat_propio),'42501');
  PERFORM pg_temp.compra_comprobar(public.agro_consultar_negociacion(n)->'propuestas'->0->>'precio_unitario'='2.01',
    'el cambio público no altera la versión');
  propuesta := public.agro_crear_contraoferta(n,v,1,2.5,'kg',2.1234,NULL,gen_random_uuid());
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',n,v),'P0001');
  aceptada := public.agro_aceptar_propuesta(n,(propuesta->>'id_propuesta')::uuid,2,clave_aceptar);
  PERFORM pg_temp.compra_comprobar(aceptada->>'estado'='aceptada'
    AND public.agro_aceptar_propuesta(n,(propuesta->>'id_propuesta')::uuid,2,clave_aceptar)=aceptada,
    'contraoferta aceptada y respuesta repetida');
  datos := public.agro_consultar_negociacion(n);
  PERFORM pg_temp.compra_comprobar(datos->>'origen'='precio_publicado'
    AND datos->'propuestas'->0->>'estado'='sustituida'
    AND datos->'propuestas'->1->>'precio_unitario'='2.1234'
    AND datos->'propuestas'->1->>'total'='5.31','origen y versiones preservados');
  RESET ROLE;
  PERFORM pg_temp.compra_comprobar((SELECT count(*) FROM public.movimientos_inventario)=movimientos_inicio
    AND (SELECT cantidad_disponible=10 FROM public.productos WHERE id_producto=producto),'sin descuento al solicitar y aceptar');

  -- Un cambio de unidad en una fila legada invalida la versión previa.
  UPDATE public.productos SET unidad_medida='kg' WHERE id_producto=previo;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',
    preventa->>'id_negociacion',preventa->>'id_propuesta'),'23514');
  RESET ROLE;
  UPDATE public.productos SET unidad_medida='unidad' WHERE id_producto=previo;

  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  venta := public.agro_registrar_venta_externa(producto,10,'kg','feria',gen_random_uuid());
  PERFORM pg_temp.compra_comprobar((venta->>'saldo_posterior')::numeric=0
    AND public.agro_consultar_negociacion(n)->'propuestas'=datos->'propuestas','venta no cambia las condiciones pactadas');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_aceptar_propuesta(%L,%L,1,gen_random_uuid())',
    pendiente->>'id_negociacion',pendiente->>'id_propuesta'),'23514');
  PERFORM pg_temp.compra_comprobar(public.agro_rechazar_propuesta((pendiente->>'id_negociacion')::uuid,
    (pendiente->>'id_propuesta')::uuid,1,gen_random_uuid())->>'estado'='rechazada','rechazo tras agotamiento');
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,3.50,gen_random_uuid())',
    producto,chat),'23514');
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_consultar_venta_externa(%L,%L)',
    producto,venta->>'id_movimiento'),'42501');
  RESET ROLE;

  FOR fila IN SELECT id_producto FROM public.productos WHERE id_producto IN (oculto,organico,alternativo) LOOP
    INSERT INTO public.chats_negociacion VALUES (gen_random_uuid(),fila.id_producto,comprador) RETURNING id_chat INTO v;
    SET LOCAL ROLE authenticated;
    PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,2,gen_random_uuid())',
      fila.id_producto,v),'23514');
    RESET ROLE;
  END LOOP;
  FOREACH actor IN ARRAY ARRAY['10000000-0000-0000-0000-000000000005'::uuid,
    '10000000-0000-0000-0000-000000000003'::uuid] LOOP
    PERFORM set_config('request.jwt.claim.sub',actor::text,true);
    SET LOCAL ROLE authenticated;
    PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,1.25,gen_random_uuid())',
      previo,chat_preventa),'42501');
    RESET ROLE;
  END LOOP;
  SET LOCAL ROLE anon;
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,1.25,gen_random_uuid())',
    previo,chat_preventa),'42501');
  RESET ROLE;

  -- El recibo es el último efecto de la escritura. Forzar su fallo revierte cabecera y propuesta.
  SELECT count(*) INTO negociaciones_antes FROM private.negociaciones_comerciales;
  ALTER TABLE private.eventos_negociacion ADD CONSTRAINT fixture_compra_falla CHECK (accion <> 'crear_directa') NOT VALID;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.compra_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,1.25,gen_random_uuid())',
    previo,chat_preventa),'23514');
  RESET ROLE;
  PERFORM pg_temp.compra_comprobar((SELECT count(*) FROM private.negociaciones_comerciales)=negociaciones_antes
    AND (SELECT count(*) FROM public.movimientos_inventario)=movimientos_inicio+1
    AND (SELECT cantidad_disponible=0 AND precio_unitario=3.50 FROM public.productos WHERE id_producto=producto)
    AND NOT EXISTS (SELECT FROM public.pedidos) AND NOT EXISTS (SELECT FROM public.detalles_pedido)
    AND NOT EXISTS (SELECT FROM private.agro_inventario_corte),'reversión y ausencia de pedidos y aperturas automáticas');
END;
$matriz$;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT 'Compra directa superada' AS resultado;
ROLLBACK;
