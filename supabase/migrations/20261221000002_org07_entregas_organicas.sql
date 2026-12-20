-- ORG-07.2: Entregas parciales y totales de aprovechamiento orgánico con apartado inmediato y confirmación en chat.
-- Instalación pasiva en servidor: private.org07_control inicia con habilitada = false.
-- Mientras esté desactivada, las RPC de ORG-07 rechazan con SQLSTATE 55000 (DETAIL: ORG07_DESHABILITADA).
-- Conserva aislamiento total frente a inventario comercial, ventas externas, NEG-01, COMP-01, PED-01 y reservas.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

-- 1. Verificación previa de dependencias y ausencia de colisiones.
DO $preflight$
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regclass('public.solicitudes_contacto') IS NULL
     OR pg_catalog.to_regclass('public.conversaciones_privadas') IS NULL
     OR pg_catalog.to_regclass('public.alertas_notificaciones') IS NULL
     OR pg_catalog.to_regclass('public.movimientos_inventario') IS NULL
     OR pg_catalog.to_regclass('private.org03_control') IS NULL
     OR pg_catalog.to_regclass('private.org03_lotes') IS NULL
     OR pg_catalog.to_regclass('private.org03_historia') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL
     OR pg_catalog.to_regprocedure('private.chat03_acceso(uuid,boolean)') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_habilitada()') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_requerir_activa()') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_auditar_control()') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_libre(uuid)') IS NULL
     OR pg_catalog.to_regprocedure('private.org03_saldo(public.productos)') IS NULL
     OR pg_catalog.to_regprocedure('private.org04_ciclo(public.productos)') IS NULL THEN
    RAISE EXCEPTION 'ORG-07 requiere ORG-03, ORG-04 y esquema base de chat/inventario instalados.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('private.org07_control') IS NOT NULL
     OR pg_catalog.to_regclass('private.org07_entregas') IS NOT NULL
     OR pg_catalog.to_regclass('private.org07_eventos') IS NOT NULL
     OR pg_catalog.to_regclass('public.org07_actualizaciones') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_organico_entrega_operar(text,uuid,uuid,bigint,numeric,text)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_listar_entregas_organicas(uuid,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'Ya existen objetos de ORG-07 instalados en el esquema.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- 2. Control privado independiente de activación en servidor (false por defecto).
CREATE TABLE private.org07_control (
  id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE),
  habilitada boolean NOT NULL DEFAULT false,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  actualizado_por uuid
);
INSERT INTO private.org07_control (id, habilitada) VALUES (true, false);

CREATE TRIGGER org07_control_auditoria
  AFTER INSERT OR UPDATE OR DELETE ON private.org07_control
  FOR EACH ROW EXECUTE FUNCTION private.org03_auditar_control();

-- 3. Entregas orgánicas (sin precios, montos ni movimientos en inventario comercial).
CREATE TABLE private.org07_entregas (
  id_entrega uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_solicitud uuid NOT NULL REFERENCES public.solicitudes_contacto(id_solicitud),
  id_conversacion uuid NOT NULL REFERENCES public.conversaciones_privadas(id_conversacion),
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto),
  id_productor uuid NOT NULL,
  id_receptor uuid NOT NULL CHECK (id_productor <> id_receptor),
  ciclo_organico bigint NOT NULL CHECK (ciclo_organico >= 0),
  origen_tipo text NOT NULL CHECK (origen_tipo IN ('conciliacion', 'destino_organico')),
  id_movimiento_origen bigint CHECK (
    (origen_tipo = 'conciliacion' AND id_movimiento_origen IS NULL)
    OR (origen_tipo = 'destino_organico' AND id_movimiento_origen IS NOT NULL)
  ),
  cantidad numeric(12,2) NOT NULL CHECK (
    cantidad BETWEEN 0.01 AND 99999999.99 AND cantidad = pg_catalog.round(cantidad, 2)
  ),
  unidad text NOT NULL CHECK (
    unidad IN ('kg', 'lb', 'unidad') AND (unidad <> 'unidad' OR cantidad = pg_catalog.trunc(cantidad))
  ),
  observacion text CHECK (observacion IS NULL OR pg_catalog.char_length(pg_catalog.btrim(observacion)) BETWEEN 1 AND 500),
  estado text NOT NULL CHECK (estado IN ('pendiente', 'confirmada', 'cancelada')),
  motivo_cancelacion text CHECK (
    motivo_cancelacion IS NULL OR pg_catalog.char_length(pg_catalog.btrim(motivo_cancelacion)) BETWEEN 1 AND 500
  ),
  revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
  registrado_por uuid NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  confirmado_por uuid,
  confirmado_en timestamptz,
  cancelado_por uuid,
  cancelado_en timestamptz,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CHECK (
    (estado = 'pendiente' AND confirmado_por IS NULL AND confirmado_en IS NULL
       AND cancelado_por IS NULL AND cancelado_en IS NULL AND motivo_cancelacion IS NULL)
    OR (estado = 'confirmada' AND confirmado_por IS NOT NULL AND confirmado_en IS NOT NULL
       AND cancelado_por IS NULL AND cancelado_en IS NULL AND motivo_cancelacion IS NULL)
    OR (estado = 'cancelada' AND cancelado_por IS NOT NULL AND cancelado_en IS NOT NULL
       AND confirmado_por IS NULL AND confirmado_en IS NULL)
  )
);

CREATE INDEX org07_entregas_saldo_idx
  ON private.org07_entregas (id_producto, origen_tipo, id_movimiento_origen)
  WHERE estado IN ('pendiente', 'confirmada');

CREATE INDEX org07_entregas_conversacion_idx
  ON private.org07_entregas (id_conversacion, creado_en DESC, id_entrega DESC);

CREATE INDEX org07_entregas_solicitud_idx
  ON private.org07_entregas (id_solicitud, creado_en DESC);

-- 4. Recibos idempotentes y bitácora de auditoría ORG-07.
CREATE TABLE private.org07_eventos (
  id_evento bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_actor uuid NOT NULL,
  clave_operacion uuid NOT NULL,
  id_entrega uuid REFERENCES private.org07_entregas(id_entrega),
  accion text NOT NULL CHECK (accion IN ('registrar', 'confirmar', 'cancelar')),
  argumentos jsonb NOT NULL,
  resultado jsonb NOT NULL,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE (id_actor, clave_operacion)
);

-- Señal Realtime dedicada exclusivamente a entregas orgánicas por conversación.
CREATE TABLE public.org07_actualizaciones (
  id_conversacion uuid PRIMARY KEY REFERENCES public.conversaciones_privadas(id_conversacion) ON DELETE CASCADE,
  revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE private.org07_control ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org07_entregas ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org07_eventos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.org07_actualizaciones ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.org07_control, private.org07_entregas, private.org07_eventos, public.org07_actualizaciones
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.org07_eventos_id_evento_seq
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT SELECT ON public.org07_actualizaciones TO authenticated;

CREATE POLICY org07_actualizaciones_select_participantes
  ON public.org07_actualizaciones
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.conversaciones_privadas c
      WHERE c.id_conversacion = org07_actualizaciones.id_conversacion
        AND auth.uid() IN (c.usuario_menor, c.usuario_mayor)
    )
  );

DO $pub$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_publication_tables
       WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'org07_actualizaciones'
     ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.org07_actualizaciones;
  END IF;
END;
$pub$;

-- 5. Control de activación ORG-07.
CREATE FUNCTION private.org07_habilitada()
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT COALESCE((SELECT c.habilitada FROM private.org07_control c WHERE c.id IS TRUE), false);
$$;

CREATE FUNCTION private.org07_requerir_activa()
RETURNS void LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
BEGIN
  IF NOT private.org07_habilitada() THEN
    RAISE EXCEPTION 'Las entregas de aprovechamiento orgánico están desactivadas.'
      USING ERRCODE = '55000', DETAIL = 'ORG07_DESHABILITADA';
  END IF;
END;
$$;

-- 6. Integración del cálculo único de disponibilidad en private.org03_saldo(public.productos).
-- Descuenta exclusivamente entregas orgánicas pendientes o confirmadas vinculadas al mismo origen vigente,
-- sin modificar public.productos.cantidad_disponible ni public.movimientos_inventario.
CREATE OR REPLACE FUNCTION private.org03_saldo(p public.productos)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
DECLARE
  l private.org03_lotes;
  m public.movimientos_inventario;
  motivo text;
  cantidad numeric;
  origen text;
  comprometido_org numeric := 0;
BEGIN
  SELECT * INTO l FROM private.org03_lotes WHERE id_producto = p.id_producto;
  SELECT * INTO m FROM public.movimientos_inventario
  WHERE id_producto = p.id_producto ORDER BY id_movimiento DESC LIMIT 1;

  IF p.estado_publicacion IS DISTINCT FROM false OR NOT EXISTS (
    SELECT 1 FROM public.fases_comercializacion
    WHERE id_fase = p.id_fase_actual
      AND pg_catalog.lower(pg_catalog.btrim(nombre_fase)) = 'aprovechamiento orgánico'
  ) THEN
    motivo := 'fase_invalida';
  ELSIF p.unidad_medida IS NULL OR p.unidad_medida NOT IN ('kg', 'lb', 'unidad')
     OR p.cantidad_disponible IS NULL OR p.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
     OR (p.unidad_medida = 'unidad' AND pg_catalog.trunc(p.cantidad_disponible) <> p.cantidad_disponible) THEN
    motivo := 'datos_invalidos';
  ELSIF NOT private.org03_libre(p.id_producto) THEN
    motivo := 'compromisos';
  ELSIF m.id_movimiento IS NULL THEN
    IF l.historico IS NOT TRUE OR (l.titular, l.unidad, l.registrada) IS DISTINCT FROM
       (p.id_productor, p.unidad_medida, p.cantidad_disponible) THEN
      motivo := 'sin_origen';
    ELSIF l.confirmada IS NULL THEN
      motivo := 'requiere_conciliacion';
    ELSE
      origen := 'conciliacion';
      cantidad := l.confirmada;
    END IF;
  ELSIF l.historico IS TRUE OR m.tipo <> 'destino_organico' OR m.saldo_posterior <> 0
     OR m.cantidad <> m.saldo_anterior OR m.cantidad <> p.cantidad_disponible
     OR EXISTS (
       SELECT 1 FROM (
         SELECT a.*, lag(saldo_posterior) OVER (ORDER BY id_movimiento) AS previo
         FROM public.movimientos_inventario a WHERE id_producto = p.id_producto
       ) h
       WHERE h.unidad_medida IS DISTINCT FROM p.unidad_medida
          OR (h.previo IS NULL AND h.tipo <> 'apertura')
          OR (h.previo IS NOT NULL AND (h.tipo = 'apertura' OR h.previo <> h.saldo_anterior))
          OR (h.tipo = 'destino_organico' AND h.id_movimiento <> m.id_movimiento)
     ) THEN
    motivo := 'libro_inconsistente';
  ELSE
    origen := 'destino_organico';
    cantidad := m.cantidad;
  END IF;

  IF motivo IS NULL AND origen IS NOT NULL AND cantidad IS NOT NULL THEN
    SELECT COALESCE(pg_catalog.sum(e.cantidad), 0)
    INTO comprometido_org
    FROM private.org07_entregas e
    WHERE e.id_producto = p.id_producto
      AND e.estado IN ('pendiente', 'confirmada')
      AND e.origen_tipo = origen
      AND e.id_movimiento_origen IS NOT DISTINCT FROM m.id_movimiento;

    IF comprometido_org > cantidad THEN
      motivo := 'libro_inconsistente';
      cantidad := 0;
    ELSE
      cantidad := cantidad - comprometido_org;
      IF cantidad = 0 THEN
        motivo := 'agotado';
      END IF;
    END IF;
  ELSIF cantidad = 0 THEN
    motivo := 'agotado';
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'id_producto', p.id_producto,
    'unidad', p.unidad_medida,
    'disponible', cantidad,
    'registrada', p.cantidad_disponible,
    'origen', origen,
    'id_movimiento', m.id_movimiento,
    'motivo', motivo,
    'revision', COALESCE(l.revision, 0),
    'activa', COALESCE(l.activa, false),
    'visible', COALESCE(l.activa AND motivo IS NULL AND cantidad > 0, false),
    'comprometido_organico', comprometido_org
  );
END;
$$;

-- 7. Proyección segura de una entrega orgánica para participantes de la conversación.
CREATE FUNCTION private.org07_proyectar_entrega(
  e private.org07_entregas,
  p_producto_nombre text,
  p_disponible numeric DEFAULT NULL,
  p_activa boolean DEFAULT NULL
) RETURNS jsonb LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT pg_catalog.jsonb_build_object(
    'id_entrega', e.id_entrega,
    'id_solicitud', e.id_solicitud,
    'id_conversacion', e.id_conversacion,
    'id_producto', e.id_producto,
    'producto_nombre', p_producto_nombre,
    'id_productor', e.id_productor,
    'id_receptor', e.id_receptor,
    'ciclo_organico', e.ciclo_organico,
    'origen_tipo', e.origen_tipo,
    'id_movimiento_origen', e.id_movimiento_origen,
    'cantidad', e.cantidad,
    'unidad', e.unidad,
    'observacion', e.observacion,
    'estado', e.estado,
    'motivo_cancelacion', e.motivo_cancelacion,
    'revision', e.revision,
    'registrado_por', e.registrado_por,
    'creado_en', e.creado_en,
    'confirmado_por', e.confirmado_por,
    'confirmado_en', e.confirmado_en,
    'cancelado_por', e.cancelado_por,
    'cancelado_en', e.cancelado_en,
    'actualizado_en', e.actualizado_en,
    'disponible_organico', p_disponible,
    'oferta_activa', p_activa
  );
$$;

-- 8. Operación unificada de entregas orgánicas: registrar (productor aparta saldo),
-- confirmar (receptor consolida recepción sin volver a descontar) y cancelar antes de confirmar.
CREATE FUNCTION public.agro_organico_entrega_operar(
  p_accion text,
  p_referencia uuid,
  p_clave uuid,
  p_revision bigint DEFAULT NULL,
  p_cantidad numeric DEFAULT NULL,
  p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  obs text := NULLIF(pg_catalog.btrim(p_observacion, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_array('org07', p_accion, p_referencia, p_revision, p_cantidad, obs);
  previo private.org07_eventos;
  sol public.solicitudes_contacto;
  prod public.productos;
  lote private.org03_lotes;
  ent private.org07_entregas;
  saldo_prev jsonb;
  saldo_post jsonb;
  disp_prev numeric;
  disp_post numeric;
  mov_origen bigint;
  receptor_alerta uuid;
  titulo_alerta text;
  cuerpo_alerta text;
  res jsonb;
BEGIN
  IF actor IS NULL OR (private.has_role('buyer') IS DISTINCT FROM true
     AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Cuenta no autorizada.' USING ERRCODE = '42501';
  END IF;

  PERFORM private.org07_requerir_activa();
  PERFORM private.org03_requerir_activa();

  IF p_accion IS NULL OR p_accion NOT IN ('registrar', 'confirmar', 'cancelar')
     OR p_referencia IS NULL OR p_clave IS NULL
     OR (obs IS NOT NULL AND pg_catalog.char_length(obs) > 500) THEN
    RAISE EXCEPTION 'Parámetros de entrega orgánica inválidos.' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('agro:org07:' || actor::text || ':' || p_clave::text, 0));
  SELECT * INTO previo FROM private.org07_eventos WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM args THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.resultado;
  END IF;

  IF p_accion = 'registrar' THEN
    IF private.has_role('producer') IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'Solo el productor titular puede registrar entregas.' USING ERRCODE = '42501';
    END IF;
    IF p_cantidad IS NULL OR p_cantidad NOT BETWEEN 0.01 AND 99999999.99
       OR p_cantidad <> pg_catalog.round(p_cantidad, 2) THEN
      RAISE EXCEPTION 'Cantidad de entrega inválida.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO sol FROM public.solicitudes_contacto
    WHERE id_solicitud = p_referencia
      AND contexto = 'organico'
      AND estado_solicitud = 'aceptada'
      AND id_destinatario = actor;
    IF NOT FOUND OR NOT private.chat03_acceso(sol.id_conversacion, true) THEN
      RAISE EXCEPTION 'Consulta orgánica no autorizada para registrar entregas.' USING ERRCODE = '42501';
    END IF;

    -- Serializa por producto en el mismo orden que ORG-03 para evitar sobreentregas concurrentes.
    SELECT * INTO prod FROM public.productos
    WHERE id_producto = sol.id_producto AND id_productor = actor FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Lote orgánico no autorizado.' USING ERRCODE = '42501';
    END IF;
    IF prod.unidad_medida = 'unidad' AND pg_catalog.trunc(p_cantidad) <> p_cantidad THEN
      RAISE EXCEPTION 'Las unidades deben ser enteras.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO lote FROM private.org03_lotes WHERE id_producto = prod.id_producto FOR UPDATE;
    IF NOT FOUND OR lote.activa IS DISTINCT FROM true OR private.org04_ciclo(prod) IS DISTINCT FROM sol.ciclo_organico THEN
      RAISE EXCEPTION 'La oferta orgánica ya no está vigente en este ciclo.' USING ERRCODE = '23514';
    END IF;

    saldo_prev := private.org03_saldo(prod);
    IF saldo_prev->>'motivo' IS NOT NULL THEN
      RAISE EXCEPTION 'El lote orgánico no admite nuevas entregas (%).', saldo_prev->>'motivo' USING ERRCODE = '23514';
    END IF;
    disp_prev := (saldo_prev->>'disponible')::numeric;
    IF disp_prev IS NULL OR p_cantidad > disp_prev THEN
      RAISE EXCEPTION 'La entrega supera la disponibilidad orgánica vigente.' USING ERRCODE = '23514';
    END IF;

    mov_origen := CASE WHEN (saldo_prev->>'origen') = 'destino_organico'
      THEN (saldo_prev->>'id_movimiento')::bigint ELSE NULL END;

    INSERT INTO private.org07_entregas (
      id_solicitud, id_conversacion, id_producto, id_productor, id_receptor,
      ciclo_organico, origen_tipo, id_movimiento_origen, cantidad, unidad,
      observacion, estado, registrado_por
    ) VALUES (
      sol.id_solicitud, sol.id_conversacion, prod.id_producto, actor, sol.id_comprador,
      sol.ciclo_organico, saldo_prev->>'origen', mov_origen, p_cantidad, prod.unidad_medida,
      obs, 'pendiente', actor
    ) RETURNING * INTO ent;

    saldo_post := private.org03_saldo(prod);
    disp_post := COALESCE((saldo_post->>'disponible')::numeric, 0);
    IF disp_post = 0 AND lote.activa IS TRUE THEN
      UPDATE private.org03_lotes
      SET activa = false, revision = revision + 1
      WHERE id_producto = prod.id_producto
      RETURNING * INTO lote;
      saldo_post := private.org03_saldo(prod);
    END IF;

    receptor_alerta := ent.id_receptor;
    titulo_alerta := 'Nueva entrega orgánica registrada';
    cuerpo_alerta := 'El productor registró una entrega orgánica pendiente de confirmación sobre '
      || COALESCE(prod.nombre_producto, 'un lote') || '.';
  ELSE
    IF p_revision IS NULL OR p_revision < 1 THEN
      RAISE EXCEPTION 'Revisión de entrega inválida.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO ent FROM private.org07_entregas WHERE id_entrega = p_referencia FOR UPDATE;
    IF NOT FOUND
       OR (p_accion = 'confirmar' AND ent.id_receptor <> actor)
       OR (p_accion = 'cancelar' AND actor NOT IN (ent.id_productor, ent.id_receptor))
       OR NOT private.chat03_acceso(ent.id_conversacion, true) THEN
      RAISE EXCEPTION 'Entrega orgánica no autorizada.' USING ERRCODE = '42501';
    END IF;

    IF ent.estado <> 'pendiente' THEN
      RAISE EXCEPTION 'La entrega orgánica ya fue resuelta.' USING ERRCODE = 'P0001';
    END IF;
    IF ent.revision <> p_revision THEN
      RAISE EXCEPTION 'La entrega cambió; actualiza el chat.' USING ERRCODE = '40001';
    END IF;

    SELECT * INTO prod FROM public.productos WHERE id_producto = ent.id_producto FOR UPDATE;
    IF NOT FOUND OR prod.estado_publicacion IS DISTINCT FROM false OR NOT EXISTS (
      SELECT 1 FROM public.fases_comercializacion f
      WHERE f.id_fase = prod.id_fase_actual
        AND pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = 'aprovechamiento orgánico'
    ) OR NOT private.org03_libre(prod.id_producto) THEN
      RAISE EXCEPTION 'El lote ya no cumple condiciones orgánicas.' USING ERRCODE = '23514';
    END IF;

    SELECT * INTO sol FROM public.solicitudes_contacto
    WHERE id_solicitud = ent.id_solicitud AND contexto = 'organico' AND estado_solicitud = 'aceptada';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La consulta orgánica asociada no está aceptada.' USING ERRCODE = '23514';
    END IF;

    IF p_accion = 'confirmar' THEN
      -- Consolida la entrega ya apartada; private.org03_saldo mantiene exactamente el mismo descuento único.
      UPDATE private.org07_entregas
      SET estado = 'confirmada',
          confirmado_por = actor,
          confirmado_en = pg_catalog.clock_timestamp(),
          revision = revision + 1,
          actualizado_en = pg_catalog.clock_timestamp()
      WHERE id_entrega = ent.id_entrega
      RETURNING * INTO ent;

      receptor_alerta := ent.id_productor;
      titulo_alerta := 'Entrega orgánica confirmada';
      cuerpo_alerta := 'El receptor confirmó la recepción de la entrega orgánica de '
        || COALESCE(prod.nombre_producto, 'tu lote') || '.';
    ELSE
      -- Libera exclusivamente la cantidad apartada sin reactivar automáticamente la oferta pública.
      UPDATE private.org07_entregas
      SET estado = 'cancelada',
          cancelado_por = actor,
          cancelado_en = pg_catalog.clock_timestamp(),
          motivo_cancelacion = obs,
          revision = revision + 1,
          actualizado_en = pg_catalog.clock_timestamp()
      WHERE id_entrega = ent.id_entrega
      RETURNING * INTO ent;

      receptor_alerta := CASE WHEN actor = ent.id_productor THEN ent.id_receptor ELSE ent.id_productor END;
      titulo_alerta := 'Entrega orgánica cancelada';
      cuerpo_alerta := 'Se canceló una entrega orgánica pendiente sobre '
        || COALESCE(prod.nombre_producto, 'el lote') || '.';
    END IF;

    saldo_post := private.org03_saldo(prod);
    disp_post := COALESCE((saldo_post->>'disponible')::numeric, 0);
  END IF;

  res := private.org07_proyectar_entrega(
    ent,
    prod.nombre_producto,
    disp_post,
    COALESCE((saldo_post->>'activa')::boolean, false)
  );

  INSERT INTO private.org07_eventos (id_actor, clave_operacion, id_entrega, accion, argumentos, resultado)
  VALUES (actor, p_clave, ent.id_entrega, p_accion, args, res);

  INSERT INTO public.org07_actualizaciones AS a (id_conversacion) VALUES (ent.id_conversacion)
  ON CONFLICT (id_conversacion) DO UPDATE
    SET revision = a.revision + 1,
        actualizado_en = pg_catalog.clock_timestamp();

  INSERT INTO public.alertas_notificaciones (
    id_usuario_receptor, titulo, mensaje_cuerpo, referencia_tipo, referencia_id
  ) VALUES (
    receptor_alerta, titulo_alerta, cuerpo_alerta, 'solicitud_contacto', ent.id_solicitud
  );

  RETURN res;
END;
$fn$;

-- 9. Listado de entregas orgánicas en conversación (incluye pendientes/históricas tras agotamiento o retiro).
CREATE FUNCTION public.agro_listar_entregas_organicas(
  p_conversacion uuid,
  p_solicitud uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  res jsonb;
BEGIN
  IF actor IS NULL OR NOT private.chat03_acceso(p_conversacion, false) THEN
    RAISE EXCEPTION 'Conversación no autorizada.' USING ERRCODE = '42501';
  END IF;
  PERFORM private.org07_requerir_activa();

  SELECT COALESCE(
    pg_catalog.jsonb_agg(
      private.org07_proyectar_entrega(e, p.nombre_producto, NULL, NULL)
      ORDER BY e.creado_en DESC, e.id_entrega DESC
    ),
    '[]'::jsonb
  ) INTO res
  FROM private.org07_entregas e
  JOIN public.productos p ON p.id_producto = e.id_producto
  WHERE e.id_conversacion = p_conversacion
    AND actor IN (e.id_productor, e.id_receptor)
    AND (p_solicitud IS NULL OR e.id_solicitud = p_solicitud);

  RETURN res;
END;
$fn$;

-- 10. Permisos mínimos explícitos.
REVOKE ALL ON FUNCTION
  private.org07_habilitada(),
  private.org07_requerir_activa(),
  private.org07_proyectar_entrega(private.org07_entregas, text, numeric, boolean)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

REVOKE ALL ON FUNCTION
  public.agro_organico_entrega_operar(text, uuid, uuid, bigint, numeric, text),
  public.agro_listar_entregas_organicas(uuid, uuid)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION
  public.agro_organico_entrega_operar(text, uuid, uuid, bigint, numeric, text),
  public.agro_listar_entregas_organicas(uuid, uuid)
  TO authenticated;

-- 11. Postcheck estructural y pasivo dentro de la transacción.
DO $postcheck$
DECLARE
  v_hab boolean;
  v_rls integer;
  v_pub_rls boolean;
BEGIN
  SELECT c.habilitada INTO STRICT v_hab FROM private.org07_control c WHERE c.id IS TRUE;
  IF v_hab IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'private.org07_control debe iniciar desactivado.' USING ERRCODE = '55000';
  END IF;

  SELECT count(*)::integer INTO v_rls
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'private'
    AND c.relname IN ('org07_control', 'org07_entregas', 'org07_eventos')
    AND c.relrowsecurity IS TRUE;
  IF v_rls <> 3 THEN
    RAISE EXCEPTION 'Falta RLS en tablas privadas de ORG-07 (% de 3).', v_rls USING ERRCODE = '55000';
  END IF;

  SELECT c.relrowsecurity INTO STRICT v_pub_rls
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'org07_actualizaciones';
  IF v_pub_rls IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'public.org07_actualizaciones requiere RLS.' USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
