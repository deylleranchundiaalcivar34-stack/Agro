-- Ejecutar solo en la base sintética de CHAT-05, con NEG-01 instalado.
BEGIN;
DO $$
DECLARE
  a uuid := '10000000-0000-0000-0000-000000000001';
  b uuid := '10000000-0000-0000-0000-000000000002';
  tercero uuid := '10000000-0000-0000-0000-000000000003';
  p1 uuid := '20000000-0000-0000-0000-000000000005';
  p2 uuid := '20000000-0000-0000-0000-000000000004';
  s1 uuid := gen_random_uuid();
  s2 uuid := gen_random_uuid();
  clave uuid := gen_random_uuid();
  sala uuid;
  inicial jsonb;
  revision jsonb;
  segundo jsonb;
  fila jsonb;
  saldo_antes jsonb;
  libro_antes jsonb;
  externas_antes jsonb;
BEGIN
  SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id_producto) INTO saldo_antes FROM public.productos p;
  SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id_movimiento) INTO libro_antes FROM public.movimientos_inventario m;
  SELECT jsonb_agg(to_jsonb(v) ORDER BY to_jsonb(v)::text) INTO externas_antes FROM private.ventas_externas v;

  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  sala := public.chat03_enviar_solicitud(s1,p1,2,'Consulta NEG-01');
  BEGIN
    PERFORM public.neg01_consultar(s1);
    RAISE EXCEPTION 'Solicitud pendiente autorizada';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',b::text,true);
  PERFORM public.chat03_responder_solicitud(s1,true);
  IF public.chat03_enviar_solicitud(s2,p2,2,'Consulta inversa') IS DISTINCT FROM sala THEN
    RAISE EXCEPTION 'Las solicitudes deben compartir la sala';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  PERFORM public.chat03_responder_solicitud(s2,true);
  BEGIN
    PERFORM public.neg01_operar('crear',s1,gen_random_uuid(),p_cantidad=>99999,
      p_unidad=>'unidad',p_precio=>1,p_fase=>'venta directa');
    RAISE EXCEPTION 'Cantidad sobre el saldo autorizada';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  inicial := public.neg01_operar('crear',s1,clave,p_cantidad=>2,p_unidad=>'unidad',
    p_precio=>3.1234,p_fase=>'venta directa');
  IF public.neg01_operar('crear',s1,clave,p_cantidad=>2,p_unidad=>'unidad',
    p_precio=>3.1234,p_fase=>'venta directa') IS DISTINCT FROM inicial THEN
    RAISE EXCEPTION 'El reintento debe devolver el recibo original';
  END IF;
  BEGIN
    PERFORM public.neg01_operar('aceptar',s1,gen_random_uuid(),(inicial->>'id_negociacion')::uuid,
      (inicial->>'id_propuesta')::uuid,1,p_unidad=>'unidad',p_fase=>'venta directa');
    RAISE EXCEPTION 'El autor aceptó su propia propuesta';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',b::text,true);
  revision := public.neg01_operar('contraofertar',s1,gen_random_uuid(),(inicial->>'id_negociacion')::uuid,
    (inicial->>'id_propuesta')::uuid,1,2,'unidad',4,'venta directa');
  segundo := public.neg01_operar('crear',s2,gen_random_uuid(),p_cantidad=>1,p_unidad=>'unidad',
    p_precio=>5,p_fase=>'venta directa');

  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  BEGIN
    PERFORM public.neg01_operar('aceptar',s2,gen_random_uuid(),(revision->>'id_negociacion')::uuid,
      (revision->>'id_propuesta')::uuid,2,p_unidad=>'unidad',p_fase=>'venta directa');
    RAISE EXCEPTION 'Se aceptó en un producto distinto';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM public.neg01_operar('aceptar',s1,gen_random_uuid(),(revision->>'id_negociacion')::uuid,
    (revision->>'id_propuesta')::uuid,2,p_unidad=>'unidad',p_fase=>'venta directa');
  fila := public.neg01_consultar(s1)->'negociaciones'->0;
  IF fila->>'id_producto' IS DISTINCT FROM p1::text
    OR fila->'propuestas'->0->>'estado' IS DISTINCT FROM 'sustituida'
    OR fila->'propuestas'->0->>'total' IS DISTINCT FROM '6.25'
    OR fila->'propuestas'->1->>'total' IS DISTINCT FROM '8.00'
    OR fila->'propuestas'->1->>'estado' IS DISTINCT FROM 'aceptada'
    OR public.neg01_consultar(s2)->'negociaciones'->0->>'estado' IS DISTINCT FROM 'pendiente' THEN
    RAISE EXCEPTION 'Historial, importe o independencia incorrectos';
  END IF;
  PERFORM public.neg01_operar('rechazar',s2,gen_random_uuid(),(segundo->>'id_negociacion')::uuid,
    (segundo->>'id_propuesta')::uuid,1);
  segundo := public.neg01_operar('crear',s2,gen_random_uuid(),p_cantidad=>1,p_unidad=>'unidad',
    p_precio=>5,p_fase=>'venta directa');
  PERFORM public.neg01_operar('cancelar',s2,gen_random_uuid(),(segundo->>'id_negociacion')::uuid,
    (segundo->>'id_propuesta')::uuid,1);
  IF (SELECT a1.revision FROM public.neg01_actualizaciones a1 WHERE id_conversacion=sala) IS DISTINCT FROM 7::bigint THEN
    RAISE EXCEPTION 'Falta invalidación Realtime o se duplicó un evento';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',tercero::text,true);
  IF EXISTS (SELECT FROM public.neg01_actualizaciones WHERE id_conversacion=sala) THEN
    RAISE EXCEPTION 'Realtime visible al tercero';
  END IF;
  BEGIN
    PERFORM public.neg01_consultar(s1);
    RAISE EXCEPTION 'Historial visible al tercero';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  EXECUTE 'RESET ROLE';
  UPDATE public.fases_comercializacion SET nombre_fase='Aprovechamiento orgánico'
    WHERE lower(nombre_fase)='venta directa';
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  BEGIN
    PERFORM public.neg01_operar('crear',s1,gen_random_uuid(),p_cantidad=>1,
      p_unidad=>'unidad',p_precio=>1,p_fase=>'aprovechamiento orgánico');
    RAISE EXCEPTION 'Venta orgánica autorizada';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  IF saldo_antes IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id_producto) FROM public.productos p)
    OR libro_antes IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id_movimiento) FROM public.movimientos_inventario m)
    OR externas_antes IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(v) ORDER BY to_jsonb(v)::text) FROM private.ventas_externas v) THEN
    RAISE EXCEPTION 'Se modificaron productos, movimientos o ventas externas';
  END IF;
END;
$$;
ROLLBACK;
SELECT 'NEG-01: roles, condiciones, versiones, recibos, Realtime e inventario validados' AS resultado;
