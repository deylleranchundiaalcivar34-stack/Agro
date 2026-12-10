BEGIN;

-- Reintentos por dispositivo sin guardar el token de Firebase.
CREATE TABLE private.chat05_entregas_v2 (
  evento text NOT NULL,
  referencia uuid NOT NULL,
  dispositivo_hash text NOT NULL CHECK (dispositivo_hash ~ '^[0-9a-f]{64}$'),
  intento uuid,
  reservado_hasta timestamptz,
  aceptado_en timestamptz,
  PRIMARY KEY (evento, referencia, dispositivo_hash)
);
ALTER TABLE private.chat05_entregas_v2 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.chat05_entregas_v2 FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.chat05_autorizar_push_v2(p_actor uuid, p_evento text, p_referencia uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  solicitud public.solicitudes_contacto%ROWTYPE;
  mensaje public.mensajes%ROWTYPE;
  conversacion public.conversaciones_privadas%ROWTYPE;
  id_sala uuid;
  receptor uuid;
  titulo text;
BEGIN
  IF p_evento IN ('contact_request', 'contact_response') THEN
    SELECT * INTO solicitud FROM public.solicitudes_contacto WHERE id_solicitud = p_referencia;
    id_sala := solicitud.id_conversacion;
    IF p_evento = 'contact_request' AND p_actor = solicitud.id_comprador
      AND solicitud.estado_solicitud = 'pendiente' THEN
      receptor := solicitud.id_destinatario;
      titulo := 'Nueva consulta de producto';
    ELSIF p_evento = 'contact_response' AND p_actor = solicitud.id_destinatario
      AND solicitud.estado_solicitud IN ('aceptada', 'rechazada') THEN
      receptor := solicitud.id_comprador;
      titulo := CASE WHEN solicitud.estado_solicitud = 'aceptada'
        THEN 'Aceptaron tu consulta' ELSE 'Rechazaron tu consulta' END;
    END IF;
  ELSIF p_evento = 'message' THEN
    SELECT * INTO mensaje FROM public.mensajes WHERE id_mensaje = p_referencia;
    IF p_actor = mensaje.id_remitente THEN
      id_sala := coalesce(mensaje.id_conversacion, (
        SELECT id_conversacion FROM public.conversaciones_chats_historicos
        WHERE id_chat = mensaje.id_chat
      ));
      SELECT * INTO conversacion FROM public.conversaciones_privadas
      WHERE id_conversacion = id_sala AND habilitada_en IS NOT NULL;
      receptor := CASE WHEN p_actor = conversacion.usuario_menor THEN conversacion.usuario_mayor
        WHEN p_actor = conversacion.usuario_mayor THEN conversacion.usuario_menor END;
      titulo := 'Nuevo mensaje en Agro+';
    END IF;
  END IF;

  IF p_actor IS NULL OR receptor IS NULL OR p_actor = receptor OR NOT EXISTS (
    SELECT 1 FROM public.conversaciones_privadas
    WHERE id_conversacion = id_sala
      AND usuario_menor = least(p_actor, receptor) AND usuario_mayor = greatest(p_actor, receptor)
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Evento no autorizado.';
  END IF;

  RETURN jsonb_build_object(
    'receptor', receptor, 'titulo', titulo, 'chat_id', id_sala,
    'request_id', CASE WHEN p_evento <> 'message' THEN p_referencia END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.chat05_autorizar_push_v2(uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.chat05_autorizar_push_v2(uuid,text,uuid) TO service_role;

CREATE FUNCTION public.chat05_reservar_dispositivo_v2(p_evento text, p_referencia uuid, p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  llave uuid := gen_random_uuid();
  resultado uuid;
BEGIN
  IF p_evento IS NULL OR p_hash IS NULL OR p_evento NOT IN ('message','contact_request','contact_response','negotiation','purchase') OR
     p_referencia IS NULL OR p_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Parámetros de entrega inválidos' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM private.chat05_push_emitidos WHERE evento=p_evento AND referencia=p_referencia) THEN
    RETURN jsonb_build_object('estado','aceptado');
  END IF;
  INSERT INTO private.chat05_entregas_v2 AS entrega
    (evento,referencia,dispositivo_hash,intento,reservado_hasta)
    VALUES (p_evento,p_referencia,p_hash,llave,clock_timestamp()+interval '2 minutes')
  ON CONFLICT (evento,referencia,dispositivo_hash) DO UPDATE
    SET intento=excluded.intento,reservado_hasta=excluded.reservado_hasta
    WHERE entrega.aceptado_en IS NULL
      AND (entrega.reservado_hasta IS NULL OR entrega.reservado_hasta < clock_timestamp())
  RETURNING intento INTO resultado;
  IF resultado IS NOT NULL THEN
    RETURN jsonb_build_object('estado','reservado','intento',resultado);
  END IF;
  IF EXISTS (SELECT 1 FROM private.chat05_entregas_v2
      WHERE evento=p_evento AND referencia=p_referencia
        AND dispositivo_hash=p_hash AND aceptado_en IS NOT NULL) THEN
    RETURN jsonb_build_object('estado','aceptado');
  END IF;
  RETURN jsonb_build_object('estado','ocupado');
END;
$$;

CREATE FUNCTION public.chat05_finalizar_dispositivo_v2(p_evento text, p_referencia uuid, p_hash text, p_intento uuid, p_aceptado boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE private.chat05_entregas_v2
    SET aceptado_en=CASE WHEN p_aceptado THEN clock_timestamp() ELSE NULL END,
        reservado_hasta=NULL,
        intento=NULL
    WHERE evento=p_evento AND referencia=p_referencia AND dispositivo_hash=p_hash
      AND intento=p_intento AND aceptado_en IS NULL;
  RETURN FOUND;
END;
$$;
REVOKE ALL ON FUNCTION public.chat05_reservar_dispositivo_v2(text,uuid,text),
  public.chat05_finalizar_dispositivo_v2(text,uuid,text,uuid,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.chat05_reservar_dispositivo_v2(text,uuid,text),
  public.chat05_finalizar_dispositivo_v2(text,uuid,text,uuid,boolean) TO service_role;

COMMIT;