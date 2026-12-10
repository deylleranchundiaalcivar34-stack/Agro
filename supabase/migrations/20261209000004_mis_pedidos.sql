BEGIN;

-- La consulta conserva las políticas de pedidos, detalles y productos del invocador.
CREATE FUNCTION public.agro_listar_mis_pedidos(
  p_participacion text, p_estado text DEFAULT 'todos', p_busqueda text DEFAULT '',
  p_antes_fecha timestamptz DEFAULT NULL, p_antes_id uuid DEFAULT NULL, p_limite integer DEFAULT 20
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  busqueda text := lower(btrim(coalesce(p_busqueda,'')));
  resultado jsonb;
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION 'Se requiere sesión.' USING ERRCODE = '42501';
  END IF;
  IF p_participacion IS NULL OR p_participacion NOT IN ('compra','venta')
    OR p_estado IS NULL OR p_estado NOT IN ('todos','activos','entregados','incidencias','cancelados',
      'confirmado','en_preparacion','en_entrega','cancelacion_solicitada')
    OR length(busqueda) > 150 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 50
    OR (p_antes_fecha IS NOT NULL AND (NOT isfinite(p_antes_fecha) OR p_antes_id IS NULL)) THEN
    RAISE EXCEPTION 'Filtros de pedidos inválidos.' USING ERRCODE = '22023';
  END IF;

  -- Los contadores se calculan antes de aplicar filtros y cursor.
  WITH propios AS MATERIALIZED (
    SELECT o.*, replace(lower(btrim(coalesce(o.estado_pedido,''))),' ','_') AS estado_normalizado
    FROM public.pedidos o
    WHERE (p_participacion = 'compra' AND o.id_comprador = actor)
       OR (p_participacion = 'venta' AND o.id_productor = actor)
  ), clasificados AS MATERIALIZED (
    SELECT o.*, CASE
      WHEN estado_normalizado IN ('entregado','entregada','completado','completada') THEN 'entregados'
      WHEN estado_normalizado IN ('cancelado','cancelada') THEN 'cancelados'
      WHEN estado_normalizado IN ('con_incidencia','incidencia') THEN 'incidencias'
      WHEN estado_normalizado IN ('confirmado','en_preparacion','en_entrega','cancelacion_solicitada','pendiente')
        THEN 'activos'
      END AS grupo
    FROM propios o
  ), conteo AS (
    SELECT jsonb_build_object('todos',count(*),'activos',count(*) FILTER (WHERE grupo='activos'),
      'entregados',count(*) FILTER (WHERE grupo='entregados'),'incidencias',count(*) FILTER (WHERE grupo='incidencias'),
      'cancelados',count(*) FILTER (WHERE grupo='cancelados')) AS datos
    FROM clasificados
  ), ventana AS MATERIALIZED (
    SELECT o.* FROM clasificados o
    WHERE (p_estado='todos' OR p_estado=grupo OR p_estado=estado_normalizado)
      AND (p_antes_id IS NULL OR (coalesce(o.confirmado_en,'-infinity'),o.id_pedido)
        < (coalesce(p_antes_fecha,'-infinity'),p_antes_id))
      AND (busqueda='' OR strpos(o.id_pedido::text,busqueda)>0 OR EXISTS (
        SELECT FROM public.detalles_pedido d LEFT JOIN public.productos p USING (id_producto)
        WHERE d.id_pedido=o.id_pedido AND strpos(lower(coalesce(d.nombre_producto_historico,p.nombre_producto,'')),busqueda)>0
      ))
    ORDER BY o.confirmado_en DESC NULLS LAST,o.id_pedido DESC LIMIT p_limite+1
  ), pagina AS (
    SELECT * FROM ventana ORDER BY confirmado_en DESC NULLS LAST,id_pedido DESC LIMIT p_limite
  )
  SELECT jsonb_build_object('contadores',(SELECT datos FROM conteo),
    'hay_mas',(SELECT count(*) FROM ventana)>p_limite,
    'pedidos',coalesce(jsonb_agg(jsonb_build_object(
      'id',o.id_pedido,'comprador',o.id_comprador,'productor',o.id_productor,'negociacion',o.id_negociacion,
      'conversacion',o.id_conversacion,'origen',o.origen,'fecha',o.confirmado_en,'moneda',o.moneda,
      'total',o.monto_total,'estado',o.estado_pedido,'lineas',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('producto',d.id_producto,
          'nombre',coalesce(d.nombre_producto_historico,p.nombre_producto),'cantidad',d.cantidad_solicitada,
          'unidad',d.unidad_pactada,'precio',d.precio_unitario_congelado) ORDER BY d.id_detalle),'[]'::jsonb)
        FROM public.detalles_pedido d LEFT JOIN public.productos p USING (id_producto)
        WHERE d.id_pedido=o.id_pedido
      )) ORDER BY o.confirmado_en DESC NULLS LAST,o.id_pedido DESC),'[]'::jsonb))
    INTO resultado FROM pagina o;
  RETURN resultado;
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)
  FROM PUBLIC,anon,authenticated,authenticator,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)
  TO authenticated;

COMMIT;
