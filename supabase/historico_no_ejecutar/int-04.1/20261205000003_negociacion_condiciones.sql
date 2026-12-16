BEGIN;

-- Comprueba las condiciones confirmadas bajo el mismo bloqueo que usa el escritor.
CREATE FUNCTION public.agro_operar_negociacion_v2(
  p_accion text,p_producto uuid,p_chat uuid,p_clave uuid,
  p_unidad_esperada text DEFAULT NULL,p_fase_esperada text DEFAULT NULL,
  p_negociacion uuid DEFAULT NULL,p_propuesta uuid DEFAULT NULL,p_version integer DEFAULT NULL,
  p_cantidad numeric DEFAULT NULL,p_precio numeric DEFAULT NULL,p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  chat public.chats_negociacion%ROWTYPE;
  negocio private.negociaciones_comerciales%ROWTYPE;
  previo private.eventos_negociacion%ROWTYPE;
  fase text;
  unidad_oferta text;
  argumentos_base jsonb;
  argumentos_v2 jsonb;
  recibo jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Se requiere sesión.' USING ERRCODE='42501'; END IF;
  IF p_clave IS NULL OR p_accion IS NULL OR p_accion NOT IN
    ('crear','crear_directa','contraofertar','aceptar','rechazar','cancelar') THEN
    RAISE EXCEPTION 'Acción o clave inválida.' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:negociacion:' || actor || ':' || p_clave,0));
  SELECT * INTO producto FROM public.productos WHERE id_producto=p_producto FOR SHARE;
  SELECT * INTO chat FROM public.chats_negociacion WHERE id_chat=p_chat FOR SHARE;
  IF producto.id_producto IS NULL OR chat.id_producto IS DISTINCT FROM producto.id_producto THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE='42501';
  END IF;
  PERFORM private.agro_negociacion_acceso(p_chat,chat.id_comprador,producto.id_productor);
  IF p_accion IN ('crear','crear_directa') THEN
    IF actor IS DISTINCT FROM chat.id_comprador OR p_negociacion IS NOT NULL
      OR p_propuesta IS NOT NULL OR p_version IS NOT NULL THEN
      RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE='42501';
    END IF;
  ELSE
    SELECT * INTO negocio FROM private.negociaciones_comerciales WHERE id_negociacion=p_negociacion;
    IF negocio.id_chat IS DISTINCT FROM p_chat OR negocio.id_producto IS DISTINCT FROM p_producto
      OR negocio.id_comprador IS DISTINCT FROM chat.id_comprador
      OR negocio.id_productor IS DISTINCT FROM producto.id_productor THEN
      RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE='42501';
    END IF;
  END IF;

  unidad_oferta := CASE WHEN p_accion IN ('crear','contraofertar') THEN p_unidad_esperada END;
  argumentos_base := jsonb_build_array(p_accion,p_chat,p_negociacion,p_propuesta,p_version,
    p_cantidad,unidad_oferta,p_precio,nullif(btrim(p_observacion),''));
  IF p_accion='crear_directa' THEN
    argumentos_base := argumentos_base || jsonb_build_array(p_producto);
  END IF;
  argumentos_v2 := argumentos_base || jsonb_build_array(p_producto,p_unidad_esperada,p_fase_esperada);

  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor=actor AND clave_operacion=p_clave;
  IF FOUND THEN
    -- Un intento directo anterior puede recuperar su recibo histórico sin reescribirlo.
    IF previo.argumentos IS DISTINCT FROM argumentos_v2
      AND NOT (p_accion='crear_directa' AND previo.argumentos=argumentos_base) THEN
      RAISE EXCEPTION 'La clave corresponde a otros argumentos.' USING ERRCODE='23505';
    END IF;
    IF NOT EXISTS (SELECT FROM private.negociaciones_comerciales n
      WHERE n.id_negociacion=previo.id_negociacion AND n.id_chat=p_chat
        AND n.id_producto=p_producto AND n.id_comprador=chat.id_comprador
        AND n.id_productor=producto.id_productor) THEN
      RAISE EXCEPTION 'Recibo no autorizado.' USING ERRCODE='42501';
    END IF;
    RETURN previo.recibo;
  END IF;

  IF p_accion IN ('crear','crear_directa','contraofertar','aceptar') THEN
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
      WHERE id_fase=producto.id_fase_actual FOR SHARE;
    IF p_unidad_esperada IS NULL OR p_fase_esperada IS NULL THEN
      RAISE EXCEPTION 'Faltan unidad y fase confirmadas.' USING ERRCODE='22023';
    END IF;
    IF producto.unidad_medida IS DISTINCT FROM p_unidad_esperada OR fase IS DISTINCT FROM p_fase_esperada THEN
      RAISE EXCEPTION 'Revisa la unidad y la fase actuales.' USING ERRCODE='P0001', DETAIL='condiciones_comerciales_cambio';
    END IF;
  END IF;

  -- El escritor conserva la máquina de estados, disponibilidad y versiones vigentes.
  BEGIN
    recibo := private.agro_negociacion_escribir_v2(p_accion,p_chat,p_negociacion,p_propuesta,p_version,
      p_cantidad,unidad_oferta,p_precio,p_observacion,p_clave,p_producto);
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    DECLARE detalle text;
    BEGIN
      GET STACKED DIAGNOSTICS detalle=PG_EXCEPTION_DETAIL;
      IF detalle='precio_publicado_cambio' THEN RAISE; END IF;
      RAISE EXCEPTION 'La versión ya no está vigente.' USING ERRCODE='P0001', DETAIL='version_comercial_cambio';
    END;
  END;
  UPDATE private.eventos_negociacion SET argumentos=argumentos_v2
    WHERE id_actor=actor AND clave_operacion=p_clave;
  RETURN recibo;
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)
  TO authenticated;

-- Rechazar ACL efectivas incompatibles, incluso por SET ROLE.
DO $acl$
DECLARE
  firma constant regprocedure := 'public.agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)';
  dueno oid := (SELECT relowner FROM pg_class WHERE oid='private.eventos_negociacion'::regclass);
  rol name;
BEGIN
  IF (SELECT proowner FROM pg_proc WHERE oid=firma) <> dueno THEN
    RAISE EXCEPTION 'Propietario de negociación incompatible.' USING ERRCODE='42501';
  END IF;
  FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'] LOOP
    IF pg_has_role(rol,dueno,'USAGE') OR pg_has_role(rol,dueno,'SET')
      OR has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (rol='authenticated')
      OR EXISTS (SELECT FROM pg_roles r WHERE pg_has_role(rol,r.oid,'SET') AND (
        (rol<>'authenticated' AND has_function_privilege(r.oid,firma,'EXECUTE'))
        OR has_function_privilege(r.oid,firma,'EXECUTE WITH GRANT OPTION'))) THEN
      RAISE EXCEPTION 'Permisos de negociación incompatibles para %.',rol USING ERRCODE='42501';
    END IF;
  END LOOP;
END;
$acl$;

COMMIT;
