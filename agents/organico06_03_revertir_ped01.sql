-- ORG-06.3 · Reversión controlada de 20261220050000_ped01_compatibilidad_contraofertas_comp01.sql.
-- Restaura EXACTAMENTE la definición previa de private.agro_motivo_confirmacion (20261214000001)
-- tras evaluar los pedidos v >= 2 creados después de la instalación.
-- No altera pedidos ya confirmados, reservas, FASE073, ORG03 ni controles comerciales.
-- Para ejecutar manualmente, cambiar en una copia confirmacion := 'REVERTIR_SOLO_PED01_COMP01'.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, pg_temp;

DO $preflight$
DECLARE
  confirmacion CONSTANT text := 'PENDIENTE';
  v_oid regprocedure :=
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::pg_catalog.regprocedure;
  v_sha_actual text;
  v_pedidos_v2_totales bigint;
  v_pedidos_v2_abiertos bigint;
  v_reservas_v2_abiertas bigint;
BEGIN
  IF confirmacion <> 'REVERTIR_SOLO_PED01_COMP01' THEN
    RAISE EXCEPTION 'Falta confirmación expresa para revertir PED-01.' USING ERRCODE = '55000';
  END IF;

  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'Falta private.agro_motivo_confirmacion.' USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.encode(
    pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')),
    'hex'
  ) INTO STRICT v_sha_actual
  FROM pg_catalog.pg_proc p WHERE p.oid = v_oid;

  IF v_sha_actual = '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5' THEN
    RAISE EXCEPTION 'private.agro_motivo_confirmacion ya tiene la definición anterior.' USING ERRCODE = '55000';
  ELSIF v_sha_actual IS DISTINCT FROM '3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95' THEN
    RAISE EXCEPTION 'Definición actual inesperada (sha256=%). Revisar antes de revertir.', v_sha_actual USING ERRCODE = '55000';
  END IF;

  -- Evaluar pedidos posteriores generados desde contraofertas v >= 2: los existentes conservan ciclo en pedidos/agro_operar_pedido,
  -- mientras nuevas confirmaciones v >= 2 volverán a quedar bloqueadas tras restaurar la función anterior.
  SELECT count(*),
         count(*) FILTER (WHERE estado_pedido::text NOT IN ('cancelado', 'entregado'))
  INTO v_pedidos_v2_totales, v_pedidos_v2_abiertos
  FROM public.pedidos
  WHERE origen = 'precio_publicado' AND version_propuesta >= 2;

  SELECT count(*)
  INTO v_reservas_v2_abiertas
  FROM public.pedidos pe
  JOIN private.reservas_pedido r ON r.id_pedido = pe.id_pedido
  WHERE pe.origen = 'precio_publicado' AND pe.version_propuesta >= 2
    AND private.ped01_comprometido(r.id_producto, r.id_reserva) > 0;

  RAISE NOTICE 'Evaluación previa a reversión PED-01: pedidos_v2_totales=%, pedidos_v2_abiertos=%, reservas_v2_abiertas=%.',
    v_pedidos_v2_totales, v_pedidos_v2_abiertos, v_reservas_v2_abiertas;
END;
$preflight$;

CREATE OR REPLACE FUNCTION private.agro_motivo_confirmacion(
  p_acuerdo private.negociaciones_comerciales, p_propuesta private.propuestas_comerciales,
  p_producto public.productos, p_fase text, p_ultimo public.movimientos_inventario
)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = ''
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
    OR p_propuesta.id_autor NOT IN (p_acuerdo.id_comprador,actor)
    OR p_propuesta.id_responde NOT IN (p_acuerdo.id_comprador,actor)
    OR p_propuesta.id_autor = p_propuesta.id_responde
    OR (p_acuerdo.origen = 'precio_publicado' AND (p_propuesta.version <> 1
      OR p_propuesta.id_autor <> p_acuerdo.id_comprador OR p_propuesta.id_responde <> actor)) THEN
    RETURN 'acuerdo_no_vigente';
  END IF;
  IF p_fase IS DISTINCT FROM 'venta directa' OR p_propuesta.fase IS DISTINCT FROM p_fase THEN
    RETURN 'fase_no_elegible';
  END IF;
  IF p_producto.estado_publicacion IS DISTINCT FROM true THEN RETURN 'no_publicado'; END IF;
  motivo := private.agro_motivo_inventario(p_producto,p_fase,p_ultimo);
  IF motivo IS NOT NULL THEN RETURN motivo; END IF;
  IF p_propuesta.unidad IS DISTINCT FROM p_ultimo.unidad_medida THEN RETURN 'unidad_incompatible'; END IF;
  IF NOT private.agro_negociacion_elegible(p_producto,p_fase,p_propuesta.unidad,p_propuesta.cantidad) THEN
    RETURN 'saldo_insuficiente';
  END IF;
  RETURN NULL;
END;
$fn$;

REVOKE ALL ON FUNCTION private.agro_motivo_confirmacion(
  private.negociaciones_comerciales, private.propuestas_comerciales,
  public.productos, text, public.movimientos_inventario
) FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

DO $postcheck$
DECLARE
  v_oid regprocedure :=
    'private.agro_motivo_confirmacion(private.negociaciones_comerciales, private.propuestas_comerciales, public.productos, text, public.movimientos_inventario)'::pg_catalog.regprocedure;
  v_sha_restaurada text;
  v_secdef boolean;
  v_exec_leak boolean;
BEGIN
  SELECT p.prosecdef,
         pg_catalog.encode(
           pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')),
           'hex'
         )
  INTO STRICT v_secdef, v_sha_restaurada
  FROM pg_catalog.pg_proc p WHERE p.oid = v_oid;

  SELECT EXISTS (
    SELECT 1 FROM (VALUES ('public'), ('anon'), ('authenticated'), ('authenticator'), ('service_role'), ('agro_direct_sale_executor')) r(rol)
    WHERE pg_catalog.has_function_privilege(r.rol, v_oid, 'EXECUTE')
  ) INTO v_exec_leak;

  IF v_secdef IS TRUE OR v_exec_leak IS TRUE
     OR v_sha_restaurada IS DISTINCT FROM '60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5' THEN
    RAISE EXCEPTION 'La reversión no restauró fielmente private.agro_motivo_confirmacion (sha=%).',
      v_sha_restaurada USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

SELECT count(*) FILTER (WHERE origen = 'precio_publicado' AND version_propuesta >= 2) AS pedidos_v2_existentes,
       count(*) FILTER (WHERE origen = 'precio_publicado' AND version_propuesta >= 2
         AND estado_pedido::text NOT IN ('cancelado', 'entregado')) AS pedidos_v2_abiertos,
       (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) AS fase073,
       (SELECT habilitada FROM private.org03_control WHERE id IS TRUE) AS org03
FROM public.pedidos;

COMMIT;
