-- PROPUESTA SEPARADA (NO APLICAR NI EJECUTAR SIN AUTORIZACIÓN EXPRESA DEL EQUIPO/PROPIETARIA)
-- Origen: Hallazgo ORG-06.2 al conciliar 20261220045051_comp01_contraofertas_versionadas con PED-01.
-- Causa: private.agro_motivo_confirmacion() aún exige version = 1, id_autor = comprador e id_responde = actor
--        para origen = 'precio_publicado', rechazando con 23514 (acuerdo_no_vigente) las contraofertas v >= 2
--        aceptadas mediante public.comp01_responder_versionado(...).
-- Nota: Esta propuesta NO altera bloqueos orgánicos, reglas de fase ni permisos; requiere despliegue formal posterior.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog, pg_temp;

DO $preflight$
BEGIN
  IF pg_catalog.to_regprocedure(
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'
  ) IS NULL OR pg_catalog.to_regprocedure(
    'public.comp01_responder_versionado(text, uuid, uuid, integer, uuid, numeric, numeric)'
  ) IS NULL OR pg_catalog.to_regprocedure(
    'public.comp01_listar_versionado(uuid, integer, timestamp with time zone, uuid)'
  ) IS NULL THEN
    RAISE EXCEPTION 'Falta agro_motivo_confirmacion o las rutinas versionadas COMP-01.' USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.encode(
    pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace((
      SELECT p.prosrc FROM pg_catalog.pg_proc p
      WHERE p.oid = 'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::pg_catalog.regprocedure
    ), E'\r\n', E'\n'), 'UTF8')), 'hex'
  ) <> '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5' THEN
    RAISE EXCEPTION 'La definición previa de private.agro_motivo_confirmacion cambió; revisar antes de aplicar.' USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

CREATE OR REPLACE FUNCTION private.agro_motivo_confirmacion(
  p_acuerdo private.negociaciones_comerciales,
  p_propuesta private.propuestas_comerciales,
  p_producto public.productos,
  p_fase text,
  p_ultimo public.movimientos_inventario
)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  motivo text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR p_acuerdo.id_productor IS DISTINCT FROM actor OR p_producto.id_productor IS DISTINCT FROM actor THEN
    RETURN 'no_autorizado';
  END IF;
  IF p_acuerdo.id_producto IS DISTINCT FROM p_producto.id_producto
    OR NOT private.agro_contexto_pedido_valido(p_acuerdo) THEN
    RETURN 'contexto_no_autorizado';
  END IF;
  IF p_acuerdo.origen = 'negociada' THEN
    IF NOT EXISTS (
      SELECT FROM public.solicitudes_contacto s
      WHERE s.id_solicitud = p_acuerdo.id_solicitud AND s.estado_solicitud = 'aceptada'
        AND s.contexto = 'comercial'
        AND s.id_conversacion = p_acuerdo.id_conversacion AND s.id_producto = p_acuerdo.id_producto
        AND s.id_comprador = p_acuerdo.id_comprador AND s.id_destinatario = actor
    ) THEN
      RETURN 'contexto_no_autorizado';
    END IF;
  ELSIF p_acuerdo.origen IS DISTINCT FROM 'precio_publicado' OR p_acuerdo.id_solicitud IS NOT NULL THEN
    RETURN 'origen_no_elegible';
  END IF;
  IF p_propuesta.id_propuesta IS NULL OR p_propuesta.id_negociacion IS DISTINCT FROM p_acuerdo.id_negociacion
    OR p_propuesta.id_propuesta IS DISTINCT FROM p_acuerdo.id_propuesta_actual
    OR p_acuerdo.estado IS DISTINCT FROM 'aceptada' OR p_propuesta.estado IS DISTINCT FROM 'aceptada'
    OR COALESCE(p_propuesta.version, 0) < 1
    OR (p_propuesta.version = 1) IS DISTINCT FROM (p_propuesta.id_anterior IS NULL)
    OR p_propuesta.id_autor IS NULL OR p_propuesta.id_responde IS NULL
    OR (p_propuesta.id_autor <> p_acuerdo.id_comprador AND p_propuesta.id_autor <> actor)
    OR (p_propuesta.id_responde <> p_acuerdo.id_comprador AND p_propuesta.id_responde <> actor)
    OR p_propuesta.id_autor = p_propuesta.id_responde
    OR (p_acuerdo.origen = 'precio_publicado' AND p_propuesta.version = 1
        AND (p_propuesta.id_autor <> p_acuerdo.id_comprador OR p_propuesta.id_responde <> actor)) THEN
    RETURN 'acuerdo_no_vigente';
  END IF;
  IF p_fase IS DISTINCT FROM 'venta directa' OR p_propuesta.fase IS DISTINCT FROM p_fase THEN
    RETURN 'fase_no_elegible';
  END IF;
  IF p_producto.estado_publicacion IS DISTINCT FROM true THEN
    RETURN 'no_publicado';
  END IF;
  motivo := private.agro_motivo_inventario(p_producto, p_fase, p_ultimo);
  IF motivo IS NOT NULL THEN
    RETURN motivo;
  END IF;
  IF p_propuesta.unidad IS DISTINCT FROM p_ultimo.unidad_medida THEN
    RETURN 'unidad_incompatible';
  END IF;
  IF NOT private.agro_negociacion_elegible(p_producto, p_fase, p_propuesta.unidad, p_propuesta.cantidad) THEN
    RETURN 'saldo_insuficiente';
  END IF;
  RETURN NULL;
END;
$fn$;

REVOKE ALL ON FUNCTION private.agro_motivo_confirmacion(
  private.negociaciones_comerciales, private.propuestas_comerciales,
  public.productos, text, public.movimientos_inventario
) FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

COMMIT;
