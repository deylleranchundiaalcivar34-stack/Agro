BEGIN;

-- Deduplica la entrega push; las alertas persistidas de CHAT-03 siguen siendo la bandeja.
CREATE TABLE private.chat05_push_emitidos (
  evento text NOT NULL,
  referencia uuid NOT NULL,
  PRIMARY KEY (evento, referencia)
);
ALTER TABLE private.chat05_push_emitidos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.chat05_push_emitidos FROM PUBLIC, anon, authenticated, service_role;

-- Solo la Edge Function puede reclamar un evento, tras autenticar el JWT.
CREATE FUNCTION public.chat05_reclamar_push(p_actor uuid, p_evento text, p_referencia uuid)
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

  INSERT INTO private.chat05_push_emitidos VALUES (p_evento, p_referencia)
  ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN jsonb_build_object('duplicado', true); END IF;

  RETURN jsonb_build_object(
    'receptor', receptor, 'titulo', titulo, 'chat_id', id_sala,
    'request_id', CASE WHEN p_evento <> 'message' THEN p_referencia END
  );
END;
$$;
REVOKE ALL ON FUNCTION public.chat05_reclamar_push(uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.chat05_reclamar_push(uuid,text,uuid) TO service_role;

-- Realtime entrega INSERT y UPDATE bajo las políticas SELECT de cada tabla.
DO $$
DECLARE tabla text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE EXCEPTION 'Se requiere la publicación supabase_realtime.';
  END IF;
  FOREACH tabla IN ARRAY ARRAY['mensajes','solicitudes_contacto','chats_lecturas',
                               'conversaciones_privadas','chat04_lecturas'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = tabla) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tabla);
    END IF;
  END LOOP;
END;
$$;

COMMIT;
