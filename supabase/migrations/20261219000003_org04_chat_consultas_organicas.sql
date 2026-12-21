-- ORG-04: Integración de consultas de aprovechamiento orgánico en el sistema unificado de chat.
-- Reutiliza conversaciones_privadas, solicitudes_contacto, chat03_tarjetas_solicitud, chat04_lecturas y chat05/push.
-- Respeta private.org03_control: impide nuevas consultas y aceptaciones orgánicas mientras ORG-03 esté desactivado,
-- conserva el historial/mensajería de conversaciones aceptadas y bloquea operaciones comerciales sobre contexto orgánico.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

-- 1. Verificación previa de dependencias base, ORG-03 y ausencia de colisiones.
DO $preflight$
DECLARE
  v_idx_ok boolean;
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.solicitudes_contacto') IS NULL
     OR pg_catalog.to_regclass('public.conversaciones_privadas') IS NULL
     OR pg_catalog.to_regclass('public.alertas_notificaciones') IS NULL
     OR pg_catalog.to_regclass('public.chat03_tarjetas_solicitud') IS NULL
     OR pg_catalog.to_regclass('private.org03_control') IS NULL
     OR pg_catalog.to_regclass('private.org03_lotes') IS NULL
     OR pg_catalog.to_regclass('private.org03_recibos') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_habilitada()') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_requerir_activa()') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_saldo(public.productos)') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL
     OR pg_catalog.to_regprocedure('private.chat03_acceso(uuid,boolean)') IS NULL
     OR pg_catalog.to_regprocedure('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_inventario_validar_solicitud()') IS NULL
     OR pg_catalog.to_regprocedure('private.neg01_contexto(uuid)') IS NULL
     OR pg_catalog.to_regprocedure('private.notify_contact_request()') IS NULL THEN
    RAISE EXCEPTION 'ORG-04 requiere ORG-03, CHAT-03/04/05, NEG-01 e inventario instalados.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('public.solicitudes_contacto_unica_pendiente_idx') IS NULL THEN
    RAISE EXCEPTION 'ORG-04 requiere el índice previo public.solicitudes_contacto_unica_pendiente_idx.'
      USING ERRCODE = '55000';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.solicitudes_contacto'::regclass
      AND a.attname IN ('contexto', 'ciclo_organico')
      AND NOT a.attisdropped
  ) OR pg_catalog.to_regprocedure('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_contexto_consulta(uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('private.org04_ciclo(public.productos)') IS NOT NULL
     OR pg_catalog.to_regprocedure('private.org04_validar()') IS NOT NULL
     OR pg_catalog.to_regprocedure('private.org04_enviar(uuid,uuid,numeric,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'Ya existen objetos de ORG-04 instalados en el esquema.'
      USING ERRCODE = '55000';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.solicitudes_contacto'::regclass
      AND t.tgname = 'agro_inventario_validar_solicitud'
      AND NOT t.tgisinternal
  ) INTO v_idx_ok;
  IF NOT v_idx_ok THEN
    RAISE EXCEPTION 'ORG-04 requiere el trigger activo agro_inventario_validar_solicitud sobre public.solicitudes_contacto.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Serializa la adaptación de columnas, índices únicos y triggers de solicitudes_contacto.
LOCK TABLE public.solicitudes_contacto IN SHARE ROW EXCLUSIVE MODE;

-- 2. Ampliación de public.solicitudes_contacto con contexto inmutable y ciclo orgánico.
-- Todas las solicitudes históricas quedan clasificadas automáticamente como 'comercial'.
ALTER TABLE public.solicitudes_contacto
  ADD COLUMN contexto text NOT NULL DEFAULT 'comercial',
  ADD COLUMN ciclo_organico bigint,
  ADD CONSTRAINT org04_contexto CHECK (
    (contexto = 'comercial' AND ciclo_organico IS NULL) OR
    (contexto = 'organico' AND ciclo_organico IS NOT NULL AND ciclo_organico >= 0 AND id_chat IS NULL)
  );

-- 3. Índices de unicidad independientes por contexto y soporte al cálculo de ciclo por retiro.
CREATE UNIQUE INDEX org04_pendiente_comercial
  ON public.solicitudes_contacto (id_producto, id_comprador)
  WHERE estado_solicitud = 'pendiente' AND contexto = 'comercial';

CREATE UNIQUE INDEX org04_consulta_vigente
  ON public.solicitudes_contacto (id_producto, id_comprador, ciclo_organico)
  WHERE contexto = 'organico' AND estado_solicitud IN ('pendiente', 'aceptada');

DROP INDEX public.solicitudes_contacto_unica_pendiente_idx;

CREATE INDEX org04_retiros
  ON private.org03_recibos (producto, actor)
  WHERE accion = 'retirar';

-- 4. Vista public.chat03_tarjetas_solicitud: agrega contexto al final conservando security_invoker=true y permisos.
CREATE OR REPLACE VIEW public.chat03_tarjetas_solicitud WITH (security_invoker = true) AS
SELECT
  id_solicitud,
  id_conversacion,
  id_producto,
  id_comprador,
  id_destinatario,
  producto_nombre_contacto,
  unidad_contacto,
  cantidad_solicitada,
  mensaje_inicial,
  estado_solicitud,
  created_at,
  responded_at,
  id_chat AS id_chat_historico,
  contexto
FROM public.solicitudes_contacto;

REVOKE ALL ON public.chat03_tarjetas_solicitud FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat03_tarjetas_solicitud TO authenticated;

-- 5. Ciclo orgánico vigente: exige oferta activa, ORG-03 habilitado en servidor y último retiro como frontera.
-- Retirar y reactivar abre un ciclo estrictamente posterior; consultas de ciclos previos no recuperan vigencia.
CREATE FUNCTION private.org04_ciclo(p public.productos)
RETURNS bigint LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT COALESCE(
    (
      SELECT max((r.resultado->>'revision')::bigint)
      FROM private.org03_recibos r
      WHERE r.producto = p.id_producto
        AND r.actor = p.id_productor
        AND r.accion = 'retirar'
    ),
    0
  )
  FROM private.org03_lotes l
  WHERE l.id_producto = p.id_producto
    AND l.titular = p.id_productor
    AND l.activa
    AND private.org03_habilitada()
    AND (private.org03_saldo(p)->>'visible')::boolean;
$$;

-- 6. Trigger condicional de inventario comercial + protección orgánica en solicitudes_contacto.
-- Conserva intacta la función private.agro_inventario_validar_solicitud(), restringida ahora a contexto = 'comercial'.
CREATE OR REPLACE TRIGGER agro_inventario_validar_solicitud
  BEFORE INSERT ON public.solicitudes_contacto
  FOR EACH ROW WHEN (NEW.contexto = 'comercial')
  EXECUTE FUNCTION private.agro_inventario_validar_solicitud();

-- Protege tanto nuevas inserciones orgánicas como la aceptación vía chat03_responder_solicitud.
CREATE FUNCTION private.org04_validar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  prod public.productos;
  disponible numeric;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF (NEW.contexto, NEW.ciclo_organico, NEW.id_producto, NEW.id_comprador, NEW.id_destinatario, NEW.id_conversacion)
       IS DISTINCT FROM (OLD.contexto, OLD.ciclo_organico, OLD.id_producto, OLD.id_comprador, OLD.id_destinatario, OLD.id_conversacion) THEN
      RAISE EXCEPTION 'El contexto original es inmutable' USING ERRCODE = '23514';
    END IF;
    IF NEW.estado_solicitud <> 'aceptada' OR OLD.estado_solicitud = 'aceptada' THEN
      RETURN NEW;
    END IF;
  END IF;

  IF NEW.contexto = 'comercial' THEN
    RETURN NEW;
  END IF;

  IF auth.uid() IS NULL
     OR (TG_OP = 'INSERT' AND (
       NEW.id_comprador IS DISTINCT FROM auth.uid()
       OR NEW.estado_solicitud <> 'pendiente'
       OR (private.has_role('buyer') IS NOT TRUE AND private.has_role('producer') IS NOT TRUE)
     ))
     OR (TG_OP = 'UPDATE' AND (
       NEW.id_destinatario IS DISTINCT FROM auth.uid()
       OR private.has_role('producer') IS NOT TRUE
     )) THEN
    RAISE EXCEPTION 'Consulta no autorizada' USING ERRCODE = '42501';
  END IF;

  -- Impide nuevas inserciones o aceptaciones orgánicas si ORG-03 está desactivado en servidor.
  PERFORM private.org03_requerir_activa();

  SELECT * INTO prod FROM public.productos WHERE id_producto = NEW.id_producto FOR SHARE;
  IF NOT FOUND
     OR prod.id_productor IS DISTINCT FROM NEW.id_destinatario
     OR prod.id_productor = NEW.id_comprador
     OR NEW.ciclo_organico IS NULL
     OR NEW.ciclo_organico IS DISTINCT FROM private.org04_ciclo(prod)
     OR NOT EXISTS (
       SELECT 1 FROM public.conversaciones_privadas c
       WHERE c.id_conversacion = NEW.id_conversacion
         AND c.usuario_menor = LEAST(NEW.id_comprador, NEW.id_destinatario)
         AND c.usuario_mayor = GREATEST(NEW.id_comprador, NEW.id_destinatario)
     ) THEN
    RAISE EXCEPTION 'Oferta no disponible' USING ERRCODE = '42501';
  END IF;

  disponible := (private.org03_saldo(prod)->>'disponible')::numeric;
  IF disponible IS NULL
     OR NEW.cantidad_solicitada NOT BETWEEN 0.01 AND disponible
     OR NEW.cantidad_solicitada <> pg_catalog.round(NEW.cantidad_solicitada, 2)
     OR (prod.unidad_medida = 'unidad' AND NEW.cantidad_solicitada <> pg_catalog.trunc(NEW.cantidad_solicitada)) THEN
    RAISE EXCEPTION 'Cantidad orgánica inválida' USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER org04_validar BEFORE INSERT OR UPDATE ON public.solicitudes_contacto
  FOR EACH ROW EXECUTE FUNCTION private.org04_validar();

-- 7. Núcleo compartido de envío idempotente para contexto comercial y orgánico.
CREATE FUNCTION private.org04_enviar(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text, p_contexto text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  anterior public.solicitudes_contacto%ROWTYPE;
  conversacion uuid;
  ciclo bigint;
  mensaje text := pg_catalog.btrim(p_mensaje);
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Se requiere una sesión activa.';
  END IF;
  IF p_solicitud IS NULL OR p_producto IS NULL OR p_cantidad IS NULL
     OR p_cantidad::text IN ('NaN', 'Infinity', '-Infinity') OR p_cantidad <= 0
     OR mensaje IS NULL OR pg_catalog.length(mensaje) NOT BETWEEN 1 AND 2000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Datos de solicitud inválidos.';
  END IF;

  IF private.has_role('buyer') IS DISTINCT FROM true
     AND private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Cuenta sin permiso para consultar productos.';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_solicitud::text, 31003));
  SELECT * INTO anterior FROM public.solicitudes_contacto WHERE id_solicitud = p_solicitud;
  IF FOUND THEN
    IF anterior.contexto IS DISTINCT FROM p_contexto
       OR anterior.id_comprador IS DISTINCT FROM actor
       OR anterior.id_producto IS DISTINCT FROM p_producto
       OR anterior.cantidad_solicitada IS DISTINCT FROM p_cantidad
       OR anterior.mensaje_inicial IS DISTINCT FROM mensaje THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'La clave ya está en uso.';
    END IF;
    RETURN anterior.id_conversacion;
  END IF;

  SELECT * INTO producto FROM public.productos WHERE id_producto = p_producto FOR SHARE;
  IF NOT FOUND OR producto.id_productor IS NULL OR producto.id_productor = actor THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Producto no disponible para consulta.';
  END IF;

  IF p_contexto = 'comercial' THEN
    IF producto.estado_publicacion IS DISTINCT FROM true OR producto.cantidad_disponible <= 0 THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Producto no disponible para consulta.';
    END IF;
  ELSIF p_contexto = 'organico' THEN
    -- Exigir control ORG-03 encendido en servidor antes de evaluar ciclo o abrir consulta orgánica.
    PERFORM private.org03_requerir_activa();
    ciclo := private.org04_ciclo(producto);
    IF ciclo IS NULL THEN
      RAISE EXCEPTION 'Oferta no disponible' USING ERRCODE = '42501';
    END IF;
  ELSE
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Contexto de solicitud inválido.';
  END IF;

  INSERT INTO public.conversaciones_privadas (usuario_menor, usuario_mayor)
  VALUES (LEAST(actor, producto.id_productor), GREATEST(actor, producto.id_productor))
  ON CONFLICT (usuario_menor, usuario_mayor) DO NOTHING;

  SELECT id_conversacion INTO STRICT conversacion
  FROM public.conversaciones_privadas
  WHERE usuario_menor = LEAST(actor, producto.id_productor)
    AND usuario_mayor = GREATEST(actor, producto.id_productor);

  INSERT INTO public.solicitudes_contacto (
    id_solicitud, id_producto, id_comprador, cantidad_solicitada, mensaje_inicial,
    id_conversacion, id_destinatario, producto_nombre_contacto, unidad_contacto,
    contexto, ciclo_organico
  ) VALUES (
    p_solicitud, p_producto, actor, p_cantidad, mensaje,
    conversacion, producto.id_productor, producto.nombre_producto, producto.unidad_medida,
    p_contexto, ciclo
  );
  RETURN conversacion;
END;
$$;

-- 8. Entradas de envío comercial (firma conservada) y orgánica (nueva RPC).
CREATE OR REPLACE FUNCTION private.chat03_enviar_solicitud(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text
) RETURNS uuid LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org04_enviar(p_solicitud, p_producto, p_cantidad, p_mensaje, 'comercial');
$$;

CREATE FUNCTION public.agro_consultar_oferta_organica(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text
) RETURNS uuid LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org04_enviar(p_solicitud, p_producto, p_cantidad, p_mensaje, 'organico');
$$;

-- 9. Notificaciones diferenciadas por contexto manteniendo referencias, navegación, lectura y push.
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
        THEN 'Tienes una consulta de aprovechamiento orgánico sobre ' || COALESCE(new.producto_nombre_contacto, 'un lote') || '.'
        ELSE 'Tienes una nueva consulta sobre ' || COALESCE(new.producto_nombre_contacto, 'un producto') || '.' END,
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
        || COALESCE(new.producto_nombre_contacto, 'tu producto') || '.',
      'solicitud_contacto', new.id_solicitud
    );
  END IF;
  RETURN new;
END;
$$;

-- 10. Lectura de contexto y permisos sin exponer precios, dirección exacta ni coordenadas privadas.
-- Permite consultar solicitudes históricas incluso cuando ORG-03 esté desactivado, marcando oferta_disponible = false.
CREATE FUNCTION public.agro_contexto_consulta(p_solicitud uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  s public.solicitudes_contacto;
  prod public.productos;
  vigente boolean;
  disponible_org numeric;
BEGIN
  SELECT * INTO s FROM public.solicitudes_contacto
  WHERE id_solicitud = p_solicitud
    AND auth.uid() IN (id_comprador, id_destinatario);
  IF NOT FOUND OR NOT private.chat03_acceso(s.id_conversacion, false) THEN
    RAISE EXCEPTION 'Consulta no disponible' USING ERRCODE = '42501';
  END IF;

  IF s.contexto = 'organico' THEN
    SELECT * INTO prod FROM public.productos
    WHERE id_producto = s.id_producto AND id_productor = s.id_destinatario;
    -- private.org04_ciclo exige private.org03_habilitada(), por lo que con control apagado vigente = false.
    vigente := FOUND AND COALESCE(private.org04_ciclo(prod) = s.ciclo_organico, false);
    IF vigente THEN
      disponible_org := (private.org03_saldo(prod)->>'disponible')::numeric;
    END IF;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'id_solicitud', s.id_solicitud,
    'id_conversacion', s.id_conversacion,
    'id_producto', s.id_producto,
    'contexto', s.contexto,
    'ciclo_organico', s.ciclo_organico,
    'estado_solicitud', s.estado_solicitud,
    'producto_nombre', s.producto_nombre_contacto,
    'unidad', s.unidad_contacto,
    'cantidad_solicitada', s.cantidad_solicitada,
    'oferta_disponible', vigente,
    'disponible_organico', disponible_org,
    'puede_escribir', private.chat03_acceso(s.id_conversacion, true),
    'permite_operaciones_comerciales', (s.contexto = 'comercial'),
    'permite_entrega_organica', (s.contexto = 'organico' AND s.estado_solicitud = 'aceptada' AND COALESCE(vigente, false))
  );
END;
$$;

-- 11. Protección comercial en NEG-01 y confirmación de pedidos independientemente del control ORG-03.
CREATE OR REPLACE FUNCTION private.neg01_contexto(p_solicitud uuid)
RETURNS public.solicitudes_contacto LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  solicitud public.solicitudes_contacto;
BEGIN
  SELECT s.* INTO solicitud
  FROM public.solicitudes_contacto s
  JOIN public.conversaciones_privadas c USING (id_conversacion)
  WHERE s.contexto = 'comercial'
    AND s.id_solicitud = p_solicitud
    AND s.estado_solicitud = 'aceptada'
    AND actor IN (s.id_comprador, s.id_destinatario)
    AND c.usuario_menor = LEAST(s.id_comprador, s.id_destinatario)
    AND c.usuario_mayor = GREATEST(s.id_comprador, s.id_destinatario)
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

-- 12. Permisos explícitos. Se preserva EXECUTE para authenticated en private.chat03_enviar_solicitud
-- porque public.chat03_enviar_solicitud continúa siendo SECURITY INVOKER.
REVOKE ALL ON FUNCTION
  private.org04_enviar(uuid, uuid, numeric, text, text),
  private.org04_validar(),
  private.org04_ciclo(public.productos),
  private.notify_contact_request(),
  private.neg01_contexto(uuid),
  private.chat03_enviar_solicitud(uuid, uuid, numeric, text)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION private.chat03_enviar_solicitud(uuid, uuid, numeric, text) TO authenticated;

REVOKE ALL ON FUNCTION
  public.agro_consultar_oferta_organica(uuid, uuid, numeric, text),
  public.agro_contexto_consulta(uuid)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION
  public.agro_consultar_oferta_organica(uuid, uuid, numeric, text),
  public.agro_contexto_consulta(uuid)
  TO authenticated;

-- 13. Comprobaciones posteriores dentro de la transacción.
DO $postcheck$
DECLARE
  v_trig_def text;
  v_vista_invoker boolean;
  v_no_comerciales bigint;
BEGIN
  SELECT pg_catalog.pg_get_triggerdef(t.oid, true) INTO STRICT v_trig_def
  FROM pg_catalog.pg_trigger t
  WHERE t.tgrelid = 'public.solicitudes_contacto'::regclass
    AND t.tgname = 'agro_inventario_validar_solicitud'
    AND NOT t.tgisinternal;
  IF v_trig_def NOT LIKE '%WHEN%' OR v_trig_def NOT LIKE '%comercial%' THEN
    RAISE EXCEPTION 'El trigger agro_inventario_validar_solicitud no quedó condicionado a contexto = comercial.'
      USING ERRCODE = '55000';
  END IF;

  SELECT ('security_invoker=true' = ANY (COALESCE(c.reloptions, ARRAY[]::text[]))) INTO STRICT v_vista_invoker
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'chat03_tarjetas_solicitud';
  IF v_vista_invoker IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'La vista public.chat03_tarjetas_solicitud debe conservar security_invoker = true.'
      USING ERRCODE = '55000';
  END IF;

  SELECT count(*) INTO STRICT v_no_comerciales
  FROM public.solicitudes_contacto
  WHERE contexto IS DISTINCT FROM 'comercial';
  IF v_no_comerciales <> 0 THEN
    RAISE EXCEPTION 'Las solicitudes preexistentes deben conservar contexto = comercial.'
      USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
