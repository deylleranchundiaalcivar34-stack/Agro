-- Matriz local sobre los mismos fixtures PGlite de inventario y chat.
BEGIN;
CREATE FUNCTION pg_temp.hibrido_rechazo(sql text, codigo text) RETURNS void
LANGUAGE plpgsql AS $fn$
BEGIN
  EXECUTE sql;
  RAISE EXCEPTION 'Se esperaba rechazo: %',sql USING ERRCODE='XX000';
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>codigo THEN RAISE; END IF;
END;
$fn$;

DO $test$
DECLARE
  comprador constant uuid := '10000000-0000-0000-0000-000000000004';
  productor constant uuid := '10000000-0000-0000-0000-000000000001';
  tercero constant uuid := '10000000-0000-0000-0000-000000000005';
  producto uuid := gen_random_uuid();
  chat uuid := gen_random_uuid();
  clave_directa uuid := gen_random_uuid();
  clave_legada uuid := gen_random_uuid();
  clave_respuesta uuid := gen_random_uuid();
  apertura jsonb;
  legado jsonb;
  directa jsonb;
  negociada jsonb;
  contra jsonb;
  acuerdo jsonb;
  venta jsonb;
  comprobante jsonb;
  nombre text;
BEGIN
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES (producto,productor,1,'kg',5,true,2);
  INSERT INTO public.chats_negociacion VALUES (chat,producto,comprador);
  PERFORM private.agro_inventario_abrir(producto,productor,'Fixture híbrido',gen_random_uuid());
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);

  -- El dueño conserva la función para representar un recibo creado por un cliente anterior.
  legado := public.agro_solicitar_compra_directa(producto,chat,1,2,clave_legada);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.hibrido_rechazo(format('SELECT public.agro_solicitar_compra_directa(%L,%L,1,2,gen_random_uuid())',
    producto,chat),'42501');
  PERFORM pg_temp.hibrido_rechazo(format('SELECT public.agro_crear_negociacion(%L,1,%L,2,NULL,gen_random_uuid())',
    chat,'kg'),'42501');
  PERFORM pg_temp.hibrido_rechazo(format('SELECT public.agro_crear_contraoferta(%L,%L,1,1,%L,2,NULL,gen_random_uuid())',
    legado->>'id_negociacion',legado->>'id_propuesta','kg'),'42501');
  FOREACH nombre IN ARRAY ARRAY['agro_aceptar_propuesta','agro_rechazar_propuesta','agro_cancelar_negociacion'] LOOP
    PERFORM pg_temp.hibrido_rechazo(format('SELECT public.%I(%L,%L,1,gen_random_uuid())',
      nombre,legado->>'id_negociacion',legado->>'id_propuesta'),'42501');
  END LOOP;
  PERFORM pg_temp.hibrido_rechazo(format(
    'SELECT private.agro_negociacion_escribir_v2(%L,%L,NULL,NULL,NULL,1,%L,2,NULL,gen_random_uuid(),%L)',
    'crear',chat,'kg',producto),'42501');
  comprobante := public.agro_consultar_recibo_comercial('crear_directa',producto,chat,clave_legada,
    'kg','venta directa',p_cantidad=>1,p_precio=>2);
  IF comprobante->'recibo' IS DISTINCT FROM legado
    OR public.agro_consultar_recibo_comercial('crear_directa',producto,chat,gen_random_uuid(),
      'kg','venta directa',p_cantidad=>1,p_precio=>2)->>'estado' IS DISTINCT FROM 'ausente' THEN
    RAISE EXCEPTION 'No se conservaron el recibo legado o la ausencia.';
  END IF;

  directa := public.agro_operar_negociacion_v2('crear_directa',producto,chat,clave_directa,
    'kg','venta directa',p_cantidad=>2,p_precio=>2);
  negociada := public.agro_operar_negociacion_v2('crear',producto,chat,gen_random_uuid(),
    'kg','venta directa',p_cantidad=>1.25,p_precio=>2.1234);
  IF jsonb_array_length(public.agro_listar_negociaciones_chat(chat)->'negociaciones')<>3 THEN
    RAISE EXCEPTION 'Las negociaciones independientes no se conservaron.';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  apertura := public.agro_consultar_inventario(producto);
  IF (apertura->>'cantidad_disponible')::numeric IS DISTINCT FROM 5 THEN
    RAISE EXCEPTION 'Una solicitud alteró el saldo.';
  END IF;
  venta := public.agro_registrar_venta_externa(producto,5,'kg','feria',gen_random_uuid());
  PERFORM pg_temp.hibrido_rechazo(format(
    'SELECT public.agro_operar_negociacion_v2(%L,%L,%L,gen_random_uuid(),%L,%L,%L,%L,1)',
    'aceptar',producto,chat,'kg','venta directa',directa->>'id_negociacion',directa->>'id_propuesta'),'23514');
  PERFORM public.agro_corregir_venta_externa(producto,(venta->>'id_movimiento')::bigint,2,'Devolución física',true,gen_random_uuid());
  contra := public.agro_operar_negociacion_v2('contraofertar',producto,chat,gen_random_uuid(),
    'kg','venta directa',(directa->>'id_negociacion')::uuid,(directa->>'id_propuesta')::uuid,1,1.25,2.2345);
  PERFORM pg_temp.hibrido_rechazo(format(
    'SELECT public.agro_operar_negociacion_v2(%L,%L,%L,gen_random_uuid(),%L,%L,%L,%L,1)',
    'aceptar',producto,chat,'kg','venta directa',directa->>'id_negociacion',directa->>'id_propuesta'),'P0001');

  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  acuerdo := public.agro_operar_negociacion_v2('aceptar',producto,chat,clave_respuesta,
    'kg','venta directa',(directa->>'id_negociacion')::uuid,(contra->>'id_propuesta')::uuid,2);
  IF acuerdo->>'estado' IS DISTINCT FROM 'aceptada'
    OR public.agro_consultar_recibo_comercial('aceptar',producto,chat,clave_respuesta,'kg','venta directa',
      (directa->>'id_negociacion')::uuid,(contra->>'id_propuesta')::uuid,2)->'recibo' IS DISTINCT FROM acuerdo
    OR public.agro_consultar_recibo_comercial('crear_directa',producto,chat,clave_directa,
      'kg','venta directa',p_cantidad=>3,p_precio=>2)->>'estado' IS DISTINCT FROM 'conflicto'
    OR (public.agro_consultar_negociacion((directa->>'id_negociacion')::uuid)->'propuestas'->0->>'precio_unitario')::numeric IS DISTINCT FROM 2
    OR (public.agro_consultar_negociacion((negociada->>'id_negociacion')::uuid)->'propuestas'->0->>'precio_unitario')::numeric IS DISTINCT FROM 2.1234 THEN
    RAISE EXCEPTION 'No se conservaron recibos o términos.';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',tercero::text,true);
  PERFORM pg_temp.hibrido_rechazo(format(
    'SELECT public.agro_consultar_recibo_comercial(%L,%L,%L,%L,p_cantidad=>1,p_precio=>2)',
    'crear_directa',producto,chat,clave_legada),'42501');
  RESET ROLE;
  SET LOCAL ROLE anon;
  PERFORM pg_temp.hibrido_rechazo(format(
    'SELECT public.agro_consultar_recibo_comercial(%L,%L,%L,%L)',
    'crear_directa',producto,chat,clave_legada),'42501');
  RESET ROLE;
  UPDATE public.productos SET estado_publicacion=false WHERE id_producto=producto;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  IF (public.agro_consultar_inventario(producto)->>'cantidad_disponible')::numeric IS DISTINCT FROM 2
    OR jsonb_array_length(public.agro_listar_movimientos_inventario_v2(producto)->'movimientos')<>3
    OR public.agro_consultar_negociacion((negociada->>'id_negociacion')::uuid)->>'puede_evaluar_aceptacion' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'Saldo, historial o disponibilidad incompatibles.';
  END IF;
  RESET ROLE;
  IF (SELECT count(*) FROM private.eventos_negociacion)<>5
    OR (SELECT count(*) FROM public.movimientos_inventario)<>3
    OR EXISTS (SELECT FROM public.pedidos) OR EXISTS (SELECT FROM public.detalles_pedido)
    OR EXISTS (SELECT FROM private.agro_inventario_corte) THEN
    RAISE EXCEPTION 'Se detectaron efectos adicionales.';
  END IF;
END;
$test$;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT 'Integración híbrida superada' AS resultado;
ROLLBACK;
