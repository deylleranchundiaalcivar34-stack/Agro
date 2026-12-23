BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL standard_conforming_strings = on;
LOCK TABLE public.productos, public.chats_negociacion, public.solicitudes_contacto,
  public.mensajes, public.chats_lecturas IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE chat05_confirmacion (
  tipo text NOT NULL CHECK (tipo IN ('chat','solicitud')),
  id uuid NOT NULL, propietario_historico uuid NOT NULL,
  evidencia text NOT NULL CHECK (length(btrim(evidencia)) > 0),
  PRIMARY KEY (tipo, id)
) ON COMMIT DROP;
SELECT set_config('agro.chat03_hilo_aislado', 'bf4f6d1f-fa39-480a-86ca-6643db3490bd', true);
INSERT INTO chat05_confirmacion SELECT * FROM jsonb_to_recordset('[
    {
        "tipo":  "chat",
        "id":  "f5af5365-531a-4251-9e94-0988887abc6b",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 2: titular actual corroborado por remitentes_historicos, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "92ba1fb0-7b32-4cce-8dbc-08a4843e5817",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 3: titular actual corroborado por remitentes_historicos, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "f2f68488-dfb0-49e9-95e5-670eec763866",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 4: titular actual corroborado por remitentes_historicos, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "81fd029b-afbd-4502-9c92-28f9b39b4aa2",
        "propietario_historico":  "178b5eeb-937b-460b-8378-86a5595deae4",
        "evidencia":  "Inspección reconstruida, fila 5: titular actual corroborado por remitentes_historicos, participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "8cdcc254-96d1-4db4-8335-a469ec53a52c",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 7: titular actual corroborado por participantes_lecturas, receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "71b1f996-e7d0-4d1c-b8c9-5c524c4a3873",
        "propietario_historico":  "63716cfd-2a64-414c-93d3-5f094b21fccc",
        "evidencia":  "Inspección reconstruida, fila 8: titular actual corroborado por remitentes_historicos, participantes_lecturas, receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "805662bf-3a82-4587-abf6-81e62cd0dd18",
        "propietario_historico":  "178b5eeb-937b-460b-8378-86a5595deae4",
        "evidencia":  "Inspección reconstruida, fila 9: titular actual corroborado por remitentes_historicos, participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "c6ef334b-4de0-4b96-96be-92fe490cd5ab",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 10: titular actual corroborado por remitentes_historicos, participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "8020cee7-9094-4cde-9e3b-3f830915ae32",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 11: titular actual corroborado por participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "969e114b-dfb4-4d86-a1b7-159a7958d48a",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 12: titular actual corroborado por remitentes_historicos, participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "chat",
        "id":  "c6689f36-3c81-4abb-aab2-74bc50997fd4",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 13: titular actual corroborado por remitentes_historicos, participantes_lecturas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "8e49ea27-038e-4bb5-88ef-a7ab6e0629b3",
        "propietario_historico":  "178b5eeb-937b-460b-8378-86a5595deae4",
        "evidencia":  "Inspección reconstruida, fila 14: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "2e323591-f808-4417-8127-0a41248a1d8d",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 15: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "aa9cf270-40d8-4d2a-96f8-95e6043887d9",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 16: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "975098d9-7a65-479f-a1ce-effb3c94ad0a",
        "propietario_historico":  "073ea751-680f-4ef1-ac70-568f88dc275c",
        "evidencia":  "Inspección reconstruida, fila 17: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "ec89ded4-c760-4b20-bd6e-cb0dcd21592a",
        "propietario_historico":  "178b5eeb-937b-460b-8378-86a5595deae4",
        "evidencia":  "Inspección reconstruida, fila 18: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    },
    {
        "tipo":  "solicitud",
        "id":  "87764b17-1fb4-4c24-814e-3786e9abbf45",
        "propietario_historico":  "178b5eeb-937b-460b-8378-86a5595deae4",
        "evidencia":  "Inspección reconstruida, fila 19: titular actual corroborado por receptores_alertas, compatibles con el contrato histórico."
    }
]
'::jsonb) AS x(tipo text,id uuid,propietario_historico uuid,evidencia text);
DO $$
BEGIN
  -- Se exige un esquema previo al corte, incluso si el registro de versiones estÃ¡ atrasado.
  IF to_regclass('public.conversaciones_privadas') IS NOT NULL
    OR to_regclass('public.conversaciones_chats_historicos') IS NOT NULL
    OR to_regclass('public.chat04_lecturas') IS NOT NULL
    OR to_regclass('private.chat03_hilos_aislados') IS NOT NULL
    OR to_regclass('private.chat05_push_emitidos') IS NOT NULL
    OR to_regprocedure('public.chat05_reclamar_push(uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'CHAT-03/04/05 ya aplicado o instalaciÃ³n parcial. Revisar el catÃ¡logo antes de continuar.';
  END IF;
  IF EXISTS (
    WITH origen AS (
      SELECT 'chat'::text AS tipo, id_chat AS id, id_producto FROM public.chats_negociacion
      WHERE id_chat IS DISTINCT FROM nullif(current_setting('agro.chat03_hilo_aislado'), '')::uuid
      UNION ALL
      SELECT 'solicitud', id_solicitud, id_producto FROM public.solicitudes_contacto
    )
    SELECT 1 FROM origen o FULL JOIN chat05_confirmacion c USING (tipo,id)
    LEFT JOIN public.productos p ON p.id_producto = o.id_producto
    WHERE o.id IS NULL OR c.id IS NULL OR p.id_productor IS DISTINCT FROM c.propietario_historico
  ) THEN
    RAISE EXCEPTION 'RevisiÃ³n histÃ³rica incompleta, desactualizada o incompatible. Corte cancelado.';
  END IF;
END;
$$;
CREATE TEMP TABLE chat05_antes ON COMMIT DROP AS
SELECT 'chats' AS entidad, to_jsonb(c) AS fila FROM public.chats_negociacion c
UNION ALL SELECT 'mensajes', to_jsonb(m) FROM public.mensajes m
UNION ALL SELECT 'lecturas', to_jsonb(l) FROM public.chats_lecturas l
UNION ALL SELECT 'solicitudes', to_jsonb(s) FROM public.solicitudes_contacto s;
-- 20261208000002_chat_conversaciones_unificadas.sql SHA256 2DE141749C3298DE025E2695C92D23CF6B72B83956B09465AF35CD11D284E348


-- El corte se aplica junto con el cliente CHAT-04. La incorporación bloquea
-- escrituras legadas mientras fija la identidad histórica de cada pareja.
LOCK TABLE public.productos, public.chats_negociacion, public.solicitudes_contacto,
  public.mensajes, public.chats_lecturas, public.alertas_notificaciones IN SHARE ROW EXCLUSIVE MODE;

-- Un hilo pendiente de revisión se conserva, pero no activa ni alimenta la sala.
CREATE TABLE private.chat03_hilos_aislados (
  id_chat uuid PRIMARY KEY REFERENCES public.chats_negociacion(id_chat),
  aislado_en timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE private.chat03_hilos_aislados ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.chat03_hilos_aislados FROM PUBLIC, anon, authenticated, service_role;

DO $$
DECLARE
  hilo uuid := nullif(current_setting('agro.chat03_hilo_aislado', true), '')::uuid;
  iniciador uuid;
BEGIN
  IF hilo IS NULL THEN RETURN; END IF;
  LOCK TABLE storage.objects IN SHARE ROW EXCLUSIVE MODE;
  SELECT id_comprador INTO iniciador FROM public.chats_negociacion WHERE id_chat = hilo;
  IF iniciador IS NULL
    OR EXISTS (SELECT 1 FROM public.solicitudes_contacto WHERE id_chat = hilo)
    OR EXISTS (SELECT 1 FROM public.mensajes WHERE id_chat = hilo AND id_remitente IS DISTINCT FROM iniciador)
    OR EXISTS (SELECT 1 FROM public.mensajes WHERE id_chat = hilo AND adjunto_ruta IS NOT NULL)
    OR EXISTS (SELECT 1 FROM storage.objects
      WHERE bucket_id = 'chat-attachments' AND split_part(name, '/', 1) = hilo::text)
    OR EXISTS (SELECT 1 FROM public.chats_lecturas WHERE id_chat = hilo AND id_usuario IS DISTINCT FROM iniciador)
    OR EXISTS (SELECT 1 FROM public.alertas_notificaciones WHERE referencia_tipo = 'chat' AND referencia_id = hilo)
    OR to_regclass('private.negociaciones_comerciales') IS NOT NULL THEN
    RAISE EXCEPTION 'El hilo aislado cambió o tiene dependencias; requiere revisión antes del corte.';
  END IF;
  INSERT INTO private.chat03_hilos_aislados (id_chat) VALUES (hilo);
END;
$$;

-- Bloquea también los objetos del prefijo si alguna política permisiva coexistiera.
CREATE FUNCTION private.chat03_prefijo_aislado(p_ruta text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM private.chat03_hilos_aislados
    WHERE id_chat::text = split_part(p_ruta, '/', 1));
$$;
REVOKE ALL ON FUNCTION private.chat03_prefijo_aislado(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat03_prefijo_aislado(text) TO anon, authenticated;
CREATE POLICY chat03_aislamiento_storage ON storage.objects AS RESTRICTIVE
  FOR ALL TO anon, authenticated
  USING (bucket_id <> 'chat-attachments' OR NOT private.chat03_prefijo_aislado(name))
  WITH CHECK (bucket_id <> 'chat-attachments' OR NOT private.chat03_prefijo_aislado(name));

CREATE TABLE public.conversaciones_privadas (
  id_conversacion uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  usuario_menor uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  usuario_mayor uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  creada_en timestamptz NOT NULL DEFAULT now(),
  habilitada_en timestamptz,
  CHECK (usuario_menor < usuario_mayor),
  UNIQUE (usuario_menor, usuario_mayor)
);

CREATE INDEX conversaciones_privadas_usuario_mayor_idx
  ON public.conversaciones_privadas (usuario_mayor);

CREATE TABLE public.conversaciones_chats_historicos (
  id_chat uuid PRIMARY KEY REFERENCES public.chats_negociacion(id_chat),
  id_conversacion uuid NOT NULL REFERENCES public.conversaciones_privadas(id_conversacion)
);

CREATE INDEX conversaciones_chats_historicos_conversacion_idx
  ON public.conversaciones_chats_historicos (id_conversacion);

ALTER TABLE public.solicitudes_contacto
  ADD COLUMN id_conversacion uuid REFERENCES public.conversaciones_privadas(id_conversacion),
  ADD COLUMN id_destinatario uuid REFERENCES public.usuarios(id_usuario),
  ADD COLUMN producto_nombre_contacto text,
  ADD COLUMN unidad_contacto text;

-- Detener toda la migración si la evidencia no permite atribuir un hilo
-- o una solicitud con seguridad. Los hilos paralelos válidos se conservan.
DO $$
DECLARE
  chats_invalidos bigint;
  solicitudes_invalidas bigint;
  mensajes_invalidos bigint;
  lecturas_invalidas bigint;
BEGIN
  SELECT count(*) INTO chats_invalidos
  FROM public.chats_negociacion c
  LEFT JOIN public.productos p USING (id_producto)
  WHERE c.id_comprador IS NULL OR p.id_productor IS NULL OR c.id_comprador = p.id_productor;

  SELECT count(*) INTO solicitudes_invalidas
  FROM public.solicitudes_contacto s
  LEFT JOIN public.productos p USING (id_producto)
  LEFT JOIN public.chats_negociacion c USING (id_chat)
  WHERE s.id_comprador IS NULL OR p.id_productor IS NULL OR s.id_comprador = p.id_productor
    OR (s.estado_solicitud = 'aceptada') IS DISTINCT FROM (s.id_chat IS NOT NULL)
    OR (s.id_chat IS NOT NULL AND (s.id_producto IS DISTINCT FROM c.id_producto
      OR s.id_comprador IS DISTINCT FROM c.id_comprador));

  SELECT count(*) INTO mensajes_invalidos
  FROM public.mensajes m
  LEFT JOIN public.chats_negociacion c USING (id_chat)
  LEFT JOIN public.productos p USING (id_producto)
  WHERE m.id_remitente IS NULL OR c.id_chat IS NULL
    OR (m.id_remitente IS DISTINCT FROM c.id_comprador
      AND m.id_remitente IS DISTINCT FROM p.id_productor);

  SELECT count(*) INTO lecturas_invalidas
  FROM public.chats_lecturas l
  LEFT JOIN public.chats_negociacion c USING (id_chat)
  LEFT JOIN public.productos p USING (id_producto)
  WHERE c.id_chat IS NULL OR (l.id_usuario IS DISTINCT FROM c.id_comprador
    AND l.id_usuario IS DISTINCT FROM p.id_productor);

  IF chats_invalidos + solicitudes_invalidas + mensajes_invalidos + lecturas_invalidas > 0 THEN
    RAISE EXCEPTION 'CHAT-03 requiere revisión histórica: chats %, solicitudes %, mensajes %, lecturas %.',
      chats_invalidos, solicitudes_invalidas, mensajes_invalidos, lecturas_invalidas;
  END IF;
END;
$$;

WITH historial AS (
  SELECT c.id_comprador AS usuario, p.id_productor AS titular, c.fecha_inicio AS fecha,
    CASE WHEN EXISTS (SELECT 1 FROM public.mensajes m WHERE m.id_chat = c.id_chat)
      THEN c.fecha_inicio END AS habilitada
  FROM public.chats_negociacion c
  JOIN public.productos p USING (id_producto)
  WHERE NOT EXISTS (SELECT 1 FROM private.chat03_hilos_aislados a WHERE a.id_chat = c.id_chat)
  UNION ALL
  SELECT s.id_comprador, p.id_productor, s.created_at,
    CASE WHEN s.estado_solicitud = 'aceptada' THEN coalesce(s.responded_at, s.created_at) END
  FROM public.solicitudes_contacto s
  JOIN public.productos p USING (id_producto)
)
INSERT INTO public.conversaciones_privadas
  (usuario_menor, usuario_mayor, creada_en, habilitada_en)
SELECT least(usuario, titular), greatest(usuario, titular),
  coalesce(min(fecha), now()), min(habilitada)
FROM historial
GROUP BY 1, 2;

INSERT INTO public.conversaciones_chats_historicos (id_chat, id_conversacion)
SELECT c.id_chat, v.id_conversacion
FROM public.chats_negociacion c
JOIN public.productos p USING (id_producto)
JOIN public.conversaciones_privadas v
  ON v.usuario_menor = least(c.id_comprador, p.id_productor)
 AND v.usuario_mayor = greatest(c.id_comprador, p.id_productor)
WHERE NOT EXISTS (SELECT 1 FROM private.chat03_hilos_aislados a WHERE a.id_chat = c.id_chat);

UPDATE public.solicitudes_contacto s
SET id_conversacion = v.id_conversacion, id_destinatario = p.id_productor,
    producto_nombre_contacto = p.nombre_producto, unidad_contacto = p.unidad_medida
FROM public.productos p, public.conversaciones_privadas v
WHERE p.id_producto = s.id_producto
  AND v.usuario_menor = least(s.id_comprador, p.id_productor)
  AND v.usuario_mayor = greatest(s.id_comprador, p.id_productor);

ALTER TABLE public.solicitudes_contacto
  ALTER COLUMN id_conversacion SET NOT NULL,
  ALTER COLUMN id_destinatario SET NOT NULL,
  ADD CONSTRAINT solicitudes_contacto_destinatario_distinto CHECK (id_comprador <> id_destinatario);

CREATE INDEX solicitudes_contacto_conversacion_idx
  ON public.solicitudes_contacto (id_conversacion, created_at, id_solicitud);

-- Cada mensaje pertenece a un hilo histórico o a la conversación nueva.
-- Las rutas de Storage mantienen su prefijo original en ambos casos.
ALTER TABLE public.mensajes
  ALTER COLUMN id_chat DROP NOT NULL,
  ADD COLUMN id_conversacion uuid REFERENCES public.conversaciones_privadas(id_conversacion),
  ADD CONSTRAINT mensajes_chat03_destino CHECK (num_nonnulls(id_chat, id_conversacion) = 1),
  ADD CONSTRAINT mensajes_chat03_ruta CHECK (
    id_conversacion IS NULL OR tipo_contenido <> 'imagen'
    OR (adjunto_ruta IS NOT NULL AND id_remitente IS NOT NULL
      AND adjunto_ruta LIKE id_conversacion::text || '/' || id_remitente::text || '/%')
  );

CREATE INDEX mensajes_conversacion_idx
  ON public.mensajes (id_conversacion, fecha_hora_envio, id_mensaje)
  WHERE id_conversacion IS NOT NULL;

-- Las filas visibles y las escrituras se limitan a la pareja persistida.
ALTER TABLE public.conversaciones_privadas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversaciones_chats_historicos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.conversaciones_privadas, public.conversaciones_chats_historicos
  FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.conversaciones_privadas, public.conversaciones_chats_historicos TO authenticated;

CREATE POLICY conversaciones_privadas_participantes ON public.conversaciones_privadas
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) IN (usuario_menor, usuario_mayor));

CREATE POLICY conversaciones_chats_historicos_participantes ON public.conversaciones_chats_historicos
  FOR SELECT TO authenticated USING (EXISTS (
    SELECT 1 FROM public.conversaciones_privadas v
    WHERE v.id_conversacion = conversaciones_chats_historicos.id_conversacion
  ));

CREATE FUNCTION private.chat03_acceso(p_id uuid, p_escritura boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.conversaciones_privadas v
    WHERE (v.id_conversacion = p_id OR EXISTS (
      SELECT 1 FROM public.conversaciones_chats_historicos h
      WHERE h.id_chat = p_id AND h.id_conversacion = v.id_conversacion
    ))
    AND (SELECT auth.uid()) IN (v.usuario_menor, v.usuario_mayor)
    AND (NOT p_escritura OR v.habilitada_en IS NOT NULL)
  );
$$;
REVOKE ALL ON FUNCTION private.chat03_acceso(uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat03_acceso(uuid, boolean) TO authenticated;

-- La autorización anterior conserva el ámbito de los hilos históricos.
-- Los adjuntos canónicos tienen sus propias políticas en el mismo bucket.
CREATE OR REPLACE FUNCTION private.can_access_chat(chat_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.conversaciones_chats_historicos h WHERE h.id_chat = chat_id
  ) AND private.chat03_acceso(chat_id, false);
$$;
REVOKE EXECUTE ON FUNCTION private.can_access_chat(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_access_chat(uuid) TO authenticated;

CREATE FUNCTION private.chat03_puede_ver_adjunto(p_ruta text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.conversaciones_privadas v
    WHERE v.habilitada_en IS NOT NULL
      AND v.id_conversacion = CASE
        WHEN (storage.foldername(p_ruta))[1] ~*
          '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        THEN (storage.foldername(p_ruta))[1]::uuid
      END
  );
$$;
REVOKE ALL ON FUNCTION private.chat03_puede_ver_adjunto(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat03_puede_ver_adjunto(text) TO authenticated;

CREATE POLICY chat03_adjunto_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'chat-attachments' AND private.chat03_puede_ver_adjunto(name));
CREATE POLICY chat03_adjunto_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'chat-attachments' AND private.chat03_puede_ver_adjunto(name)
    AND (storage.foldername(name))[2] = (SELECT auth.uid())::text);
CREATE POLICY chat03_adjunto_delete ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'chat-attachments' AND private.chat03_puede_ver_adjunto(name)
    AND (storage.foldername(name))[2] = (SELECT auth.uid())::text);

CREATE POLICY chat03_historico_select ON public.chats_negociacion
  FOR SELECT TO authenticated USING (private.chat03_acceso(id_chat, false));
CREATE POLICY chat03_historico_aislamiento ON public.chats_negociacion AS RESTRICTIVE
  FOR SELECT TO authenticated USING (private.chat03_acceso(id_chat, false));

CREATE POLICY chat03_solicitud_select ON public.solicitudes_contacto
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) IN (id_comprador, id_destinatario));
CREATE POLICY chat03_solicitud_aislamiento ON public.solicitudes_contacto AS RESTRICTIVE
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) IN (id_comprador, id_destinatario));

CREATE POLICY chat03_mensaje_select ON public.mensajes
  FOR SELECT TO authenticated USING (private.chat03_acceso(coalesce(id_conversacion, id_chat), false));
CREATE POLICY chat03_mensaje_aislamiento ON public.mensajes AS RESTRICTIVE
  FOR SELECT TO authenticated USING (private.chat03_acceso(coalesce(id_conversacion, id_chat), false));
CREATE POLICY chat03_mensaje_insert ON public.mensajes
  FOR INSERT TO authenticated WITH CHECK (id_conversacion IS NOT NULL);
CREATE POLICY chat03_mensaje_autorizado ON public.mensajes AS RESTRICTIVE
  FOR INSERT TO authenticated WITH CHECK (
    id_remitente = (SELECT auth.uid())
    AND private.chat03_acceso(coalesce(id_conversacion, id_chat), true)
  );

-- Las tablas legadas son legibles y los mensajes históricos legítimos
-- siguen operativos. Ninguna escritura cliente puede abrir otro hilo.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.chats_negociacion, public.solicitudes_contacto
  FROM PUBLIC, anon, authenticated;
REVOKE UPDATE, DELETE, TRUNCATE ON public.mensajes FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.mensajes TO authenticated;

CREATE POLICY chat03_cierre_insert_chat ON public.chats_negociacion AS RESTRICTIVE
  FOR INSERT TO anon, authenticated WITH CHECK (false);
CREATE POLICY chat03_cierre_insert_solicitud ON public.solicitudes_contacto AS RESTRICTIVE
  FOR INSERT TO anon, authenticated WITH CHECK (false);
CREATE POLICY chat03_cierre_update_solicitud ON public.solicitudes_contacto AS RESTRICTIVE
  FOR UPDATE TO anon, authenticated USING (false);

DO $$
DECLARE
  tabla regclass;
  columnas text;
BEGIN
  FOREACH tabla IN ARRAY ARRAY['public.chats_negociacion'::regclass,
                               'public.solicitudes_contacto'::regclass,
                               'public.mensajes'::regclass] LOOP
    SELECT string_agg(quote_ident(attname), ', ') INTO columnas
    FROM pg_attribute WHERE attrelid = tabla AND attnum > 0 AND NOT attisdropped;
    EXECUTE format('REVOKE UPDATE (%s) ON %s FROM PUBLIC, anon, authenticated', columnas, tabla);
    IF tabla <> 'public.mensajes'::regclass THEN
      EXECUTE format('REVOKE INSERT (%s) ON %s FROM PUBLIC, anon, authenticated', columnas, tabla);
    END IF;
  END LOOP;
END;
$$;

-- Las tarjetas consultan la solicitud original y nunca son mensajes editables.
CREATE VIEW public.chat03_tarjetas_solicitud WITH (security_invoker = true) AS
SELECT id_solicitud, id_conversacion, id_producto, id_comprador, id_destinatario,
  producto_nombre_contacto, unidad_contacto, cantidad_solicitada, mensaje_inicial,
  estado_solicitud, created_at, responded_at, id_chat AS id_chat_historico
FROM public.solicitudes_contacto;
REVOKE ALL ON public.chat03_tarjetas_solicitud FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat03_tarjetas_solicitud TO authenticated;

-- El UUID de solicitud es también la clave de idempotencia del envío.
CREATE FUNCTION private.chat03_enviar_solicitud(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text
)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  anterior public.solicitudes_contacto%ROWTYPE;
  conversacion uuid;
  mensaje text := btrim(p_mensaje);
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Se requiere una sesión activa.';
  END IF;
  IF p_solicitud IS NULL OR p_producto IS NULL OR p_cantidad IS NULL
    OR p_cantidad::text IN ('NaN', 'Infinity', '-Infinity') OR p_cantidad <= 0
    OR mensaje IS NULL OR length(mensaje) NOT BETWEEN 1 AND 2000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Datos de solicitud inválidos.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_solicitud::text, 31003));
  SELECT * INTO anterior FROM public.solicitudes_contacto WHERE id_solicitud = p_solicitud;
  IF FOUND THEN
    IF anterior.id_comprador IS DISTINCT FROM actor
      OR anterior.id_producto IS DISTINCT FROM p_producto
      OR anterior.cantidad_solicitada IS DISTINCT FROM p_cantidad
      OR anterior.mensaje_inicial IS DISTINCT FROM mensaje THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'La clave ya está en uso.';
    END IF;
    RETURN anterior.id_conversacion;
  END IF;

  IF private.has_role('buyer') IS DISTINCT FROM true
    AND private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cuenta sin permiso para consultar productos.';
  END IF;

  SELECT * INTO producto FROM public.productos WHERE id_producto = p_producto FOR SHARE;
  IF NOT FOUND OR producto.id_productor IS NULL OR producto.id_productor = actor
    OR producto.estado_publicacion IS DISTINCT FROM true OR producto.cantidad_disponible <= 0 THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Producto no disponible para consulta.';
  END IF;

  INSERT INTO public.conversaciones_privadas (usuario_menor, usuario_mayor)
  VALUES (least(actor, producto.id_productor), greatest(actor, producto.id_productor))
  ON CONFLICT (usuario_menor, usuario_mayor) DO NOTHING;

  SELECT id_conversacion INTO STRICT conversacion
  FROM public.conversaciones_privadas
  WHERE usuario_menor = least(actor, producto.id_productor)
    AND usuario_mayor = greatest(actor, producto.id_productor);

  -- Los triggers existentes siguen validando disponibilidad y emitiendo la alerta.
  INSERT INTO public.solicitudes_contacto (
    id_solicitud, id_producto, id_comprador, cantidad_solicitada, mensaje_inicial,
    id_conversacion, id_destinatario, producto_nombre_contacto, unidad_contacto
  ) VALUES (
    p_solicitud, p_producto, actor, p_cantidad, mensaje, conversacion,
    producto.id_productor, producto.nombre_producto, producto.unidad_medida
  );
  RETURN conversacion;
END;
$$;

-- Repetir la misma decisión devuelve la misma conversación; una decisión
-- contraria nunca reemplaza una respuesta confirmada.
CREATE FUNCTION private.chat03_responder_solicitud(p_solicitud uuid, p_aceptar boolean)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  solicitud public.solicitudes_contacto%ROWTYPE;
  destino text := CASE WHEN p_aceptar THEN 'aceptada' ELSE 'rechazada' END;
BEGIN
  IF p_aceptar IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Indica una decisión.';
  END IF;

  SELECT * INTO solicitud FROM public.solicitudes_contacto
  WHERE id_solicitud = p_solicitud AND id_destinatario = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Solicitud no disponible para esta cuenta.';
  END IF;
  IF solicitud.estado_solicitud = destino THEN
    RETURN solicitud.id_conversacion;
  END IF;
  IF solicitud.estado_solicitud <> 'pendiente' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'La solicitud ya fue respondida.';
  END IF;

  UPDATE public.solicitudes_contacto
  SET estado_solicitud = destino, responded_at = now()
  WHERE id_solicitud = p_solicitud;

  IF p_aceptar THEN
    UPDATE public.conversaciones_privadas SET habilitada_en = now()
    WHERE id_conversacion = solicitud.id_conversacion AND habilitada_en IS NULL;
  END IF;
  RETURN solicitud.id_conversacion;
END;
$$;

CREATE FUNCTION public.chat03_enviar_solicitud(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text
)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT private.chat03_enviar_solicitud(p_solicitud, p_producto, p_cantidad, p_mensaje); $$;

CREATE FUNCTION public.chat03_responder_solicitud(p_solicitud uuid, p_aceptar boolean)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT private.chat03_responder_solicitud(p_solicitud, p_aceptar); $$;

REVOKE ALL ON FUNCTION private.chat03_enviar_solicitud(uuid, uuid, numeric, text),
  public.chat03_enviar_solicitud(uuid, uuid, numeric, text),
  private.chat03_responder_solicitud(uuid, boolean), public.chat03_responder_solicitud(uuid, boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.chat03_enviar_solicitud(uuid, uuid, numeric, text),
  public.chat03_enviar_solicitud(uuid, uuid, numeric, text),
  private.chat03_responder_solicitud(uuid, boolean), public.chat03_responder_solicitud(uuid, boolean)
  TO authenticated;

REVOKE EXECUTE ON FUNCTION public.respond_to_contact_request(uuid, boolean),
  private.respond_to_contact_request(uuid, boolean) FROM PUBLIC, anon, authenticated;

-- Las alertas refieren el hilo original o la conversación canónica. Las
-- solicitudes conservan sus triggers y apuntan a su destinatario persistido.
CREATE OR REPLACE FUNCTION private.notify_contact_request()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF tg_op = 'INSERT' THEN
    INSERT INTO public.alertas_notificaciones (
      id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
    ) VALUES (
      new.id_destinatario, 'Nueva consulta de producto',
      'Tienes una nueva consulta sobre ' || coalesce(new.producto_nombre_contacto, 'un producto') || '.',
      'solicitud_contacto', new.id_solicitud
    );
  ELSIF new.estado_solicitud IS DISTINCT FROM old.estado_solicitud THEN
    INSERT INTO public.alertas_notificaciones (
      id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
    ) VALUES (
      new.id_comprador,
      CASE WHEN new.estado_solicitud = 'aceptada' THEN 'El productor aceptó tu consulta'
        ELSE 'El productor respondió a tu consulta' END,
      CASE WHEN new.estado_solicitud = 'aceptada' THEN 'Ya puedes conversar sobre '
        ELSE 'El productor no puede continuar con la consulta de ' END
        || coalesce(new.producto_nombre_contacto, 'tu producto') || '.',
      'solicitud_contacto', new.id_solicitud
    );
  END IF;
  RETURN new;
END;
$$;

CREATE OR REPLACE FUNCTION private.notify_new_chat_message()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  receptor uuid;
  producto_nombre text;
BEGIN
  SELECT CASE WHEN new.id_remitente = v.usuario_menor THEN v.usuario_mayor
              WHEN new.id_remitente = v.usuario_mayor THEN v.usuario_menor END
  INTO receptor
  FROM public.conversaciones_privadas v
  WHERE v.id_conversacion = coalesce(new.id_conversacion, (
    SELECT h.id_conversacion FROM public.conversaciones_chats_historicos h WHERE h.id_chat = new.id_chat
  ));

  IF receptor IS NOT NULL THEN
    SELECT p.nombre_producto INTO producto_nombre
    FROM public.chats_negociacion c JOIN public.productos p USING (id_producto)
    WHERE c.id_chat = new.id_chat;

    INSERT INTO public.alertas_notificaciones (
      id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
    ) VALUES (
      receptor, 'Nuevo mensaje',
      CASE WHEN producto_nombre IS NULL THEN 'Tienes un mensaje nuevo.'
        ELSE 'Tienes un mensaje nuevo sobre ' || producto_nombre || '.' END,
      'chat', coalesce(new.id_conversacion, new.id_chat)
    );
  END IF;
  RETURN new;
END;
$$;

-- La FK protege las solicitudes incluso frente a carreras con DELETE.
-- La guardia explica al productor por qué debe ocultar la publicación.
CREATE FUNCTION private.chat03_proteger_producto()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.solicitudes_contacto WHERE id_producto = old.id_producto) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'El producto tiene solicitudes. Utiliza Ocultar producto.',
      DETAIL = 'AGRO_ACTIVIDAD_COMERCIAL';
  END IF;
  RETURN old;
END;
$$;
REVOKE ALL ON FUNCTION private.chat03_proteger_producto() FROM PUBLIC, anon, authenticated;

ALTER TABLE public.solicitudes_contacto
  DROP CONSTRAINT solicitudes_contacto_id_producto_fkey,
  ADD CONSTRAINT solicitudes_contacto_id_producto_fkey
    FOREIGN KEY (id_producto) REFERENCES public.productos(id_producto) ON DELETE RESTRICT;

CREATE TRIGGER chat03_proteger_producto
  BEFORE DELETE ON public.productos FOR EACH ROW EXECUTE FUNCTION private.chat03_proteger_producto();

-- El corte impide activar las firmas comerciales anteriores si el entorno
-- local ya contiene C1/C3/C4/C5. Las ventas externas tienen firmas propias.
DO $$
DECLARE
  firma regprocedure;
BEGIN
  FOR firma IN
    SELECT p.oid::regprocedure FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname IN (
      'agro_operar_negociacion_v2', 'agro_solicitar_compra_directa',
      'agro_crear_negociacion', 'agro_crear_contraoferta',
      'agro_aceptar_propuesta', 'agro_rechazar_propuesta', 'agro_cancelar_negociacion'
    )
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', firma);
  END LOOP;

  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') AND NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'solicitudes_contacto'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.solicitudes_contacto;
  END IF;
END;
$$;


-- 20261208000003_chat_lecturas_y_escritura.sql SHA256 8346BF4E1FE0392064F388951B2C44B7D0A3EC8782C28E0DA594E5CC2843CD49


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


-- 20261208000004_chat_realtime_y_push.sql SHA256 F080E86096158A71558781E81741B8131530A27D83D7F53F6C1E715AAE60E316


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


DO $$
BEGIN
  IF EXISTS (
    SELECT * FROM chat05_antes
    EXCEPT ALL (
      SELECT 'chats', to_jsonb(c) FROM public.chats_negociacion c
      UNION ALL SELECT 'mensajes', to_jsonb(m) - 'id_conversacion' FROM public.mensajes m
      UNION ALL SELECT 'lecturas', to_jsonb(l) FROM public.chats_lecturas l
      UNION ALL SELECT 'solicitudes', to_jsonb(s) - ARRAY[
        'id_conversacion','id_destinatario','producto_nombre_contacto','unidad_contacto'
      ] FROM public.solicitudes_contacto s
    )
  ) OR (SELECT count(*) FROM public.conversaciones_chats_historicos) <>
       (SELECT count(*) FROM chat05_antes WHERE entidad = 'chats') -
       (SELECT count(*) FROM private.chat03_hilos_aislados) THEN
    RAISE EXCEPTION 'FallÃ³ la conservaciÃ³n de registros histÃ³ricos.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.chat03_hilos_aislados a
    JOIN public.conversaciones_chats_historicos h USING (id_chat)
  ) OR (SELECT count(*) FROM private.chat03_hilos_aislados) <>
    (CASE WHEN current_setting('agro.chat03_hilo_aislado') = '' THEN 0 ELSE 1 END) THEN
    RAISE EXCEPTION 'El aislamiento histÃ³rico difiere de lo autorizado.';
  END IF;
  -- Confirmar la pareja exacta y la identidad de la solicitud tras la incorporaciÃ³n.
  IF EXISTS (
    SELECT 1 FROM chat05_confirmacion a
    JOIN public.chats_negociacion c ON a.tipo = 'chat' AND a.id = c.id_chat
    LEFT JOIN public.conversaciones_chats_historicos h USING (id_chat)
    LEFT JOIN public.conversaciones_privadas v USING (id_conversacion)
    WHERE v.usuario_menor IS DISTINCT FROM least(c.id_comprador, a.propietario_historico)
       OR v.usuario_mayor IS DISTINCT FROM greatest(c.id_comprador, a.propietario_historico)
  ) OR EXISTS (
    SELECT 1 FROM chat05_confirmacion a
    JOIN public.solicitudes_contacto s ON a.tipo = 'solicitud' AND a.id = s.id_solicitud
    LEFT JOIN public.conversaciones_privadas v USING (id_conversacion)
    WHERE s.id_destinatario IS DISTINCT FROM a.propietario_historico
       OR v.usuario_menor IS DISTINCT FROM least(s.id_comprador, a.propietario_historico)
       OR v.usuario_mayor IS DISTINCT FROM greatest(s.id_comprador, a.propietario_historico)
  ) THEN
    RAISE EXCEPTION 'La pareja incorporada difiere de la evidencia aprobada.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND pubinsert AND pubupdate
  ) OR EXISTS (
    SELECT 1
    FROM unnest(ARRAY['mensajes','solicitudes_contacto','conversaciones_privadas',
                      'chats_lecturas','chat04_lecturas']) esperada(tabla)
    LEFT JOIN pg_publication_tables r ON r.pubname = 'supabase_realtime'
      AND r.schemaname = 'public' AND r.tablename = esperada.tabla
    WHERE r.tablename IS NULL OR r.rowfilter IS NOT NULL
       OR NOT EXISTS (
         SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public' AND c.relname = esperada.tabla AND c.relrowsecurity
       )
  ) THEN
    RAISE EXCEPTION 'PublicaciÃ³n Realtime incompleta, filtrada o sin RLS. Revisar antes del corte.';
  END IF;
  IF has_table_privilege('authenticated', 'public.chats_negociacion','INSERT')
     OR has_table_privilege('authenticated', 'public.solicitudes_contacto','INSERT')
     OR has_any_column_privilege('authenticated','public.solicitudes_contacto','INSERT')
     OR has_any_column_privilege('authenticated','public.chats_negociacion','INSERT')
     OR has_function_privilege('authenticated','public.respond_to_contact_request(uuid,boolean)','EXECUTE')
     OR has_function_privilege('authenticated','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE')
     OR has_function_privilege('anon','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Permisos de corte inesperados.';
  END IF;
END;
$$;
SELECT entidad, count(*) AS filas_conservadas FROM chat05_antes GROUP BY entidad;
NOTIFY pgrst, 'reload schema';
ROLLBACK;
