-- FASE-07.6 — Inspección de solo lectura para confirmar la respuesta JSON real
-- de public.agro_consultar_periodo_publicacion sobre el lote con reserva abierta
-- (Cebada, disponible = 3, comprometido = 4) y el tipo real de id_historial.
-- No modifica datos ni expone PII.

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;

WITH objetivo AS (
  SELECT
    p.id_producto,
    p.id_productor,
    p.id_categoria,
    p.cantidad_disponible,
    private.ped01_comprometido(p.id_producto) AS reservado_actual
  FROM public.productos p
  WHERE private.ped01_comprometido(p.id_producto) > 0
  ORDER BY p.id_producto
  LIMIT 1
),
simulacion_rpc AS MATERIALIZED (
  -- Simular rol authenticated + sub del productor titular dentro de esta transacción READ ONLY.
  SELECT
    o.id_producto,
    o.cantidad_disponible,
    o.reservado_actual,
    (SELECT count(*) FROM public.historial_fases_producto h WHERE h.id_producto = o.id_producto) AS eventos_historial,
    set_config('request.jwt.claims', jsonb_build_object('sub', o.id_productor::text, 'role', 'authenticated')::text, true) AS _claims_set
  FROM objetivo o
),
llamada AS MATERIALIZED (
  SELECT
    s.id_producto,
    s.cantidad_disponible,
    s.reservado_actual,
    s.eventos_historial,
    public.agro_consultar_periodo_publicacion(s.id_producto) AS payload_sin_pii
  FROM simulacion_rpc s
),
tipos AS (
  SELECT
    l.*,
    (
      SELECT pg_catalog.jsonb_object_agg(k, jsonb_typeof(v))
      FROM jsonb_each(l.payload_sin_pii) AS kv(k, v)
    ) AS tipos_json
  FROM tipos l
),
universo AS (
  SELECT
    count(*) AS total_productos,
    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM public.historial_fases_producto h WHERE h.id_producto = p.id_producto)) AS productos_con_id_historial_uuid
  FROM public.productos p
)
SELECT
  '01_producto_reserva_abierta' AS seccion,
  jsonb_build_object(
    'id_producto', l.id_producto,
    'disponible', l.cantidad_disponible,
    'reservado', l.reservado_actual,
    'eventos_historial', l.eventos_historial,
    'id_historial_tipo_json', l.tipos_json->>'id_historial',
    'tipos_json_completos', l.tipos_json,
    'bloqueos', l.payload_sin_pii->'bloqueos',
    'origen', l.payload_sin_pii->'origen',
    'duracion', l.payload_sin_pii->'duracion',
    'dias_en_fase', l.payload_sin_pii->'dias_en_fase',
    'dias_restantes', l.payload_sin_pii->'dias_restantes',
    'error_historial', l.payload_sin_pii->'error_historial',
    'es_candidato', l.payload_sin_pii->'es_candidato'
  ) AS detalle
FROM tipos l
UNION ALL
SELECT
  '02_alcance_productos',
  to_jsonb(u)
FROM universo u
ORDER BY 1;

ROLLBACK;
