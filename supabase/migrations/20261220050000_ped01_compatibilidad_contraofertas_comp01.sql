-- ORG-06.3: Compatibilidad de confirmación de pedidos (PED-01) con contraofertas versionadas de COMP-01.
-- Corrige private.agro_motivo_confirmacion() para permitir confirmar acuerdos origen = 'precio_publicado'
-- aceptados en versiones >= 2 mediante public.comp01_responder_versionado(), conservando intactas
-- todas las restricciones de identidad, autoría, vigencia, fase, inventario, aislamiento orgánico y permisos.
-- No modifica datos comerciales existentes ni activa private.org03_control.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, pg_temp;

DO $preflight$
DECLARE
  v_sig constant text :=
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)';
  v_sha_previa text;
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('private.negociaciones_comerciales') IS NULL
     OR pg_catalog.to_regclass('private.propuestas_comerciales') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.movimientos_inventario') IS NULL
     OR pg_catalog.to_regclass('public.solicitudes_contacto') IS NULL THEN
    RAISE EXCEPTION 'Faltan relaciones requeridas para aplicar la corrección COMP-01/PED-01.' USING ERRCODE = '42P01';
  END IF;

  IF pg_catalog.to_regprocedure(v_sig) IS NULL
     OR pg_catalog.to_regprocedure('public.comp01_responder_versionado(text, uuid, uuid, integer, uuid, numeric, numeric)') IS NULL
     OR pg_catalog.to_regprocedure('public.comp01_listar_versionado(uuid, integer, timestamp with time zone, uuid)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_confirmar_pedido(uuid, uuid, integer, uuid)') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_contexto_pedido_valido(private.negociaciones_comerciales)') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_motivo_inventario(public.productos, text, public.movimientos_inventario)') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_negociacion_elegible(public.productos, text, text, numeric)') IS NULL THEN
    RAISE EXCEPTION 'Faltan funciones requeridas de COMP-01 o PED-01.' USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.encode(
    pg_catalog.sha256(
      pg_catalog.convert_to(
        pg_catalog.replace(p.prosrc, E'\r\n', E'\n'),
        'UTF8'
      )
    ),
    'hex'
  )
  INTO STRICT v_sha_previa
  FROM pg_catalog.pg_proc p
  WHERE p.oid = v_sig::pg_catalog.regprocedure;

  IF v_sha_previa IS DISTINCT FROM '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5' THEN
    RAISE EXCEPTION 'La definición previa de private.agro_motivo_confirmacion cambió (sha256=%).', v_sha_previa
      USING ERRCODE = '55000';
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

DO $postcheck$
DECLARE
  v_oid regprocedure :=
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::pg_catalog.regprocedure;
  v_secdef boolean;
  v_config text[];
  v_owner name;
  v_sha_nueva text;
  v_exec_leak boolean;
BEGIN
  SELECT p.prosecdef, p.proconfig, pg_catalog.pg_get_userbyid(p.proowner),
         pg_catalog.encode(
           pg_catalog.sha256(
             pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')
           ),
           'hex'
         )
  INTO STRICT v_secdef, v_config, v_owner, v_sha_nueva
  FROM pg_catalog.pg_proc p
  WHERE p.oid = v_oid;

  SELECT EXISTS (
    SELECT 1
    FROM (VALUES ('public'), ('anon'), ('authenticated'), ('authenticator'), ('service_role'), ('agro_direct_sale_executor')) r(rol)
    WHERE pg_catalog.has_function_privilege(r.rol, v_oid, 'EXECUTE')
  )
  INTO v_exec_leak;

  IF v_secdef IS TRUE
     OR v_config IS DISTINCT FROM ARRAY['search_path=""']
     OR v_exec_leak IS TRUE
     OR v_sha_nueva = '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5' THEN
    RAISE EXCEPTION 'Postcheck fallido en private.agro_motivo_confirmacion (secdef=%, owner=%, sha=%).',
      v_secdef, v_owner, v_sha_nueva USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
