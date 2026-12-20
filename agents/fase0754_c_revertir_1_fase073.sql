-- FASE-07.5.4.C — NIVEL 2 (Paso 3/3): Reversión estructural segura de FASE-07.3 (20261219000001).
-- Ejecutar SOLO después de revertir ORG-04 y ORG-03.
-- Protección estricta contra pérdida de datos:
--   * Si existen agrupaciones de tipos, clasificaciones, reglas por tipo (id_tipo) o recibos,
--     ABORTA para no borrar configuraciones nuevas; usar Nivel 1 (desactivar).
--   * Conserva intactas las reglas previas (incluida id_regla = 1 120/60), propuestas,
--     cosechas, inventario, reservas abiertas, pedidos y trabajos Cron.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  reglas_tipo bigint := 0;
  tipos_creados bigint := 0;
  clasifs bigint := 0;
  recibos bigint := 0;
BEGIN
  IF pg_catalog.to_regclass('private.org03_lotes') IS NOT NULL THEN
    RAISE EXCEPTION 'Debe revertirse primero ORG-03 antes de revertir FASE-07.3.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('private.fase021_reglas') IS NOT NULL AND EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = pg_catalog.to_regclass('private.fase021_reglas')
      AND a.attname = 'id_tipo' AND NOT a.attisdropped
  ) THEN
    EXECUTE 'SELECT count(*) FROM private.fase021_reglas WHERE id_tipo IS NOT NULL' INTO reglas_tipo;
  END IF;

  IF pg_catalog.to_regclass('private.fase073_mapa') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM private.fase073_mapa' INTO tipos_creados;
  END IF;
  IF pg_catalog.to_regclass('private.fase073_clasificacion') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM private.fase073_clasificacion' INTO clasifs;
  END IF;
  IF pg_catalog.to_regclass('private.fase073_recibos') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM private.fase073_recibos' INTO recibos;
  END IF;

  IF reglas_tipo > 0 OR tipos_creados > 0 OR clasifs > 0 OR recibos > 0 THEN
    RAISE EXCEPTION
      'Reversión estructural FASE-07.3 bloqueada (reglas_tipo=%, tipos=%, clasifs=%, recibos=%). Usar fase0754_c_desactivar_funcionalidad.sql para volver al motor legado sin borrar configuraciones.',
      reglas_tipo, tipos_creados, clasifs, recibos
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- 1. Restaurar private.fase021_evaluar directamente al motor FASE-02.1 original (20261218000001).
CREATE OR REPLACE FUNCTION private.fase021_evaluar(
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

-- 2. Retirar triggers y funciones propios de FASE-07.3.
DROP TRIGGER IF EXISTS fase073_edicion ON public.productos;
DROP TRIGGER IF EXISTS fase073_catalogo ON public.productos_referencia;
DROP TRIGGER IF EXISTS fase073_espera ON private.fase023_propuestas;
DROP TRIGGER IF EXISTS fase073_vinculo ON private.fase023_propuestas;
DROP TRIGGER IF EXISTS fase073_version ON private.fase021_reglas;
DROP TRIGGER IF EXISTS fase073_control_auditoria ON private.fase073_control;
DROP TRIGGER IF EXISTS fase073_tipo ON private.fase073_mapa;
DROP TRIGGER IF EXISTS fase073_asignacion ON private.fase073_clasificacion;

DROP FUNCTION IF EXISTS public.agro_admin_agrupar_referencia(uuid, bigint, bigint, boolean, bigint);
DROP FUNCTION IF EXISTS public.agro_clasificar_publicacion(uuid, uuid, bigint, bigint);
DROP FUNCTION IF EXISTS public.agro_listar_tipos_agricolas(integer);
DROP FUNCTION IF EXISTS public.agro_admin_configurar_periodos_tipo(uuid, bigint, date, integer, integer, bigint, boolean);
DROP FUNCTION IF EXISTS public.agro_admin_listar_periodos_tipo(bigint);
DROP FUNCTION IF EXISTS public.agro_consultar_periodo_publicacion(uuid);

DROP FUNCTION IF EXISTS private.fase073_espera();
DROP FUNCTION IF EXISTS private.fase073_evaluar_nuevo(date, uuid, uuid, integer);
DROP FUNCTION IF EXISTS private.fase073_evaluar_legado(date, uuid, uuid, integer);
DROP FUNCTION IF EXISTS private.fase073_reloj(public.productos, date);
DROP FUNCTION IF EXISTS private.fase073_recibo(uuid, jsonb);
DROP FUNCTION IF EXISTS private.fase073_requerir_activa();
DROP FUNCTION IF EXISTS private.fase073_coherencia();
DROP FUNCTION IF EXISTS private.fase073_auditar();

-- 3. Restaurar restricción original de ámbito en private.fase021_reglas (conservando id_regla = 1).
ALTER TABLE private.fase021_reglas
  DROP CONSTRAINT IF EXISTS fase073_ambito,
  DROP CONSTRAINT IF EXISTS fase021_reglas_id_tipo_vigente_desde_key,
  DROP COLUMN IF EXISTS id_tipo;

DO $reglas$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'private.fase021_reglas'::regclass
      AND contype = 'c'
      AND pg_catalog.pg_get_constraintdef(oid) LIKE '%num_nonnulls(id_producto, id_categoria)%'
  ) THEN
    ALTER TABLE private.fase021_reglas
      ADD CONSTRAINT fase021_reglas_check CHECK (num_nonnulls(id_producto, id_categoria) = 1);
  END IF;
END;
$reglas$;

-- 4. Retirar tablas y secuencia propias de FASE-07.3 (sin tocar fase021_reglas ni fase023_propuestas).
DROP TABLE IF EXISTS private.fase073_historia;
DROP TABLE IF EXISTS private.fase073_recibos;
DROP TABLE IF EXISTS private.fase073_clasificacion;
DROP TABLE IF EXISTS private.fase073_mapa;
DROP TABLE IF EXISTS private.fase073_control;
DROP SEQUENCE IF EXISTS private.fase073_historia_evento_seq;

COMMIT;
