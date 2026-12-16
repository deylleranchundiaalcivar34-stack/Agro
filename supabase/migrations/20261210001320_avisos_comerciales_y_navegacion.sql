BEGIN;

-- Cada evento comercial confirmado produce un solo aviso persistente.
CREATE FUNCTION private.chat06_notificar_evento_comercial()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  negocio private.negociaciones_comerciales%ROWTYPE;
  receptor uuid;
BEGIN
  SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion=NEW.id_negociacion;
  IF NEW.id_actor NOT IN (negocio.id_comprador, negocio.id_productor) THEN
    RAISE EXCEPTION 'Actor comercial no autorizado' USING ERRCODE='42501';
  END IF;
  receptor := CASE WHEN NEW.id_actor=negocio.id_comprador
    THEN negocio.id_productor ELSE negocio.id_comprador END;
  INSERT INTO public.alertas_notificaciones
    (id_usuario_receptor,titulo,mensaje_cuerpo,referencia_tipo,referencia_id)
  VALUES (receptor,
    CASE WHEN negocio.origen='precio_publicado' THEN 'Novedad en tu compra'
      ELSE 'Novedad en tu negociación' END,
    'Abre Agro+ para consultar la operación.',
    CASE WHEN negocio.origen='precio_publicado' THEN 'purchase' ELSE 'negotiation' END,
    negocio.id_negociacion);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.chat06_notificar_evento_comercial() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER chat06_aviso_comercial AFTER INSERT ON private.eventos_negociacion
  FOR EACH ROW EXECUTE FUNCTION private.chat06_notificar_evento_comercial();

CREATE FUNCTION public.chat06_resolver_aviso(p_tipo text,p_referencia uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE negocio private.negociaciones_comerciales%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR p_tipo IS NULL OR p_referencia IS NULL OR p_tipo NOT IN ('negotiation','purchase') THEN
    RAISE EXCEPTION 'Aviso no autorizado' USING ERRCODE='42501';
  END IF;
  SELECT * INTO negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion=p_referencia AND auth.uid() IN (id_comprador,id_productor)
      AND ((p_tipo='purchase' AND origen='precio_publicado') OR
           (p_tipo='negotiation' AND origen='negociada'));
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('chat_id',negocio.id_conversacion,
    'request_id',negocio.id_solicitud,'negotiation_id',CASE WHEN negocio.origen='negociada' THEN negocio.id_negociacion END,
    'purchase_id',CASE WHEN p_tipo='purchase' THEN negocio.id_negociacion END);
END;
$$;
REVOKE ALL ON FUNCTION public.chat06_resolver_aviso(text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.chat06_resolver_aviso(text,uuid) TO authenticated;

-- Firma independiente para conservar el contrato anterior del servidor.
CREATE FUNCTION public.chat06_autorizar_push(p_actor uuid,p_evento text,p_referencia uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  negocio private.negociaciones_comerciales%ROWTYPE;
  receptor uuid;
BEGIN
  IF p_actor IS NULL OR p_evento NOT IN ('negotiation','purchase') THEN
    RAISE EXCEPTION 'Evento no autorizado' USING ERRCODE='42501';
  END IF;
  SELECT n.* INTO negocio FROM private.eventos_negociacion e
    JOIN private.negociaciones_comerciales n USING(id_negociacion)
    WHERE e.id_actor=p_actor AND e.clave_operacion=p_referencia
      AND p_actor IN (n.id_comprador,n.id_productor)
      AND ((p_evento='purchase' AND n.origen='precio_publicado')
        OR (p_evento='negotiation' AND n.origen='negociada'));
  IF NOT FOUND THEN RAISE EXCEPTION 'Evento no autorizado' USING ERRCODE='42501'; END IF;
  receptor := CASE WHEN p_actor=negocio.id_comprador THEN negocio.id_productor ELSE negocio.id_comprador END;
  RETURN jsonb_build_object('receptor',receptor,'delivery_reference',md5(p_actor::text || ':' || p_referencia::text)::uuid,
    'titulo',CASE WHEN p_evento='purchase' THEN 'Novedad en tu compra' ELSE 'Novedad en tu negociación' END,
    'chat_id',negocio.id_conversacion,'request_id',negocio.id_solicitud,'negotiation_id',CASE WHEN negocio.origen='negociada' THEN negocio.id_negociacion END,
    'purchase_id',CASE WHEN p_evento='purchase' THEN negocio.id_negociacion END);
END;
$$;
REVOKE ALL ON FUNCTION public.chat06_autorizar_push(uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.chat06_autorizar_push(uuid,text,uuid) TO service_role;
COMMIT;
