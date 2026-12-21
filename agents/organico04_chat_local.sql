-- ORG-04. Ensayo local posterior a ORG-03 y CHAT-03/04/05. No instala tareas.
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='5s';

-- El contexto pertenece a la solicitud. Nunca reclasificar por la fase actual.
ALTER TABLE public.solicitudes_contacto
 ADD COLUMN contexto text NOT NULL DEFAULT 'comercial',
 ADD COLUMN ciclo_organico bigint,
 ADD CONSTRAINT org04_contexto CHECK (
   (contexto='comercial' AND ciclo_organico IS NULL) OR
   (contexto='organico' AND ciclo_organico IS NOT NULL AND ciclo_organico>=0 AND id_chat IS NULL));
-- Conservar la exclusión comercial y permitir una consulta independiente tras retirar y volver a ofrecer.
CREATE UNIQUE INDEX org04_pendiente_comercial ON public.solicitudes_contacto(id_producto,id_comprador)
 WHERE estado_solicitud='pendiente' AND contexto='comercial';
CREATE UNIQUE INDEX org04_consulta_vigente ON public.solicitudes_contacto(id_producto,id_comprador,ciclo_organico)
 WHERE contexto='organico' AND estado_solicitud IN ('pendiente','aceptada');
DROP INDEX public.solicitudes_contacto_unica_pendiente_idx;
CREATE INDEX org04_retiros ON private.org03_recibos(producto,actor) WHERE accion='retirar';

-- RLS de CHAT-03 se mantiene sobre la fila original y la vista se ejecuta como invocador.
CREATE OR REPLACE VIEW public.chat03_tarjetas_solicitud WITH (security_invoker=true) AS
SELECT id_solicitud,id_conversacion,id_producto,id_comprador,id_destinatario,
 producto_nombre_contacto,unidad_contacto,cantidad_solicitada,mensaje_inicial,
 estado_solicitud,created_at,responded_at,id_chat AS id_chat_historico,contexto
FROM public.solicitudes_contacto;

-- Último retiro como frontera de vigencia. Repetir ofrecer sin retirar no abre otro ciclo.
CREATE FUNCTION private.org04_ciclo(p public.productos) RETURNS bigint
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT max((r.resultado->>'revision')::bigint) FROM private.org03_recibos r
     WHERE r.producto=p.id_producto AND r.actor=p.id_productor AND r.accion='retirar'),0)
 FROM private.org03_lotes l WHERE l.id_producto=p.id_producto AND l.titular=p.id_productor
   AND l.activa AND (private.org03_saldo(p)->>'visible')::boolean
$$;

-- La comprobación comercial original permanece intacta y solo se aplica a su propio ámbito.
CREATE OR REPLACE TRIGGER agro_inventario_validar_solicitud BEFORE INSERT ON public.solicitudes_contacto
 FOR EACH ROW WHEN (NEW.contexto='comercial') EXECUTE FUNCTION private.agro_inventario_validar_solicitud();

-- También protege la aceptación por las firmas anteriores de CHAT-03.
CREATE FUNCTION private.org04_validar() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE prod public.productos; disponible numeric;
BEGIN
 IF TG_OP='UPDATE' THEN
   IF (NEW.contexto,NEW.ciclo_organico,NEW.id_producto,NEW.id_comprador,NEW.id_destinatario,NEW.id_conversacion)
      IS DISTINCT FROM (OLD.contexto,OLD.ciclo_organico,OLD.id_producto,OLD.id_comprador,OLD.id_destinatario,OLD.id_conversacion)
   THEN RAISE EXCEPTION 'El contexto original es inmutable' USING ERRCODE='23514'; END IF;
   IF NEW.estado_solicitud<>'aceptada' OR OLD.estado_solicitud='aceptada' THEN RETURN NEW; END IF;
 END IF;
 IF NEW.contexto='comercial' THEN RETURN NEW; END IF;
 IF auth.uid() IS NULL OR
   (TG_OP='INSERT' AND (NEW.id_comprador IS DISTINCT FROM auth.uid() OR NEW.estado_solicitud<>'pendiente'
     OR (private.has_role('producer') IS NOT TRUE AND private.has_role('buyer') IS NOT TRUE))) OR
   (TG_OP='UPDATE' AND (NEW.id_destinatario IS DISTINCT FROM auth.uid() OR private.has_role('producer') IS NOT TRUE))
 THEN RAISE EXCEPTION 'Consulta no autorizada' USING ERRCODE='42501'; END IF;
 SELECT * INTO prod FROM public.productos WHERE id_producto=NEW.id_producto FOR SHARE;
 IF NOT FOUND OR prod.id_productor IS DISTINCT FROM NEW.id_destinatario OR prod.id_productor=NEW.id_comprador
    OR NEW.ciclo_organico IS NULL OR NEW.ciclo_organico IS DISTINCT FROM private.org04_ciclo(prod)
    OR NOT EXISTS(SELECT FROM public.conversaciones_privadas c WHERE c.id_conversacion=NEW.id_conversacion
      AND c.usuario_menor=least(NEW.id_comprador,NEW.id_destinatario)
      AND c.usuario_mayor=greatest(NEW.id_comprador,NEW.id_destinatario))
 THEN RAISE EXCEPTION 'Oferta no disponible' USING ERRCODE='42501'; END IF;
 disponible:=(private.org03_saldo(prod)->>'disponible')::numeric;
 IF disponible IS NULL OR NEW.cantidad_solicitada NOT BETWEEN 0.01 AND disponible
    OR NEW.cantidad_solicitada<>round(NEW.cantidad_solicitada,2)
    OR (prod.unidad_medida='unidad' AND NEW.cantidad_solicitada<>trunc(NEW.cantidad_solicitada))
 THEN RAISE EXCEPTION 'Cantidad orgánica inválida' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER org04_validar BEFORE INSERT OR UPDATE ON public.solicitudes_contacto
 FOR EACH ROW EXECUTE FUNCTION private.org04_validar();

-- Núcleo compartido de CHAT-03. La clave también queda vinculada al contexto.
CREATE FUNCTION private.org04_enviar(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text, p_contexto text
)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  anterior public.solicitudes_contacto%ROWTYPE;
  conversacion uuid;
  ciclo bigint;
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
    IF anterior.contexto IS DISTINCT FROM p_contexto OR anterior.id_comprador IS DISTINCT FROM actor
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
    OR (p_contexto='comercial' AND (producto.estado_publicacion IS DISTINCT FROM true
        OR producto.cantidad_disponible <= 0)) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Producto no disponible para consulta.';
  END IF;

  IF p_contexto='organico' THEN
    ciclo:=private.org04_ciclo(producto);
    IF ciclo IS NULL THEN RAISE EXCEPTION 'Oferta no disponible' USING ERRCODE='42501'; END IF;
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
    id_conversacion, id_destinatario, producto_nombre_contacto, unidad_contacto, contexto, ciclo_organico
  ) VALUES (
    p_solicitud, p_producto, actor, p_cantidad, mensaje, conversacion,
    producto.id_productor, producto.nombre_producto, producto.unidad_medida, p_contexto, ciclo
  );
  RETURN conversacion;
END;
$$;


-- Las dos entradas fijan el contexto en servidor. Ningún cliente elige destinatario o sala.
CREATE OR REPLACE FUNCTION private.chat03_enviar_solicitud(
 p_solicitud uuid,p_producto uuid,p_cantidad numeric,p_mensaje text)
RETURNS uuid LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org04_enviar(p_solicitud,p_producto,p_cantidad,p_mensaje,'comercial')
$$;
CREATE FUNCTION public.agro_consultar_oferta_organica(
 p_solicitud uuid,p_producto uuid,p_cantidad numeric,p_mensaje text)
RETURNS uuid LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org04_enviar(p_solicitud,p_producto,p_cantidad,p_mensaje,'organico')
$$;

-- Conserva las alertas persistidas y compatibilidad push (chat05_reclamar_push) con texto diferenciado para contexto orgánico.
CREATE OR REPLACE FUNCTION private.notify_contact_request()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF tg_op = 'INSERT' THEN
    INSERT INTO public.alertas_notificaciones (
      id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
    ) VALUES (
      new.id_destinatario,
      CASE WHEN new.contexto = 'organico' THEN 'Nueva consulta orgánica'
        ELSE 'Nueva consulta de producto' END,
      CASE WHEN new.contexto = 'organico'
        THEN 'Tienes una consulta de aprovechamiento orgánico sobre ' || coalesce(new.producto_nombre_contacto, 'un lote') || '.'
        ELSE 'Tienes una nueva consulta sobre ' || coalesce(new.producto_nombre_contacto, 'un producto') || '.' END,
      'solicitud_contacto', new.id_solicitud
    );
  ELSIF new.estado_solicitud IS DISTINCT FROM old.estado_solicitud THEN
    INSERT INTO public.alertas_notificaciones (
      id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
    ) VALUES (
      new.id_comprador,
      CASE
        WHEN new.estado_solicitud = 'aceptada' AND new.contexto = 'organico' THEN 'El productor aceptó tu consulta orgánica'
        WHEN new.estado_solicitud = 'aceptada' THEN 'El productor aceptó tu consulta'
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

-- Los participantes pueden leer el estado y permisos sin consultar precios ni datos privados del producto.
CREATE FUNCTION public.agro_contexto_consulta(p_solicitud uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
  s public.solicitudes_contacto;
  prod public.productos;
  vigente boolean;
  disponible_org numeric;
BEGIN
 SELECT * INTO s FROM public.solicitudes_contacto WHERE id_solicitud=p_solicitud
    AND auth.uid() IN (id_comprador,id_destinatario);
 IF NOT FOUND OR NOT private.chat03_acceso(s.id_conversacion,false) THEN
   RAISE EXCEPTION 'Consulta no disponible' USING ERRCODE='42501'; END IF;
 IF s.contexto='organico' THEN
   SELECT * INTO prod FROM public.productos WHERE id_producto=s.id_producto AND id_productor=s.id_destinatario;
   vigente := FOUND AND coalesce(private.org04_ciclo(prod)=s.ciclo_organico,false);
   IF vigente THEN
     disponible_org := (private.org03_saldo(prod)->>'disponible')::numeric;
   END IF;
 END IF;
 RETURN jsonb_build_object(
   'id_solicitud',s.id_solicitud,
   'id_conversacion',s.id_conversacion,
   'id_producto',s.id_producto,
   'contexto',s.contexto,
   'ciclo_organico',s.ciclo_organico,
   'estado_solicitud',s.estado_solicitud,
   'producto_nombre',s.producto_nombre_contacto,
   'unidad',s.unidad_contacto,
   'cantidad_solicitada',s.cantidad_solicitada,
   'oferta_disponible',vigente,
   'disponible_organico',disponible_org,
   'puede_escribir',private.chat03_acceso(s.id_conversacion,true),
   'permite_operaciones_comerciales',(s.contexto='comercial'),
   'permite_entrega_organica',(s.contexto='organico' AND s.estado_solicitud='aceptada' AND coalesce(vigente,false))
 );
END $$;

-- NEG-01 y la confirmación negociada de PED-01 solo admiten solicitudes comerciales.
CREATE OR REPLACE FUNCTION private.neg01_contexto(p_solicitud uuid)
RETURNS public.solicitudes_contacto LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  solicitud public.solicitudes_contacto;
BEGIN
  SELECT s.* INTO solicitud FROM public.solicitudes_contacto s
  JOIN public.conversaciones_privadas c USING (id_conversacion)
  WHERE s.contexto='comercial' AND s.id_solicitud = p_solicitud AND s.estado_solicitud = 'aceptada'
    AND actor IN (s.id_comprador,s.id_destinatario)
    AND c.usuario_menor = least(s.id_comprador,s.id_destinatario)
    AND c.usuario_mayor = greatest(s.id_comprador,s.id_destinatario)
    AND c.habilitada_en IS NOT NULL;
  IF NOT FOUND
    OR (actor = solicitud.id_comprador AND private.has_role('buyer') IS DISTINCT FROM true
      AND private.has_role('producer') IS DISTINCT FROM true)
    OR (actor = solicitud.id_destinatario AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
  RETURN solicitud;
END;
$fn$;

REVOKE ALL ON FUNCTION private.org04_enviar(uuid,uuid,numeric,text,text),
 private.org04_validar(),private.org04_ciclo(public.productos),
 private.notify_contact_request()
 FROM PUBLIC,anon,authenticated,service_role,authenticator,agro_direct_sale_executor;
REVOKE ALL ON FUNCTION public.agro_consultar_oferta_organica(uuid,uuid,numeric,text),
 public.agro_contexto_consulta(uuid) FROM PUBLIC,anon,authenticated,service_role,authenticator,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_consultar_oferta_organica(uuid,uuid,numeric,text),
 public.agro_contexto_consulta(uuid) TO authenticated;
COMMIT;
