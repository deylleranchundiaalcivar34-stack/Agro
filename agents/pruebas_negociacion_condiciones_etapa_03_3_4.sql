-- Fixture sintético reversible. Las carreras entre conexiones quedan para PostgreSQL nativo.
BEGIN;
DO $test$
DECLARE
  comprador constant uuid := '10000000-0000-0000-0000-000000000004';
  productor constant uuid := '10000000-0000-0000-0000-000000000001';
  producto uuid := gen_random_uuid();
  chat uuid := gen_random_uuid();
  clave uuid := gen_random_uuid();
  clave_legada uuid := gen_random_uuid();
  antes jsonb;
  directo jsonb;
  nuevo jsonb;
  negociacion uuid;
  version_original uuid;
  corregida uuid;
  dato text;
BEGIN
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES (producto,productor,1,'kg',5,true,2);
  INSERT INTO public.chats_negociacion VALUES (chat,producto,comprador);
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  SET LOCAL ROLE authenticated;
  antes := public.agro_solicitar_compra_directa(producto,chat,1,2,clave_legada);
  directo := public.agro_operar_negociacion_v2('crear_directa',producto,chat,clave,'kg','venta directa',
    p_cantidad=>1,p_precio=>2);
  RESET ROLE;

  UPDATE public.productos SET unidad_medida='lb',precio_unitario=3 WHERE id_producto=producto;
  SET LOCAL ROLE authenticated;
  IF public.agro_operar_negociacion_v2('crear_directa',producto,chat,clave,'kg','venta directa',
      p_cantidad=>1,p_precio=>2) IS DISTINCT FROM directo OR
    public.agro_operar_negociacion_v2('crear_directa',producto,chat,clave_legada,'kg','venta directa',
      p_cantidad=>1,p_precio=>2) IS DISTINCT FROM antes THEN
    RAISE EXCEPTION 'El reintento perdió el recibo original.';
  END IF;
  BEGIN
    PERFORM public.agro_operar_negociacion_v2('crear_directa',producto,chat,clave,'lb','venta directa',
      p_cantidad=>1,p_precio=>2);
    RAISE EXCEPTION 'La clave no debe aceptar otras expectativas.' USING ERRCODE='XX000';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_operar_negociacion_v2('crear_directa',producto,chat,gen_random_uuid(),'kg','venta directa',
      p_cantidad=>1,p_precio=>3);
    RAISE EXCEPTION 'No se rechazó el cambio de unidad.' USING ERRCODE='XX000';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS dato=PG_EXCEPTION_DETAIL;
    IF dato IS DISTINCT FROM 'condiciones_comerciales_cambio' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.agro_operar_negociacion_v2('crear',producto,chat,gen_random_uuid(),'lb','preventa',
      p_cantidad=>1,p_precio=>2);
    RAISE EXCEPTION 'No se rechazó el cambio de fase.' USING ERRCODE='XX000';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS dato=PG_EXCEPTION_DETAIL;
    IF dato IS DISTINCT FROM 'condiciones_comerciales_cambio' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.agro_operar_negociacion_v2('crear_directa',producto,chat,gen_random_uuid(),'lb','venta directa',
      p_cantidad=>1,p_precio=>2);
    RAISE EXCEPTION 'No se rechazó el cambio de precio.' USING ERRCODE='XX000';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS dato=PG_EXCEPTION_DETAIL;
    IF dato IS DISTINCT FROM 'precio_publicado_cambio' THEN RAISE; END IF;
  END;
  nuevo := public.agro_operar_negociacion_v2('crear',producto,chat,gen_random_uuid(),'lb','venta directa',
    p_cantidad=>1,p_precio=>2.1234);
  negociacion := (nuevo->>'id_negociacion')::uuid;
  version_original := (nuevo->>'id_propuesta')::uuid;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  nuevo := public.agro_operar_negociacion_v2('contraofertar',producto,chat,gen_random_uuid(),'lb','venta directa',
    negociacion,version_original,1,1,2.2345);
  corregida := (nuevo->>'id_propuesta')::uuid;
  BEGIN
    PERFORM public.agro_operar_negociacion_v2('aceptar',producto,chat,gen_random_uuid(),'lb','venta directa',
      negociacion,version_original,1);
    RAISE EXCEPTION 'Aceptó una versión sustituida.' USING ERRCODE='XX000';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS dato=PG_EXCEPTION_DETAIL;
    IF dato IS DISTINCT FROM 'version_comercial_cambio' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  nuevo := public.agro_operar_negociacion_v2('aceptar',producto,chat,gen_random_uuid(),'lb','venta directa',
    negociacion,corregida,2);
  IF nuevo->>'estado' IS DISTINCT FROM 'aceptada' THEN
    RAISE EXCEPTION 'No se registró el acuerdo.';
  END IF;
  RESET ROLE;
  IF (SELECT count(*) FROM private.negociaciones_comerciales) <> 3
    OR (SELECT count(*) FROM private.eventos_negociacion) <> 5
    OR (SELECT cantidad_disponible FROM public.productos WHERE id_producto=producto) <> 5
    OR EXISTS (SELECT FROM public.movimientos_inventario)
    OR EXISTS (SELECT FROM public.pedidos) THEN
    RAISE EXCEPTION 'Conteos o saldo inesperados.';
  END IF;
END;
$test$;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT 'Condiciones comerciales superadas' AS resultado;
ROLLBACK;
