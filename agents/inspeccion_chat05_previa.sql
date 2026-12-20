-- Ejecutar manualmente antes del corte. Los posibles titulares son indicios.
BEGIN READ ONLY;

WITH origen AS (
  SELECT c.id_chat AS id, 'chat'::text AS tipo, c.id_producto, c.id_comprador,
    c.fecha_inicio AS fecha, c.id_chat
  FROM public.chats_negociacion c
  UNION ALL
  SELECT s.id_solicitud, 'solicitud', s.id_producto, s.id_comprador,
    s.created_at, s.id_chat
  FROM public.solicitudes_contacto s
)
SELECT o.tipo, o.id, o.id_producto, o.fecha, o.id_comprador, p.id_productor AS titular_actual,
  pistas.otros_participantes,
  CASE
    WHEN p.id_productor IS NULL OR o.id_comprador IS NULL OR o.id_comprador = p.id_productor
      THEN 'INCONSISTENTE'
    WHEN s.id_solicitud IS NOT NULL AND (
      (s.estado_solicitud = 'aceptada') IS DISTINCT FROM (s.id_chat IS NOT NULL)
      OR (s.id_chat IS NOT NULL AND (c.id_producto IS DISTINCT FROM s.id_producto
        OR c.id_comprador IS DISTINCT FROM s.id_comprador))) THEN 'VINCULO_INCONSISTENTE'
    WHEN EXISTS (SELECT 1 FROM unnest(pistas.otros_participantes) u
                 WHERE u IS DISTINCT FROM p.id_productor) THEN 'POSIBLE_REASIGNACION_O_TERCERO'
    ELSE 'PENDIENTE_EVIDENCIA_DE_TITULARIDAD'
  END AS revision
FROM origen o
LEFT JOIN public.productos p ON p.id_producto = o.id_producto
LEFT JOIN public.chats_negociacion c ON c.id_chat = o.id_chat
LEFT JOIN public.solicitudes_contacto s ON o.tipo = 'solicitud' AND s.id_solicitud = o.id
CROSS JOIN LATERAL (
  SELECT array_agg(DISTINCT usuario) AS otros_participantes FROM (
    SELECT m.id_remitente AS usuario FROM public.mensajes m WHERE m.id_chat = o.id_chat
    UNION ALL
    SELECT l.id_usuario FROM public.chats_lecturas l WHERE l.id_chat = o.id_chat
    UNION ALL
    SELECT a.id_usuario_receptor FROM public.alertas_notificaciones a
    WHERE o.tipo = 'solicitud' AND a.referencia_tipo = 'solicitud_contacto' AND a.referencia_id = o.id
  ) evidencia WHERE usuario IS DISTINCT FROM o.id_comprador
) pistas
ORDER BY o.fecha, o.tipo, o.id;

SELECT (SELECT count(*) FROM public.chats_negociacion) AS hilos,
       (SELECT count(*) FROM public.mensajes) AS mensajes,
       (SELECT count(*) FROM public.chats_lecturas) AS lecturas,
       (SELECT count(*) FROM public.solicitudes_contacto) AS solicitudes;
ROLLBACK;
