-- FASE-02.3. Propuestas persistentes de cambio de fase y aprobación asistida.
-- Migración formal FASE-02.3 sobre FASE-02.1 y FASE-02.2; conserva controles comerciales.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

-- Exige los componentes base de FASE-02.1, FASE-02.2 y las tres RPC de transición.
DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase021_reglas') IS NULL
     OR pg_catalog.to_regclass('private.fase021_cosechas') IS NULL
     OR pg_catalog.to_regclass('private.fase022_operaciones') IS NULL
     OR pg_catalog.to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_confirmar_cosecha(uuid,date,uuid,integer,text)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)') IS NULL
     OR pg_catalog.to_regprocedure('agro_direct_sale_private.jwt_user_id()') IS NULL THEN
    RAISE EXCEPTION 'FASE-02.3 requiere FASE-02.1, FASE-02.2 y las RPC de transición instaladas.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Propuestas persistentes de cambio de fase. A lo sumo una propuesta activa por producto.
CREATE TABLE private.fase023_propuestas (
  id_propuesta uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  id_productor uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  id_fase_origen integer NOT NULL REFERENCES public.fases_comercializacion(id_fase),
  fase_origen text NOT NULL CHECK (fase_origen IN ('preventa','venta directa','canales alternativos')),
  id_fase_destino integer NOT NULL REFERENCES public.fases_comercializacion(id_fase),
  fase_destino text NOT NULL CHECK (fase_destino IN ('venta directa','canales alternativos','aprovechamiento orgánico')),
  motivo text NOT NULL,
  id_regla bigint REFERENCES private.fase021_reglas(id_regla) ON DELETE SET NULL,
  dias_umbral integer,
  fecha_evaluacion date NOT NULL CHECK (isfinite(fecha_evaluacion)),
  fecha_estimada_cosecha date,
  fecha_real_cosecha date,
  revision_cosecha integer NOT NULL DEFAULT 0 CHECK (revision_cosecha >= 0),
  id_historial_origen uuid NOT NULL,
  id_movimiento_origen bigint,
  stock_evaluado numeric,
  cantidad_estimada_evaluada numeric,
  unidad_medida text,
  huella_condiciones text NOT NULL,
  generada_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  generada_por text NOT NULL DEFAULT 'evaluador',
  estado text NOT NULL CHECK (estado IN ('pendiente','pospuesta','aceptada','rechazada','obsoleta')),
  proxima_evaluacion_en date CHECK (proxima_evaluacion_en IS NULL OR isfinite(proxima_evaluacion_en)),
  pospuesta_por uuid REFERENCES public.usuarios(id_usuario),
  pospuesta_en timestamptz,
  veces_pospuesta integer NOT NULL DEFAULT 0 CHECK (veces_pospuesta >= 0),
  resuelta_por uuid REFERENCES public.usuarios(id_usuario),
  resuelta_en timestamptz,
  motivo_resolucion text CHECK (motivo_resolucion IS NULL OR pg_catalog.char_length(motivo_resolucion) <= 500),
  motivo_invalidacion text,
  datos_resolucion jsonb,
  resultado_transicion jsonb,
  actualizada_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  CHECK (
    (fase_origen = 'preventa' AND fase_destino = 'venta directa')
    OR (fase_origen = 'venta directa' AND fase_destino = 'canales alternativos')
    OR (fase_origen = 'canales alternativos' AND fase_destino = 'aprovechamiento orgánico')
  ),
  CHECK (
    (estado IN ('pendiente','pospuesta') AND resuelta_en IS NULL)
    OR (estado IN ('aceptada','rechazada','obsoleta') AND resuelta_en IS NOT NULL)
  ),
  CHECK (estado <> 'pospuesta' OR proxima_evaluacion_en IS NOT NULL)
);

CREATE UNIQUE INDEX fase023_propuesta_activa_unica
  ON private.fase023_propuestas (id_producto)
  WHERE estado IN ('pendiente','pospuesta');

CREATE INDEX fase023_propuestas_productor_estado_idx
  ON private.fase023_propuestas (id_productor, estado, generada_en DESC, id_propuesta DESC);

CREATE INDEX fase023_propuestas_producto_historial_idx
  ON private.fase023_propuestas (id_producto, generada_en DESC, id_propuesta DESC);

-- Auditoría y recibos idempotentes por actor y clave de operación.
CREATE TABLE private.fase023_operaciones (
  id_actor uuid NOT NULL,
  clave_operacion uuid NOT NULL,
  id_propuesta uuid REFERENCES private.fase023_propuestas(id_propuesta) ON DELETE CASCADE,
  operacion text NOT NULL CHECK (operacion IN ('aceptar','posponer','rechazar')),
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  argumentos jsonb NOT NULL,
  anterior jsonb,
  resultado jsonb NOT NULL,
  PRIMARY KEY (id_actor, clave_operacion)
);

-- Bandeja privada de salida para integración futura con el sistema de avisos (sin envíos externos ahora).
CREATE TABLE private.fase023_eventos_aviso (
  id_evento uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  id_propuesta uuid NOT NULL UNIQUE REFERENCES private.fase023_propuestas(id_propuesta) ON DELETE CASCADE,
  id_productor uuid NOT NULL,
  id_producto uuid NOT NULL,
  fase_origen text NOT NULL,
  fase_destino text NOT NULL,
  motivo text NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  procesado_en timestamptz
);

-- Bitácora privada de ejecuciones por lote para futuro Supabase Cron.
CREATE TABLE private.fase023_ejecuciones_lote (
  id_ejecucion bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha_evaluacion date NOT NULL,
  ejecutado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  evaluados integer NOT NULL,
  generadas integer NOT NULL,
  reactivadas integer NOT NULL,
  invalidadas integer NOT NULL,
  omitidas_rechazo integer NOT NULL,
  omitidas_pospuestas integer NOT NULL,
  estado text NOT NULL CHECK (estado IN ('completado','omitido_solapamiento'))
);

ALTER TABLE private.fase023_propuestas ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase023_operaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase023_eventos_aviso ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase023_ejecuciones_lote ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.fase023_propuestas, private.fase023_operaciones,
  private.fase023_eventos_aviso, private.fase023_ejecuciones_lote
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.fase023_ejecuciones_lote_id_ejecucion_seq
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Recibo idempotente compartido para aceptar, posponer y rechazar.
CREATE FUNCTION private.fase023_recibo(
  p_actor uuid, p_clave uuid, p_operacion text, p_argumentos jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  previo private.fase023_operaciones%ROWTYPE;
BEGIN
  IF p_clave IS NULL THEN
    RAISE EXCEPTION 'Se requiere una clave de operación' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('agro:fase023:op:' || p_actor::text || ':' || p_clave::text, 0)
  );
  SELECT * INTO previo FROM private.fase023_operaciones
  WHERE id_actor = p_actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.operacion <> p_operacion OR previo.argumentos IS DISTINCT FROM p_argumentos THEN
      RAISE EXCEPTION 'Clave reutilizada con otra operación' USING ERRCODE = '22023';
    END IF;
    RETURN previo.resultado;
  END IF;
  RETURN NULL;
END;
$fn$;

-- Evalúa un único producto reutilizando el motor FASE-02.1 sin duplicar reglas.
CREATE FUNCTION private.fase023_evaluar_producto(p_fecha date, p_producto uuid)
RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $fn$
#variable_conflict use_column
DECLARE
  v_productor uuid;
  v_fase text;
  v_cursor uuid;
  v_ultimo uuid;
  v_filas integer;
BEGIN
  SELECT p.id_productor, pg_catalog.lower(pg_catalog.btrim(f.nombre_fase))
    INTO v_productor, v_fase
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  WHERE p.id_producto = p_producto;
  IF NOT FOUND OR v_fase NOT IN ('preventa','venta directa','canales alternativos') THEN
    RETURN;
  END IF;

  SELECT p2.id_producto INTO v_cursor
  FROM public.productos p2
  JOIN public.fases_comercializacion f2 ON f2.id_fase = p2.id_fase_actual
  WHERE p2.id_productor = v_productor
    AND p2.id_producto < p_producto
    AND pg_catalog.lower(pg_catalog.btrim(f2.nombre_fase)) IN ('preventa','venta directa','canales alternativos')
  ORDER BY p2.id_producto DESC
  LIMIT 1;

  LOOP
    RETURN QUERY
    SELECT e.* FROM private.fase021_evaluar(p_fecha, v_productor, v_cursor, 100) e
    WHERE e.id_producto = p_producto;

    SELECT e2.id_producto, pg_catalog.count(*) OVER ()::integer
      INTO v_ultimo, v_filas
    FROM private.fase021_evaluar(p_fecha, v_productor, v_cursor, 100) e2
    ORDER BY e2.id_producto DESC
    LIMIT 1;

    EXIT WHEN v_filas IS NULL OR v_filas < 100 OR v_ultimo IS NULL OR v_ultimo >= p_producto;
    v_cursor := v_ultimo;
  END LOOP;
END;
$fn$;

-- Huella determinista de las condiciones bajo las cuales se generó o evaluó la propuesta.
CREATE FUNCTION private.fase023_huella_condiciones(
  p_fase_actual text, p_fase_sugerida text, p_id_historial uuid, p_id_movimiento bigint,
  p_id_regla bigint, p_dias_umbral integer, p_estimada date, p_real date,
  p_revision_cosecha integer, p_stock numeric, p_cantidad_estimada numeric, p_unidad text
) RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $fn$
  SELECT pg_catalog.md5(pg_catalog.jsonb_build_array(
    p_fase_actual, p_fase_sugerida, p_id_historial, p_id_movimiento,
    p_id_regla, p_dias_umbral, p_estimada, p_real,
    coalesce(p_revision_cosecha, 0),
    p_stock, p_cantidad_estimada, p_unidad
  )::text);
$fn$;

-- Marca una propuesta activa como obsoleta dejando constancia del motivo.
CREATE FUNCTION private.fase023_invalidar_propuesta(
  p_id_propuesta uuid, p_motivo text
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $fn$
BEGIN
  UPDATE private.fase023_propuestas
  SET estado = 'obsoleta',
      resuelta_en = pg_catalog.statement_timestamp(),
      motivo_invalidacion = p_motivo,
      actualizada_en = pg_catalog.statement_timestamp()
  WHERE id_propuesta = p_id_propuesta
    AND estado IN ('pendiente','pospuesta');
  RETURN FOUND;
END;
$fn$;

-- Describe los datos explícitos requeridos para confirmar cada transición sin inventar valores.
CREATE FUNCTION private.fase023_requisitos_transicion(
  p_fase_origen text, p_fase_destino text, p_fecha_real date
) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = ''
AS $fn$
  SELECT CASE
    WHEN p_fase_origen = 'preventa' AND p_fase_destino = 'venta directa' THEN
      pg_catalog.jsonb_build_object(
        'requiere_confirmacion', true,
        'campos', CASE WHEN p_fecha_real IS NULL
          THEN ARRAY['cantidad','unidad','precio','confirmado','fecha_real_cosecha']
          ELSE ARRAY['cantidad','unidad','precio','confirmado'] END
      )
    WHEN p_fase_origen = 'venta directa' AND p_fase_destino = 'canales alternativos' THEN
      pg_catalog.jsonb_build_object(
        'requiere_confirmacion', true,
        'campos', ARRAY['cantidad','unidad','precio','confirmado']
      )
    ELSE
      pg_catalog.jsonb_build_object(
        'requiere_confirmacion', true,
        'campos', ARRAY['confirmado']
      )
  END;
$fn$;

-- Sincronización idempotente de propuestas para una página o productor concreto.
-- Puede ejecutarse por el evaluador automático o por solicitud del titular.
CREATE FUNCTION private.fase023_sincronizar_propuestas(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL,
  p_limite integer DEFAULT 100, p_generado_por text DEFAULT 'evaluador'
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $fn$
#variable_conflict use_column
DECLARE
  v_candidato record;
  v_eval record;
  v_activa private.fase023_propuestas%ROWTYPE;
  v_rechazada private.fase023_propuestas%ROWTYPE;
  v_obsoleta record;
  v_rev_cosecha integer;
  v_huella text;
  v_fase_origen_id integer;
  v_fase_destino_id integer;
  v_nueva_id uuid;
  v_ultimo_id uuid;
  v_motivo_inv text;
  v_evaluados integer := 0;
  v_generadas integer := 0;
  v_reactivadas integer := 0;
  v_invalidadas integer := 0;
  v_omitidas_rechazo integer := 0;
  v_omitidas_pospuestas integer := 0;
BEGIN
  IF p_fecha IS NULL OR NOT isfinite(p_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Fecha o límite de sincronización inválido' USING ERRCODE = '22023';
  END IF;

  -- Al iniciar un barrido desde el principio, invalidar propuestas activas cuyos productos
  -- salieron del ámbito evaluable (por ejemplo transición manual a Aprovechamiento orgánico).
  IF p_despues IS NULL THEN
    FOR v_obsoleta IN
      SELECT pr.id_propuesta, pr.id_producto,
        CASE
          WHEN p.id_productor IS DISTINCT FROM pr.id_productor THEN 'cambio_de_titular'
          WHEN pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) NOT IN ('preventa','venta directa','canales alternativos')
            THEN 'fase_terminal'
          ELSE 'cambio_manual_de_fase'
        END AS motivo_sweep
      FROM private.fase023_propuestas pr
      JOIN public.productos p ON p.id_producto = pr.id_producto
      JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
      WHERE pr.estado IN ('pendiente','pospuesta')
        AND (p_productor IS NULL OR pr.id_productor = p_productor)
        AND (
          p.id_productor IS DISTINCT FROM pr.id_productor
          OR p.id_fase_actual IS DISTINCT FROM pr.id_fase_origen
          OR pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) NOT IN ('preventa','venta directa','canales alternativos')
        )
      ORDER BY pr.id_producto
    LOOP
      PERFORM 1 FROM public.productos WHERE id_producto = v_obsoleta.id_producto FOR UPDATE;
      IF private.fase023_invalidar_propuesta(v_obsoleta.id_propuesta, v_obsoleta.motivo_sweep) THEN
        v_invalidadas := v_invalidadas + 1;
      END IF;
    END LOOP;
  END IF;

  FOR v_candidato IN
    SELECT e.id_producto FROM private.fase021_evaluar(p_fecha, p_productor, p_despues, p_limite) e
    ORDER BY e.id_producto
  LOOP
    v_evaluados := v_evaluados + 1;
    v_ultimo_id := v_candidato.id_producto;

    -- Bloqueo en orden estable por producto antes de reevaluar e insertar/actualizar propuesta.
    PERFORM 1 FROM public.productos WHERE id_producto = v_candidato.id_producto FOR UPDATE;

    SELECT e.* INTO v_eval FROM private.fase023_evaluar_producto(p_fecha, v_candidato.id_producto) e;
    IF NOT FOUND THEN
      -- El producto pasó concurrentemente a fase terminal.
      FOR v_obsoleta IN
        SELECT id_propuesta FROM private.fase023_propuestas
        WHERE id_producto = v_candidato.id_producto AND estado IN ('pendiente','pospuesta') FOR UPDATE
      LOOP
        IF private.fase023_invalidar_propuesta(v_obsoleta.id_propuesta, 'fase_terminal') THEN
          v_invalidadas := v_invalidadas + 1;
        END IF;
      END LOOP;
      CONTINUE;
    END IF;

    SELECT coalesce(c.revision, 0) INTO v_rev_cosecha
    FROM private.fase021_cosechas c
    WHERE c.id_producto = v_eval.id_producto AND c.confirmado_por = v_eval.id_productor;
    v_rev_cosecha := coalesce(v_rev_cosecha, 0);

    IF v_eval.es_candidato IS TRUE THEN
      v_huella := private.fase023_huella_condiciones(
        v_eval.fase_actual, v_eval.fase_sugerida, v_eval.id_historial, v_eval.id_movimiento,
        v_eval.id_regla, v_eval.dias_umbral, v_eval.fecha_estimada_cosecha,
        v_eval.fecha_real_cosecha, v_rev_cosecha, v_eval.stock_disponible,
        v_eval.cantidad_estimada, v_eval.unidad_medida
      );
    ELSE
      v_huella := NULL;
    END IF;

    SELECT * INTO v_activa FROM private.fase023_propuestas
    WHERE id_producto = v_eval.id_producto AND estado IN ('pendiente','pospuesta')
    FOR UPDATE;

    IF FOUND THEN
      IF v_eval.es_candidato IS NOT TRUE
         OR v_eval.fase_actual IS DISTINCT FROM v_activa.fase_origen
         OR v_eval.fase_sugerida IS DISTINCT FROM v_activa.fase_destino
         OR v_eval.id_historial IS DISTINCT FROM v_activa.id_historial_origen
         OR (v_eval.fase_actual <> 'preventa' AND v_eval.id_regla IS DISTINCT FROM v_activa.id_regla) THEN
        v_motivo_inv := CASE
          WHEN v_eval.id_historial IS DISTINCT FROM v_activa.id_historial_origen
            OR v_eval.fase_actual IS DISTINCT FROM v_activa.fase_origen THEN 'cambio_manual_de_fase'
          WHEN v_eval.fase_actual <> 'preventa' AND v_eval.id_regla IS DISTINCT FROM v_activa.id_regla
            THEN 'cambio_de_regla_comercial'
          WHEN pg_catalog.cardinality(v_eval.bloqueos) > 0
            THEN 'bloqueado:' || pg_catalog.array_to_string(v_eval.bloqueos, ',')
          ELSE coalesce(v_eval.motivo, 'condiciones_modificadas')
        END;
        IF private.fase023_invalidar_propuesta(v_activa.id_propuesta, v_motivo_inv) THEN
          v_invalidadas := v_invalidadas + 1;
        END IF;
        -- Si sigue siendo candidato bajo el nuevo ciclo o nueva regla, continuará abajo para generar nueva.
        IF v_eval.es_candidato IS NOT TRUE THEN
          CONTINUE;
        END IF;
      ELSE
        -- La propuesta activa sigue siendo válida para el mismo ciclo y regla.
        IF v_activa.estado = 'pospuesta' THEN
          IF p_fecha >= v_activa.proxima_evaluacion_en THEN
            UPDATE private.fase023_propuestas
            SET estado = 'pendiente',
                motivo = v_eval.motivo,
                fecha_evaluacion = p_fecha,
                fecha_estimada_cosecha = v_eval.fecha_estimada_cosecha,
                fecha_real_cosecha = v_eval.fecha_real_cosecha,
                revision_cosecha = v_rev_cosecha,
                id_movimiento_origen = v_eval.id_movimiento,
                stock_evaluado = v_eval.stock_disponible,
                cantidad_estimada_evaluada = v_eval.cantidad_estimada,
                huella_condiciones = v_huella,
                proxima_evaluacion_en = p_fecha,
                actualizada_en = pg_catalog.statement_timestamp()
            WHERE id_propuesta = v_activa.id_propuesta;
            v_reactivadas := v_reactivadas + 1;
          ELSE
            v_omitidas_pospuestas := v_omitidas_pospuestas + 1;
          END IF;
        ELSE
          -- Ya existe una propuesta pendiente: refrescar datos si cambiaron, sin duplicar aviso.
          IF v_activa.huella_condiciones IS DISTINCT FROM v_huella
             OR v_activa.fecha_evaluacion IS DISTINCT FROM p_fecha THEN
            UPDATE private.fase023_propuestas
            SET motivo = v_eval.motivo,
                fecha_evaluacion = p_fecha,
                fecha_estimada_cosecha = v_eval.fecha_estimada_cosecha,
                fecha_real_cosecha = v_eval.fecha_real_cosecha,
                revision_cosecha = v_rev_cosecha,
                id_movimiento_origen = v_eval.id_movimiento,
                stock_evaluado = v_eval.stock_disponible,
                cantidad_estimada_evaluada = v_eval.cantidad_estimada,
                huella_condiciones = v_huella,
                proxima_evaluacion_en = p_fecha,
                actualizada_en = pg_catalog.statement_timestamp()
            WHERE id_propuesta = v_activa.id_propuesta;
          END IF;
        END IF;
        CONTINUE;
      END IF;
    END IF;

    IF v_eval.es_candidato IS NOT TRUE THEN
      CONTINUE;
    END IF;

    -- Supresión tras rechazo: no reaparece bajo la misma huella salvo que exista una fecha
    -- explícita de reevaluación ya alcanzada o que hayan cambiado las condiciones.
    SELECT * INTO v_rechazada
    FROM private.fase023_propuestas
    WHERE id_producto = v_eval.id_producto
      AND fase_origen = v_eval.fase_actual
      AND fase_destino = v_eval.fase_sugerida
      AND estado = 'rechazada'
    ORDER BY resuelta_en DESC NULLS LAST, id_propuesta DESC
    LIMIT 1;

    IF FOUND AND v_rechazada.huella_condiciones = v_huella
       AND (v_rechazada.proxima_evaluacion_en IS NULL OR p_fecha < v_rechazada.proxima_evaluacion_en) THEN
      v_omitidas_rechazo := v_omitidas_rechazo + 1;
      CONTINUE;
    END IF;

    SELECT f.id_fase INTO STRICT v_fase_origen_id FROM public.fases_comercializacion f
    WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = v_eval.fase_actual;
    SELECT f.id_fase INTO STRICT v_fase_destino_id FROM public.fases_comercializacion f
    WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = v_eval.fase_sugerida;

    v_nueva_id := NULL;
    INSERT INTO private.fase023_propuestas (
      id_producto, id_productor, id_fase_origen, fase_origen, id_fase_destino, fase_destino,
      motivo, id_regla, dias_umbral, fecha_evaluacion, fecha_estimada_cosecha, fecha_real_cosecha,
      revision_cosecha, id_historial_origen, id_movimiento_origen, stock_evaluado,
      cantidad_estimada_evaluada, unidad_medida, huella_condiciones, generada_por, estado,
      proxima_evaluacion_en
    ) VALUES (
      v_eval.id_producto, v_eval.id_productor, v_fase_origen_id, v_eval.fase_actual,
      v_fase_destino_id, v_eval.fase_sugerida, v_eval.motivo, v_eval.id_regla, v_eval.dias_umbral,
      p_fecha, v_eval.fecha_estimada_cosecha, v_eval.fecha_real_cosecha, v_rev_cosecha,
      v_eval.id_historial, v_eval.id_movimiento, v_eval.stock_disponible,
      v_eval.cantidad_estimada, v_eval.unidad_medida, v_huella,
      coalesce(nullif(pg_catalog.btrim(p_generado_por), ''), 'evaluador'),
      'pendiente', p_fecha
    )
    ON CONFLICT (id_producto) WHERE estado IN ('pendiente','pospuesta') DO NOTHING
    RETURNING id_propuesta INTO v_nueva_id;

    IF v_nueva_id IS NOT NULL THEN
      INSERT INTO private.fase023_eventos_aviso (
        id_propuesta, id_productor, id_producto, fase_origen, fase_destino, motivo
      ) VALUES (
        v_nueva_id, v_eval.id_productor, v_eval.id_producto,
        v_eval.fase_actual, v_eval.fase_sugerida, v_eval.motivo
      ) ON CONFLICT (id_propuesta) DO NOTHING;
      v_generadas := v_generadas + 1;
    END IF;
  END LOOP;

  RETURN pg_catalog.jsonb_build_object(
    'fecha_evaluacion', p_fecha,
    'evaluados', v_evaluados,
    'generadas', v_generadas,
    'reactivadas', v_reactivadas,
    'invalidadas', v_invalidadas,
    'omitidas_rechazo', v_omitidas_rechazo,
    'omitidas_pospuestas', v_omitidas_pospuestas,
    'ultimo_id', v_ultimo_id
  );
END;
$fn$;

-- Punto de entrada privado por lotes para futuro Supabase Cron.
-- Protegido contra ejecuciones solapadas; nunca modifica fases ni stock.
CREATE FUNCTION private.fase023_ejecutar_lote(
  p_fecha date DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  v_fecha date := coalesce(p_fecha, (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date);
  v_cursor uuid := NULL;
  v_pagina jsonb;
  v_evaluados integer := 0;
  v_generadas integer := 0;
  v_reactivadas integer := 0;
  v_invalidadas integer := 0;
  v_omitidas_rechazo integer := 0;
  v_omitidas_pospuestas integer := 0;
  v_pag_eval integer;
BEGIN
  IF NOT isfinite(v_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Parámetros de lote inválidos' USING ERRCODE = '22023';
  END IF;

  IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('agro:fase023:lote', 0)) THEN
    INSERT INTO private.fase023_ejecuciones_lote (
      fecha_evaluacion, evaluados, generadas, reactivadas, invalidadas,
      omitidas_rechazo, omitidas_pospuestas, estado
    ) VALUES (v_fecha, 0, 0, 0, 0, 0, 0, 'omitido_solapamiento');
    RETURN pg_catalog.jsonb_build_object(
      'ejecutado', false, 'estado', 'omitido_solapamiento', 'fecha_evaluacion', v_fecha
    );
  END IF;

  LOOP
    v_pagina := private.fase023_sincronizar_propuestas(v_fecha, NULL, v_cursor, p_limite, 'cron');
    v_pag_eval := (v_pagina->>'evaluados')::integer;
    v_evaluados := v_evaluados + v_pag_eval;
    v_generadas := v_generadas + (v_pagina->>'generadas')::integer;
    v_reactivadas := v_reactivadas + (v_pagina->>'reactivadas')::integer;
    v_invalidadas := v_invalidadas + (v_pagina->>'invalidadas')::integer;
    v_omitidas_rechazo := v_omitidas_rechazo + (v_pagina->>'omitidas_rechazo')::integer;
    v_omitidas_pospuestas := v_omitidas_pospuestas + (v_pagina->>'omitidas_pospuestas')::integer;
    v_cursor := nullif(v_pagina->>'ultimo_id', '')::uuid;
    EXIT WHEN v_pag_eval < p_limite OR v_cursor IS NULL;
  END LOOP;

  INSERT INTO private.fase023_ejecuciones_lote (
    fecha_evaluacion, evaluados, generadas, reactivadas, invalidadas,
    omitidas_rechazo, omitidas_pospuestas, estado
  ) VALUES (
    v_fecha, v_evaluados, v_generadas, v_reactivadas, v_invalidadas,
    v_omitidas_rechazo, v_omitidas_pospuestas, 'completado'
  );

  RETURN pg_catalog.jsonb_build_object(
    'ejecutado', true,
    'estado', 'completado',
    'fecha_evaluacion', v_fecha,
    'evaluados', v_evaluados,
    'generadas', v_generadas,
    'reactivadas', v_reactivadas,
    'invalidadas', v_invalidadas,
    'omitidas_rechazo', v_omitidas_rechazo,
    'omitidas_pospuestas', v_omitidas_pospuestas
  );
END;
$fn$;

-- Sincroniza las propuestas del productor autenticado usando la fecha de Ecuador.
CREATE FUNCTION public.agro_sincronizar_mis_propuestas_fase(
  p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  RETURN private.fase023_sincronizar_propuestas(hoy, actor, p_despues, p_limite, 'productor');
END;
$rpc$;

-- Consulta de solo lectura de propuestas persistidas del titular autenticado.
CREATE FUNCTION public.agro_listar_mis_propuestas_fase(
  p_estado text DEFAULT 'activas', p_producto uuid DEFAULT NULL,
  p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  estado_norm text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_estado, 'activas')));
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF estado_norm NOT IN ('activas','pendiente','pospuesta','aceptada','rechazada','obsoleta','todas')
     OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Filtros de propuestas inválidos' USING ERRCODE = '22023';
  END IF;

  RETURN (
    SELECT coalesce(pg_catalog.jsonb_agg(
      pg_catalog.to_jsonb(pr) || pg_catalog.jsonb_build_object(
        'requiere_datos', private.fase023_requisitos_transicion(
          pr.fase_origen, pr.fase_destino, pr.fecha_real_cosecha
        )
      )
      ORDER BY pr.generada_en DESC, pr.id_propuesta DESC
    ), '[]'::jsonb)
    FROM (
      SELECT * FROM private.fase023_propuestas x
      WHERE x.id_productor = actor
        AND (p_producto IS NULL OR x.id_producto = p_producto)
        AND (p_despues IS NULL OR x.id_propuesta > p_despues)
        AND (
          estado_norm = 'todas'
          OR (estado_norm = 'activas' AND x.estado IN ('pendiente','pospuesta'))
          OR x.estado = estado_norm
        )
      ORDER BY x.generada_en DESC, x.id_propuesta DESC
      LIMIT p_limite
    ) pr
  );
END;
$rpc$;

-- Consulta detallada de una propuesta con verificación en vivo de vigencia y requisitos.
CREATE FUNCTION public.agro_consultar_propuesta_fase(p_propuesta uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  prop private.fase023_propuestas%ROWTYPE;
  eval record;
  vigente boolean := false;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_propuesta IS NULL THEN
    RAISE EXCEPTION 'Identificador de propuesta requerido' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO prop FROM private.fase023_propuestas
  WHERE id_propuesta = p_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;

  SELECT e.* INTO eval FROM private.fase023_evaluar_producto(hoy, prop.id_producto) e;
  IF FOUND AND prop.estado IN ('pendiente','pospuesta') THEN
    vigente := eval.es_candidato IS TRUE
      AND eval.fase_actual = prop.fase_origen
      AND eval.fase_sugerida = prop.fase_destino
      AND eval.id_historial IS NOT DISTINCT FROM prop.id_historial_origen
      AND (prop.fase_origen = 'preventa' OR eval.id_regla IS NOT DISTINCT FROM prop.id_regla);
  END IF;

  RETURN pg_catalog.to_jsonb(prop) || pg_catalog.jsonb_build_object(
    'vigente', vigente,
    'evaluacion_actual', CASE WHEN eval.id_producto IS NOT NULL THEN pg_catalog.to_jsonb(eval) END,
    'requiere_datos', private.fase023_requisitos_transicion(
      prop.fase_origen, prop.fase_destino, coalesce(eval.fecha_real_cosecha, prop.fecha_real_cosecha)
    )
  );
END;
$rpc$;

-- Posponer una propuesta activa hasta una fecha civil futura de Ecuador.
CREATE FUNCTION public.agro_posponer_propuesta_fase(
  p_propuesta uuid, p_clave uuid, p_proxima_fecha date, p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  v_motivo text := nullif(pg_catalog.btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_object(
    'propuesta', p_propuesta, 'proxima_fecha', p_proxima_fecha, 'motivo', v_motivo
  );
  v_id_producto uuid;
  prop private.fase023_propuestas%ROWTYPE;
  eval record;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_propuesta IS NULL THEN
    RAISE EXCEPTION 'Identificador de propuesta requerido' USING ERRCODE = '22023';
  END IF;

  respuesta := private.fase023_recibo(actor, p_clave, 'posponer', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  IF p_proxima_fecha IS NULL OR NOT isfinite(p_proxima_fecha) OR p_proxima_fecha <= hoy
     OR pg_catalog.char_length(v_motivo) > 500 THEN
    RAISE EXCEPTION 'La fecha de posposición debe ser posterior a hoy y el motivo válido'
      USING ERRCODE = '22023';
  END IF;

  SELECT id_producto INTO v_id_producto FROM private.fase023_propuestas
  WHERE id_propuesta = p_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;

  -- Orden de bloqueo compatible con PED/HAB: producto primero, propuesta después.
  PERFORM 1 FROM public.productos WHERE id_producto = v_id_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO prop FROM private.fase023_propuestas WHERE id_propuesta = p_propuesta FOR UPDATE;
  IF prop.id_productor IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF prop.estado NOT IN ('pendiente','pospuesta') THEN
    RAISE EXCEPTION 'La propuesta ya fue resuelta o invalidada' USING ERRCODE = '40001';
  END IF;

  SELECT e.* INTO eval FROM private.fase023_evaluar_producto(hoy, v_id_producto) e;
  IF NOT FOUND OR eval.es_candidato IS NOT TRUE
     OR eval.fase_actual IS DISTINCT FROM prop.fase_origen
     OR eval.fase_sugerida IS DISTINCT FROM prop.fase_destino
     OR eval.id_historial IS DISTINCT FROM prop.id_historial_origen
     OR (prop.fase_origen <> 'preventa' AND eval.id_regla IS DISTINCT FROM prop.id_regla) THEN
    RAISE EXCEPTION 'La propuesta quedó obsoleta; sincroniza las evaluaciones'
      USING ERRCODE = '23514';
  END IF;

  UPDATE private.fase023_propuestas AS x
  SET estado = 'pospuesta',
      proxima_evaluacion_en = p_proxima_fecha,
      pospuesta_por = actor,
      pospuesta_en = pg_catalog.statement_timestamp(),
      veces_pospuesta = x.veces_pospuesta + 1,
      motivo_resolucion = v_motivo,
      actualizada_en = pg_catalog.statement_timestamp()
  WHERE x.id_propuesta = p_propuesta
  RETURNING pg_catalog.to_jsonb(x) INTO respuesta;

  INSERT INTO private.fase023_operaciones (
    id_actor, clave_operacion, id_propuesta, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, p_propuesta, 'posponer', args, pg_catalog.to_jsonb(prop), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

-- Rechazar una propuesta activa. No reaparece bajo las mismas condiciones salvo fecha explícita.
CREATE FUNCTION public.agro_rechazar_propuesta_fase(
  p_propuesta uuid, p_clave uuid, p_motivo text DEFAULT NULL, p_reevaluar_en date DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  v_motivo text := nullif(pg_catalog.btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_object(
    'propuesta', p_propuesta, 'motivo', v_motivo, 'reevaluar_en', p_reevaluar_en
  );
  v_id_producto uuid;
  prop private.fase023_propuestas%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_propuesta IS NULL THEN
    RAISE EXCEPTION 'Identificador de propuesta requerido' USING ERRCODE = '22023';
  END IF;

  respuesta := private.fase023_recibo(actor, p_clave, 'rechazar', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  IF (p_reevaluar_en IS NOT NULL AND (NOT isfinite(p_reevaluar_en) OR p_reevaluar_en <= hoy))
     OR pg_catalog.char_length(v_motivo) > 500 THEN
    RAISE EXCEPTION 'Motivo o fecha de reevaluación inválidos' USING ERRCODE = '22023';
  END IF;

  SELECT id_producto INTO v_id_producto FROM private.fase023_propuestas
  WHERE id_propuesta = p_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;

  PERFORM 1 FROM public.productos WHERE id_producto = v_id_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO prop FROM private.fase023_propuestas WHERE id_propuesta = p_propuesta FOR UPDATE;
  IF prop.id_productor IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF prop.estado NOT IN ('pendiente','pospuesta') THEN
    RAISE EXCEPTION 'La propuesta ya fue resuelta o invalidada' USING ERRCODE = '40001';
  END IF;

  UPDATE private.fase023_propuestas AS x
  SET estado = 'rechazada',
      proxima_evaluacion_en = p_reevaluar_en,
      resuelta_por = actor,
      resuelta_en = pg_catalog.statement_timestamp(),
      motivo_resolucion = v_motivo,
      actualizada_en = pg_catalog.statement_timestamp()
  WHERE x.id_propuesta = p_propuesta
  RETURNING pg_catalog.to_jsonb(x) INTO respuesta;

  INSERT INTO private.fase023_operaciones (
    id_actor, clave_operacion, id_propuesta, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, p_propuesta, 'rechazar', args, pg_catalog.to_jsonb(prop), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

-- Aceptar y aplicar atómicamente una propuesta asistida reutilizando las RPC oficiales.
CREATE FUNCTION public.agro_aceptar_propuesta_fase(
  p_propuesta uuid, p_clave uuid, p_cantidad numeric DEFAULT NULL,
  p_precio numeric DEFAULT NULL, p_unidad text DEFAULT NULL,
  p_confirmado boolean DEFAULT false, p_fecha_real date DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  args jsonb := pg_catalog.jsonb_build_object(
    'propuesta', p_propuesta, 'cantidad', p_cantidad, 'precio', p_precio,
    'unidad', p_unidad, 'confirmado', p_confirmado, 'fecha_real', p_fecha_real
  );
  v_id_producto uuid;
  producto public.productos%ROWTYPE;
  prop private.fase023_propuestas%ROWTYPE;
  eval record;
  v_claims_sub uuid;
  v_cosecha_clave uuid;
  v_cosecha_resp jsonb;
  v_transicion jsonb;
  v_historial_actual uuid;
  v_datos_res jsonb;
  v_prop_json jsonb;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_propuesta IS NULL THEN
    RAISE EXCEPTION 'Identificador de propuesta requerido' USING ERRCODE = '22023';
  END IF;

  respuesta := private.fase023_recibo(actor, p_clave, 'aceptar', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  SELECT id_producto INTO v_id_producto FROM private.fase023_propuestas
  WHERE id_propuesta = p_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;

  -- Orden de bloqueo compatible con PED/HAB: producto primero, propuesta después.
  SELECT * INTO producto FROM public.productos
  WHERE id_producto = v_id_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO prop FROM private.fase023_propuestas WHERE id_propuesta = p_propuesta FOR UPDATE;
  IF prop.id_productor IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF prop.estado NOT IN ('pendiente','pospuesta') THEN
    RAISE EXCEPTION 'La propuesta ya fue resuelta o invalidada' USING ERRCODE = '40001';
  END IF;

  -- Revalidación integral bajo bloqueo de producto antes de aplicar cualquier cambio.
  IF producto.id_fase_actual IS DISTINCT FROM prop.id_fase_origen THEN
    RAISE EXCEPTION 'La fase del producto cambió; propuesta obsoleta' USING ERRCODE = '23514';
  END IF;
  IF producto.estado_publicacion IS NOT TRUE THEN
    RAISE EXCEPTION 'El producto debe estar publicado para aplicar la transición' USING ERRCODE = '23514';
  END IF;

  SELECT e.* INTO eval FROM private.fase023_evaluar_producto(hoy, v_id_producto) e;
  IF NOT FOUND OR eval.es_candidato IS NOT TRUE THEN
    RAISE EXCEPTION 'La propuesta ya no cumple las condiciones comerciales vigentes: %',
      coalesce(pg_catalog.array_to_string(eval.bloqueos, ','), eval.motivo, 'bloqueado')
      USING ERRCODE = '23514';
  END IF;
  IF eval.fase_actual IS DISTINCT FROM prop.fase_origen
     OR eval.fase_sugerida IS DISTINCT FROM prop.fase_destino
     OR eval.id_historial IS DISTINCT FROM prop.id_historial_origen THEN
    RAISE EXCEPTION 'Hubo cambios manuales posteriores; la propuesta quedó obsoleta' USING ERRCODE = '23514';
  END IF;
  IF prop.fase_origen <> 'preventa' AND (eval.id_regla IS NULL OR eval.id_regla IS DISTINCT FROM prop.id_regla) THEN
    RAISE EXCEPTION 'Las reglas comerciales vigentes cambiaron; sincroniza las propuestas' USING ERRCODE = '23514';
  END IF;

  -- Exigir confirmación explícita y datos requeridos según la transición; nunca inventar valores.
  IF p_confirmado IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere confirmación explícita del propietario' USING ERRCODE = '22023';
  END IF;

  -- Sincronizar claims de JWT únicamente si el entorno local solo fijó auth.uid() y coincide.
  v_claims_sub := agro_direct_sale_private.jwt_user_id();
  IF v_claims_sub IS NOT NULL AND v_claims_sub IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'Inconsistencia de identidad en sesión' USING ERRCODE = '42501';
  END IF;
  IF v_claims_sub IS NULL THEN
    PERFORM pg_catalog.set_config(
      'request.jwt.claims', pg_catalog.jsonb_build_object('sub', actor)::text, true
    );
  END IF;

  IF prop.fase_origen = 'preventa' AND prop.fase_destino = 'venta directa' THEN
    IF p_cantidad IS NULL OR p_precio IS NULL OR p_unidad IS NULL THEN
      RAISE EXCEPTION 'Preventa a Venta directa exige cantidad, unidad y precio explícitos'
        USING ERRCODE = '22023';
    END IF;
    IF eval.fecha_real_cosecha IS NULL THEN
      IF p_fecha_real IS NULL THEN
        RAISE EXCEPTION 'Se requiere confirmar la fecha real de cosecha' USING ERRCODE = '22023';
      END IF;
      v_cosecha_clave := pg_catalog.md5('fase023:cosecha:' || actor::text || ':' || p_clave::text)::uuid;
      v_cosecha_resp := public.agro_confirmar_cosecha(v_id_producto, p_fecha_real, v_cosecha_clave, 0, NULL);
    ELSIF p_fecha_real IS NOT NULL AND p_fecha_real IS DISTINCT FROM eval.fecha_real_cosecha THEN
      RAISE EXCEPTION 'La fecha real difiere de la cosecha ya confirmada; corrígela con motivo antes de aceptar'
        USING ERRCODE = '40001';
    END IF;

    v_transicion := public.agro_pasar_a_venta_directa(
      v_id_producto::text, p_cantidad, p_precio, p_unidad, prop.id_fase_origen::bigint, true
    );
  ELSIF prop.fase_origen = 'venta directa' AND prop.fase_destino = 'canales alternativos' THEN
    IF p_cantidad IS NULL OR p_precio IS NULL OR p_unidad IS NULL THEN
      RAISE EXCEPTION 'Venta directa a Canales alternativos exige cantidad, unidad y precio explícitos'
        USING ERRCODE = '22023';
    END IF;
    IF p_fecha_real IS NOT NULL AND p_fecha_real IS DISTINCT FROM eval.fecha_real_cosecha THEN
      RAISE EXCEPTION 'La fecha real no coincide con la cosecha confirmada' USING ERRCODE = '40001';
    END IF;
    v_transicion := public.agro_pasar_a_canales_alternativos(
      v_id_producto::text, p_cantidad, p_precio, p_unidad, prop.id_fase_origen::bigint, true
    );
  ELSIF prop.fase_origen = 'canales alternativos' AND prop.fase_destino = 'aprovechamiento orgánico' THEN
    v_transicion := public.agro_pasar_a_aprovechamiento_organico(
      v_id_producto::text, prop.id_fase_origen::bigint, true
    );
  ELSE
    RAISE EXCEPTION 'Transición no soportada' USING ERRCODE = '23514';
  END IF;

  -- Verificación posterior de consistencia antes de cerrar la propuesta.
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto = v_id_producto;
  SELECT h.id_historial INTO v_historial_actual
  FROM public.historial_fases_producto h
  WHERE h.id_producto = v_id_producto
  ORDER BY h.fecha_transicion DESC NULLS FIRST, h.id_historial DESC LIMIT 1;

  IF producto.id_fase_actual IS DISTINCT FROM prop.id_fase_destino
     OR v_historial_actual IS NULL OR v_historial_actual IS NOT DISTINCT FROM prop.id_historial_origen THEN
    RAISE EXCEPTION 'No se pudo confirmar la transición de fase; se revierte la operación'
      USING ERRCODE = '55000';
  END IF;

  v_datos_res := pg_catalog.jsonb_build_object(
    'cantidad', p_cantidad,
    'precio', p_precio,
    'unidad', p_unidad,
    'confirmado', p_confirmado,
    'fecha_real_cosecha', coalesce(p_fecha_real, eval.fecha_real_cosecha),
    'cosecha_registrada', v_cosecha_resp
  );

  UPDATE private.fase023_propuestas AS x
  SET estado = 'aceptada',
      resuelta_por = actor,
      resuelta_en = pg_catalog.statement_timestamp(),
      datos_resolucion = v_datos_res,
      resultado_transicion = v_transicion,
      actualizada_en = pg_catalog.statement_timestamp()
  WHERE x.id_propuesta = p_propuesta
  RETURNING pg_catalog.to_jsonb(x) INTO v_prop_json;

  respuesta := pg_catalog.jsonb_build_object(
    'propuesta', v_prop_json,
    'transicion', v_transicion
  );

  INSERT INTO private.fase023_operaciones (
    id_actor, clave_operacion, id_propuesta, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, p_propuesta, 'aceptar', args, pg_catalog.to_jsonb(prop), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

-- Privilegios estrictos: funciones privadas cerradas y RPC públicas solo para authenticated.
REVOKE ALL ON FUNCTION private.fase023_recibo(uuid,uuid,text,jsonb),
  private.fase023_evaluar_producto(date,uuid),
  private.fase023_huella_condiciones(text,text,uuid,bigint,bigint,integer,date,date,integer,numeric,numeric,text),
  private.fase023_invalidar_propuesta(uuid,text),
  private.fase023_requisitos_transicion(text,text,date),
  private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text),
  private.fase023_ejecutar_lote(date,integer),
  public.agro_sincronizar_mis_propuestas_fase(uuid,integer),
  public.agro_listar_mis_propuestas_fase(text,uuid,uuid,integer),
  public.agro_consultar_propuesta_fase(uuid),
  public.agro_posponer_propuesta_fase(uuid,uuid,date,text),
  public.agro_rechazar_propuesta_fase(uuid,uuid,text,date),
  public.agro_aceptar_propuesta_fase(uuid,uuid,numeric,numeric,text,boolean,date)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION public.agro_sincronizar_mis_propuestas_fase(uuid,integer),
  public.agro_listar_mis_propuestas_fase(text,uuid,uuid,integer),
  public.agro_consultar_propuesta_fase(uuid),
  public.agro_posponer_propuesta_fase(uuid,uuid,date,text),
  public.agro_rechazar_propuesta_fase(uuid,uuid,text,date),
  public.agro_aceptar_propuesta_fase(uuid,uuid,numeric,numeric,text,boolean,date)
  TO authenticated;

COMMIT;
