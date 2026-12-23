-- FASE-02.4. Programación periódica, control operativo, manejo de fallos y recuperación.
-- Migración formal FASE-02.4; instala control operativo con habilitada = false y sin activar pg_cron.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

-- Exige la base local de FASE-02.3 y los controles comerciales intactos.
DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase023_propuestas') IS NULL
     OR pg_catalog.to_regclass('private.fase023_eventos_aviso') IS NULL
     OR pg_catalog.to_regclass('private.fase023_ejecuciones_lote') IS NULL
     OR pg_catalog.to_regprocedure('private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)') IS NULL
     OR pg_catalog.to_regprocedure('private.fase023_ejecutar_lote(date,integer)') IS NULL THEN
    RAISE EXCEPTION 'FASE-02.4 requiere FASE-02.3 instalada.' USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Valida expresiones cron de 5 campos con frecuencia mínima segura (>= 15 min).
CREATE FUNCTION private.fase024_cron_valido(p_expresion text)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = ''
AS $fn$
DECLARE
  v_limpia text := pg_catalog.btrim(coalesce(p_expresion, ''));
  v_partes text[];
  v_minuto text;
  v_paso integer;
  v_i integer;
BEGIN
  IF v_limpia = '' OR pg_catalog.char_length(v_limpia) > 64 THEN
    RETURN false;
  END IF;
  v_partes := pg_catalog.regexp_split_to_array(v_limpia, '[[:space:]]+');
  IF pg_catalog.cardinality(v_partes) <> 5 THEN
    RETURN false;
  END IF;
  FOR v_i IN 1..5 LOOP
    IF v_partes[v_i] !~ '^[0-9*,/-]+$' THEN
      RETURN false;
    END IF;
  END LOOP;

  -- Evitar ejecuciones cada minuto en producción; admitir minuto fijo o paso >= 15.
  v_minuto := v_partes[1];
  IF v_minuto = '*' OR v_minuto ~ '^[0-9]+-[0-9]+$' THEN
    RETURN false;
  ELSIF v_minuto ~ '^\*/[0-9]+$' THEN
    v_paso := substring(v_minuto from 3)::integer;
    IF v_paso < 15 OR v_paso > 59 THEN
      RETURN false;
    END IF;
  ELSIF v_minuto !~ '^([0-5]?[0-9])(,[0-5]?[0-9])*$' THEN
    RETURN false;
  END IF;

  RETURN true;
END;
$fn$;

-- Configuración única de programación (deshabilitada por defecto).
CREATE TABLE private.fase024_configuracion (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  habilitada boolean NOT NULL DEFAULT false,
  cron_expresion text NOT NULL DEFAULT '0 */6 * * *'
    CHECK (private.fase024_cron_valido(cron_expresion)),
  tamano_lote integer NOT NULL DEFAULT 100 CHECK (tamano_lote BETWEEN 1 AND 100),
  lock_timeout_ms integer NOT NULL DEFAULT 3000 CHECK (lock_timeout_ms BETWEEN 500 AND 15000),
  statement_timeout_ms integer NOT NULL DEFAULT 25000 CHECK (statement_timeout_ms BETWEEN 5000 AND 120000),
  max_fallos_consecutivos integer NOT NULL DEFAULT 3 CHECK (max_fallos_consecutivos BETWEEN 1 AND 10),
  nombre_tarea text NOT NULL DEFAULT 'agro_fase024_evaluacion_periodica'
    CHECK (nombre_tarea ~ '^[a-z0-9_]{5,64}$'),
  ultima_ejecucion_en timestamptz,
  ultimo_estado text,
  ultimo_resumen jsonb,
  fallos_consecutivos integer NOT NULL DEFAULT 0 CHECK (fallos_consecutivos >= 0),
  cursor_pendiente uuid,
  ultimo_error_codigo text,
  ultimo_error_mensaje text,
  actualizado_por uuid REFERENCES public.usuarios(id_usuario),
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp()
);

INSERT INTO private.fase024_configuracion DEFAULT VALUES
ON CONFLICT (id) DO NOTHING;

-- Bitácora persistente de corridas programadas, omisiones, errores y recuperaciones.
CREATE TABLE private.fase024_historial_programacion (
  id_corrida bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  iniciado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  finalizado_en timestamptz,
  fecha_evaluacion date NOT NULL,
  origen text NOT NULL CHECK (origen IN ('cron','manual_admin','recuperacion')),
  estado text NOT NULL CHECK (estado IN (
    'iniciado','completado','omitido_deshabilitada','omitido_solapamiento','error_controlado'
  )),
  evaluados integer NOT NULL DEFAULT 0,
  generadas integer NOT NULL DEFAULT 0,
  reactivadas integer NOT NULL DEFAULT 0,
  invalidadas integer NOT NULL DEFAULT 0,
  omitidas_rechazo integer NOT NULL DEFAULT 0,
  omitidas_pospuestas integer NOT NULL DEFAULT 0,
  cursor_inicio uuid,
  cursor_recuperacion uuid,
  codigo_error text,
  detalle_error text,
  duracion_ms integer,
  id_ejecucion_lote bigint REFERENCES private.fase023_ejecuciones_lote(id_ejecucion)
);

CREATE INDEX fase024_historial_iniciado_idx
  ON private.fase024_historial_programacion (iniciado_en DESC, id_corrida DESC);

-- Recibos idempotentes de acciones administrativas de programación.
CREATE TABLE private.fase024_operaciones (
  id_actor uuid NOT NULL,
  clave_operacion uuid NOT NULL,
  operacion text NOT NULL CHECK (operacion IN ('configurar','activar','recuperar')),
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  argumentos jsonb NOT NULL,
  anterior jsonb,
  resultado jsonb NOT NULL,
  PRIMARY KEY (id_actor, clave_operacion)
);

ALTER TABLE private.fase024_configuracion ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase024_historial_programacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase024_operaciones ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.fase024_configuracion, private.fase024_historial_programacion,
  private.fase024_operaciones
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.fase024_historial_programacion_id_corrida_seq
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Recibo idempotente para las operaciones administrativas.
CREATE FUNCTION private.fase024_recibo(
  p_actor uuid, p_clave uuid, p_operacion text, p_argumentos jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  previo private.fase024_operaciones%ROWTYPE;
BEGIN
  IF p_clave IS NULL THEN
    RAISE EXCEPTION 'Se requiere una clave de operación' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('agro:fase024:op:' || p_actor::text || ':' || p_clave::text, 0)
  );
  SELECT * INTO previo FROM private.fase024_operaciones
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

-- Punto de entrada único para pg_cron y recuperación controlada.
-- Comparte el bloqueo asesor con private.fase023_ejecutar_lote para evitar solapamientos.
-- Nunca modifica fases, stock, precios, publicaciones, reservas ni pedidos.
CREATE FUNCTION private.fase024_ejecutar_programado(
  p_origen text DEFAULT 'cron', p_fecha date DEFAULT NULL,
  p_cursor_inicio uuid DEFAULT NULL, p_forzar boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_inicio timestamptz := pg_catalog.clock_timestamp();
  v_fecha date := coalesce(p_fecha, (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date);
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_corrida_id bigint;
  v_lote_id bigint;
  v_cursor uuid;
  v_cursor_pagina uuid;
  v_pagina jsonb;
  v_pag_eval integer;
  v_evaluados integer := 0;
  v_generadas integer := 0;
  v_reactivadas integer := 0;
  v_invalidadas integer := 0;
  v_omitidas_rechazo integer := 0;
  v_omitidas_pospuestas integer := 0;
  v_err_code text;
  v_err_msg text;
  v_auto_pausada boolean := false;
  v_duracion_ms integer;
  v_resumen jsonb;
BEGIN
  IF p_origen IS NULL OR p_origen NOT IN ('cron','manual_admin','recuperacion')
     OR NOT isfinite(v_fecha) THEN
    RAISE EXCEPTION 'Origen o fecha de evaluación inválidos' USING ERRCODE = '22023';
  END IF;

  IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('agro:fase023:lote', 0)) THEN
    INSERT INTO private.fase024_historial_programacion (
      fecha_evaluacion, origen, estado, finalizado_en, duracion_ms
    ) VALUES (
      v_fecha, p_origen, 'omitido_solapamiento', pg_catalog.clock_timestamp(), 0
    );
    RETURN pg_catalog.jsonb_build_object(
      'ejecutado', false, 'estado', 'omitido_solapamiento', 'fecha_evaluacion', v_fecha
    );
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;
  IF NOT v_cfg.habilitada AND NOT (coalesce(p_forzar, false) AND p_origen IN ('manual_admin','recuperacion')) THEN
    INSERT INTO private.fase024_historial_programacion (
      fecha_evaluacion, origen, estado, finalizado_en, duracion_ms
    ) VALUES (
      v_fecha, p_origen, 'omitido_deshabilitada', pg_catalog.clock_timestamp(), 0
    );
    UPDATE private.fase024_configuracion
    SET ultima_ejecucion_en = pg_catalog.clock_timestamp(),
        ultimo_estado = 'omitido_deshabilitada'
    WHERE id IS TRUE;
    RETURN pg_catalog.jsonb_build_object(
      'ejecutado', false, 'estado', 'omitido_deshabilitada', 'fecha_evaluacion', v_fecha
    );
  END IF;

  v_cursor := coalesce(p_cursor_inicio, v_cfg.cursor_pendiente);
  INSERT INTO private.fase024_historial_programacion (
    fecha_evaluacion, origen, estado, cursor_inicio
  ) VALUES (
    v_fecha, p_origen, 'iniciado', v_cursor
  ) RETURNING id_corrida INTO v_corrida_id;

  PERFORM pg_catalog.set_config('lock_timeout', v_cfg.lock_timeout_ms::text || 'ms', true);
  PERFORM pg_catalog.set_config('statement_timeout', v_cfg.statement_timeout_ms::text || 'ms', true);

  LOOP
    v_cursor_pagina := v_cursor;
    BEGIN
      v_pagina := private.fase023_sincronizar_propuestas(
        v_fecha, NULL, v_cursor_pagina, v_cfg.tamano_lote, p_origen
      );
    EXCEPTION WHEN OTHERS THEN
      v_err_code := SQLSTATE;
      v_err_msg := pg_catalog.left(SQLERRM, 300);
      EXIT;
    END;

    v_pag_eval := (v_pagina->>'evaluados')::integer;
    v_evaluados := v_evaluados + v_pag_eval;
    v_generadas := v_generadas + (v_pagina->>'generadas')::integer;
    v_reactivadas := v_reactivadas + (v_pagina->>'reactivadas')::integer;
    v_invalidadas := v_invalidadas + (v_pagina->>'invalidadas')::integer;
    v_omitidas_rechazo := v_omitidas_rechazo + (v_pagina->>'omitidas_rechazo')::integer;
    v_omitidas_pospuestas := v_omitidas_pospuestas + (v_pagina->>'omitidas_pospuestas')::integer;
    v_cursor := nullif(v_pagina->>'ultimo_id', '')::uuid;
    EXIT WHEN v_pag_eval < v_cfg.tamano_lote OR v_cursor IS NULL;
  END LOOP;

  -- Restaurar límites seguros para persistir la bitácora tras un fallo de página.
  PERFORM pg_catalog.set_config('statement_timeout', '0', true);
  PERFORM pg_catalog.set_config('lock_timeout', '5s', true);
  v_duracion_ms := greatest(
    0, (extract(epoch FROM (pg_catalog.clock_timestamp() - v_inicio)) * 1000)::integer
  );

  IF v_err_code IS NOT NULL THEN
    v_auto_pausada := p_origen = 'cron'
      AND (v_cfg.fallos_consecutivos + 1) >= v_cfg.max_fallos_consecutivos;

    UPDATE private.fase024_historial_programacion
    SET finalizado_en = pg_catalog.clock_timestamp(),
        estado = 'error_controlado',
        evaluados = v_evaluados,
        generadas = v_generadas,
        reactivadas = v_reactivadas,
        invalidadas = v_invalidadas,
        omitidas_rechazo = v_omitidas_rechazo,
        omitidas_pospuestas = v_omitidas_pospuestas,
        cursor_recuperacion = v_cursor_pagina,
        codigo_error = v_err_code,
        detalle_error = v_err_msg,
        duracion_ms = v_duracion_ms
    WHERE id_corrida = v_corrida_id;

    UPDATE private.fase024_configuracion
    SET ultima_ejecucion_en = pg_catalog.clock_timestamp(),
        ultimo_estado = 'error_controlado',
        fallos_consecutivos = fallos_consecutivos + 1,
        cursor_pendiente = v_cursor_pagina,
        ultimo_error_codigo = v_err_code,
        ultimo_error_mensaje = v_err_msg,
        habilitada = CASE WHEN v_auto_pausada THEN false ELSE habilitada END
    WHERE id IS TRUE;

    RETURN pg_catalog.jsonb_build_object(
      'ejecutado', false,
      'estado', 'error_controlado',
      'id_corrida', v_corrida_id,
      'fecha_evaluacion', v_fecha,
      'evaluados_parciales', v_evaluados,
      'generadas_parciales', v_generadas,
      'cursor_recuperacion', v_cursor_pagina,
      'codigo_error', v_err_code,
      'detalle_error', v_err_msg,
      'fallos_consecutivos', v_cfg.fallos_consecutivos + 1,
      'auto_pausada', v_auto_pausada
    );
  END IF;

  INSERT INTO private.fase023_ejecuciones_lote (
    fecha_evaluacion, evaluados, generadas, reactivadas, invalidadas,
    omitidas_rechazo, omitidas_pospuestas, estado
  ) VALUES (
    v_fecha, v_evaluados, v_generadas, v_reactivadas, v_invalidadas,
    v_omitidas_rechazo, v_omitidas_pospuestas, 'completado'
  ) RETURNING id_ejecucion INTO v_lote_id;

  v_resumen := pg_catalog.jsonb_build_object(
    'ejecutado', true,
    'estado', 'completado',
    'id_corrida', v_corrida_id,
    'id_ejecucion_lote', v_lote_id,
    'fecha_evaluacion', v_fecha,
    'evaluados', v_evaluados,
    'generadas', v_generadas,
    'reactivadas', v_reactivadas,
    'invalidadas', v_invalidadas,
    'omitidas_rechazo', v_omitidas_rechazo,
    'omitidas_pospuestas', v_omitidas_pospuestas,
    'duracion_ms', v_duracion_ms
  );

  UPDATE private.fase024_historial_programacion
  SET finalizado_en = pg_catalog.clock_timestamp(),
      estado = 'completado',
      evaluados = v_evaluados,
      generadas = v_generadas,
      reactivadas = v_reactivadas,
      invalidadas = v_invalidadas,
      omitidas_rechazo = v_omitidas_rechazo,
      omitidas_pospuestas = v_omitidas_pospuestas,
      cursor_recuperacion = NULL,
      duracion_ms = v_duracion_ms,
      id_ejecucion_lote = v_lote_id
  WHERE id_corrida = v_corrida_id;

  UPDATE private.fase024_configuracion
  SET ultima_ejecucion_en = pg_catalog.clock_timestamp(),
      ultimo_estado = 'completado',
      ultimo_resumen = v_resumen,
      fallos_consecutivos = 0,
      cursor_pendiente = NULL,
      ultimo_error_codigo = NULL,
      ultimo_error_mensaje = NULL
  WHERE id IS TRUE;

  RETURN v_resumen;
END;
$fn$;

-- Adaptador seguro para sincronizar la tarea en pg_cron cuando la extensión exista.
-- Nunca se invoca automáticamente al instalar este archivo ni altera controles remotos.
CREATE FUNCTION private.fase024_sincronizar_pg_cron()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_cfg private.fase024_configuracion%ROWTYPE;
  v_jobid bigint;
  v_comando text := 'SELECT private.fase024_ejecutar_programado(''cron'');';
BEGIN
  IF pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NULL
     OR pg_catalog.to_regclass('cron.job') IS NULL THEN
    RETURN pg_catalog.jsonb_build_object(
      'pg_cron_disponible', false,
      'accion', 'omitido'
    );
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE;
  EXECUTE 'SELECT j.jobid FROM cron.job j WHERE j.jobname = $1 LIMIT 1'
    INTO v_jobid USING v_cfg.nombre_tarea;

  IF v_cfg.habilitada THEN
    EXECUTE 'SELECT cron.schedule($1, $2, $3)'
      INTO v_jobid USING v_cfg.nombre_tarea, v_cfg.cron_expresion, v_comando;
    RETURN pg_catalog.jsonb_build_object(
      'pg_cron_disponible', true,
      'accion', 'programada',
      'jobid', v_jobid,
      'nombre_tarea', v_cfg.nombre_tarea,
      'cron_expresion', v_cfg.cron_expresion
    );
  ELSE
    IF v_jobid IS NOT NULL THEN
      EXECUTE 'SELECT cron.unschedule($1)' USING v_jobid;
      RETURN pg_catalog.jsonb_build_object(
        'pg_cron_disponible', true,
        'accion', 'desprogramada',
        'jobid', v_jobid,
        'nombre_tarea', v_cfg.nombre_tarea
      );
    END IF;
    RETURN pg_catalog.jsonb_build_object(
      'pg_cron_disponible', true,
      'accion', 'sin_tarea_activa',
      'nombre_tarea', v_cfg.nombre_tarea
    );
  END IF;
END;
$fn$;

-- Consulta administrativa del estado de programación y últimas corridas.
CREATE FUNCTION public.agro_admin_consultar_programacion_fases()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  v_cfg private.fase024_configuracion%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO STRICT v_cfg FROM private.fase024_configuracion WHERE id IS TRUE;
  RETURN pg_catalog.jsonb_build_object(
    'configuracion', pg_catalog.to_jsonb(v_cfg),
    'pg_cron_disponible', pg_catalog.to_regnamespace('cron') IS NOT NULL
      AND pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NOT NULL,
    'avisos_pendientes', (
      SELECT pg_catalog.count(*) FROM private.fase023_eventos_aviso WHERE procesado_en IS NULL
    ),
    'ultimas_corridas', (
      SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(h) ORDER BY h.iniciado_en DESC, h.id_corrida DESC), '[]'::jsonb)
      FROM (
        SELECT * FROM private.fase024_historial_programacion
        ORDER BY iniciado_en DESC, id_corrida DESC LIMIT 10
      ) h
    )
  );
END;
$rpc$;

-- Configurar frecuencia, tamaño de lote y límites de espera de forma idempotente.
CREATE FUNCTION public.agro_admin_configurar_programacion_fases(
  p_clave uuid, p_cron_expresion text, p_tamano_lote integer DEFAULT 100,
  p_lock_timeout_ms integer DEFAULT 3000, p_statement_timeout_ms integer DEFAULT 25000,
  p_max_fallos integer DEFAULT 3
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_cron text := pg_catalog.btrim(coalesce(p_cron_expresion, ''));
  args jsonb := pg_catalog.jsonb_build_object(
    'cron_expresion', v_cron, 'tamano_lote', p_tamano_lote,
    'lock_timeout_ms', p_lock_timeout_ms, 'statement_timeout_ms', p_statement_timeout_ms,
    'max_fallos', p_max_fallos
  );
  anterior private.fase024_configuracion%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;

  respuesta := private.fase024_recibo(actor, p_clave, 'configurar', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  IF NOT private.fase024_cron_valido(v_cron)
     OR p_tamano_lote IS NULL OR p_tamano_lote NOT BETWEEN 1 AND 100
     OR p_lock_timeout_ms IS NULL OR p_lock_timeout_ms NOT BETWEEN 500 AND 15000
     OR p_statement_timeout_ms IS NULL OR p_statement_timeout_ms NOT BETWEEN 5000 AND 120000
     OR p_max_fallos IS NULL OR p_max_fallos NOT BETWEEN 1 AND 10 THEN
    RAISE EXCEPTION 'Parámetros de programación inválidos' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT anterior FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;
  UPDATE private.fase024_configuracion
  SET cron_expresion = v_cron,
      tamano_lote = p_tamano_lote,
      lock_timeout_ms = p_lock_timeout_ms,
      statement_timeout_ms = p_statement_timeout_ms,
      max_fallos_consecutivos = p_max_fallos,
      actualizado_por = actor,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE
  RETURNING pg_catalog.to_jsonb(fase024_configuracion) INTO respuesta;

  INSERT INTO private.fase024_operaciones (
    id_actor, clave_operacion, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, 'configurar', args, pg_catalog.to_jsonb(anterior), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

-- Habilitar o deshabilitar la evaluación programada de forma segura e idempotente.
CREATE FUNCTION public.agro_admin_activar_programacion_fases(
  p_clave uuid, p_habilitar boolean, p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_motivo text := nullif(pg_catalog.btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_object('habilitar', p_habilitar, 'motivo', v_motivo);
  anterior private.fase024_configuracion%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;

  respuesta := private.fase024_recibo(actor, p_clave, 'activar', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  IF p_habilitar IS NULL OR pg_catalog.char_length(v_motivo) > 500 THEN
    RAISE EXCEPTION 'Parámetros de activación inválidos' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT anterior FROM private.fase024_configuracion WHERE id IS TRUE FOR UPDATE;
  UPDATE private.fase024_configuracion
  SET habilitada = p_habilitar,
      fallos_consecutivos = CASE WHEN p_habilitar THEN 0 ELSE fallos_consecutivos END,
      actualizado_por = actor,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE
  RETURNING pg_catalog.to_jsonb(fase024_configuracion) INTO respuesta;

  INSERT INTO private.fase024_operaciones (
    id_actor, clave_operacion, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, 'activar', args, pg_catalog.to_jsonb(anterior), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

-- Ejecuta una recuperación controlada tras interrupción o error, con recibo idempotente.
CREATE FUNCTION public.agro_admin_recuperar_evaluacion_fases(
  p_clave uuid, p_desde_cursor uuid DEFAULT NULL, p_forzar boolean DEFAULT false,
  p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_motivo text := nullif(pg_catalog.btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_object(
    'desde_cursor', p_desde_cursor, 'forzar', p_forzar, 'motivo', v_motivo
  );
  anterior private.fase024_configuracion%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;

  respuesta := private.fase024_recibo(actor, p_clave, 'recuperar', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;

  IF p_forzar IS NULL OR pg_catalog.char_length(v_motivo) > 500 THEN
    RAISE EXCEPTION 'Parámetros de recuperación inválidos' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT anterior FROM private.fase024_configuracion WHERE id IS TRUE;
  respuesta := private.fase024_ejecutar_programado('recuperacion', NULL, p_desde_cursor, p_forzar);

  INSERT INTO private.fase024_operaciones (
    id_actor, clave_operacion, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, 'recuperar', args, pg_catalog.to_jsonb(anterior), respuesta
  );
  RETURN respuesta;
END;
$rpc$;

REVOKE ALL ON FUNCTION private.fase024_cron_valido(text),
  private.fase024_recibo(uuid,uuid,text,jsonb),
  private.fase024_ejecutar_programado(text,date,uuid,boolean),
  private.fase024_sincronizar_pg_cron(),
  public.agro_admin_consultar_programacion_fases(),
  public.agro_admin_configurar_programacion_fases(uuid,text,integer,integer,integer,integer),
  public.agro_admin_activar_programacion_fases(uuid,boolean,text),
  public.agro_admin_recuperar_evaluacion_fases(uuid,uuid,boolean,text)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION public.agro_admin_consultar_programacion_fases(),
  public.agro_admin_configurar_programacion_fases(uuid,text,integer,integer,integer,integer),
  public.agro_admin_activar_programacion_fases(uuid,boolean,text),
  public.agro_admin_recuperar_evaluacion_fases(uuid,uuid,boolean,text)
  TO authenticated;

COMMIT;
