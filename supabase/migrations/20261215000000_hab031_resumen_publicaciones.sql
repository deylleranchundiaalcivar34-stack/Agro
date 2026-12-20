BEGIN;

-- HAB-03.1 consulta los lotes del titular después de HAB-02.2.
DO $hab$
BEGIN
  IF to_regprocedure('private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)') IS NULL
    OR to_regprocedure('private.agro_operacion_habilitada(text)') IS NULL
    OR to_regprocedure('private.ped01_comprometido(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION 'El resumen de Mis publicaciones requiere HAB-02.2 y PED-01.'
      USING ERRCODE = '55000';
  END IF;
END;
$hab$;

CREATE FUNCTION public.agro_resumir_mis_publicaciones(p_productos uuid[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  resumen jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere un productor autenticado.' USING ERRCODE = '42501';
  END IF;
  IF p_productos IS NULL OR cardinality(p_productos) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'La consulta admite entre uno y cincuenta productos.' USING ERRCODE = '22023';
  END IF;

  -- Solo se agregan productos propios y pedidos canónicos del productor.
  WITH propios AS MATERIALIZED (
    SELECT p.id_producto, p AS producto, lower(btrim(f.nombre_fase)) AS fase
    FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE p.id_productor = actor AND p.id_producto = ANY(p_productos)
  ), pedidos AS (
    SELECT d.id_producto, count(DISTINCT o.id_pedido) AS activos
    FROM propios p JOIN public.detalles_pedido d USING (id_producto)
    JOIN public.pedidos o ON o.id_pedido = d.id_pedido AND o.id_detalle_canonico = d.id_detalle
    WHERE o.id_productor = actor AND o.id_negociacion IS NOT NULL
      AND o.estado_pedido IN ('confirmado','en_preparacion','en_entrega','con_incidencia','cancelacion_solicitada')
    GROUP BY d.id_producto
  ), datos AS MATERIALIZED (
    SELECT p.*, ultimo.movimiento, coalesce(o.activos,0) AS activos,
      private.agro_motivo_inventario(p.producto,p.fase,ultimo.movimiento) AS motivo,
      CASE WHEN p.fase IN ('venta directa','canales alternativos')
        THEN private.ped01_comprometido(p.id_producto) END AS reservado
    FROM propios p LEFT JOIN pedidos o USING (id_producto)
    LEFT JOIN LATERAL (
      SELECT m AS movimiento FROM public.movimientos_inventario m
      WHERE m.id_producto = p.id_producto ORDER BY m.id_movimiento DESC LIMIT 1
    ) ultimo ON true
  ), controles AS (
    SELECT private.agro_operacion_habilitada('inventario') AS inventario,
      private.agro_operacion_habilitada('ventas_externas') AS ventas
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id_producto',d.id_producto,'id_productor',actor,'id_fase_actual',(d.producto).id_fase_actual,
    'unidad_medida',(d.producto).unidad_medida,
    'disponible',CASE WHEN d.motivo IS NULL THEN (d.movimiento).saldo_posterior END,
    'reservado',CASE WHEN d.motivo IS NULL
      AND d.reservado BETWEEN 0 AND 99999999.99
      AND d.reservado + (d.movimiento).saldo_posterior <= 99999999.99
      AND (d.reservado > 0) = (d.activos > 0) THEN d.reservado END,
    'pedidos_activos',CASE WHEN d.fase IN ('venta directa','canales alternativos') THEN d.activos END,
    'cantidad_organica',CASE WHEN d.fase = 'aprovechamiento orgánico'
      THEN CASE WHEN (d.movimiento).tipo = 'destino_organico' THEN (d.movimiento).cantidad
                ELSE (d.producto).cantidad_disponible END END,
    'oferta_organica_activa',CASE WHEN d.fase = 'aprovechamiento orgánico'
      THEN to_jsonb(d.producto)->'oferta_organica_activa' END,
    'operaciones',jsonb_build_object(
      'inventario',jsonb_build_object('habilitada',d.motivo IS NULL AND c.inventario),
      'ventas_externas',jsonb_build_object('habilitada',d.motivo IS NULL AND c.ventas)
    )
  ) ORDER BY d.id_producto),'[]'::jsonb)
  INTO resumen FROM datos d CROSS JOIN controles c;
  RETURN resumen;
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_resumir_mis_publicaciones(uuid[])
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_resumir_mis_publicaciones(uuid[]) TO authenticated;

COMMIT;
