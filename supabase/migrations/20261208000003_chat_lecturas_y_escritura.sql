BEGIN;

-- Los marcadores canónicos se guardan aparte de las lecturas históricas.
CREATE TABLE public.chat04_lecturas (
  id_conversacion uuid NOT NULL REFERENCES public.conversaciones_privadas(id_conversacion),
  id_usuario uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  leido_hasta timestamptz NOT NULL,
  PRIMARY KEY (id_conversacion, id_usuario)
);
ALTER TABLE public.chat04_lecturas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat04_lecturas FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat04_lecturas TO authenticated;
CREATE POLICY chat04_lecturas_participantes ON public.chat04_lecturas
  FOR SELECT TO authenticated USING (EXISTS (
    SELECT 1 FROM public.conversaciones_privadas c
    WHERE c.id_conversacion = chat04_lecturas.id_conversacion
  ));

-- Solo se puede avanzar la lectura propia hasta un mensaje recibido de ese hilo.
CREATE FUNCTION private.chat04_marcar_lectura(p_hilo uuid, p_leido_hasta timestamptz)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  limite timestamptz;
  canonica boolean;
BEGIN
  IF actor IS NULL OR NOT private.chat03_acceso(p_hilo, false) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Conversación no disponible.';
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.conversaciones_privadas WHERE id_conversacion = p_hilo)
  INTO canonica;
  SELECT max(m.fecha_hora_envio) INTO limite FROM public.mensajes m
  WHERE ((canonica AND m.id_conversacion = p_hilo) OR (NOT canonica AND m.id_chat = p_hilo))
    AND m.id_remitente <> actor AND m.fecha_hora_envio <= p_leido_hasta;
  IF limite IS NULL THEN RETURN; END IF;

  IF canonica THEN
    INSERT INTO public.chat04_lecturas AS l VALUES (p_hilo, actor, limite)
    ON CONFLICT (id_conversacion, id_usuario) DO UPDATE SET
      leido_hasta = excluded.leido_hasta WHERE excluded.leido_hasta > l.leido_hasta;
  ELSE
    INSERT INTO public.chats_lecturas AS l (id_chat, id_usuario, leido_hasta)
    VALUES (p_hilo, actor, limite)
    ON CONFLICT (id_chat, id_usuario) DO UPDATE SET
      leido_hasta = excluded.leido_hasta, updated_at = now()
      WHERE excluded.leido_hasta > l.leido_hasta;
  END IF;
END;
$$;
CREATE FUNCTION public.chat04_marcar_lectura(p_hilo uuid, p_leido_hasta timestamptz)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT private.chat04_marcar_lectura(p_hilo, p_leido_hasta); $$;
REVOKE ALL ON FUNCTION private.chat04_marcar_lectura(uuid, timestamptz),
  public.chat04_marcar_lectura(uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat04_marcar_lectura(uuid, timestamptz),
  public.chat04_marcar_lectura(uuid, timestamptz) TO authenticated;

-- La escritura efímera canónica tiene un canal privado distinto del histórico.
CREATE FUNCTION private.chat04_puede_escribir(p_tema text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.conversaciones_privadas c WHERE c.habilitada_en IS NOT NULL
      AND c.id_conversacion = CASE
        WHEN p_tema ~ '^agro-chat04:[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}:typing$'
        THEN substring(p_tema from 13 for 36)::uuid
      END
  );
$$;
REVOKE ALL ON FUNCTION private.chat04_puede_escribir(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat04_puede_escribir(text) TO authenticated;
CREATE POLICY agro_chat04_typing_receive ON realtime.messages FOR SELECT TO authenticated
  USING (extension = 'broadcast' AND event = 'typing' AND private.chat04_puede_escribir(realtime.topic()));
CREATE POLICY agro_chat04_typing_send ON realtime.messages FOR INSERT TO authenticated
  WITH CHECK (extension = 'broadcast' AND event = 'typing'
    AND payload ->> 'user_id' = (SELECT auth.uid())::text
    AND private.chat04_puede_escribir(realtime.topic()));

COMMIT;
