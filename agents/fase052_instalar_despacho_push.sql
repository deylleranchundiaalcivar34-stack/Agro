-- AGRO+ · FASE-05.2: Infraestructura de despacho push seguro para propuestas de cambio de fase.
-- Instalación pasiva (habilitado = false): no envía push, no altera fases, inventario ni controles comerciales,
-- y preserva intacto el flujo existente de chat, negociaciones, compras y pedidos.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase025_notificaciones') IS NULL
     OR pg_catalog.to_regclass('private.fase025_cola_push') IS NULL
     OR pg_catalog.to_regclass('private.fase024_historial_programacion') IS NULL
     OR pg_catalog.to_regclass('public.dispositivos_fcm') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.proname = 'hmac'
         AND pg_catalog.pg_get_function_identity_arguments(p.oid) = 'bytea, bytea, text'
     ) THEN
    RAISE EXCEPTION 'FASE-05.2 requiere FASE-02.4, FASE-02.5, dispositivos_fcm y pgcrypto(hmac).'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Configuración singleton del trabajador push (apagado por defecto hasta completar Vault + Edge Function).
CREATE TABLE IF NOT EXISTS private.fase025_push_config (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  habilitado boolean NOT NULL DEFAULT false,
  cron_expresion text NOT NULL DEFAULT '*/2 * * * *'
    CHECK (cron_expresion ~ '^[0-9*,/ -]{5,64}$'),
  nombre_tarea text NOT NULL DEFAULT 'agro_fase025_despacho_push'
    CHECK (nombre_tarea ~ '^[a-z0-9_]{5,64}$'),
  tamano_lote integer NOT NULL DEFAULT 10 CHECK (tamano_lote BETWEEN 1 AND 50),
  max_reintentos integer NOT NULL DEFAULT 5 CHECK (max_reintentos BETWEEN 1 AND 10),
  max_reintentos_dispositivo integer NOT NULL DEFAULT 3 CHECK (max_reintentos_dispositivo BETWEEN 1 AND 5),
  timeout_http_ms integer NOT NULL DEFAULT 10000 CHECK (timeout_http_ms BETWEEN 2000 AND 20000),
  actor_interno text NOT NULL DEFAULT 'pg_cron_fase025' CHECK (actor_interno = 'pg_cron_fase025'),
  max_fallos_consecutivos integer NOT NULL DEFAULT 5 CHECK (max_fallos_consecutivos BETWEEN 1 AND 20),
  fallos_consecutivos integer NOT NULL DEFAULT 0 CHECK (fallos_consecutivos >= 0),
  ultima_corrida_en timestamptz,
  ultimo_estado text,
  ultimo_resumen jsonb,
  ultimo_error text,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp()
);

INSERT INTO private.fase025_push_config DEFAULT VALUES
ON CONFLICT (id) DO NOTHING;

-- Estado por dispositivo (identificado por hash SHA-256) para evitar reenvíos duplicados y limpiar tokens inválidos.
CREATE TABLE IF NOT EXISTS private.fase025_entregas_push (
  id_cola uuid NOT NULL REFERENCES private.fase025_cola_push(id_cola) ON DELETE CASCADE,
  dispositivo_hash text NOT NULL CHECK (dispositivo_hash ~ '^[0-9a-f]{64}$'),
  intento uuid,
  reservado_hasta timestamptz,
  aceptado_en timestamptz,
  invalidado_en timestamptz,
  permanente_en timestamptz,
  intentos integer NOT NULL DEFAULT 0 CHECK (intentos >= 0),
  ultimo_error text,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  PRIMARY KEY (id_cola, dispositivo_hash)
);

-- Bitácora auditable de solicitudes HTTP enviadas a la Edge Function send-push desde el servidor.
CREATE TABLE IF NOT EXISTS private.fase025_push_envios_http (
  id_envio bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_cola uuid NOT NULL REFERENCES private.fase025_cola_push(id_cola) ON DELETE CASCADE,
  id_solicitud_http bigint,
  actor_interno text NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  conciliado boolean NOT NULL DEFAULT false,
  conciliado_en timestamptz,
  status_http integer,
  detalle text
);

CREATE INDEX IF NOT EXISTS fase025_push_envios_cola_idx
  ON private.fase025_push_envios_http (id_cola, creado_en DESC);

CREATE INDEX IF NOT EXISTS fase025_push_envios_pendientes_idx
  ON private.fase025_push_envios_http (creado_en ASC)
  WHERE conciliado IS FALSE;

ALTER TABLE private.fase025_push_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase025_entregas_push ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase025_push_envios_http ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.fase025_push_config, private.fase025_entregas_push, private.fase025_push_envios_http
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.fase025_push_envios_http_id_envio_seq
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Al encolar una nueva notificación mientras push está activo, pasarla automáticamente a pendiente_envio.
CREATE OR REPLACE FUNCTION private.fase052_trg_cola_push_estado_inicial()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $trg$
BEGIN
  IF NEW.estado = 'pendiente_configuracion_remota'
     AND EXISTS (SELECT 1 FROM private.fase025_push_config WHERE id IS TRUE AND habilitado IS TRUE) THEN
    NEW.estado := 'pendiente_envio';
  END IF;
  RETURN NEW;
END;
$trg$;

DROP TRIGGER IF EXISTS fase052_cola_push_estado_inicial ON private.fase025_cola_push;
CREATE TRIGGER fase052_cola_push_estado_inicial
  BEFORE INSERT ON private.fase025_cola_push
  FOR EACH ROW EXECUTE FUNCTION private.fase052_trg_cola_push_estado_inicial();

-- Autorización autoritativa para send-push (solo service_role tras autenticar identidad interna HMAC).
CREATE OR REPLACE FUNCTION public.fase052_autorizar_push(
  p_id_cola uuid, p_clave_entrega uuid, p_actor_interno text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_cola private.fase025_cola_push%ROWTYPE;
  v_notif private.fase025_notificaciones%ROWTYPE;
  v_prop private.fase023_propuestas%ROWTYPE;
  v_propietario uuid;
BEGIN
  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;
  IF p_id_cola IS NULL OR p_clave_entrega IS NULL OR coalesce(p_actor_interno, '') <> v_cfg.actor_interno THEN
    RAISE EXCEPTION 'Actor interno no autorizado' USING ERRCODE = '42501';
  END IF;

  IF NOT v_cfg.habilitado THEN
    RETURN pg_catalog.jsonb_build_object('autorizado', false, 'estado', 'pausado');
  END IF;

  SELECT * INTO v_cola
  FROM private.fase025_cola_push
  WHERE id_cola = p_id_cola AND clave_entrega = p_clave_entrega
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN pg_catalog.jsonb_build_object('autorizado', false, 'estado', 'inexistente');
  END IF;

  IF v_cola.estado IN ('enviado', 'omitido_sin_dispositivos', 'cancelado') THEN
    RETURN pg_catalog.jsonb_build_object('autorizado', false, 'duplicado', true, 'estado', v_cola.estado);
  END IF;

  SELECT * INTO v_notif FROM private.fase025_notificaciones WHERE id_notificacion = v_cola.id_notificacion;
  SELECT * INTO v_prop FROM private.fase023_propuestas WHERE id_propuesta = v_cola.id_propuesta;
  SELECT p.id_productor INTO v_propietario FROM public.productos p WHERE p.id_producto = v_prop.id_producto;

  -- Cancelar inmediatamente si fue aceptada, rechazada, pospuesta, obsoleta o cambió de dueño.
  IF v_notif.id_notificacion IS NULL
     OR v_notif.estado_aviso <> 'activo'
     OR v_prop.id_propuesta IS NULL
     OR v_prop.estado <> 'pendiente'
     OR v_propietario IS DISTINCT FROM v_cola.id_productor THEN
    UPDATE private.fase025_cola_push
    SET estado = 'cancelado',
        reservado_hasta = NULL,
        cancelado_en = coalesce(cancelado_en, pg_catalog.clock_timestamp()),
        ultimo_error = 'propuesta_no_vigente_o_cambio_titular'
    WHERE id_cola = v_cola.id_cola;
    RETURN pg_catalog.jsonb_build_object('autorizado', false, 'estado', 'cancelado');
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'autorizado', true,
    'id_cola', v_cola.id_cola,
    'clave_entrega', v_cola.clave_entrega,
    'recipient_id', v_cola.id_productor,
    'title', v_cola.titulo,
    'body', v_cola.cuerpo_seguro,
    'data', v_cola.payload
  );
END;
$rpc$;

-- Reserva atómica por dispositivo para evitar envíos duplicados ante reintentos.
CREATE OR REPLACE FUNCTION public.fase052_reservar_dispositivo_push(
  p_id_cola uuid, p_hash text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_prev private.fase025_entregas_push%ROWTYPE;
  v_llave uuid := pg_catalog.gen_random_uuid();
  v_intento uuid;
BEGIN
  IF p_id_cola IS NULL OR p_hash IS NULL OR p_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Parámetros de dispositivo inválidos' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;

  INSERT INTO private.fase025_entregas_push AS e (
    id_cola, dispositivo_hash, intento, reservado_hasta, intentos, actualizado_en
  ) VALUES (
    p_id_cola, p_hash, v_llave, pg_catalog.clock_timestamp() + interval '2 minutes', 1, pg_catalog.clock_timestamp()
  )
  ON CONFLICT (id_cola, dispositivo_hash) DO UPDATE
    SET intento = excluded.intento,
        reservado_hasta = excluded.reservado_hasta,
        intentos = e.intentos + 1,
        actualizado_en = excluded.actualizado_en
    WHERE e.aceptado_en IS NULL
      AND e.invalidado_en IS NULL
      AND e.permanente_en IS NULL
      AND e.intentos < v_cfg.max_reintentos_dispositivo
      AND (e.reservado_hasta IS NULL OR e.reservado_hasta < pg_catalog.clock_timestamp())
  RETURNING intento INTO v_intento;

  IF v_intento IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('estado', 'reservado', 'intento', v_intento);
  END IF;

  SELECT * INTO v_prev FROM private.fase025_entregas_push
  WHERE id_cola = p_id_cola AND dispositivo_hash = p_hash;

  IF v_prev.aceptado_en IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('estado', 'aceptado');
  ELSIF v_prev.invalidado_en IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('estado', 'token_invalido');
  ELSIF v_prev.permanente_en IS NOT NULL OR v_prev.intentos >= v_cfg.max_reintentos_dispositivo THEN
    RETURN pg_catalog.jsonb_build_object('estado', 'agotado');
  END IF;
  RETURN pg_catalog.jsonb_build_object('estado', 'ocupado');
END;
$rpc$;

-- Confirma el resultado por dispositivo y limpia tokens FCM inválidos exclusivamente del propietario afectado.
CREATE OR REPLACE FUNCTION public.fase052_finalizar_dispositivo_push(
  p_id_cola uuid,
  p_hash text,
  p_intento uuid,
  p_resultado text,
  p_token_invalido text DEFAULT NULL,
  p_error text DEFAULT NULL
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  v_productor uuid;
  v_token text := nullif(pg_catalog.btrim(p_token_invalido), '');
BEGIN
  IF p_id_cola IS NULL OR p_hash IS NULL OR p_intento IS NULL
     OR p_resultado NOT IN ('enviado', 'fallo_temporal', 'token_invalido', 'permanente') THEN
    RAISE EXCEPTION 'Parámetros de cierre por dispositivo inválidos' USING ERRCODE = '22023';
  END IF;

  UPDATE private.fase025_entregas_push
  SET aceptado_en = CASE WHEN p_resultado = 'enviado' THEN pg_catalog.clock_timestamp() ELSE aceptado_en END,
      invalidado_en = CASE WHEN p_resultado = 'token_invalido' THEN pg_catalog.clock_timestamp() ELSE invalidado_en END,
      permanente_en = CASE WHEN p_resultado = 'permanente' THEN pg_catalog.clock_timestamp() ELSE permanente_en END,
      ultimo_error = CASE WHEN p_resultado = 'enviado' THEN NULL ELSE pg_catalog.left(p_error, 300) END,
      reservado_hasta = NULL,
      intento = NULL,
      actualizado_en = pg_catalog.clock_timestamp()
  WHERE id_cola = p_id_cola AND dispositivo_hash = p_hash
    AND intento = p_intento AND aceptado_en IS NULL;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF p_resultado = 'token_invalido' AND v_token IS NOT NULL THEN
    SELECT id_productor INTO v_productor FROM private.fase025_cola_push WHERE id_cola = p_id_cola;
    IF v_productor IS NOT NULL THEN
      DELETE FROM public.dispositivos_fcm
      WHERE id_usuario = v_productor AND token = v_token;
    END IF;
  END IF;

  RETURN true;
END;
$rpc$;

-- Cierra o programa reintento de una fila de private.fase025_cola_push tras procesar dispositivos en send-push.
CREATE OR REPLACE FUNCTION public.fase052_cerrar_envio_push(
  p_id_cola uuid,
  p_clave_entrega uuid,
  p_enviados integer,
  p_fallos_temporales integer,
  p_tokens_invalidos integer,
  p_detalle text DEFAULT NULL
) RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_cola private.fase025_cola_push%ROWTYPE;
  v_nuevo_estado text;
BEGIN
  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;
  SELECT * INTO v_cola FROM private.fase025_cola_push
  WHERE id_cola = p_id_cola AND clave_entrega = p_clave_entrega FOR UPDATE;
  IF NOT FOUND THEN
    RETURN 'inexistente';
  END IF;

  IF v_cola.estado IN ('enviado', 'cancelado', 'omitido_sin_dispositivos') THEN
    RETURN v_cola.estado;
  END IF;

  IF coalesce(p_enviados, 0) > 0 AND coalesce(p_fallos_temporales, 0) = 0 THEN
    v_nuevo_estado := 'enviado';
  ELSIF coalesce(p_enviados, 0) = 0 AND coalesce(p_fallos_temporales, 0) = 0
        AND coalesce(p_tokens_invalidos, 0) = 0 THEN
    v_nuevo_estado := 'omitido_sin_dispositivos';
  ELSIF coalesce(p_enviados, 0) = 0 AND coalesce(p_fallos_temporales, 0) = 0
        AND coalesce(p_tokens_invalidos, 0) > 0 THEN
    IF EXISTS (SELECT 1 FROM public.dispositivos_fcm d WHERE d.id_usuario = v_cola.id_productor) THEN
      v_nuevo_estado := 'cancelado';
    ELSE
      v_nuevo_estado := 'omitido_sin_dispositivos';
    END IF;
  ELSIF v_cola.intentos >= v_cfg.max_reintentos THEN
    v_nuevo_estado := 'cancelado';
  ELSE
    v_nuevo_estado := 'fallo_temporal';
  END IF;

  PERFORM private.fase025_confirmar_entrega_push(
    v_cola.id_cola,
    v_nuevo_estado,
    CASE
      WHEN v_nuevo_estado = 'fallo_temporal' THEN coalesce(p_detalle, 'fallo_temporal_fcm')
      ELSE NULL
    END
  );

  IF v_nuevo_estado = 'cancelado' AND coalesce(p_fallos_temporales, 0) > 0 THEN
    UPDATE private.fase025_cola_push
    SET ultimo_error = pg_catalog.left(coalesce(p_detalle, 'reintentos_agotados'), 300)
    WHERE id_cola = v_cola.id_cola;
  END IF;

  UPDATE private.fase025_push_envios_http
  SET conciliado = true,
      conciliado_en = coalesce(conciliado_en, pg_catalog.clock_timestamp()),
      status_http = coalesce(status_http, CASE WHEN v_nuevo_estado = 'fallo_temporal' THEN 503 ELSE 200 END),
      detalle = coalesce(detalle, v_nuevo_estado)
  WHERE id_cola = v_cola.id_cola AND conciliado IS FALSE;

  RETURN v_nuevo_estado;
END;
$rpc$;

-- Reconcilia respuestas asincrónicas previas de pg_net (o reservas vencidas si Edge Function no respondió).
CREATE OR REPLACE FUNCTION private.fase052_conciliar_http_push()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_ev record;
  v_status integer;
  v_err text;
  v_conciliados integer := 0;
  v_reintentos integer := 0;
  v_agotados integer := 0;
BEGIN
  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;

  FOR v_ev IN
    SELECT h.id_envio, h.id_cola, h.id_solicitud_http, h.creado_en,
           q.estado AS estado_cola, q.intentos AS intentos_cola
    FROM private.fase025_push_envios_http h
    JOIN private.fase025_cola_push q ON q.id_cola = h.id_cola
    WHERE h.conciliado IS FALSE
    ORDER BY h.creado_en ASC
    FOR UPDATE OF h SKIP LOCKED
  LOOP
    IF v_ev.estado_cola IN ('enviado', 'omitido_sin_dispositivos', 'cancelado') THEN
      UPDATE private.fase025_push_envios_http
      SET conciliado = true, conciliado_en = pg_catalog.clock_timestamp(), detalle = coalesce(detalle, v_ev.estado_cola)
      WHERE id_envio = v_ev.id_envio;
      v_conciliados := v_conciliados + 1;
      CONTINUE;
    END IF;

    v_status := NULL;
    v_err := NULL;
    IF v_ev.id_solicitud_http IS NOT NULL AND pg_catalog.to_regclass('net._http_response') IS NOT NULL THEN
      EXECUTE 'SELECT status_code, error_msg FROM net._http_response WHERE id = $1'
        INTO v_status, v_err USING v_ev.id_solicitud_http;
    END IF;

    IF v_status IS NULL AND v_err IS NULL AND v_ev.creado_en > pg_catalog.clock_timestamp() - interval '3 minutes' THEN
      CONTINUE;
    END IF;

    IF v_status BETWEEN 200 AND 299 AND v_ev.estado_cola = 'fallo_temporal' THEN
      UPDATE private.fase025_push_envios_http
      SET conciliado = true, conciliado_en = pg_catalog.clock_timestamp(), status_http = v_status
      WHERE id_envio = v_ev.id_envio;
      v_conciliados := v_conciliados + 1;
      CONTINUE;
    END IF;

    IF v_ev.intentos_cola >= v_cfg.max_reintentos THEN
      PERFORM private.fase025_confirmar_entrega_push(v_ev.id_cola, 'cancelado', NULL);
      UPDATE private.fase025_cola_push
      SET ultimo_error = pg_catalog.left(coalesce(v_err, 'http_' || coalesce(v_status::text, 'timeout')), 300)
      WHERE id_cola = v_ev.id_cola;
      v_agotados := v_agotados + 1;
    ELSE
      PERFORM private.fase025_confirmar_entrega_push(
        v_ev.id_cola, 'fallo_temporal', coalesce(v_err, 'http_' || coalesce(v_status::text, 'timeout'))
      );
      v_reintentos := v_reintentos + 1;
    END IF;

    UPDATE private.fase025_push_envios_http
    SET conciliado = true,
        conciliado_en = pg_catalog.clock_timestamp(),
        status_http = v_status,
        detalle = pg_catalog.left(coalesce(v_err, 'http_' || coalesce(v_status::text, 'timeout')), 300)
    WHERE id_envio = v_ev.id_envio;
    v_conciliados := v_conciliados + 1;
  END LOOP;

  RETURN pg_catalog.jsonb_build_object('conciliados', v_conciliados, 'reintentos', v_reintentos, 'agotados', v_agotados);
END;
$fn$;

-- Despachador seguro servidor -> send-push con Vault + HMAC-SHA256 (sin suplantar usuarios).
CREATE OR REPLACE FUNCTION private.fase052_despachar_push_programado(p_forzar boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_conciliacion jsonb := '{}'::jsonb;
  v_hmac_schema text;
  v_url text;
  v_secret text;
  v_gateway_jwt text;
  v_item record;
  v_ts text;
  v_nonce text;
  v_firma text;
  v_headers jsonb;
  v_body jsonb;
  v_req_id bigint;
  v_enviados_http integer := 0;
  v_cancelados integer := 0;
  v_pendientes_backoff integer := 0;
  v_resumen jsonb;
BEGIN
  IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('agro:fase025:push_worker', 0)) THEN
    RETURN pg_catalog.jsonb_build_object('ejecutado', false, 'estado', 'omitido_solapamiento');
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;
  v_conciliacion := private.fase052_conciliar_http_push();

  IF NOT v_cfg.habilitado AND NOT p_forzar THEN
    RETURN pg_catalog.jsonb_build_object('ejecutado', false, 'estado', 'omitido_deshabilitado', 'conciliacion', v_conciliacion);
  END IF;

  -- Cancelar automáticamente entregas de propuestas ya resueltas, pospuestas, obsoletas o con cambio de titular.
  WITH cancelables AS (
    UPDATE private.fase025_cola_push q
    SET estado = 'cancelado',
        reservado_hasta = NULL,
        cancelado_en = coalesce(q.cancelado_en, pg_catalog.clock_timestamp()),
        ultimo_error = CASE
          WHEN q.intentos >= v_cfg.max_reintentos THEN 'reintentos_agotados'
          ELSE 'propuesta_cerrada_o_pospuesta'
        END
    FROM private.fase025_notificaciones n, private.fase023_propuestas pr, public.productos p
    WHERE q.id_notificacion = n.id_notificacion
      AND q.id_propuesta = pr.id_propuesta
      AND p.id_producto = pr.id_producto
      AND q.estado IN ('pendiente_envio', 'fallo_temporal')
      AND (
        pr.estado <> 'pendiente'
        OR n.estado_aviso <> 'activo'
        OR p.id_productor IS DISTINCT FROM q.id_productor
        OR q.intentos >= v_cfg.max_reintentos
      )
    RETURNING q.id_cola
  )
  SELECT count(*) INTO v_cancelados FROM cancelables;

  IF NOT EXISTS (
    SELECT 1 FROM private.fase025_cola_push
    WHERE estado IN ('pendiente_envio', 'fallo_temporal')
       OR (estado = 'reservado' AND reservado_hasta < pg_catalog.clock_timestamp())
  ) THEN
    v_resumen := pg_catalog.jsonb_build_object(
      'ejecutado', true, 'estado', 'sin_pendientes',
      'cancelados', v_cancelados, 'conciliacion', v_conciliacion
    );
    UPDATE private.fase025_push_config
    SET ultima_corrida_en = pg_catalog.clock_timestamp(),
        ultimo_estado = 'sin_pendientes',
        ultimo_resumen = v_resumen
    WHERE id IS TRUE;
    RETURN v_resumen;
  END IF;

  IF pg_catalog.to_regnamespace('net') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'net' AND p.proname = 'http_post'
     ) THEN
    RAISE EXCEPTION 'pg_net no está instalada para despachar push.' USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN
    RAISE EXCEPTION 'supabase_vault no está disponible.' USING ERRCODE = '55000';
  END IF;

  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_edge_url'' LIMIT 1' INTO v_url;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_push_hmac_secret'' LIMIT 1' INTO v_secret;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_gateway_jwt'' LIMIT 1' INTO v_gateway_jwt;

  IF nullif(pg_catalog.btrim(v_url), '') IS NULL OR nullif(pg_catalog.btrim(v_secret), '') IS NULL THEN
    UPDATE private.fase025_push_config
    SET ultima_corrida_en = pg_catalog.clock_timestamp(),
        ultimo_estado = 'pendiente_secretos_vault',
        ultimo_error = 'Faltan secretos agro_fase052_edge_url o agro_fase052_push_hmac_secret en Vault'
    WHERE id IS TRUE;
    RETURN pg_catalog.jsonb_build_object('ejecutado', false, 'estado', 'pendiente_secretos_vault');
  END IF;

  SELECT n.nspname INTO v_hmac_schema
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE p.proname = 'hmac' AND pg_catalog.pg_get_function_identity_arguments(p.oid) = 'bytea, bytea, text'
  LIMIT 1;

  FOR v_item IN
    SELECT q.id_cola, q.clave_entrega, q.estado, q.intentos,
           coalesce((
             SELECT pg_catalog.max(h.creado_en) FROM private.fase025_push_envios_http h WHERE h.id_cola = q.id_cola
           ), '-infinity'::timestamptz) AS ultimo_envio_en
    FROM private.fase025_cola_push q
    JOIN private.fase025_notificaciones n ON n.id_notificacion = q.id_notificacion
    JOIN private.fase023_propuestas pr ON pr.id_propuesta = q.id_propuesta
    JOIN public.productos p ON p.id_producto = pr.id_producto
    WHERE pr.estado = 'pendiente'
      AND n.estado_aviso = 'activo'
      AND p.id_productor = q.id_productor
      AND q.intentos < v_cfg.max_reintentos
      AND (
        q.estado IN ('pendiente_envio', 'fallo_temporal')
        OR (q.estado = 'reservado' AND q.reservado_hasta < pg_catalog.clock_timestamp())
      )
    ORDER BY q.creado_en ASC, q.id_cola ASC
    LIMIT v_cfg.tamano_lote
    FOR UPDATE OF q SKIP LOCKED
  LOOP
    -- Backoff exponencial para fallo_temporal (1m, 2m, 4m, 8m, 16m).
    IF v_item.estado = 'fallo_temporal'
       AND v_item.ultimo_envio_en + pg_catalog.make_interval(mins => (1 << least(greatest(v_item.intentos - 1, 0), 4)))
           > pg_catalog.clock_timestamp() THEN
      v_pendientes_backoff := v_pendientes_backoff + 1;
      CONTINUE;
    END IF;

    UPDATE private.fase025_cola_push
    SET estado = 'reservado',
        intentos = intentos + 1,
        reservado_hasta = pg_catalog.clock_timestamp() + interval '2 minutes'
    WHERE id_cola = v_item.id_cola;

    v_ts := floor(extract(epoch from pg_catalog.clock_timestamp()))::bigint::text;
    v_nonce := pg_catalog.gen_random_uuid()::text;

    EXECUTE pg_catalog.format(
      'SELECT pg_catalog.encode(%I.hmac(pg_catalog.convert_to($1, ''UTF8''), pg_catalog.convert_to($2, ''UTF8''), ''sha256''), ''hex'')',
      v_hmac_schema
    ) INTO v_firma USING
      (v_ts || '.' || v_nonce || '.phase_proposal.' || v_item.id_cola::text || '.' || v_item.clave_entrega::text),
      v_secret;

    v_headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'x-agro-internal-actor', v_cfg.actor_interno,
      'x-agro-internal-timestamp', v_ts,
      'x-agro-internal-nonce', v_nonce,
      'x-agro-internal-signature', v_firma
    );
    IF nullif(pg_catalog.btrim(v_gateway_jwt), '') IS NOT NULL THEN
      v_headers := v_headers || pg_catalog.jsonb_build_object('Authorization', 'Bearer ' || v_gateway_jwt);
    END IF;

    v_body := pg_catalog.jsonb_build_object(
      'event_type', 'phase_proposal',
      'queue_id', v_item.id_cola,
      'delivery_key', v_item.clave_entrega
    );

    EXECUTE 'SELECT net.http_post(url => $1, body => $2, params => ''{}''::jsonb, headers => $3, timeout_milliseconds => $4)'
      INTO v_req_id
      USING v_url, v_body, v_headers, v_cfg.timeout_http_ms;

    INSERT INTO private.fase025_push_envios_http (id_cola, id_solicitud_http, actor_interno)
    VALUES (v_item.id_cola, v_req_id, v_cfg.actor_interno);

    v_enviados_http := v_enviados_http + 1;
  END LOOP;

  v_resumen := pg_catalog.jsonb_build_object(
    'ejecutado', true,
    'estado', 'completado',
    'enviados_http', v_enviados_http,
    'cancelados', v_cancelados,
    'en_espera_backoff', v_pendientes_backoff,
    'conciliacion', v_conciliacion
  );

  UPDATE private.fase025_push_config
  SET ultima_corrida_en = pg_catalog.clock_timestamp(),
      ultimo_estado = 'completado',
      ultimo_resumen = v_resumen,
      fallos_consecutivos = 0,
      ultimo_error = NULL
  WHERE id IS TRUE;

  RETURN v_resumen;
EXCEPTION WHEN OTHERS THEN
  UPDATE private.fase025_push_config
  SET ultima_corrida_en = pg_catalog.clock_timestamp(),
      ultimo_estado = 'error_controlado',
      fallos_consecutivos = fallos_consecutivos + 1,
      ultimo_error = pg_catalog.left(SQLERRM, 300),
      habilitado = CASE
        WHEN fallos_consecutivos + 1 >= max_fallos_consecutivos THEN false
        ELSE habilitado
      END
  WHERE id IS TRUE;
  RETURN pg_catalog.jsonb_build_object('ejecutado', false, 'estado', 'error_controlado', 'error', SQLERRM);
END;
$fn$;

-- Disparo inmediato tras una corrida programada que haya generado o reactivado propuestas;
-- nunca revierte propuestas ni avisos internos si falla el transporte HTTP.
CREATE OR REPLACE FUNCTION private.fase052_trg_despachar_tras_evaluacion()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $trg$
BEGIN
  IF EXISTS (SELECT 1 FROM private.fase025_push_config WHERE id IS TRUE AND habilitado IS TRUE) THEN
    BEGIN
      PERFORM private.fase052_despachar_push_programado(false);
    EXCEPTION WHEN OTHERS THEN
      UPDATE private.fase025_push_config
      SET ultimo_estado = 'error_disparo_inmediato',
          ultimo_error = pg_catalog.left(SQLERRM, 300)
      WHERE id IS TRUE;
    END;
  END IF;
  RETURN NEW;
END;
$trg$;

DROP TRIGGER IF EXISTS fase052_historial_despachar_push ON private.fase024_historial_programacion;
CREATE TRIGGER fase052_historial_despachar_push
  AFTER UPDATE OF estado ON private.fase024_historial_programacion
  FOR EACH ROW
  WHEN (NEW.estado = 'completado' AND (NEW.generadas > 0 OR NEW.reactivadas > 0))
  EXECUTE FUNCTION private.fase052_trg_despachar_tras_evaluacion();

-- Sincroniza la tarea secundaria de barrido/reintentos push en pg_cron sin duplicados.
CREATE OR REPLACE FUNCTION private.fase052_sincronizar_pg_cron()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_cfg private.fase025_push_config%ROWTYPE;
  v_jobid bigint;
  v_dup record;
  v_comando text := 'SELECT private.fase052_despachar_push_programado();';
BEGIN
  IF pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regprocedure('cron.schedule(text,text,text)') IS NULL
     OR pg_catalog.to_regclass('cron.job') IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('pg_cron_disponible', false, 'accion', 'omitido');
  END IF;

  SELECT * INTO STRICT v_cfg FROM private.fase025_push_config WHERE id IS TRUE;

  FOR v_dup IN
    SELECT jobid FROM cron.job
    WHERE (command ILIKE '%fase052_despachar_push_programado%' AND jobname IS DISTINCT FROM v_cfg.nombre_tarea)
  LOOP
    EXECUTE 'SELECT cron.unschedule($1)' USING v_dup.jobid;
  END LOOP;

  EXECUTE 'SELECT jobid FROM cron.job WHERE jobname = $1 LIMIT 1' INTO v_jobid USING v_cfg.nombre_tarea;
  IF v_cfg.habilitado THEN
    EXECUTE 'SELECT cron.schedule($1, $2, $3)'
      INTO v_jobid USING v_cfg.nombre_tarea, v_cfg.cron_expresion, v_comando;
    RETURN pg_catalog.jsonb_build_object(
      'pg_cron_disponible', true, 'accion', 'programada',
      'jobid', v_jobid, 'nombre_tarea', v_cfg.nombre_tarea, 'cron_expresion', v_cfg.cron_expresion
    );
  ELSIF v_jobid IS NOT NULL THEN
    EXECUTE 'SELECT cron.unschedule($1)' USING v_jobid;
    RETURN pg_catalog.jsonb_build_object('pg_cron_disponible', true, 'accion', 'desprogramada', 'jobid', v_jobid);
  END IF;

  RETURN pg_catalog.jsonb_build_object('pg_cron_disponible', true, 'accion', 'sin_tarea_activa');
END;
$fn$;

REVOKE ALL ON FUNCTION private.fase052_trg_cola_push_estado_inicial(),
  private.fase052_conciliar_http_push(),
  private.fase052_despachar_push_programado(boolean),
  private.fase052_trg_despachar_tras_evaluacion(),
  private.fase052_sincronizar_pg_cron(),
  public.fase052_autorizar_push(uuid,uuid,text),
  public.fase052_reservar_dispositivo_push(uuid,text),
  public.fase052_finalizar_dispositivo_push(uuid,text,uuid,text,text,text),
  public.fase052_cerrar_envio_push(uuid,uuid,integer,integer,integer,text)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION public.fase052_autorizar_push(uuid,uuid,text),
  public.fase052_reservar_dispositivo_push(uuid,text),
  public.fase052_finalizar_dispositivo_push(uuid,text,uuid,text,text,text),
  public.fase052_cerrar_envio_push(uuid,uuid,integer,integer,integer,text)
  TO service_role;

COMMIT;
