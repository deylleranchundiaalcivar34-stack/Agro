-- FASE-02.5. Notificaciones internas, outbox, estado de lectura, cola push y deep-link.
-- Migración formal FASE-02.5; instala bandeja interna y cola push pasiva sin activar pg_net ni FCM.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

-- Exige FASE-02.3 y la tabla de alertas existente en Agro+.
DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase023_propuestas') IS NULL
     OR pg_catalog.to_regclass('private.fase023_eventos_aviso') IS NULL
     OR pg_catalog.to_regprocedure('private.fase023_requisitos_transicion(text,text,date)') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL
     OR pg_catalog.to_regclass('public.alertas_notificaciones') IS NULL THEN
    RAISE EXCEPTION 'FASE-02.5 requiere FASE-02.3 y public.alertas_notificaciones instaladas.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Registro autoritativo de avisos internos por propuesta y ciclo (evita duplicados y soporta reactivación).
CREATE TABLE private.fase025_notificaciones (
  id_notificacion uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  id_evento_origen uuid REFERENCES private.fase023_eventos_aviso(id_evento) ON DELETE CASCADE,
  id_propuesta uuid NOT NULL REFERENCES private.fase023_propuestas(id_propuesta) ON DELETE CASCADE,
  id_productor uuid NOT NULL REFERENCES public.usuarios(id_usuario),
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  ciclo_aviso integer NOT NULL DEFAULT 1 CHECK (ciclo_aviso >= 1),
  clave_deduplicacion text NOT NULL UNIQUE,
  tipo_transicion text NOT NULL CHECK (tipo_transicion IN (
    'preventa_a_venta_directa',
    'venta_directa_a_canales_alternativos',
    'canales_alternativos_a_aprovechamiento_organico'
  )),
  fase_origen text NOT NULL CHECK (fase_origen IN ('preventa','venta directa','canales alternativos')),
  fase_destino text NOT NULL CHECK (fase_destino IN ('venta directa','canales alternativos','aprovechamiento orgánico')),
  titulo varchar(150) NOT NULL,
  mensaje_cuerpo text NOT NULL,
  estado_propuesta text NOT NULL CHECK (estado_propuesta IN ('pendiente','pospuesta','aceptada','rechazada','obsoleta')),
  estado_aviso text NOT NULL CHECK (estado_aviso IN ('activo','resuelto','archivado')),
  motivo_cierre text,
  id_alerta_publica uuid,
  creado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  leida_en timestamptz,
  resuelto_en timestamptz,
  UNIQUE (id_propuesta, ciclo_aviso),
  CHECK (
    (estado_aviso = 'activo' AND resuelto_en IS NULL)
    OR (estado_aviso IN ('resuelto','archivado') AND resuelto_en IS NOT NULL)
  )
);

-- Como máximo un aviso activo simultáneo por propuesta.
CREATE UNIQUE INDEX fase025_notificacion_activa_unica_idx
  ON private.fase025_notificaciones (id_propuesta)
  WHERE estado_aviso = 'activo';

CREATE INDEX fase025_notificaciones_bandeja_idx
  ON private.fase025_notificaciones (id_productor, estado_aviso, leida_en, creado_en DESC, id_notificacion DESC);

CREATE INDEX fase025_notificaciones_alerta_publica_idx
  ON private.fase025_notificaciones (id_alerta_publica)
  WHERE id_alerta_publica IS NOT NULL;

-- Cola privada desacoplada para futura entrega Push móvil (FCM vía pg_net/worker cuando se habilite).
-- Diferencia explícitamente el aviso in-app de la notificación push externa al teléfono.
CREATE TABLE private.fase025_cola_push (
  id_cola uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  id_notificacion uuid NOT NULL UNIQUE REFERENCES private.fase025_notificaciones(id_notificacion) ON DELETE CASCADE,
  id_propuesta uuid NOT NULL,
  id_productor uuid NOT NULL,
  clave_entrega uuid NOT NULL UNIQUE,
  canal text NOT NULL DEFAULT 'fcm' CHECK (canal IN ('fcm')),
  titulo varchar(150) NOT NULL,
  cuerpo_seguro text NOT NULL,
  payload jsonb NOT NULL,
  estado text NOT NULL DEFAULT 'pendiente_configuracion_remota' CHECK (estado IN (
    'pendiente_configuracion_remota',
    'pendiente_envio',
    'reservado',
    'enviado',
    'omitido_sin_dispositivos',
    'cancelado',
    'fallo_temporal'
  )),
  intentos integer NOT NULL DEFAULT 0 CHECK (intentos >= 0),
  ultimo_error text,
  reservado_hasta timestamptz,
  creado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  enviado_en timestamptz,
  cancelado_en timestamptz
);

CREATE INDEX fase025_cola_push_estado_idx
  ON private.fase025_cola_push (estado, creado_en ASC)
  WHERE estado IN ('pendiente_envio','reservado','fallo_temporal');

ALTER TABLE private.fase025_notificaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase025_cola_push ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.fase025_notificaciones, private.fase025_cola_push
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Helper puro para construir tipo de transición, textos seguros y ruta Flutter.
CREATE FUNCTION private.fase025_construir_contenido(
  p_fase_origen text, p_fase_destino text, p_nombre_producto text, p_es_reactivacion boolean DEFAULT false
) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = ''
AS $fn$
  SELECT pg_catalog.jsonb_build_object(
    'tipo_transicion', CASE
      WHEN p_fase_origen = 'preventa' AND p_fase_destino = 'venta directa'
        THEN 'preventa_a_venta_directa'
      WHEN p_fase_origen = 'venta directa' AND p_fase_destino = 'canales alternativos'
        THEN 'venta_directa_a_canales_alternativos'
      ELSE 'canales_alternativos_a_aprovechamiento_organico'
    END,
    'titulo', CASE
      WHEN p_fase_origen = 'preventa' AND p_fase_destino = 'venta directa' THEN
        CASE WHEN p_es_reactivacion THEN 'Recordatorio: pasar a Venta directa'
             ELSE 'Propuesta: pasar a Venta directa' END
      WHEN p_fase_origen = 'venta directa' AND p_fase_destino = 'canales alternativos' THEN
        CASE WHEN p_es_reactivacion THEN 'Recordatorio: pasar a Canales alternativos'
             ELSE 'Propuesta: pasar a Canales alternativos' END
      ELSE
        CASE WHEN p_es_reactivacion THEN 'Recordatorio: Aprovechamiento orgánico'
             ELSE 'Propuesta: Aprovechamiento orgánico' END
    END,
    'mensaje_cuerpo', CASE
      WHEN p_fase_origen = 'preventa' AND p_fase_destino = 'venta directa'
        THEN 'Tu lote "' || coalesce(nullif(pg_catalog.btrim(p_nombre_producto), ''), 'producto')
          || '" cumple las condiciones para pasar de Preventa a Venta directa. Revisa y confirma cantidad, unidad y precio.'
      WHEN p_fase_origen = 'venta directa' AND p_fase_destino = 'canales alternativos'
        THEN 'Tu lote "' || coalesce(nullif(pg_catalog.btrim(p_nombre_producto), ''), 'producto')
          || '" alcanzó el criterio para pasar a Canales alternativos. Revisa y confirma la transición.'
      ELSE 'Tu lote "' || coalesce(nullif(pg_catalog.btrim(p_nombre_producto), ''), 'producto')
          || '" cumplió el periodo comercial para Aprovechamiento orgánico. Revisa y confirma el retiro de ventas.'
    END,
    'cuerpo_push', 'Abre Agro+ para revisar la propuesta de cambio de fase.'
  );
$fn$;

-- Proyecta o cierra de forma segura el espejo en public.alertas_notificaciones sin depender de
-- columnas opcionales de fixtures antiguos y respetando el diseño actual de la campana de perfil.
CREATE FUNCTION private.fase025_proyectar_alerta_publica(
  p_accion text,
  p_id_alerta uuid,
  p_id_productor uuid,
  p_id_propuesta uuid,
  p_titulo text DEFAULT NULL,
  p_cuerpo text DEFAULT NULL
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_tiene_ref boolean;
  v_tiene_leida boolean;
  v_nueva_alerta uuid;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
      AND a.attname = 'referencia_tipo' AND NOT a.attisdropped
  ) AND EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
      AND a.attname = 'referencia_id' AND NOT a.attisdropped
  ) INTO v_tiene_ref;

  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
      AND a.attname = 'leida' AND NOT a.attisdropped
  ) INTO v_tiene_leida;

  IF p_accion = 'crear' THEN
    IF v_tiene_ref THEN
      EXECUTE 'INSERT INTO public.alertas_notificaciones (
          id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
        ) VALUES ($1, $2, $3, ''propuesta_fase'', $4)
        RETURNING id_notificacion'
        INTO v_nueva_alerta
        USING p_id_productor, pg_catalog.left(p_titulo, 150), p_cuerpo, p_id_propuesta;
    ELSE
      INSERT INTO public.alertas_notificaciones (id_usuario_receptor, titulo, mensaje_cuerpo)
      VALUES (p_id_productor, pg_catalog.left(p_titulo, 150), p_cuerpo)
      RETURNING id_notificacion INTO v_nueva_alerta;
    END IF;
    RETURN v_nueva_alerta;
  ELSIF p_accion = 'marcar_leida' AND p_id_alerta IS NOT NULL AND v_tiene_leida THEN
    EXECUTE 'UPDATE public.alertas_notificaciones
      SET leida = true
      WHERE id_notificacion = $1 AND id_usuario_receptor = $2 AND leida IS DISTINCT FROM true'
      USING p_id_alerta, p_id_productor;
  END IF;
  RETURN p_id_alerta;
END;
$fn$;

-- Materializa una notificación autoritativa + cola push a partir de una propuesta y ciclo.
CREATE FUNCTION private.fase025_registrar_aviso(
  p_id_evento uuid,
  p_id_propuesta uuid,
  p_ciclo integer,
  p_es_reactivacion boolean DEFAULT false
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_prop private.fase023_propuestas%ROWTYPE;
  v_nombre_producto text;
  v_contenido jsonb;
  v_clave text;
  v_clave_entrega uuid;
  v_notif_id uuid;
  v_alerta_id uuid;
BEGIN
  SELECT * INTO v_prop FROM private.fase023_propuestas WHERE id_propuesta = p_id_propuesta;
  IF NOT FOUND OR v_prop.estado <> 'pendiente' THEN
    RETURN NULL;
  END IF;

  SELECT p.nombre_producto INTO v_nombre_producto
  FROM public.productos p
  WHERE p.id_producto = v_prop.id_producto;

  -- Validar pertenencia consistente del lote antes de emitir cualquier aviso.
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  v_clave := 'fase_propuesta:' || v_prop.id_propuesta::text || ':c' || p_ciclo::text;
  SELECT n.id_notificacion INTO v_notif_id
  FROM private.fase025_notificaciones n
  WHERE n.clave_deduplicacion = v_clave;
  IF FOUND THEN
    RETURN v_notif_id;
  END IF;

  -- Archivar cualquier ciclo previo activo de esta misma propuesta antes de insertar el nuevo.
  UPDATE private.fase025_notificaciones
  SET estado_aviso = 'archivado',
      motivo_cierre = coalesce(motivo_cierre, 'reemplazado_por_reactivacion'),
      resuelto_en = coalesce(resuelto_en, pg_catalog.statement_timestamp()),
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id_propuesta = v_prop.id_propuesta AND estado_aviso = 'activo';

  v_contenido := private.fase025_construir_contenido(
    v_prop.fase_origen, v_prop.fase_destino, v_nombre_producto, p_es_reactivacion
  );

  INSERT INTO private.fase025_notificaciones (
    id_evento_origen, id_propuesta, id_productor, id_producto, ciclo_aviso, clave_deduplicacion,
    tipo_transicion, fase_origen, fase_destino, titulo, mensaje_cuerpo,
    estado_propuesta, estado_aviso
  ) VALUES (
    p_id_evento, v_prop.id_propuesta, v_prop.id_productor, v_prop.id_producto, p_ciclo, v_clave,
    v_contenido->>'tipo_transicion', v_prop.fase_origen, v_prop.fase_destino,
    pg_catalog.left(v_contenido->>'titulo', 150), v_contenido->>'mensaje_cuerpo',
    v_prop.estado, 'activo'
  )
  ON CONFLICT (clave_deduplicacion) DO NOTHING
  RETURNING id_notificacion INTO v_notif_id;

  IF v_notif_id IS NULL THEN
    SELECT n.id_notificacion INTO v_notif_id
    FROM private.fase025_notificaciones n
    WHERE n.clave_deduplicacion = v_clave;
    RETURN v_notif_id;
  END IF;

  v_alerta_id := private.fase025_proyectar_alerta_publica(
    'crear', NULL, v_prop.id_productor, v_prop.id_propuesta,
    v_contenido->>'titulo', v_contenido->>'mensaje_cuerpo'
  );

  IF v_alerta_id IS NOT NULL THEN
    UPDATE private.fase025_notificaciones
    SET id_alerta_publica = v_alerta_id
    WHERE id_notificacion = v_notif_id;
  END IF;

  v_clave_entrega := pg_catalog.md5('agro:fase025:push:' || v_clave)::uuid;
  INSERT INTO private.fase025_cola_push (
    id_notificacion, id_propuesta, id_productor, clave_entrega,
    titulo, cuerpo_seguro, payload
  ) VALUES (
    v_notif_id,
    v_prop.id_propuesta,
    v_prop.id_productor,
    v_clave_entrega,
    pg_catalog.left(v_contenido->>'titulo', 150),
    v_contenido->>'cuerpo_push',
    pg_catalog.jsonb_build_object(
      'kind', 'phase_proposal',
      'event_id', 'phase_proposal:' || v_clave_entrega::text,
      'proposal_id', v_prop.id_propuesta,
      'product_id', v_prop.id_producto,
      'notification_id', v_notif_id,
      'transition', v_contenido->>'tipo_transicion',
      'route', '/products/' || v_prop.id_producto::text || '?propuesta=' || v_prop.id_propuesta::text
    )
  ) ON CONFLICT (id_notificacion) DO NOTHING;

  RETURN v_notif_id;
END;
$fn$;

-- Procesa el outbox private.fase023_eventos_aviso de forma idempotente y segura ante concurrencia.
CREATE FUNCTION private.fase025_sincronizar_avisos(
  p_propuesta uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_ev record;
  v_procesados integer := 0;
  v_omitidos integer := 0;
  v_notif_id uuid;
BEGIN
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Límite de procesamiento de avisos inválido' USING ERRCODE = '22023';
  END IF;

  FOR v_ev IN
    SELECT ev.id_evento, ev.id_propuesta
    FROM private.fase023_eventos_aviso ev
    WHERE ev.procesado_en IS NULL
      AND (p_propuesta IS NULL OR ev.id_propuesta = p_propuesta)
    ORDER BY ev.creado_en ASC, ev.id_evento ASC
    LIMIT p_limite
    FOR UPDATE OF ev SKIP LOCKED
  LOOP
    v_notif_id := private.fase025_registrar_aviso(v_ev.id_evento, v_ev.id_propuesta, 1, false);
    UPDATE private.fase023_eventos_aviso
    SET procesado_en = pg_catalog.clock_timestamp()
    WHERE id_evento = v_ev.id_evento;

    IF v_notif_id IS NOT NULL THEN
      v_procesados := v_procesados + 1;
    ELSE
      v_omitidos := v_omitidos + 1;
    END IF;
  END LOOP;

  RETURN pg_catalog.jsonb_build_object(
    'procesados', v_procesados,
    'omitidos', v_omitidos
  );
END;
$fn$;

-- Trigger sobre el outbox private.fase023_eventos_aviso para despachar al crear una propuesta nueva.
CREATE FUNCTION private.fase025_trg_evento_aviso()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $trg$
DECLARE
  v_notif_id uuid;
BEGIN
  v_notif_id := private.fase025_registrar_aviso(NEW.id_evento, NEW.id_propuesta, 1, false);
  UPDATE private.fase023_eventos_aviso
  SET procesado_en = pg_catalog.clock_timestamp()
  WHERE id_evento = NEW.id_evento AND procesado_en IS NULL;
  RETURN NEW;
END;
$trg$;

CREATE TRIGGER fase025_eventos_aviso_despachar
  AFTER INSERT ON private.fase023_eventos_aviso
  FOR EACH ROW EXECUTE FUNCTION private.fase025_trg_evento_aviso();

-- Trigger sobre private.fase023_propuestas para sincronizar aceptación, rechazo, posposición,
-- reactivación e invalidación sin duplicar notificaciones ni dejar globos huérfanos.
CREATE FUNCTION private.fase025_trg_cambio_propuesta()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $trg$
DECLARE
  v_ciclo integer;
  v_alerta record;
  v_evento_id uuid;
  v_nuevo_estado_aviso text;
BEGIN
  IF NEW.estado IS NOT DISTINCT FROM OLD.estado
     AND NEW.motivo_invalidacion IS NOT DISTINCT FROM OLD.motivo_invalidacion THEN
    RETURN NEW;
  END IF;

  -- Caso 1: Reactivación desde 'pospuesta' -> 'pendiente' abre un nuevo ciclo no leído.
  IF OLD.estado = 'pospuesta' AND NEW.estado = 'pendiente' THEN
    FOR v_alerta IN
      SELECT id_alerta_publica, id_productor
      FROM private.fase025_notificaciones
      WHERE id_propuesta = NEW.id_propuesta AND id_alerta_publica IS NOT NULL
    LOOP
      PERFORM private.fase025_proyectar_alerta_publica(
        'marcar_leida', v_alerta.id_alerta_publica, v_alerta.id_productor, NEW.id_propuesta
      );
    END LOOP;

    SELECT coalesce(pg_catalog.max(ciclo_aviso), 0) + 1 INTO v_ciclo
    FROM private.fase025_notificaciones
    WHERE id_propuesta = NEW.id_propuesta;

    SELECT ev.id_evento INTO v_evento_id
    FROM private.fase023_eventos_aviso ev
    WHERE ev.id_propuesta = NEW.id_propuesta;

    PERFORM private.fase025_registrar_aviso(v_evento_id, NEW.id_propuesta, v_ciclo, true);
    RETURN NEW;
  END IF;

  -- Caso 2: Cierre o posposición de una propuesta.
  IF NEW.estado IN ('pospuesta', 'aceptada', 'rechazada', 'obsoleta') THEN
    v_nuevo_estado_aviso := CASE
      WHEN NEW.estado IN ('aceptada', 'rechazada') THEN 'resuelto'
      ELSE 'archivado'
    END;

    FOR v_alerta IN
      SELECT id_notificacion, id_alerta_publica, id_productor
      FROM private.fase025_notificaciones
      WHERE id_propuesta = NEW.id_propuesta
        AND (
          estado_aviso = 'activo'
          OR ciclo_aviso = (
            SELECT pg_catalog.max(x.ciclo_aviso)
            FROM private.fase025_notificaciones x
            WHERE x.id_propuesta = NEW.id_propuesta
          )
        )
      FOR UPDATE
    LOOP
      UPDATE private.fase025_notificaciones
      SET estado_propuesta = NEW.estado,
          estado_aviso = v_nuevo_estado_aviso,
          motivo_cierre = CASE
            WHEN NEW.estado = 'obsoleta' THEN NEW.motivo_invalidacion
            WHEN NEW.estado = 'rechazada' THEN NEW.motivo_resolucion
            ELSE motivo_cierre
          END,
          resuelto_en = coalesce(resuelto_en, NEW.resuelta_en, pg_catalog.statement_timestamp()),
          leida_en = CASE
            WHEN NEW.estado IN ('aceptada', 'rechazada', 'obsoleta')
              THEN coalesce(leida_en, pg_catalog.statement_timestamp())
            ELSE leida_en
          END,
          actualizado_en = pg_catalog.statement_timestamp()
      WHERE id_notificacion = v_alerta.id_notificacion;

      UPDATE private.fase025_cola_push
      SET estado = 'cancelado',
          cancelado_en = coalesce(cancelado_en, pg_catalog.clock_timestamp())
      WHERE id_notificacion = v_alerta.id_notificacion
        AND estado IN ('pendiente_configuracion_remota','pendiente_envio','reservado','fallo_temporal');

      IF v_alerta.id_alerta_publica IS NOT NULL THEN
        PERFORM private.fase025_proyectar_alerta_publica(
          'marcar_leida', v_alerta.id_alerta_publica, v_alerta.id_productor, NEW.id_propuesta
        );
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$trg$;

CREATE TRIGGER fase025_propuestas_sincronizar_avisos
  AFTER UPDATE OF estado, motivo_invalidacion ON private.fase023_propuestas
  FOR EACH ROW EXECUTE FUNCTION private.fase025_trg_cambio_propuesta();

-- Si la tabla public.alertas_notificaciones ya cuenta con la columna 'leida' (como en producción),
-- sincronizar el marcado de lectura realizado desde ProfileNotificationsView hacia FASE-02.5.
CREATE FUNCTION private.fase025_trg_alerta_publica_leida()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $trg$
BEGIN
  UPDATE private.fase025_notificaciones
  SET leida_en = coalesce(leida_en, pg_catalog.clock_timestamp()),
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id_alerta_publica = NEW.id_notificacion
    AND id_productor = NEW.id_usuario_receptor
    AND leida_en IS NULL;
  RETURN NEW;
END;
$trg$;

DO $trg_leida$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.alertas_notificaciones'::regclass
      AND a.attname = 'leida' AND NOT a.attisdropped
  ) THEN
    EXECUTE 'CREATE TRIGGER fase025_alertas_publicas_marcar_leida
      AFTER UPDATE OF leida ON public.alertas_notificaciones
      FOR EACH ROW
      WHEN (NEW.leida IS TRUE AND OLD.leida IS DISTINCT FROM TRUE)
      EXECUTE FUNCTION private.fase025_trg_alerta_publica_leida()';
  END IF;
END;
$trg_leida$;

-- Contrato interno privado para un futuro trabajador push (sin activar pg_net ni FCM externo aún).
CREATE FUNCTION private.fase025_reclamar_lote_push(p_limite integer DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  v_item record;
  v_resultado jsonb := '[]'::jsonb;
BEGIN
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Límite de lote push inválido' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN
    SELECT q.id_cola, q.id_notificacion, q.id_propuesta, q.id_productor, q.clave_entrega,
           q.titulo, q.cuerpo_seguro, q.payload,
           pr.estado AS estado_propuesta_actual, p.id_productor AS propietario_actual
    FROM private.fase025_cola_push q
    JOIN private.fase025_notificaciones n ON n.id_notificacion = q.id_notificacion
    JOIN private.fase023_propuestas pr ON pr.id_propuesta = q.id_propuesta
    JOIN public.productos p ON p.id_producto = pr.id_producto
    WHERE q.estado IN ('pendiente_envio','fallo_temporal')
       OR (q.estado = 'reservado' AND q.reservado_hasta < pg_catalog.clock_timestamp())
    ORDER BY q.creado_en ASC, q.id_cola ASC
    LIMIT p_limite
    FOR UPDATE OF q SKIP LOCKED
  LOOP
    IF v_item.estado_propuesta_actual <> 'pendiente'
       OR v_item.propietario_actual IS DISTINCT FROM v_item.id_productor THEN
      UPDATE private.fase025_cola_push
      SET estado = 'cancelado',
          cancelado_en = pg_catalog.clock_timestamp()
      WHERE id_cola = v_item.id_cola;
      CONTINUE;
    END IF;

    UPDATE private.fase025_cola_push
    SET estado = 'reservado',
        intentos = intentos + 1,
        reservado_hasta = pg_catalog.clock_timestamp() + interval '2 minutes'
    WHERE id_cola = v_item.id_cola;

    v_resultado := v_resultado || pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'id_cola', v_item.id_cola,
        'id_notificacion', v_item.id_notificacion,
        'id_propuesta', v_item.id_propuesta,
        'id_productor', v_item.id_productor,
        'clave_entrega', v_item.clave_entrega,
        'titulo', v_item.titulo,
        'cuerpo', v_item.cuerpo_seguro,
        'data', v_item.payload
      )
    );
  END LOOP;

  RETURN v_resultado;
END;
$fn$;

CREATE FUNCTION private.fase025_confirmar_entrega_push(
  p_id_cola uuid, p_estado text, p_detalle text DEFAULT NULL
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF p_id_cola IS NULL OR p_estado NOT IN ('enviado','omitido_sin_dispositivos','fallo_temporal','cancelado') THEN
    RAISE EXCEPTION 'Estado de confirmación push inválido' USING ERRCODE = '22023';
  END IF;

  UPDATE private.fase025_cola_push
  SET estado = p_estado,
      ultimo_error = CASE WHEN p_estado = 'fallo_temporal' THEN pg_catalog.left(p_detalle, 300) ELSE NULL END,
      reservado_hasta = NULL,
      enviado_en = CASE WHEN p_estado = 'enviado' THEN coalesce(enviado_en, pg_catalog.clock_timestamp()) ELSE enviado_en END,
      cancelado_en = CASE WHEN p_estado = 'cancelado' THEN coalesce(cancelado_en, pg_catalog.clock_timestamp()) ELSE cancelado_en END
  WHERE id_cola = p_id_cola
    AND estado IN ('reservado','pendiente_envio','pendiente_configuracion_remota','fallo_temporal');
  RETURN FOUND;
END;
$fn$;

-- RPC autenticada para contar avisos internos no leídos del productor (sin tocar datos comerciales).
CREATE FUNCTION public.agro_contar_notificaciones_fase()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_no_leidas bigint := 0;
  v_activas bigint := 0;
  v_ultima timestamptz;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;

  SELECT pg_catalog.count(*) FILTER (WHERE leida_en IS NULL),
         pg_catalog.count(*),
         pg_catalog.max(creado_en)
    INTO v_no_leidas, v_activas, v_ultima
  FROM private.fase025_notificaciones
  WHERE id_productor = actor
    AND estado_aviso = 'activo'
    AND estado_propuesta = 'pendiente';

  RETURN pg_catalog.jsonb_build_object(
    'no_leidas', coalesce(v_no_leidas, 0),
    'activas_pendientes', coalesce(v_activas, 0),
    'ultima_generada_en', v_ultima
  );
END;
$rpc$;

-- RPC autenticada para listar avisos del productor propietario con paginación segura.
CREATE FUNCTION public.agro_listar_notificaciones_fase(
  p_estado text DEFAULT 'activas',
  p_solo_no_leidas boolean DEFAULT false,
  p_despues timestamptz DEFAULT NULL,
  p_despues_id uuid DEFAULT NULL,
  p_limite integer DEFAULT 50
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_estado text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_estado, 'activas')));
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF v_estado NOT IN ('activas','todas','resueltas','archivadas')
     OR p_solo_no_leidas IS NULL
     OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Filtros de notificaciones inválidos' USING ERRCODE = '22023';
  END IF;

  RETURN (
    SELECT coalesce(pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'id_notificacion', n.id_notificacion,
        'id_propuesta', n.id_propuesta,
        'id_producto', n.id_producto,
        'nombre_producto', p.nombre_producto,
        'fase_actual_producto', pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)),
        'estado_publicacion', p.estado_publicacion,
        'ciclo_aviso', n.ciclo_aviso,
        'tipo_transicion', n.tipo_transicion,
        'fase_origen', n.fase_origen,
        'fase_destino', n.fase_destino,
        'titulo', n.titulo,
        'mensaje_cuerpo', n.mensaje_cuerpo,
        'estado_propuesta', n.estado_propuesta,
        'estado_aviso', n.estado_aviso,
        'motivo_cierre', n.motivo_cierre,
        'leida', (n.leida_en IS NOT NULL),
        'leida_en', n.leida_en,
        'creado_en', n.creado_en,
        'resuelto_en', n.resuelto_en,
        'requiere_datos', private.fase023_requisitos_transicion(
          pr.fase_origen, pr.fase_destino, pr.fecha_real_cosecha
        ),
        'navegacion', pg_catalog.jsonb_build_object(
          'kind', 'phase_proposal',
          'proposal_id', n.id_propuesta,
          'product_id', n.id_producto,
          'notification_id', n.id_notificacion,
          'route', '/products/' || n.id_producto::text || '?propuesta=' || n.id_propuesta::text
        )
      )
      ORDER BY (n.leida_en IS NULL) DESC, n.creado_en DESC, n.id_notificacion DESC
    ), '[]'::jsonb)
    FROM (
      SELECT *
      FROM private.fase025_notificaciones x
      WHERE x.id_productor = actor
        AND (
          v_estado = 'todas'
          OR (v_estado = 'activas' AND x.estado_aviso = 'activo')
          OR (v_estado = 'resueltas' AND x.estado_aviso = 'resuelto')
          OR (v_estado = 'archivadas' AND x.estado_aviso = 'archivado')
        )
        AND (NOT p_solo_no_leidas OR x.leida_en IS NULL)
        AND (
          p_despues IS NULL
          OR x.creado_en < p_despues
          OR (x.creado_en = p_despues AND (p_despues_id IS NULL OR x.id_notificacion < p_despues_id))
        )
      ORDER BY x.creado_en DESC, x.id_notificacion DESC
      LIMIT p_limite
    ) n
    JOIN public.productos p ON p.id_producto = n.id_producto
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    JOIN private.fase023_propuestas pr ON pr.id_propuesta = n.id_propuesta
    WHERE p.id_productor = actor
  );
END;
$rpc$;

-- RPC autenticada para marcar avisos como leídos de forma idempotente y persistente.
-- No altera fases, stock, precios, reservas, pedidos ni publicaciones.
CREATE FUNCTION public.agro_marcar_notificaciones_fase_leidas(
  p_ids uuid[] DEFAULT NULL, p_todas_pendientes boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_ahora timestamptz := pg_catalog.statement_timestamp();
  v_fila record;
  v_marcadas integer := 0;
  v_restantes bigint := 0;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_todas_pendientes IS NULL OR (p_ids IS NULL AND NOT p_todas_pendientes) THEN
    RAISE EXCEPTION 'Indica notificaciones a marcar como leídas' USING ERRCODE = '22023';
  END IF;
  IF p_ids IS NOT NULL AND pg_catalog.cardinality(p_ids) > 100 THEN
    RAISE EXCEPTION 'Máximo 100 notificaciones por operación' USING ERRCODE = '22023';
  END IF;

  FOR v_fila IN
    UPDATE private.fase025_notificaciones
    SET leida_en = v_ahora,
        actualizado_en = v_ahora
    WHERE id_productor = actor
      AND leida_en IS NULL
      AND (
        p_todas_pendientes IS TRUE
        OR (p_ids IS NOT NULL AND id_notificacion = ANY(p_ids))
      )
    RETURNING id_notificacion, id_alerta_publica
  LOOP
    v_marcadas := v_marcadas + 1;
    IF v_fila.id_alerta_publica IS NOT NULL THEN
      PERFORM private.fase025_proyectar_alerta_publica(
        'marcar_leida', v_fila.id_alerta_publica, actor, NULL
      );
    END IF;
  END LOOP;

  SELECT pg_catalog.count(*) INTO v_restantes
  FROM private.fase025_notificaciones
  WHERE id_productor = actor
    AND estado_aviso = 'activo'
    AND estado_propuesta = 'pendiente'
    AND leida_en IS NULL;

  RETURN pg_catalog.jsonb_build_object(
    'marcadas', v_marcadas,
    'no_leidas_restantes', coalesce(v_restantes, 0)
  );
END;
$rpc$;

-- Contrato de navegación directa para que Flutter abra una propuesta desde un aviso o push.
-- Acepta id_notificacion o id_propuesta y exige titularidad efectiva del propietario actual.
CREATE FUNCTION public.agro_resolver_notificacion_fase(p_referencia uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  v_notif private.fase025_notificaciones%ROWTYPE;
  v_prop private.fase023_propuestas%ROWTYPE;
  v_nombre text;
  v_fase_actual text;
  v_publicado boolean;
BEGIN
  IF actor IS NULL OR p_referencia IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Aviso de propuesta no autorizado' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_notif
  FROM private.fase025_notificaciones
  WHERE id_productor = actor
    AND (id_notificacion = p_referencia OR id_propuesta = p_referencia)
  ORDER BY ciclo_aviso DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aviso de propuesta no autorizado' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_prop
  FROM private.fase023_propuestas
  WHERE id_propuesta = v_notif.id_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aviso de propuesta no autorizado' USING ERRCODE = '42501';
  END IF;

  SELECT p.nombre_producto, pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)), p.estado_publicacion
    INTO v_nombre, v_fase_actual, v_publicado
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  WHERE p.id_producto = v_prop.id_producto AND p.id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aviso de propuesta no autorizado' USING ERRCODE = '42501';
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'autorizado', true,
    'tipo', 'propuesta_fase',
    'id_notificacion', v_notif.id_notificacion,
    'id_propuesta', v_prop.id_propuesta,
    'id_producto', v_prop.id_producto,
    'nombre_producto', v_nombre,
    'ciclo_aviso', v_notif.ciclo_aviso,
    'leida', (v_notif.leida_en IS NOT NULL),
    'estado_notificacion', v_notif.estado_aviso,
    'estado_propuesta', v_prop.estado,
    'fase_actual_producto', v_fase_actual,
    'estado_publicacion', v_publicado,
    'accion_disponible', (v_prop.estado = 'pendiente'),
    'motivo_no_disponible', CASE
      WHEN v_prop.estado = 'pendiente' THEN NULL
      WHEN v_prop.estado = 'pospuesta' THEN 'Propuesta pospuesta hasta ' || coalesce(v_prop.proxima_evaluacion_en::text, 'nueva evaluación')
      WHEN v_prop.estado = 'aceptada' THEN 'Esta propuesta ya fue aceptada'
      WHEN v_prop.estado = 'rechazada' THEN 'Esta propuesta fue rechazada'
      ELSE coalesce(v_prop.motivo_invalidacion, v_notif.motivo_cierre, 'La propuesta ya no está vigente')
    END,
    'fase_origen', v_prop.fase_origen,
    'fase_destino', v_prop.fase_destino,
    'motivo', v_prop.motivo,
    'requiere_datos', private.fase023_requisitos_transicion(
      v_prop.fase_origen, v_prop.fase_destino, v_prop.fecha_real_cosecha
    ),
    'ruta_flutter', '/products/' || v_prop.id_producto::text || '?propuesta=' || v_prop.id_propuesta::text,
    'parametros_ruta', pg_catalog.jsonb_build_object(
      'product_id', v_prop.id_producto,
      'proposal_id', v_prop.id_propuesta
    )
  );
END;
$rpc$;

-- Sincronizar todas las filas preexistentes en el outbox private.fase023_eventos_aviso.
DO $backfill$
DECLARE
  v_res jsonb;
BEGIN
  LOOP
    v_res := private.fase025_sincronizar_avisos(NULL, 500);
    EXIT WHEN ((v_res->>'procesados')::integer + (v_res->>'omitidos')::integer) < 500;
  END LOOP;
END;
$backfill$;

REVOKE ALL ON FUNCTION private.fase025_construir_contenido(text,text,text,boolean),
  private.fase025_proyectar_alerta_publica(text,uuid,uuid,uuid,text,text),
  private.fase025_registrar_aviso(uuid,uuid,integer,boolean),
  private.fase025_sincronizar_avisos(uuid,integer),
  private.fase025_trg_evento_aviso(),
  private.fase025_trg_cambio_propuesta(),
  private.fase025_trg_alerta_publica_leida(),
  private.fase025_reclamar_lote_push(integer),
  private.fase025_confirmar_entrega_push(uuid,text,text),
  public.agro_contar_notificaciones_fase(),
  public.agro_listar_notificaciones_fase(text,boolean,timestamptz,uuid,integer),
  public.agro_marcar_notificaciones_fase_leidas(uuid[],boolean),
  public.agro_resolver_notificacion_fase(uuid)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION public.agro_contar_notificaciones_fase(),
  public.agro_listar_notificaciones_fase(text,boolean,timestamptz,uuid,integer),
  public.agro_marcar_notificaciones_fase_leidas(uuid[],boolean),
  public.agro_resolver_notificacion_fase(uuid)
  TO authenticated;

COMMIT;
