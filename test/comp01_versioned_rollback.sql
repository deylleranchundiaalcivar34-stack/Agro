-- Ejecutar solo dentro de BEGIN/ROLLBACK y con dos identidades QA autorizadas.
DO $qa$
DECLARE
  vendedor uuid := current_setting('agro.qa_producer')::uuid;
  comprador uuid := current_setting('agro.qa_buyer')::uuid;
  producto uuid := gen_random_uuid();
  categoria integer; fase integer;
  solicitud jsonb; oferta jsonb; resultado jsonb; repetido jsonb;
  clave uuid := gen_random_uuid();
  lectura jsonb;
BEGIN
  SELECT id_categoria INTO STRICT categoria FROM public.categorias_agricolas ORDER BY id_categoria LIMIT 1;
  SELECT id_fase INTO STRICT fase FROM public.fases_comercializacion WHERE lower(btrim(nombre_fase))='venta directa';
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  IF NOT private.has_role('producer') THEN RAISE EXCEPTION 'Productor QA inválido'; END IF;
  INSERT INTO public.productos(id_producto,id_productor,id_categoria,id_fase_actual,nombre_producto,cantidad_disponible,precio_unitario,unidad_medida,estado_publicacion)
    VALUES(producto,vendedor,categoria,fase,'QA transaccional contraoferta',10,2,'kg',true);
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  IF NOT private.has_role('buyer') THEN RAISE EXCEPTION 'Comprador QA inválido'; END IF;
  solicitud:=public.comp01_operar('crear',producto,gen_random_uuid(),3,'kg',2);
  BEGIN
    PERFORM public.comp01_responder_versionado('aceptar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid());
    RAISE EXCEPTION 'Autor aceptó su propuesta';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  BEGIN
    PERFORM public.comp01_responder_versionado('contraofertar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid(),11,1);
    RAISE EXCEPTION 'Aceptó cantidad superior a la anunciada';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  oferta:=public.comp01_responder_versionado('contraofertar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,clave,4,1.5);
  repetido:=public.comp01_responder_versionado('contraofertar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,clave,4,1.5);
  IF repetido<>oferta OR oferta->>'version'<>'2' THEN RAISE EXCEPTION 'Idempotencia o versión incorrecta'; END IF;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  BEGIN
    PERFORM public.comp01_responder_versionado('aceptar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid());
    RAISE EXCEPTION 'Aceptó propuesta antigua';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM='Aceptó propuesta antigua' THEN RAISE; END IF;
  END;
  clave:=gen_random_uuid();
  resultado:=public.comp01_responder_versionado('aceptar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,2,clave);
  repetido:=public.comp01_responder_versionado('aceptar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,2,clave);
  IF resultado<>repetido OR resultado->>'estado'<>'aceptada' THEN RAISE EXCEPTION 'Aceptación incorrecta'; END IF;
  IF (SELECT count(*) FROM private.propuestas_comerciales WHERE id_negociacion=(oferta->>'id_negociacion')::uuid)<>2 THEN RAISE EXCEPTION 'Historial incompleto'; END IF;
  IF (SELECT total FROM private.propuestas_comerciales WHERE id_propuesta=(oferta->>'id_propuesta')::uuid)<>6 THEN RAISE EXCEPTION 'Total incorrecto'; END IF;
  SELECT value INTO lectura FROM jsonb_array_elements(public.comp01_listar_versionado((oferta->>'id_conversacion')::uuid)) WHERE value->>'id_negociacion'=oferta->>'id_negociacion';
  IF jsonb_array_length(lectura->'propuestas') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Lectura versionada incorrecta'; END IF;
  SELECT value INTO lectura FROM jsonb_array_elements(public.comp01_listar((oferta->>'id_conversacion')::uuid)) WHERE value->>'id_negociacion'=oferta->>'id_negociacion';
  IF jsonb_array_length(lectura->'propuestas') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Compatibilidad de lectura anterior rota'; END IF;
  solicitud:=public.comp01_operar('crear',producto,gen_random_uuid(),2,'kg',2);
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  oferta:=public.comp01_responder_versionado('contraofertar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid(),3,1.25);
  BEGIN
    PERFORM public.comp01_operar('aceptar',(oferta->>'id_negociacion')::uuid,gen_random_uuid());
    RAISE EXCEPTION 'Cliente antiguo aceptó contraoferta';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    IF SQLERRM='Cliente antiguo aceptó contraoferta' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  resultado:=public.comp01_responder_versionado('rechazar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,2,gen_random_uuid());
  IF resultado->>'estado'<>'rechazada' THEN RAISE EXCEPTION 'Rechazo incorrecto'; END IF;
  solicitud:=public.comp01_operar('crear',producto,gen_random_uuid(),2,'kg',2);
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  oferta:=public.comp01_responder_versionado('contraofertar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid(),3,1.25);
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  oferta:=public.comp01_responder_versionado('contraofertar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,2,gen_random_uuid(),2,1.75);
  IF oferta->>'version'<>'3' THEN RAISE EXCEPTION 'Contraoferta del comprador inválida'; END IF;
  PERFORM set_config('request.jwt.claim.sub',vendedor::text,true);
  resultado:=public.comp01_responder_versionado('rechazar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,3,gen_random_uuid());
  IF resultado->>'estado'<>'rechazada' THEN RAISE EXCEPTION 'Rechazo del productor inválido'; END IF;
  PERFORM set_config('request.jwt.claim.sub',comprador::text,true);
  solicitud:=public.comp01_operar('crear',producto,gen_random_uuid(),2,'kg',2);
  resultado:=public.comp01_responder_versionado('cancelar',(solicitud->>'id_negociacion')::uuid,(solicitud->>'id_propuesta')::uuid,1,gen_random_uuid());
  IF resultado->>'estado' IS DISTINCT FROM 'cancelada' THEN RAISE EXCEPTION 'Cancelación inválida'; END IF;
  IF (SELECT cantidad_disponible FROM public.productos WHERE id_producto=producto)<>10 THEN RAISE EXCEPTION 'Se activó una reserva no autorizada'; END IF;
  PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  BEGIN
    PERFORM public.comp01_responder_versionado('aceptar',(oferta->>'id_negociacion')::uuid,(oferta->>'id_propuesta')::uuid,2,gen_random_uuid());
    RAISE EXCEPTION 'Tercero autorizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$qa$;
