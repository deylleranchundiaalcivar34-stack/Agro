-- FASE-07.5.4.C — NIVEL 2 (Paso 1/3): Reversión estructural segura de ORG-04 (20261219000003).
-- Ejecutar SOLO en orden inverso: 3 (ORG-04) -> 2 (ORG-03) -> 1 (FASE-07.3).
-- Protección estricta contra pérdida de datos:
--   * Nunca borra solicitudes, conversaciones, mensajes ni notificaciones.
--   * Si ya existen solicitudes con contexto <> 'comercial', ABORTA y exige usar Nivel 1
--     (desactivar funcionalidad sin eliminar columnas ni conversaciones).

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

LOCK TABLE public.solicitudes_contacto IN SHARE ROW EXCLUSIVE MODE;

DO $preflight$
DECLARE
  tiene_contexto boolean;
  no_comerciales bigint;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = pg_catalog.to_regclass('public.solicitudes_contacto')
      AND a.attname = 'contexto'
      AND NOT a.attisdropped
  ) INTO tiene_contexto;

  IF tiene_contexto THEN
    EXECUTE 'SELECT count(*) FROM public.solicitudes_contacto WHERE contexto IS DISTINCT FROM ''comercial'''
      INTO no_comerciales;
    IF no_comerciales > 0 THEN
      RAISE EXCEPTION
        'Reversión estructural ORG-04 bloqueada: existen % consultas no comerciales. Usar fase0754_c_desactivar_funcionalidad.sql para desactivar sin perder datos ni conversaciones.',
        no_comerciales
        USING ERRCODE = '55000';
    END IF;
  END IF;
END;
$preflight$;

-- 1. Restaurar definición original de private.neg01_contexto(uuid) sin filtro de contexto.
CREATE OR REPLACE FUNCTION private.neg01_contexto(p_solicitud uuid)
RETURNS public.solicitudes_contacto LANGUAGE plpgsql STABLE SET search_path = ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  solicitud public.solicitudes_contacto;
BEGIN
  SELECT s.* INTO solicitud FROM public.solicitudes_contacto s
  JOIN public.conversaciones_privadas c USING (id_conversacion)
  WHERE s.id_solicitud = p_solicitud AND s.estado_solicitud = 'aceptada'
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
$function$;

-- 2. Restaurar definición original de private.notify_contact_request().
CREATE OR REPLACE FUNCTION private.notify_contact_request()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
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
$function$;

-- 3. Restaurar definición original de private.chat03_enviar_solicitud(...) y sus permisos.
CREATE OR REPLACE FUNCTION private.chat03_enviar_solicitud(
  p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $function$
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
$function$;

REVOKE ALL ON FUNCTION
  private.neg01_contexto(uuid),
  private.notify_contact_request(),
  private.chat03_enviar_solicitud(uuid, uuid, numeric, text)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION private.chat03_enviar_solicitud(uuid, uuid, numeric, text) TO authenticated;

-- 4. Restaurar trigger comercial sin WHEN y retirar objetos propios de ORG-04.
CREATE OR REPLACE TRIGGER agro_inventario_validar_solicitud
  BEFORE INSERT ON public.solicitudes_contacto
  FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_validar_solicitud();

DROP TRIGGER IF EXISTS org04_validar ON public.solicitudes_contacto;
DROP FUNCTION IF EXISTS public.agro_consultar_oferta_organica(uuid, uuid, numeric, text);
DROP FUNCTION IF EXISTS public.agro_contexto_consulta(uuid);
DROP FUNCTION IF EXISTS private.org04_enviar(uuid, uuid, numeric, text, text);
DROP FUNCTION IF EXISTS private.org04_validar();
DROP FUNCTION IF EXISTS private.org04_ciclo(public.productos);

-- 5. Recrear public.chat03_tarjetas_solicitud con sus 13 columnas originales y security_invoker=true.
DROP VIEW IF EXISTS public.chat03_tarjetas_solicitud;
CREATE VIEW public.chat03_tarjetas_solicitud WITH (security_invoker = true) AS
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
  id_chat AS id_chat_historico
FROM public.solicitudes_contacto;

REVOKE ALL ON public.chat03_tarjetas_solicitud FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat03_tarjetas_solicitud TO authenticated;

-- 6. Restaurar índice único comercial y retirar columnas/índices de ORG-04.
DROP INDEX IF EXISTS public.org04_pendiente_comercial;
DROP INDEX IF EXISTS public.org04_consulta_vigente;
DROP INDEX IF EXISTS private.org04_retiros;

CREATE UNIQUE INDEX IF NOT EXISTS solicitudes_contacto_unica_pendiente_idx
  ON public.solicitudes_contacto (id_producto, id_comprador)
  WHERE estado_solicitud = 'pendiente';

ALTER TABLE public.solicitudes_contacto
  DROP CONSTRAINT IF EXISTS org04_contexto,
  DROP COLUMN IF EXISTS ciclo_organico,
  DROP COLUMN IF EXISTS contexto;

COMMIT;
