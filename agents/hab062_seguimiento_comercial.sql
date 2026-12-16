-- HAB-06.2. Ejecutar manualmente en una sesión nueva para cada fotografía.
-- Solo se consultan tablas y catálogo. No se invocan RPC ni se simulan usuarios.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

-- En caso de homónimos, sustituir NULL por el UUID del lote autorizado.
WITH objetivo AS (
  SELECT NULL::uuid AS producto, 'Mora'::text AS nombre
), lotes AS (
  SELECT p.id_producto, p.nombre_producto, f.nombre_fase, p.estado_publicacion,
         p.unidad_medida, p.cantidad_disponible AS libre
  FROM public.productos p JOIN public.fases_comercializacion f
    ON f.id_fase = p.id_fase_actual CROSS JOIN objetivo o
  WHERE CASE WHEN o.producto IS NULL THEN lower(btrim(p.nombre_producto)) = lower(o.nombre)
             ELSE p.id_producto = o.producto END
), libro AS (
  SELECT m.*, v.id_original, v.id_movimiento IS NOT NULL AS tiene_ficha,
         lag(m.saldo_posterior) OVER (PARTITION BY m.id_producto ORDER BY m.id_movimiento) AS previo,
         count(*) OVER (PARTITION BY m.id_producto, m.clave_operacion) AS usos,
         row_number() OVER (PARTITION BY m.id_producto ORDER BY m.id_movimiento DESC) AS posicion
  FROM public.movimientos_inventario m JOIN lotes l USING (id_producto)
  LEFT JOIN private.ventas_externas v ON v.id_movimiento = m.id_movimiento
), acuerdos AS (
  -- Se incluyen acuerdos sin pedido para comprobar el momento exacto de la reserva.
  SELECT n.id_producto, n.id_negociacion, n.origen, n.estado AS acuerdo,
         a.version, a.estado AS propuesta, a.cantidad, a.unidad,
         p.id_pedido, p.estado_pedido, d.id_detalle, r.id_reserva,
         (SELECT count(*) FROM private.recibos_pedido c
          WHERE c.id_pedido = p.id_pedido AND c.recibo->>'resultado' = 'confirmado') AS confirmaciones,
         (SELECT count(*) FROM libro m WHERE m.id_reserva = r.id_reserva
          AND m.tipo = 'reserva') AS asientos_reserva,
         (SELECT sum(m.cantidad) FROM libro m WHERE m.id_reserva = r.id_reserva
          AND m.tipo = 'reserva') AS cantidad_inicial,
         (SELECT coalesce(sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END),0)
          FROM libro m WHERE m.id_reserva = r.id_reserva) AS comprometido
  FROM private.negociaciones_comerciales n JOIN lotes l USING (id_producto)
  LEFT JOIN private.propuestas_comerciales a
    ON a.id_negociacion = n.id_negociacion AND a.id_propuesta = n.id_propuesta_actual
  LEFT JOIN public.pedidos p ON p.id_negociacion = n.id_negociacion
  LEFT JOIN public.detalles_pedido d ON d.id_pedido = p.id_pedido AND d.id_producto = l.id_producto
  LEFT JOIN private.reservas_pedido r ON r.id_pedido = p.id_pedido AND r.id_detalle = d.id_detalle
    AND r.id_producto = l.id_producto
), resumen AS (
  SELECT l.*,
    (SELECT saldo_posterior FROM libro m WHERE m.id_producto=l.id_producto AND posicion=1) AS libre_libro,
    (SELECT count(*) FROM libro m WHERE m.id_producto=l.id_producto) AS movimientos,
    (SELECT count(*) FROM libro m WHERE m.id_producto=l.id_producto AND m.tipo='venta_externa') AS ventas,
    (SELECT count(*) FROM libro m WHERE m.id_producto=l.id_producto AND m.tipo='correccion_venta_externa') AS correcciones,
    (SELECT count(*) FROM libro m WHERE m.id_producto=l.id_producto AND m.tipo='reserva') AS reservas_creadas,
    (SELECT coalesce(sum(CASE WHEN m.tipo='reserva' THEN m.cantidad ELSE -m.cantidad END),0)
      FROM libro m WHERE m.id_producto=l.id_producto AND m.id_reserva IS NOT NULL) AS reservado,
    (SELECT count(*) FROM libro m WHERE m.id_producto=l.id_producto AND
      (m.usos<>1 OR m.clave_operacion IS NULL OR m.unidad_medida IS DISTINCT FROM l.unidad_medida
       OR (m.previo IS NOT NULL AND m.previo IS DISTINCT FROM m.saldo_anterior)
       OR (m.tipo IN ('venta_externa','correccion_venta_externa')) IS DISTINCT FROM m.tiene_ficha
       OR (m.tipo='correccion_venta_externa' AND m.id_original IS NULL))) AS anomalias_libro,
    (SELECT jsonb_agg(jsonb_build_array(m.id_movimiento,m.tipo,m.cantidad,m.saldo_anterior,
       m.saldo_posterior,m.id_original,m.id_reserva) ORDER BY m.id_movimiento)
     FROM libro m WHERE m.id_producto=l.id_producto AND m.posicion<=10) AS ultimos,
    (SELECT jsonb_agg(to_jsonb(a)-'id_producto' ORDER BY a.id_negociacion)
     FROM acuerdos a WHERE a.id_producto=l.id_producto) AS acuerdos
  FROM lotes l
)
SELECT statement_timestamp() AS lectura,
  (SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales) AS controles,
  count(*) AS coincidencias, jsonb_agg(to_jsonb(s) ORDER BY s.id_producto) AS lotes
FROM resumen s;
ROLLBACK;
