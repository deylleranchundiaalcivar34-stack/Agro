-- Prueba focalizada sobre la base sintética de NEG-01; todo se revierte.
BEGIN;
DO $$
DECLARE
  comprador uuid := '10000000-0000-0000-0000-000000000004';
  vendedor uuid := '10000000-0000-0000-0000-000000000002';
  tercero uuid := '10000000-0000-0000-0000-000000000003';
  producto uuid := '20000000-0000-0000-0000-000000000005';
  propio uuid := '20000000-0000-0000-0000-000000000002';
  recibo jsonb;
  segundo jsonb;
  fila jsonb;
  sala uuid;
  compra uuid;
  clave uuid := gen_random_uuid();
  saldo jsonb;
  movimientos jsonb;
  ventas jsonb;
  contactos bigint;
  cantidad_original numeric;
BEGIN
  UPDATE public.productos SET precio_unitario=3.1250 WHERE id_producto=producto;
  SELECT jsonb_agg(cantidad_disponible ORDER BY id_producto) INTO saldo FROM public.productos;
  SELECT jsonb_agg(to_jsonb(m) ORDER BY id_movimiento) INTO movimientos FROM public.movimientos_inventario m;
  SELECT jsonb_agg(to_jsonb(v) ORDER BY to_jsonb(v)::text) INTO ventas FROM private.ventas_externas v;
  SELECT count(*) INTO contactos FROM public.solicitudes_contacto;
  SELECT cantidad_disponible INTO cantidad_original FROM public.productos WHERE id_producto=producto;
  IF EXISTS (SELECT FROM public.conversaciones_privadas
    WHERE usuario_menor=least(comprador,vendedor) AND usuario_mayor=greatest(comprador,vendedor)) THEN
    RAISE EXCEPTION 'Usar una pareja de prueba sin sala previa';
  END IF;

  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  BEGIN
    PERFORM public.comp01_operar('crear',producto,gen_random_uuid(),2,'unidad',3);
    RAISE EXCEPTION 'Se aceptó un precio observado distinto';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM NOT LIKE 'El precio publicado cambió%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.comp01_operar('crear',producto,gen_random_uuid(),99999,'unidad',3.125);
    RAISE EXCEPTION 'Se excedió la disponibilidad';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  recibo := public.comp01_operar('crear',producto,clave,2,'unidad',3.125);
  sala := (recibo->>'id_conversacion')::uuid;
  compra := (recibo->>'id_negociacion')::uuid;
  IF public.comp01_operar('crear',producto,clave,2,'unidad',3.125) IS DISTINCT FROM recibo
    OR (SELECT revision FROM public.neg01_actualizaciones WHERE id_conversacion=sala) IS DISTINCT FROM 1::bigint
    OR private.chat03_acceso(sala,true) THEN
    RAISE EXCEPTION 'Reintento duplicado o sala habilitada antes de aceptar';
  END IF;
  BEGIN
    PERFORM public.comp01_operar('aceptar',compra,gen_random_uuid());
    RAISE EXCEPTION 'El comprador aceptó su solicitud';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  UPDATE public.productos SET precio_unitario=5,cantidad_disponible=1 WHERE id_producto=producto;
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  BEGIN
    PERFORM public.comp01_operar('aceptar',compra,gen_random_uuid());
    RAISE EXCEPTION 'Se aceptó una compra cuyo saldo dejó de alcanzar';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  UPDATE public.productos SET cantidad_disponible=cantidad_original WHERE id_producto=producto;
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.comp01_operar('crear',propio,gen_random_uuid(),1,'unidad',1);
    RAISE EXCEPTION 'Compra de producto propio autorizada';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM public.comp01_operar('aceptar',compra,gen_random_uuid());
  fila := public.comp01_listar(sala)->0;
  IF fila->>'origen' IS DISTINCT FROM 'precio_publicado'
    OR fila->>'estado' IS DISTINCT FROM 'aceptada'
    OR fila->>'id_solicitud' IS NOT NULL
    OR fila->'propuestas'->0->>'precio_unitario' IS DISTINCT FROM '3.125'
    OR fila->'propuestas'->0->>'total' IS DISTINCT FROM '6.25'
    OR NOT private.chat03_acceso(sala,true) THEN
    RAISE EXCEPTION 'El precio histórico, el acuerdo o la sala no se conservaron';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  segundo := public.comp01_operar('crear',producto,gen_random_uuid(),1,'unidad',5);
  IF segundo->>'id_conversacion' IS DISTINCT FROM sala::text THEN
    RAISE EXCEPTION 'La pareja no reutilizó la sala';
  END IF;
  PERFORM public.comp01_operar('cancelar',(segundo->>'id_negociacion')::uuid,gen_random_uuid());
  segundo := public.comp01_operar('crear',producto,gen_random_uuid(),1,'unidad',5);
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  PERFORM public.comp01_operar('rechazar',(segundo->>'id_negociacion')::uuid,gen_random_uuid());
  IF (SELECT revision FROM public.neg01_actualizaciones WHERE id_conversacion=sala) IS DISTINCT FROM 6::bigint THEN
    RAISE EXCEPTION 'La revisión de Realtime no refleja las transiciones';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',tercero::text,true);
  IF EXISTS (SELECT FROM public.neg01_actualizaciones WHERE id_conversacion=sala) THEN
    RAISE EXCEPTION 'La señal se expuso a un tercero';
  END IF;
  BEGIN
    PERFORM public.comp01_listar(sala);
    RAISE EXCEPTION 'Lectura no autorizada';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';

  UPDATE public.productos SET estado_publicacion=false WHERE id_producto=producto;
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  BEGIN
    PERFORM public.comp01_operar('crear',producto,gen_random_uuid(),1,'unidad',5);
    RAISE EXCEPTION 'Compra sobre producto oculto autorizada';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  IF saldo IS DISTINCT FROM (SELECT jsonb_agg(cantidad_disponible ORDER BY id_producto) FROM public.productos)
    OR movimientos IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(m) ORDER BY id_movimiento) FROM public.movimientos_inventario m)
    OR ventas IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(v) ORDER BY to_jsonb(v)::text) FROM private.ventas_externas v)
    OR contactos <> (SELECT count(*) FROM public.solicitudes_contacto) THEN
    RAISE EXCEPTION 'Se modificaron saldo, movimientos, ventas o contactos';
  END IF;
END;
$$;
ROLLBACK;
SELECT 'COMP-01: precio, permisos, reintentos, Realtime e inventario comprobados' AS resultado;
