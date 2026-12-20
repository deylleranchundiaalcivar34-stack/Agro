-- ORG-06 · Comparar exclusivamente un lote orgánico de ensayo sin ventas ni pedidos previos.
-- Copia de ejecución: indicar UUID del producto y, en la segunda lectura, la huella inicial.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';
WITH parametros AS (
 SELECT NULL::uuid AS producto, NULL::text AS huella_anterior
), lote AS (
 SELECT p.id_producto,p.cantidad_disponible,p.unidad_medida,p.estado_publicacion,p.id_fase_actual
 FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
 JOIN parametros x ON x.producto=p.id_producto
 WHERE lower(btrim(f.nombre_fase))='aprovechamiento orgánico'
), consultas AS (
 SELECT s.id_solicitud,s.estado_solicitud FROM public.solicitudes_contacto s
 JOIN lote l USING(id_producto) WHERE s.contexto='organico'
), vinculos AS (
 -- No usar id_conversacion como unión comercial. La sala puede ser mixta.
 SELECT count(DISTINCT n.id_negociacion) negociaciones,count(DISTINCT p.id_pedido) pedidos,
 count(DISTINCT r.id_reserva) reservas
 FROM consultas s JOIN private.negociaciones_comerciales n USING(id_solicitud)
 LEFT JOIN public.pedidos p ON p.id_negociacion=n.id_negociacion
 LEFT JOIN private.reservas_pedido r ON r.id_pedido=p.id_pedido
), foto AS (
 -- Detectar también efectos comerciales sin id_solicitud en este producto.
 SELECT (SELECT count(*) FROM lote) AS lotes,
 (SELECT count(*) FROM lote WHERE estado_publicacion IS DISTINCT FROM false) AS publicados,
 (SELECT count(*) FROM public.detalles_pedido JOIN lote USING(id_producto)) AS detalles,
 (SELECT count(*) FROM private.reservas_pedido JOIN lote USING(id_producto)) AS reservas,
 (SELECT count(*) FROM private.negociaciones_comerciales JOIN lote USING(id_producto)) AS negociaciones,
 (SELECT count(*) FROM public.movimientos_inventario JOIN lote USING(id_producto)) AS movimientos,
 (SELECT count(*) FROM private.ventas_externas v JOIN public.movimientos_inventario m ON m.id_movimiento=v.id_movimiento
   JOIN lote l ON l.id_producto=m.id_producto) AS ventas,
 (SELECT to_jsonb(l) FROM lote l) AS producto,
 (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id_movimiento) FROM public.movimientos_inventario m JOIN lote USING(id_producto)) AS libro
), prueba AS (
 SELECT f.*,encode(sha256(convert_to(to_jsonb(f)::text,'UTF8')),'hex') AS huella,
 (SELECT count(*) FROM consultas) AS total_consultas,
 (SELECT count(*) FROM consultas WHERE estado_solicitud='aceptada') AS aceptadas
 FROM foto f
)
SELECT CASE
 WHEN p.lotes<>1 THEN 'SIN_LOTE_ORGANICO_VALIDO'
 WHEN p.publicados+p.detalles+p.reservas+p.negociaciones+p.ventas+v.negociaciones+v.pedidos+v.reservas<>0 THEN 'DETENER'
 WHEN x.huella_anterior IS NULL AND p.total_consultas=0 THEN 'BASE_CAPTURADA'
 WHEN x.huella_anterior IS NULL THEN 'FALTA_BASE'
 WHEN x.huella_anterior<>p.huella THEN 'DETENER_CAMBIO_COMERCIAL'
 WHEN p.total_consultas=0 THEN 'SIN_CONSULTAS_NO_APROBADO'
 ELSE 'OK_SIN_EFECTO_COMERCIAL' END AS estado,
 p.huella,p.movimientos,p.total_consultas,p.aceptadas,p.publicados,p.detalles,p.ventas,
 p.negociaciones AS negociaciones_lote,p.reservas AS reservas_lote,to_jsonb(v) AS vinculados_a_consultas,
 (SELECT habilitada FROM private.org03_control WHERE id) AS org03,
 (SELECT habilitada FROM private.fase073_control WHERE id) AS fase073,
 (SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales) AS controles
FROM prueba p CROSS JOIN parametros x CROSS JOIN vinculos v;
ROLLBACK;
