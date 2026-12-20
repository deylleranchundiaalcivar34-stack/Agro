-- HAB-06.1 · Todos los lotes comerciales, incluso ocultos o agotados. Solo lectura.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '45s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

-- Reconstruir libre y reservado desde el libro sin llamar a funciones de negocio.
WITH movimientos AS (
  SELECT m.*,lag(saldo_posterior) OVER (PARTITION BY id_producto ORDER BY id_movimiento) AS previo
  FROM public.movimientos_inventario m
), libros AS (
  SELECT m.id_producto,count(*) AS asientos,count(*) FILTER (WHERE tipo='apertura') AS aperturas,
    bool_or(m.unidad_medida IS DISTINCT FROM p.unidad_medida
      OR (previo IS NULL AND tipo<>'apertura')
      OR (previo IS NOT NULL AND (tipo='apertura' OR saldo_anterior IS DISTINCT FROM previo))) AS discontinuo,
    coalesce(sum(CASE WHEN tipo='reserva' THEN cantidad ELSE -cantidad END)
      FILTER (WHERE id_reserva IS NOT NULL),0) AS comprometido,
    md5(string_agg(md5((to_jsonb(m)-'previo')::text),'' ORDER BY id_movimiento)) AS huella_libro
  FROM movimientos m JOIN public.productos p USING (id_producto) GROUP BY m.id_producto
), ultimo AS (
  SELECT DISTINCT ON (id_producto) id_producto,tipo,saldo_posterior
  FROM movimientos ORDER BY id_producto,id_movimiento DESC
), por_reserva AS (
  SELECT r.id_producto,r.id_reserva,o.estado_pedido,o.id_pedido IS NULL AS sin_pedido,
    count(*) FILTER (WHERE m.tipo='reserva') AS inicios,
    coalesce(sum(CASE WHEN m.tipo='reserva' THEN m.cantidad ELSE -m.cantidad END),0) AS saldo
  FROM private.reservas_pedido r LEFT JOIN public.pedidos o USING (id_pedido)
  LEFT JOIN movimientos m ON m.id_reserva=r.id_reserva AND m.id_producto=r.id_producto
  GROUP BY r.id_producto,r.id_reserva,o.estado_pedido,o.id_pedido
), reservas AS (
  SELECT id_producto,count(*) AS total,count(*) FILTER (WHERE saldo>0) AS abiertas,
    sum(saldo) AS reservado,count(*) FILTER (WHERE sin_pedido OR inicios<>1 OR saldo<0
      OR (saldo=0) IS DISTINCT FROM (estado_pedido IN ('entregado','cancelado'))) AS anomalas
  FROM por_reserva GROUP BY id_producto
), pedidos AS (
  -- Una apertura nueva rechaza cualquier pedido canónico y todo legado no terminal.
  SELECT d.id_producto,count(DISTINCT o.id_pedido) FILTER (WHERE o.id_negociacion IS NOT NULL) AS canonicos,
    count(*) FILTER (WHERE o.id_negociacion IS NULL AND lower(btrim(coalesce(o.estado_pedido,'')))
      NOT IN ('entregado','entregada','completado','completada','cancelado','cancelada')) AS detalles_sin_cierre,
    count(*) FILTER (WHERE o.id_negociacion IS NOT NULL AND r.id_reserva IS NULL) AS sin_reserva,
    count(DISTINCT o.id_pedido) FILTER (WHERE o.id_negociacion IS NOT NULL AND o.estado_pedido
      IN ('confirmado','en_preparacion','en_entrega','con_incidencia','cancelacion_solicitada')) AS activos
  FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING (id_pedido)
  LEFT JOIN private.reservas_pedido r ON r.id_detalle=d.id_detalle AND r.id_pedido=d.id_pedido
    AND r.id_producto=d.id_producto
  GROUP BY d.id_producto
), lotes AS (
  SELECT p.id_producto,p.nombre_producto,f.nombre_fase,p.estado_publicacion,p.unidad_medida,
    p.cantidad_disponible AS saldo_registrado,u.saldo_posterior AS libre_libro,
    coalesce(l.asientos,0) AS asientos,coalesce(l.aperturas,0) AS aperturas,l.huella_libro,
    coalesce(l.comprometido,0) AS comprometido,coalesce(r.total,0) AS reservas,
    coalesce(r.abiertas,0) AS abiertas,coalesce(d.canonicos,0) AS canonicos,
    coalesce(d.activos,0) AS pedidos_activos,coalesce(d.detalles_sin_cierre,0) AS detalles_legados_abiertos,
    array_remove(ARRAY[
      CASE WHEN t.nombre_tipo IS DISTINCT FROM 'producer' THEN 'titular sin rol productor' END,
      CASE WHEN p.unidad_medida IS NULL OR p.unidad_medida NOT IN ('kg','lb','unidad') THEN 'unidad' END,
      CASE WHEN p.cantidad_disponible IS NULL OR p.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
        OR p.cantidad_disponible<>round(p.cantidad_disponible,2)
        OR (p.unidad_medida='unidad' AND p.cantidad_disponible<>trunc(p.cantidad_disponible)) THEN 'saldo' END,
      CASE WHEN l.asientos IS NULL AND (r.total>0 OR d.canonicos>0 OR d.detalles_sin_cierre>0)
        THEN 'compromiso impide apertura' END,
      CASE WHEN l.asientos>0 AND (l.aperturas<>1 OR l.discontinuo OR u.tipo='destino_organico'
        OR p.cantidad_disponible IS DISTINCT FROM u.saldo_posterior) THEN 'libro inconsistente' END,
      CASE WHEN r.anomalas>0 OR d.sin_reserva>0 OR coalesce(r.abiertas,0)<>coalesce(d.activos,0)
        OR coalesce(l.comprometido,0)<>coalesce(r.reservado,0) THEN 'reserva o pedido inconsistente' END,
      CASE WHEN u.saldo_posterior+l.comprometido>99999999.99 THEN 'capacidad excedida' END
    ],NULL) AS revisar
  FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
  LEFT JOIN public.usuarios a ON a.id_usuario=p.id_productor LEFT JOIN public.tipos_usuario t USING (id_tipo_usuario)
  LEFT JOIN libros l USING (id_producto) LEFT JOIN ultimo u USING (id_producto)
  LEFT JOIN reservas r USING (id_producto) LEFT JOIN pedidos d USING (id_producto)
  WHERE lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos')
)
-- Una fila de resumen incluso si no hay lotes. La cantidad física requiere confirmación externa.
SELECT count(*) AS comerciales,count(*) FILTER (WHERE asientos=0) AS sin_libro,
  count(*) FILTER (WHERE cardinality(revisar)>0) AS por_revisar,
  EXISTS (SELECT FROM private.agro_inventario_corte WHERE habilitado) AS corte,
  coalesce(jsonb_agg(to_jsonb(lotes)||jsonb_build_object('estado',
    CASE WHEN cardinality(revisar)>0 THEN 'REVISAR' WHEN asientos=0 THEN 'PENDIENTE CONTEO'
      ELSE 'INCORPORADO' END) ORDER BY asientos,id_producto),'[]'::jsonb) AS productos,
  (SELECT count(*) FROM public.movimientos_inventario) AS movimientos,
  (SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NULL) AS historicos,
  (SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NOT NULL) AS pedidos_canonicos,
  (SELECT count(*) FROM public.detalles_pedido) AS detalles,
  (SELECT count(*) FROM private.reservas_pedido) AS total_reservas,
  (SELECT count(*) FROM private.eventos_pedido) AS eventos,
  (SELECT count(*) FROM private.recibos_pedido) AS recibos,
  (SELECT count(*) FROM private.ventas_externas) AS ventas
FROM lotes;
ROLLBACK;
