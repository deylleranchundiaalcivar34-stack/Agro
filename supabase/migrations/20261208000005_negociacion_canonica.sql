BEGIN;

-- Se conservan las restricciones de versiones, totales y recibos de C1.
CREATE TABLE private.negociaciones_comerciales (
  id_negociacion uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_conversacion uuid NOT NULL REFERENCES public.conversaciones_privadas ON DELETE RESTRICT,
  id_solicitud uuid NOT NULL REFERENCES public.solicitudes_contacto ON DELETE RESTRICT,
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE RESTRICT,
  id_comprador uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  id_productor uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  origen text NOT NULL DEFAULT 'negociada' CHECK (origen = 'negociada'),
  estado text NOT NULL CHECK (estado IN ('pendiente','aceptada','rechazada','cancelada')),
  id_propuesta_actual uuid NOT NULL,
  CHECK (id_comprador <> id_productor)
);
CREATE INDEX negociaciones_solicitud_pagina ON private.negociaciones_comerciales
  (id_solicitud, creado_en DESC, id_negociacion DESC);

-- Cada versión conserva sus condiciones y apunta a la versión inmediatamente anterior.
CREATE TABLE private.propuestas_comerciales (
  id_propuesta uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_negociacion uuid NOT NULL REFERENCES private.negociaciones_comerciales ON DELETE RESTRICT,
  version integer NOT NULL CHECK (version > 0),
  id_anterior uuid,
  version_anterior integer GENERATED ALWAYS AS (version - 1) STORED,
  id_autor uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  fase text NOT NULL CHECK (fase IN ('preventa','venta directa')),
  cantidad numeric NOT NULL CHECK (cantidad BETWEEN 0.01 AND 99999999.99 AND cantidad = round(cantidad,2)),
  unidad text NOT NULL CHECK (unidad IN ('kg','lb','unidad')),
  precio_unitario numeric NOT NULL CHECK (
    precio_unitario BETWEEN 0.0001 AND 99999999.99 AND precio_unitario = round(precio_unitario,4)
  ),
  moneda text NOT NULL DEFAULT 'USD' CHECK (moneda = 'USD'),
  total numeric GENERATED ALWAYS AS (round(cantidad * precio_unitario,2)) STORED,
  observacion text CHECK (char_length(observacion) BETWEEN 1 AND 500),
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  respondido_en timestamptz,
  id_responde uuid REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  estado text NOT NULL CHECK (estado IN ('pendiente','sustituida','aceptada','rechazada','cancelada')),
  CHECK (total BETWEEN 0.01 AND 99999999.99),
  CHECK (unidad <> 'unidad' OR cantidad = trunc(cantidad)),
  CHECK ((version = 1) = (id_anterior IS NULL)),
  CHECK ((estado = 'pendiente' AND respondido_en IS NULL AND id_responde IS NULL)
    OR (estado <> 'pendiente' AND respondido_en IS NOT NULL AND id_responde IS NOT NULL)),
  UNIQUE (id_negociacion, version),
  UNIQUE (id_negociacion, id_propuesta, version),
  UNIQUE (id_negociacion, id_propuesta, estado),
  FOREIGN KEY (id_negociacion, id_anterior, version_anterior)
    REFERENCES private.propuestas_comerciales(id_negociacion,id_propuesta,version)
);
CREATE UNIQUE INDEX propuestas_una_pendiente ON private.propuestas_comerciales(id_negociacion)
  WHERE estado = 'pendiente';
CREATE UNIQUE INDEX propuestas_una_aceptada ON private.propuestas_comerciales(id_negociacion)
  WHERE estado = 'aceptada';
ALTER TABLE private.negociaciones_comerciales ADD CONSTRAINT negociacion_propuesta_actual
  FOREIGN KEY (id_negociacion,id_propuesta_actual,estado)
  REFERENCES private.propuestas_comerciales(id_negociacion,id_propuesta,estado)
  DEFERRABLE INITIALLY DEFERRED;

-- El resultado histórico permite recuperar un intento aun después de cambiar de versión.
CREATE TABLE private.eventos_negociacion (
  id_actor uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  clave_operacion uuid NOT NULL,
  id_negociacion uuid NOT NULL REFERENCES private.negociaciones_comerciales ON DELETE RESTRICT,
  accion text NOT NULL CHECK (accion IN ('crear','contraofertar','aceptar','rechazar','cancelar')),
  argumentos jsonb NOT NULL,
  recibo jsonb NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (id_actor, clave_operacion)
);

ALTER TABLE private.negociaciones_comerciales ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.propuestas_comerciales ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.eventos_negociacion ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.negociaciones_comerciales, private.propuestas_comerciales,
  private.eventos_negociacion FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor;

-- El bloqueo de producto coordina la comprobación con ediciones de fase, saldo y visibilidad.
CREATE FUNCTION private.agro_negociacion_elegible(
  p_producto public.productos, p_fase text, p_unidad text, p_cantidad numeric
) RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = ''
AS $fn$
  SELECT coalesce(p_producto.estado_publicacion IS TRUE
    AND p_fase IN ('preventa','venta directa')
    AND p_unidad IN ('kg','lb','unidad') AND p_unidad = p_producto.unidad_medida
    AND p_producto.cantidad_disponible BETWEEN 0.01 AND 99999999.99
    AND p_cantidad <= p_producto.cantidad_disponible, false);
$fn$;

-- Realtime publica solo una revisión por conversación, bajo RLS.
CREATE TABLE public.neg01_actualizaciones (
  id_conversacion uuid PRIMARY KEY REFERENCES public.conversaciones_privadas ON DELETE RESTRICT,
  revision bigint NOT NULL DEFAULT 1
);
ALTER TABLE public.neg01_actualizaciones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.neg01_actualizaciones FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor;
GRANT SELECT ON public.neg01_actualizaciones TO authenticated;
CREATE POLICY neg01_actualizaciones_participantes ON public.neg01_actualizaciones
  FOR SELECT TO authenticated USING (EXISTS (
    SELECT FROM public.conversaciones_privadas c
    WHERE c.id_conversacion = neg01_actualizaciones.id_conversacion
      AND (SELECT auth.uid()) IN (c.usuario_menor,c.usuario_mayor)
  ));
ALTER PUBLICATION supabase_realtime ADD TABLE public.neg01_actualizaciones;

-- La solicitud aceptada fija el producto y el papel de cada participante.
CREATE FUNCTION private.neg01_contexto(p_solicitud uuid)
RETURNS public.solicitudes_contacto LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  solicitud public.solicitudes_contacto;
BEGIN
  SELECT s.* INTO solicitud FROM public.solicitudes_contacto s
  JOIN public.conversaciones_privadas c USING (id_conversacion)
  WHERE s.id_solicitud = p_solicitud AND s.estado_solicitud = 'aceptada'
    AND actor IN (s.id_comprador,s.id_destinatario)
    AND c.usuario_menor = least(s.id_comprador,s.id_destinatario)
    AND c.usuario_mayor = greatest(s.id_comprador,s.id_destinatario)
    AND c.habilitada_en IS NOT NULL;
  IF NOT FOUND
    OR (actor = solicitud.id_comprador AND private.has_role('buyer') IS DISTINCT FROM true
      AND private.has_role('producer') IS DISTINCT FROM true)
    OR (actor = solicitud.id_destinatario AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
  RETURN solicitud;
END;
$fn$;

-- El escritor conserva las versiones de C1, las condiciones de C4 y la clave idempotente de C5.
CREATE FUNCTION public.neg01_operar(
  p_accion text, p_solicitud uuid, p_clave uuid,
  p_negociacion uuid DEFAULT NULL, p_propuesta uuid DEFAULT NULL, p_version integer DEFAULT NULL,
  p_cantidad numeric DEFAULT NULL, p_unidad text DEFAULT NULL, p_precio numeric DEFAULT NULL,
  p_fase text DEFAULT NULL, p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  solicitud public.solicitudes_contacto;
  producto public.productos%ROWTYPE;
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  previo private.eventos_negociacion%ROWTYPE;
  propuesta_id uuid;
  fase_actual text;
  estado_final text := 'pendiente';
  observacion text := nullif(btrim(p_observacion),'');
  argumentos jsonb;
  recibo jsonb;
BEGIN
  IF p_clave IS NULL OR p_accion IS NULL OR p_accion NOT IN
      ('crear','contraofertar','aceptar','rechazar','cancelar')
    OR (p_accion = 'crear' AND num_nonnulls(p_negociacion,p_propuesta,p_version) <> 0)
    OR (p_accion <> 'crear' AND num_nonnulls(p_negociacion,p_propuesta,p_version) <> 3) THEN
    RAISE EXCEPTION 'Acción o contexto inválido.' USING ERRCODE = '22023';
  END IF;
  solicitud := private.neg01_contexto(p_solicitud);
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:neg01:' || actor || ':' || p_clave, 0));
  argumentos := jsonb_build_array(p_accion,p_solicitud,solicitud.id_producto,solicitud.id_conversacion,
    p_negociacion,p_propuesta,p_version,p_cantidad,p_unidad,p_precio,p_fase,observacion);
  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  SELECT * INTO producto FROM public.productos WHERE id_producto = solicitud.id_producto FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Producto no disponible.' USING ERRCODE = '23514'; END IF;

  IF p_accion <> 'crear' THEN
    SELECT n.* INTO negocio FROM private.negociaciones_comerciales n
    WHERE n.id_negociacion = p_negociacion AND n.id_solicitud = p_solicitud
      AND n.id_conversacion = solicitud.id_conversacion AND n.id_producto = solicitud.id_producto
      AND n.id_comprador = solicitud.id_comprador AND n.id_productor = solicitud.id_destinatario FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501'; END IF;
    SELECT p.* INTO propuesta FROM private.propuestas_comerciales p
    WHERE p.id_propuesta = negocio.id_propuesta_actual AND p.id_negociacion = negocio.id_negociacion;
    IF negocio.estado <> 'pendiente' OR propuesta.estado IS DISTINCT FROM 'pendiente'
      OR propuesta.id_propuesta IS DISTINCT FROM p_propuesta OR propuesta.version IS DISTINCT FROM p_version THEN
      RAISE EXCEPTION 'La propuesta ya no es vigente.' USING ERRCODE = 'P0001';
    END IF;
    IF (p_accion = 'cancelar') IS DISTINCT FROM (actor = propuesta.id_autor) THEN
      RAISE EXCEPTION 'Acción no autorizada para este participante.' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF p_accion IN ('crear','contraofertar','aceptar') THEN
    SELECT lower(btrim(nombre_fase)) INTO fase_actual FROM public.fases_comercializacion
    WHERE id_fase = producto.id_fase_actual FOR SHARE;
    IF producto.id_productor IS DISTINCT FROM solicitud.id_destinatario
      OR producto.unidad_medida IS DISTINCT FROM p_unidad OR fase_actual IS DISTINCT FROM p_fase THEN
      RAISE EXCEPTION 'Revisa la unidad, fase y titular vigentes.' USING ERRCODE = 'P0001';
    END IF;
    IF p_accion = 'aceptar' THEN
      IF fase_actual IS DISTINCT FROM propuesta.fase
        OR NOT private.agro_negociacion_elegible(producto,fase_actual,propuesta.unidad,propuesta.cantidad) THEN
        RAISE EXCEPTION 'La propuesta requiere condiciones actualizadas.' USING ERRCODE = '23514';
      END IF;
    ELSE
      IF p_cantidad IS NULL OR p_precio IS NULL
        OR NOT (p_cantidad BETWEEN 0.01 AND 99999999.99) OR p_cantidad <> round(p_cantidad,2)
        OR NOT (p_precio BETWEEN 0.0001 AND 99999999.99) OR p_precio <> round(p_precio,4)
        OR (p_unidad = 'unidad' AND p_cantidad <> trunc(p_cantidad))
        OR char_length(observacion) > 500
        OR NOT (round(p_cantidad * p_precio,2) BETWEEN 0.01 AND 99999999.99) THEN
        RAISE EXCEPTION 'Condiciones fuera del contrato.' USING ERRCODE = '22023';
      END IF;
      IF NOT private.agro_negociacion_elegible(producto,fase_actual,p_unidad,p_cantidad) THEN
        RAISE EXCEPTION 'El producto no admite estas condiciones.' USING ERRCODE = '23514';
      END IF;
    END IF;
  END IF;

  IF p_accion IN ('crear','contraofertar') THEN
    propuesta_id := gen_random_uuid();
    IF p_accion = 'crear' THEN
      INSERT INTO private.negociaciones_comerciales
        (id_conversacion,id_solicitud,id_producto,id_comprador,id_productor,estado,id_propuesta_actual)
      VALUES (solicitud.id_conversacion,p_solicitud,solicitud.id_producto,solicitud.id_comprador,
              solicitud.id_destinatario,'pendiente',propuesta_id)
      RETURNING * INTO negocio;
    ELSE
      UPDATE private.propuestas_comerciales SET estado = 'sustituida',
        respondido_en = clock_timestamp(), id_responde = actor WHERE id_propuesta = propuesta.id_propuesta;
      UPDATE private.negociaciones_comerciales SET id_propuesta_actual = propuesta_id
      WHERE id_negociacion = negocio.id_negociacion;
    END IF;
    INSERT INTO private.propuestas_comerciales
      (id_propuesta,id_negociacion,version,id_anterior,id_autor,fase,cantidad,unidad,precio_unitario,observacion,estado)
    VALUES (propuesta_id,negocio.id_negociacion,coalesce(propuesta.version,0)+1,propuesta.id_propuesta,
      actor,fase_actual,p_cantidad,p_unidad,p_precio,observacion,'pendiente')
    RETURNING * INTO propuesta;
  ELSE
    estado_final := CASE p_accion WHEN 'aceptar' THEN 'aceptada'
      WHEN 'rechazar' THEN 'rechazada' WHEN 'cancelar' THEN 'cancelada' END;
    UPDATE private.propuestas_comerciales SET estado = estado_final,
      respondido_en = clock_timestamp(), id_responde = actor
    WHERE id_propuesta = propuesta.id_propuesta;
    UPDATE private.negociaciones_comerciales SET estado = estado_final
    WHERE id_negociacion = negocio.id_negociacion;
  END IF;

  recibo := jsonb_build_object('id_negociacion',negocio.id_negociacion,'id_propuesta',propuesta.id_propuesta,
    'version',propuesta.version,'estado',estado_final);
  INSERT INTO private.eventos_negociacion(id_actor,clave_operacion,id_negociacion,accion,argumentos,recibo)
  VALUES (actor,p_clave,negocio.id_negociacion,p_accion,argumentos,recibo);
  INSERT INTO public.neg01_actualizaciones AS a (id_conversacion)
  VALUES (solicitud.id_conversacion)
  ON CONFLICT (id_conversacion) DO UPDATE SET revision = a.revision + 1;
  RETURN recibo;
END;
$fn$;

-- Devuelve las condiciones vigentes y el historial con importes exactos.
CREATE FUNCTION public.neg01_consultar(p_solicitud uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  solicitud public.solicitudes_contacto := private.neg01_contexto(p_solicitud);
  producto public.productos%ROWTYPE;
  fase_actual text;
  habilitada boolean;
  historial jsonb;
BEGIN
  SELECT * INTO producto FROM public.productos WHERE id_producto = solicitud.id_producto;
  SELECT lower(btrim(nombre_fase)) INTO fase_actual FROM public.fases_comercializacion
  WHERE id_fase = producto.id_fase_actual;
  habilitada := producto.id_productor = solicitud.id_destinatario
    AND private.agro_negociacion_elegible(producto,fase_actual,producto.unidad_medida,0.01);
  SELECT coalesce(jsonb_agg(to_jsonb(n) || jsonb_build_object(
    'puede_evaluar_aceptacion', habilitada AND n.estado = 'pendiente'
      AND fase_actual = vigente.fase
      AND private.agro_negociacion_elegible(producto,fase_actual,vigente.unidad,vigente.cantidad),
    'propuestas', (SELECT jsonb_agg(to_jsonb(p) - 'version_anterior' || jsonb_build_object(
      'cantidad',trim_scale(p.cantidad)::text,'precio_unitario',trim_scale(p.precio_unitario)::text,
      'total',p.total::text) ORDER BY p.version)
      FROM private.propuestas_comerciales p WHERE p.id_negociacion = n.id_negociacion)
  ) ORDER BY n.creado_en DESC,n.id_negociacion DESC),'[]'::jsonb)
  INTO historial
  FROM private.negociaciones_comerciales n JOIN private.propuestas_comerciales vigente
    ON vigente.id_propuesta = n.id_propuesta_actual
  WHERE n.id_solicitud = p_solicitud AND n.id_conversacion = solicitud.id_conversacion
    AND n.id_producto = solicitud.id_producto AND n.id_comprador = solicitud.id_comprador
    AND n.id_productor = solicitud.id_destinatario;
  RETURN jsonb_build_object('puede_ofertar', habilitada, 'unidad', producto.unidad_medida,
    'fase', fase_actual, 'negociaciones', historial);
END;
$fn$;

-- El contrato canónico mantiene cerrados los auxiliares y las escrituras directas.
REVOKE ALL ON FUNCTION private.neg01_contexto(uuid),
  private.agro_negociacion_elegible(public.productos,text,text,numeric),
  public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text),
  public.neg01_consultar(uuid) FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text),
  public.neg01_consultar(uuid) TO authenticated;

-- Verifica los permisos efectivos de los roles de la API, incluidos los roles asumibles.
DO $acl$
DECLARE
  firma regprocedure;
  tabla regclass;
  rol name;
  publica boolean;
BEGIN
  FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'] LOOP
    FOREACH firma IN ARRAY ARRAY[
      'private.neg01_contexto(uuid)'::regprocedure,
      'private.agro_negociacion_elegible(public.productos,text,text,numeric)'::regprocedure,
      'public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)'::regprocedure,
      'public.neg01_consultar(uuid)'::regprocedure
    ] LOOP
      SELECT n.nspname = 'public' INTO publica
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE p.oid = firma;
      IF has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (publica AND rol = 'authenticated')
        OR EXISTS (SELECT FROM pg_roles r WHERE pg_has_role(rol,r.oid,'SET')
          AND (has_function_privilege(r.oid,firma,'EXECUTE WITH GRANT OPTION')
            OR ((NOT publica OR rol <> 'authenticated') AND has_function_privilege(r.oid,firma,'EXECUTE')))) THEN
        RAISE EXCEPTION 'Permisos de negociación incompatibles para % sobre %.',rol,firma USING ERRCODE = '42501';
      END IF;
    END LOOP;
    FOREACH tabla IN ARRAY ARRAY['private.negociaciones_comerciales'::regclass,
      'private.propuestas_comerciales'::regclass,'private.eventos_negociacion'::regclass,
      'public.neg01_actualizaciones'::regclass] LOOP
      IF EXISTS (SELECT FROM pg_roles r WHERE (pg_has_role(rol,r.oid,'SET') OR pg_has_role(rol,r.oid,'USAGE'))
        AND (has_table_privilege(r.oid,tabla,'INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER,REFERENCES,MAINTAIN')
          OR has_any_column_privilege(r.oid,tabla,'INSERT,UPDATE,REFERENCES')
          OR ((tabla <> 'public.neg01_actualizaciones'::regclass OR rol <> 'authenticated')
            AND (has_table_privilege(r.oid,tabla,'SELECT') OR has_any_column_privilege(r.oid,tabla,'SELECT'))))) THEN
        RAISE EXCEPTION 'Permisos de tabla incompatibles para % sobre %.',rol,tabla USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
END;
$acl$;

COMMIT;

