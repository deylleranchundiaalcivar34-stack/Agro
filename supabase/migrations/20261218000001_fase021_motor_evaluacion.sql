-- FASE-02.1: Motor de evaluación comercial asistida (esquema privado y RPC de consulta).
-- Instalación pasiva: no crea reglas agrícolas, no activa Cron ni altera fases o inventario.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.categorias_agricolas') IS NULL
     OR pg_catalog.to_regclass('public.usuarios') IS NULL
     OR pg_catalog.to_regclass('public.tipos_usuario') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regclass('public.historial_fases_producto') IS NULL
     OR pg_catalog.to_regclass('public.movimientos_inventario') IS NULL
     OR pg_catalog.to_regclass('public.detalles_pedido') IS NULL
     OR pg_catalog.to_regclass('public.pedidos') IS NULL
     OR pg_catalog.to_regclass('private.reservas_pedido') IS NULL
     OR pg_catalog.to_regclass('private.negociaciones_comerciales') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)') IS NULL
     OR pg_catalog.to_regprocedure('private.ped01_comprometido(uuid,uuid)') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL THEN
    RAISE EXCEPTION 'FASE-02.1 requiere esquema base, HAB y PED-01 instalados.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Una versión rige hasta la siguiente en el mismo ámbito. Un producto tiene prioridad sobre su categoría.
CREATE TABLE private.fase021_reglas (
  id_regla bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_producto uuid REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  id_categoria integer REFERENCES public.categorias_agricolas(id_categoria) ON DELETE CASCADE,
  vigente_desde date NOT NULL CHECK (isfinite(vigente_desde)),
  dias_alternativos integer NOT NULL,
  dias_revision_organica integer NOT NULL,
  CHECK (num_nonnulls(id_producto, id_categoria) = 1),
  CHECK (dias_revision_organica > 0 AND dias_alternativos BETWEEN 0 AND dias_revision_organica),
  UNIQUE (id_producto, vigente_desde),
  UNIQUE (id_categoria, vigente_desde)
);

-- Evidencia física de cosecha real independiente de la fecha estimada.
CREATE TABLE private.fase021_cosechas (
  id_producto uuid PRIMARY KEY REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  confirmado_por uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  fecha_real_cosecha date NOT NULL CHECK (isfinite(fecha_real_cosecha)),
  confirmado_en timestamptz NOT NULL DEFAULT statement_timestamp() CHECK (isfinite(confirmado_en)),
  CHECK (fecha_real_cosecha <= (confirmado_en AT TIME ZONE 'America/Guayaquil')::date
         AND confirmado_en <= statement_timestamp())
);

-- Ningún cliente puede consultar o alterar directamente reglas o cosechas privadas.
ALTER TABLE private.fase021_reglas ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase021_cosechas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.fase021_reglas, private.fase021_cosechas
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.fase021_reglas_id_regla_seq
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Evaluador por lote con cursor determinista. Solo diagnostica candidatos; nunca muta datos comerciales.
CREATE FUNCTION private.fase021_evaluar(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $motor$
#variable_conflict use_column
BEGIN
  IF p_fecha IS NULL OR NOT isfinite(p_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Fecha o tamaño de lote inválido' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  -- El estado orgánico es terminal. Los ocultos sí entran para diagnosticar el bloqueo.
  WITH lote AS MATERIALIZED (
    SELECT p AS producto, p.id_producto, p.id_productor, p.id_categoria, p.id_fase_actual,
      p.estado_publicacion, p.fecha_estimada_cosecha::date AS estimada,
      p.unidad_medida::text AS unidad, p.cantidad_disponible AS cantidad,
      lower(btrim(f.nombre_fase)) AS fase, t.nombre_tipo AS rol
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    LEFT JOIN public.usuarios u ON u.id_usuario = p.id_productor
    LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE (p_productor IS NULL OR p.id_productor = p_productor)
      AND (p_despues IS NULL OR p.id_producto > p_despues)
      AND lower(btrim(f.nombre_fase)) IN ('preventa', 'venta directa', 'canales alternativos')
    ORDER BY p.id_producto LIMIT p_limite
  ), datos AS (
    SELECT l.*, h.id_historial, h.fecha_cambio, h.id_fase_nueva, h.empates,
      c.fecha_real_cosecha AS real_confirmada, c.confirmado_en, r.id_regla,
      CASE WHEN l.fase = 'venta directa' THEN r.dias_alternativos
           WHEN l.fase = 'canales alternativos' THEN r.dias_revision_organica END AS umbral,
      (m.ultimo).id_movimiento AS movimiento,
      CASE WHEN l.fase <> 'preventa' THEN private.agro_motivo_inventario(l.producto, l.fase, m.ultimo) END AS error_libro,
      libro.discontinuo, private.ped01_comprometido(l.id_producto) AS comprometido,
      pedidos.abierto, pedidos.sin_reserva, reservas.activa, reservas.anomala,
      EXISTS (SELECT FROM private.negociaciones_comerciales n
        WHERE n.id_producto = l.id_producto AND n.estado IN ('pendiente', 'aceptada')
        AND NOT EXISTS (SELECT FROM public.pedidos o WHERE o.id_negociacion = n.id_negociacion)) AS negociacion
    FROM lote l
    LEFT JOIN private.fase021_cosechas c ON c.id_producto = l.id_producto AND c.confirmado_por = l.id_productor
    LEFT JOIN LATERAL (
      SELECT v.* FROM private.fase021_reglas v
      WHERE l.fase <> 'preventa' AND v.vigente_desde <= p_fecha
        AND (v.id_producto = l.id_producto OR v.id_categoria = l.id_categoria)
      ORDER BY (v.id_producto IS NOT NULL) DESC, v.vigente_desde DESC LIMIT 1
    ) r ON true
    -- Un empate no permite identificar con seguridad el ciclo manual vigente.
    LEFT JOIN LATERAL (
      -- El historial remoto guarda fecha_transicion sin zona, con now() en UTC.
      SELECT a.id_historial, a.id_fase_nueva, a.fecha_transicion AT TIME ZONE 'UTC' AS fecha_cambio,
        count(*) OVER (PARTITION BY a.fecha_transicion) AS empates
      FROM public.historial_fases_producto a WHERE a.id_producto = l.id_producto
      ORDER BY a.fecha_transicion DESC NULLS FIRST, a.id_historial DESC LIMIT 1
    ) h ON true
    LEFT JOIN LATERAL (
      SELECT a AS ultimo FROM public.movimientos_inventario a
      WHERE a.id_producto = l.id_producto ORDER BY a.id_movimiento DESC LIMIT 1
    ) m ON true
    -- Conciliar también la cadena intermedia, sin restar la reserva al libre por segunda vez.
    CROSS JOIN LATERAL (
      SELECT bool_or(a.unidad_medida IS DISTINCT FROM l.unidad OR
        CASE WHEN a.previo IS NULL THEN a.tipo <> 'apertura'
             ELSE a.tipo = 'apertura' OR a.saldo_anterior IS DISTINCT FROM a.previo END) AS discontinuo
      FROM (SELECT b.*, lag(b.saldo_posterior) OVER (ORDER BY b.id_movimiento) AS previo
            FROM public.movimientos_inventario b WHERE b.id_producto = l.id_producto) a
    ) libro
    -- Los pedidos legados sin cierre inequívoco bloquean aunque no tengan reserva.
    CROSS JOIN LATERAL (
      SELECT bool_or(CASE WHEN o.id_negociacion IS NULL
        THEN lower(btrim(coalesce(o.estado_pedido, ''))) NOT IN
          ('entregado', 'entregada', 'completado', 'completada', 'cancelado', 'cancelada')
        ELSE coalesce(o.estado_pedido, '') NOT IN ('entregado', 'cancelado') END) AS abierto,
        bool_or(o.id_negociacion IS NOT NULL AND b.id_reserva IS NULL) AS sin_reserva
      FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING (id_pedido)
      LEFT JOIN private.reservas_pedido b ON b.id_detalle = d.id_detalle AND b.id_pedido = d.id_pedido
        AND b.id_producto = d.id_producto
      WHERE d.id_producto = l.id_producto
    ) pedidos
    CROSS JOIN LATERAL (
      SELECT bool_or(s.saldo > 0) AS activa,
        bool_or(s.saldo < 0 OR s.inicios <> 1 OR s.estado IS NULL OR s.sin_detalle
          OR (s.saldo = 0) IS DISTINCT FROM (s.estado IN ('entregado', 'cancelado'))) AS anomala
      FROM (
        SELECT o.estado_pedido AS estado, d.id_detalle IS NULL AS sin_detalle,
          private.ped01_comprometido(b.id_producto, b.id_reserva) AS saldo,
          (SELECT count(*) FROM public.movimientos_inventario a WHERE a.id_reserva = b.id_reserva
            AND a.id_producto = b.id_producto AND a.tipo = 'reserva') AS inicios
        FROM private.reservas_pedido b LEFT JOIN public.pedidos o USING (id_pedido)
        LEFT JOIN public.detalles_pedido d ON d.id_detalle = b.id_detalle AND d.id_producto = b.id_producto
          AND d.id_pedido = b.id_pedido
        WHERE b.id_producto = l.id_producto
      ) s
    ) reservas
  ), evaluacion AS (
    -- Cada bloqueo se conserva por separado. Las fechas son días civiles de Ecuador.
    SELECT d.*,
      CASE WHEN fase = 'preventa' THEN ((real_confirmada IS NOT NULL AND real_confirmada <= p_fecha) OR estimada <= p_fecha)
           WHEN isfinite(real_confirmada) THEN p_fecha - real_confirmada >= umbral END AS vencida,
      array_remove(ARRAY[
        CASE WHEN rol IS DISTINCT FROM 'producer' THEN 'titular_invalido' END,
        CASE WHEN estado_publicacion IS NOT TRUE THEN 'producto_oculto' END,
        CASE WHEN id_historial IS NULL THEN 'historial_ausente'
             WHEN fecha_cambio IS NULL OR NOT isfinite(fecha_cambio) OR fecha_cambio > statement_timestamp()
               OR (fecha_cambio AT TIME ZONE 'America/Guayaquil')::date > p_fecha
               OR empates <> 1 OR id_fase_nueva IS DISTINCT FROM id_fase_actual THEN 'historial_inconsistente' END,
        CASE WHEN fase = 'preventa' AND estimada IS NULL AND real_confirmada IS NULL THEN 'sin_fecha_estimada'
             WHEN fase = 'preventa' AND estimada IS NOT NULL AND NOT isfinite(estimada) THEN 'fechas_inconsistentes'
             WHEN fase <> 'preventa' AND real_confirmada IS NULL THEN 'sin_cosecha_confirmada'
             WHEN real_confirmada > p_fecha OR (confirmado_en AT TIME ZONE 'America/Guayaquil')::date > p_fecha
               THEN 'fechas_inconsistentes' END,
        CASE WHEN fase <> 'preventa' AND id_regla IS NULL THEN 'sin_regla_vigente' END,
        CASE WHEN unidad IS NULL OR unidad NOT IN ('kg', 'lb', 'unidad')
          OR cantidad IS NULL OR cantidad NOT BETWEEN 0 AND 99999999.99
          OR cantidad <> round(cantidad, 2) OR (unidad = 'unidad' AND cantidad <> trunc(cantidad))
          THEN 'cantidad_o_unidad_invalida'
          WHEN cantidad = 0 THEN 'sin_stock' END,
        CASE WHEN fase = 'preventa' AND movimiento IS NOT NULL THEN 'preventa_con_libro'
             WHEN discontinuo THEN 'libro_discontinuo' ELSE error_libro END,
        CASE WHEN abierto THEN 'pedido_abierto' END,
        CASE WHEN activa OR comprometido > 0 THEN 'reserva_abierta' END,
        CASE WHEN sin_reserva OR anomala OR comprometido < 0 OR comprometido + cantidad > 99999999.99
             THEN 'compromisos_inconsistentes' END,
        CASE WHEN negociacion THEN 'negociacion_pendiente' END
      ], NULL) AS motivos
    FROM datos d
  ), decision AS (
    SELECT e.*, cardinality(motivos) = 0 AND vencida IS TRUE AS proponer FROM evaluacion e
  )
  -- Una única fase siguiente. Toda sugerencia requiere revisión humana.
  SELECT d.id_producto, d.id_productor, d.fase,
    CASE WHEN proponer THEN CASE fase WHEN 'preventa' THEN 'venta directa'
      WHEN 'venta directa' THEN 'canales alternativos' ELSE 'aprovechamiento orgánico' END END,
    proponer, CASE WHEN cardinality(motivos) > 0 THEN 'bloqueado'
      WHEN NOT proponer THEN 'antes_del_umbral'
      WHEN fase = 'preventa' AND real_confirmada IS NOT NULL THEN 'cosecha_real_confirmada'
      WHEN fase = 'preventa' THEN 'confirmar_cosecha_estimada'
      WHEN fase = 'venta directa' THEN 'periodo_venta_directa_cumplido'
      ELSE 'revision_organica_manual' END,
    p_fecha, CASE WHEN fase <> 'preventa' AND error_libro IS NULL AND NOT coalesce(discontinuo, false)
      AND NOT ('cantidad_o_unidad_invalida' = ANY(motivos)) THEN cantidad END,
    CASE WHEN fase = 'preventa' THEN cantidad END, unidad, comprometido, motivos,
    estimada, real_confirmada, d.id_regla, umbral, d.id_historial, movimiento::bigint
  FROM decision d ORDER BY d.id_producto;
END;
$motor$;

REVOKE ALL ON FUNCTION private.fase021_evaluar(date, uuid, uuid, integer)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- La RPC pública fija el titular y la fecha. El cursor nunca amplía el ámbito de lectura.
CREATE FUNCTION public.agro_evaluar_mis_fases(p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  titular uuid := auth.uid();
  hoy date := (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
BEGIN
  IF titular IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere un productor autenticado' USING ERRCODE = '42501';
  END IF;
  RETURN (SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.id_producto), '[]'::jsonb)
          FROM private.fase021_evaluar(hoy, titular, p_despues, p_limite) e);
END;
$rpc$;

REVOKE ALL ON FUNCTION public.agro_evaluar_mis_fases(uuid, integer)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_evaluar_mis_fases(uuid, integer) TO authenticated;

COMMIT;
