-- ETAPA 2: revisión comercial por publicación; no predice deterioro ni caducidad.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $$ BEGIN
  IF to_regprocedure('private.fase073_reloj(public.productos,date)') IS NULL THEN
    RAISE EXCEPTION 'Se requiere FASE-07.3';
  END IF;
  IF (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere el reloj independiente FASE-07.3 activo para conservar los plazos actuales'
      USING ERRCODE = '55000';
  END IF;
END $$;

-- Serializar el corte con altas, clasificaciones y cambios administrativos.
LOCK TABLE public.productos IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE private.fase073_clasificacion IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE private.fase021_reglas IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE public.productos ADD COLUMN referencia_plazo_comercial bigint
  REFERENCES public.productos_referencia(id);
GRANT INSERT (referencia_plazo_comercial) ON public.productos TO authenticated;

CREATE TABLE private.comercial_plazos_publicacion (
  producto uuid PRIMARY KEY REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  regla bigint REFERENCES private.fase021_reglas(id_regla) ON DELETE RESTRICT,
  origen text NOT NULL CHECK (origen IN ('publicacion','tipo','categoria','sin_regla')),
  vigente_desde date,
  dias_directa integer,
  dias_alternativos integer,
  fijado_en timestamptz NOT NULL DEFAULT statement_timestamp(),
  CHECK ((regla IS NULL AND dias_directa IS NULL AND dias_alternativos IS NULL)
    OR (regla IS NOT NULL AND dias_directa >= 0 AND dias_alternativos >= 0))
);
ALTER TABLE private.comercial_plazos_publicacion ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.comercial_plazos_publicacion
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

CREATE FUNCTION private.comercial_seleccionar_regla(p_producto uuid, p_categoria integer, p_referencia bigint)
RETURNS SETOF private.fase021_reglas LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT r.* FROM private.fase021_reglas r
  LEFT JOIN private.fase073_mapa m ON m.referencia = p_referencia
  WHERE r.vigente_desde <= (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date
    AND (r.id_producto = p_producto OR r.id_tipo = m.tipo OR r.id_categoria = p_categoria)
  ORDER BY (r.id_producto IS NOT NULL) DESC, (r.id_tipo IS NOT NULL) DESC,
    r.vigente_desde DESC LIMIT 1
$$;

-- Capturar ANTES de crear nuevas versiones, conservando IDs de propuestas históricas.
INSERT INTO private.comercial_plazos_publicacion
  (producto, regla, origen, vigente_desde, dias_directa, dias_alternativos)
SELECT p.id_producto, r.id_regla,
  CASE WHEN r.id_producto IS NOT NULL THEN 'publicacion'
    WHEN r.id_tipo IS NOT NULL THEN 'tipo' WHEN r.id_categoria IS NOT NULL THEN 'categoria'
    ELSE 'sin_regla' END,
  r.vigente_desde, r.dias_alternativos, r.dias_revision_organica - r.dias_alternativos
FROM public.productos p
LEFT JOIN private.fase073_clasificacion c ON c.producto = p.id_producto
LEFT JOIN LATERAL private.comercial_seleccionar_regla(p.id_producto,p.id_categoria,c.referencia) r ON true;

-- Una versión usada es inmutable; las RPC administrativas permiten agregar otra vigencia.
CREATE FUNCTION private.comercial_proteger_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM private.comercial_plazos_publicacion WHERE regla = OLD.id_regla) THEN
    RAISE EXCEPTION 'Regla asignada a publicaciones: crea una nueva versión con otra vigencia'
      USING ERRCODE = '55000', DETAIL = 'PLAZO_COMERCIAL_FIJADO';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comercial_proteger_version BEFORE UPDATE OR DELETE ON private.fase021_reglas
  FOR EACH ROW EXECUTE FUNCTION private.comercial_proteger_version();

-- Nuevas versiones por categoría. Una configuración administrativa del día prevalece.
INSERT INTO private.fase021_reglas (id_categoria,vigente_desde,dias_alternativos,dias_revision_organica)
SELECT id_categoria, (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date, 15, 22
FROM public.categorias_agricolas
ON CONFLICT (id_categoria,vigente_desde) DO NOTHING;

CREATE FUNCTION private.comercial_validar_referencia(p_categoria integer, p_referencia bigint)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = '' AS $$
BEGIN
  IF p_referencia IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM private.fase073_mapa m JOIN private.fase073_mapa t ON t.referencia = m.tipo
    JOIN public.productos_referencia r ON r.id = m.referencia
    JOIN public.productos_referencia c ON c.id = t.referencia
    WHERE m.referencia = p_referencia AND m.habilitada AND t.habilitada
      AND r.estado = 'aprobado' AND c.estado = 'aprobado'
      AND r.id_categoria = p_categoria AND c.id_categoria = p_categoria
  ) THEN
    RAISE EXCEPTION 'Referencia comercial incompatible con la categoría' USING ERRCODE = '23514';
  END IF;
END $$;

CREATE FUNCTION private.comercial_fijar_plazos()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r private.fase021_reglas%ROWTYPE;
BEGIN
  PERFORM private.comercial_validar_referencia(NEW.id_categoria,NEW.referencia_plazo_comercial);
  -- El bloqueo comparte el orden con las RPC administrativas antes de seleccionar la versión.
  PERFORM 1 FROM public.categorias_agricolas WHERE id_categoria = NEW.id_categoria FOR SHARE;
  SELECT * INTO r FROM private.comercial_seleccionar_regla(
    NEW.id_producto,NEW.id_categoria,NEW.referencia_plazo_comercial);
  IF r.id_regla IS NOT NULL THEN
    PERFORM 1 FROM private.fase021_reglas WHERE id_regla = r.id_regla FOR SHARE;
  END IF;
  INSERT INTO private.comercial_plazos_publicacion
    (producto,regla,origen,vigente_desde,dias_directa,dias_alternativos)
  VALUES (NEW.id_producto,r.id_regla,
    CASE WHEN r.id_producto IS NOT NULL THEN 'publicacion' WHEN r.id_tipo IS NOT NULL THEN 'tipo'
      WHEN r.id_categoria IS NOT NULL THEN 'categoria' ELSE 'sin_regla' END,
    r.vigente_desde,r.dias_alternativos,r.dias_revision_organica-r.dias_alternativos);
  RETURN NEW;
END $$;
CREATE TRIGGER comercial_fijar_plazos AFTER INSERT ON public.productos
  FOR EACH ROW EXECUTE FUNCTION private.comercial_fijar_plazos();

CREATE FUNCTION public.agro_previsualizar_plazo_comercial(p_categoria integer, p_referencia bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE r private.fase021_reglas%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Solo productor' USING ERRCODE = '42501';
  END IF;
  IF p_categoria IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.categorias_agricolas WHERE id_categoria = p_categoria
  ) THEN RAISE EXCEPTION 'Categoría inválida' USING ERRCODE = '22023'; END IF;
  PERFORM private.comercial_validar_referencia(p_categoria,p_referencia);
  SELECT * INTO r FROM private.comercial_seleccionar_regla(NULL,p_categoria,p_referencia);
  RETURN jsonb_build_object('dias_venta_directa',r.dias_alternativos,
    'dias_canales_alternativos',r.dias_revision_organica-r.dias_alternativos,
    'hoy',(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date);
END $$;

REVOKE ALL ON FUNCTION private.comercial_seleccionar_regla(uuid,integer,bigint),
  private.comercial_validar_referencia(integer,bigint), private.comercial_fijar_plazos(),
  private.comercial_proteger_version(), public.agro_previsualizar_plazo_comercial(integer,bigint)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_previsualizar_plazo_comercial(integer,bigint) TO authenticated;

-- Los reemplazos siguientes conservan el reloj, los bloqueos y los contratos del motor.

CREATE OR REPLACE FUNCTION private.fase073_reloj(p public.productos, d date)
RETURNS TABLE (
  fase text, id_historial uuid, ingreso date, error_historial text,
  referencia bigint, tipo bigint, revision bigint, id_regla bigint,
  origen text, vigente_desde date, duracion integer
) LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH eventos AS (
    SELECT h.id_historial, h.id_fase_nueva,
      CASE WHEN pg_catalog.pg_typeof(h.fecha_transicion) = 'timestamp without time zone'::regtype
        THEN h.fecha_transicion::timestamp AT TIME ZONE 'UTC'
        ELSE h.fecha_transicion::timestamptz END AS instante,
      pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS destino,
      lag(pg_catalog.lower(pg_catalog.btrim(f.nombre_fase))) OVER w AS anterior,
      count(*) OVER (PARTITION BY h.fecha_transicion) AS iguales
    FROM public.historial_fases_producto h
    LEFT JOIN public.fases_comercializacion f ON f.id_fase = h.id_fase_nueva
    WHERE h.id_producto = p.id_producto
    WINDOW w AS (ORDER BY h.fecha_transicion, h.id_historial)
  ), ultimo AS (
    SELECT e.*, bool_or(
      iguales > 1 OR instante IS NULL OR NOT isfinite(instante) OR destino IS NULL
      OR (anterior IS NOT NULL AND (anterior, destino) NOT IN (
        ('preventa', 'venta directa'),
        ('venta directa', 'canales alternativos'),
        ('canales alternativos', 'aprovechamiento orgánico')
      ))
    ) OVER () AS inconsistente
    FROM eventos e ORDER BY instante DESC NULLS FIRST, id_historial DESC LIMIT 1
  ), base AS (
    SELECT pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase, h.id_historial,
      (h.instante AT TIME ZONE 'America/Guayaquil')::date AS fecha,
      CASE WHEN h.id_historial IS NULL THEN 'historial_ausente'
        WHEN h.inconsistente OR h.instante > pg_catalog.statement_timestamp()
          OR h.id_fase_nueva IS DISTINCT FROM p.id_fase_actual
          OR (h.instante AT TIME ZONE 'America/Guayaquil')::date > d
        THEN 'historial_inconsistente' END AS error,
      x.referencia, m.tipo, COALESCE(x.revision, 0) AS revision
    FROM public.fases_comercializacion f
    LEFT JOIN ultimo h ON true
    LEFT JOIN private.fase073_clasificacion x ON x.producto = p.id_producto
    LEFT JOIN private.fase073_mapa m ON m.referencia = x.referencia
    WHERE f.id_fase = p.id_fase_actual
  )
  SELECT b.fase, b.id_historial,
    CASE WHEN b.error IS NULL THEN b.fecha END,
    b.error, b.referencia, b.tipo, b.revision, r.id_regla,
    CASE WHEN b.fase NOT IN ('venta directa', 'canales alternativos') THEN 'no_aplica'
      WHEN r.id_producto IS NOT NULL THEN 'publicacion'
      WHEN r.id_tipo IS NOT NULL THEN 'tipo'
      WHEN r.id_categoria IS NOT NULL THEN 'categoria'
      ELSE 'sin_regla' END,
    r.vigente_desde,
    CASE b.fase WHEN 'venta directa' THEN r.dias_alternativos
      WHEN 'canales alternativos' THEN r.dias_revision_organica - r.dias_alternativos END
  FROM base b
  LEFT JOIN private.comercial_plazos_publicacion fijo ON fijo.producto = p.id_producto
  LEFT JOIN private.fase021_reglas r ON r.id_regla = fijo.regla
    AND b.fase IN ('venta directa', 'canales alternativos')
$$;

-- También fijar la regla al volver al evaluador legado, conservando su cálculo original.
CREATE OR REPLACE FUNCTION private.fase073_evaluar_legado(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $legado$
#variable_conflict use_column
BEGIN
  IF p_fecha IS NULL OR NOT isfinite(p_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Fecha o tamaño de lote inválido' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  WITH lote AS MATERIALIZED (
    SELECT p AS producto, p.id_producto, p.id_productor, p.id_categoria, p.id_fase_actual,
      p.estado_publicacion, p.fecha_estimada_cosecha::date AS estimada,
      p.unidad_medida::text AS unidad, p.cantidad_disponible AS cantidad,
      pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase, t.nombre_tipo AS rol
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    LEFT JOIN public.usuarios u ON u.id_usuario = p.id_productor
    LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE (p_productor IS NULL OR p.id_productor = p_productor)
      AND (p_despues IS NULL OR p.id_producto > p_despues)
      AND pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) IN ('preventa', 'venta directa', 'canales alternativos')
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
      EXISTS (SELECT 1 FROM private.negociaciones_comerciales n
        WHERE n.id_producto = l.id_producto AND n.estado IN ('pendiente', 'aceptada')
        AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.id_negociacion = n.id_negociacion)) AS negociacion
    FROM lote l
    LEFT JOIN private.fase021_cosechas c ON c.id_producto = l.id_producto AND c.confirmado_por = l.id_productor
    LEFT JOIN private.comercial_plazos_publicacion fijo ON fijo.producto = l.id_producto
    LEFT JOIN private.fase021_reglas r ON r.id_regla = fijo.regla AND l.fase <> 'preventa'
    LEFT JOIN LATERAL (
      SELECT a.id_historial, a.id_fase_nueva, a.fecha_transicion AT TIME ZONE 'UTC' AS fecha_cambio,
        count(*) OVER (PARTITION BY a.fecha_transicion) AS empates
      FROM public.historial_fases_producto a WHERE a.id_producto = l.id_producto
      ORDER BY a.fecha_transicion DESC NULLS FIRST, a.id_historial DESC LIMIT 1
    ) h ON true
    LEFT JOIN LATERAL (
      SELECT a AS ultimo FROM public.movimientos_inventario a
      WHERE a.id_producto = l.id_producto ORDER BY a.id_movimiento DESC LIMIT 1
    ) m ON true
    CROSS JOIN LATERAL (
      SELECT bool_or(a.unidad_medida IS DISTINCT FROM l.unidad OR
        CASE WHEN a.previo IS NULL THEN a.tipo <> 'apertura'
             ELSE a.tipo = 'apertura' OR a.saldo_anterior IS DISTINCT FROM a.previo END) AS discontinuo
      FROM (SELECT b.*, lag(b.saldo_posterior) OVER (ORDER BY b.id_movimiento) AS previo
            FROM public.movimientos_inventario b WHERE b.id_producto = l.id_producto) a
    ) libro
    CROSS JOIN LATERAL (
      SELECT bool_or(CASE WHEN o.id_negociacion IS NULL
        THEN pg_catalog.lower(pg_catalog.btrim(COALESCE(o.estado_pedido, ''))) NOT IN
          ('entregado', 'entregada', 'completado', 'completada', 'cancelado', 'cancelada')
        ELSE COALESCE(o.estado_pedido, '') NOT IN ('entregado', 'cancelado') END) AS abierto,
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
    SELECT d.*,
      CASE WHEN fase = 'preventa' THEN ((real_confirmada IS NOT NULL AND real_confirmada <= p_fecha) OR estimada <= p_fecha)
           WHEN isfinite(real_confirmada) THEN p_fecha - real_confirmada >= umbral END AS vencida,
      pg_catalog.array_remove(ARRAY[
        CASE WHEN rol IS DISTINCT FROM 'producer' THEN 'titular_invalido' END,
        CASE WHEN estado_publicacion IS NOT TRUE THEN 'producto_oculto' END,
        CASE WHEN id_historial IS NULL THEN 'historial_ausente'
             WHEN fecha_cambio IS NULL OR NOT isfinite(fecha_cambio) OR fecha_cambio > pg_catalog.statement_timestamp()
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
          OR cantidad <> pg_catalog.round(cantidad, 2) OR (unidad = 'unidad' AND cantidad <> pg_catalog.trunc(cantidad))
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
    SELECT e.*, pg_catalog.cardinality(motivos) = 0 AND vencida IS TRUE AS proponer FROM evaluacion e
  )
  SELECT d.id_producto, d.id_productor, d.fase,
    CASE WHEN proponer THEN CASE fase WHEN 'preventa' THEN 'venta directa'
      WHEN 'venta directa' THEN 'canales alternativos' ELSE 'aprovechamiento orgánico' END END,
    proponer, CASE WHEN pg_catalog.cardinality(motivos) > 0 THEN 'bloqueado'
      WHEN NOT proponer THEN 'antes_del_umbral'
      WHEN fase = 'preventa' AND real_confirmada IS NOT NULL THEN 'cosecha_real_confirmada'
      WHEN fase = 'preventa' THEN 'confirmar_cosecha_estimada'
      WHEN fase = 'venta directa' THEN 'periodo_venta_directa_cumplido'
      ELSE 'revision_organica_manual' END,
    p_fecha, CASE WHEN fase <> 'preventa' AND error_libro IS NULL AND NOT COALESCE(discontinuo, false)
      AND NOT ('cantidad_o_unidad_invalida' = ANY(motivos)) THEN cantidad END,
    CASE WHEN fase = 'preventa' THEN cantidad END, unidad, comprometido, motivos,
    estimada, real_confirmada, d.id_regla, umbral, d.id_historial, movimiento::bigint
  FROM decision d ORDER BY d.id_producto;
END;
$legado$;

COMMIT;
