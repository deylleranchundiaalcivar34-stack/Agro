BEGIN;

-- Las funciones de autorización pertenecen a la línea base de Auth y chat.
DO $dependencias$
BEGIN
  IF to_regprocedure('auth.uid()') IS NULL OR to_regprocedure('private.has_role(text)') IS NULL
    OR to_regprocedure('private.can_access_chat(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Faltan dependencias de autorización de la negociación.' USING ERRCODE = '42883';
  END IF;
END;
$dependencias$;

-- El chat conserva su modelo. Las claves foráneas protegen el historial comercial.
CREATE TABLE private.negociaciones_comerciales (
  id_negociacion uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_chat uuid NOT NULL REFERENCES public.chats_negociacion(id_chat) ON DELETE RESTRICT,
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE RESTRICT,
  id_comprador uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  id_productor uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  estado text NOT NULL CHECK (estado IN ('pendiente','aceptada','rechazada','cancelada')),
  id_propuesta_actual uuid NOT NULL,
  CHECK (id_comprador <> id_productor)
);
CREATE INDEX negociaciones_chat_pagina ON private.negociaciones_comerciales
  (id_chat, creado_en DESC, id_negociacion DESC);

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

-- Solo los participantes del chat pueden actuar. Un cambio de titular no transfiere el historial.
CREATE FUNCTION private.agro_negociacion_acceso(
  p_chat uuid, p_comprador uuid, p_productor uuid
) RETURNS void LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
BEGIN
  IF actor IS NULL OR p_comprador IS NULL OR p_productor IS NULL
    OR p_comprador = p_productor OR actor NOT IN (p_comprador,p_productor)
    OR private.can_access_chat(p_chat) IS DISTINCT FROM true
    OR (actor = p_comprador AND private.has_role('buyer') IS DISTINCT FROM true
      AND private.has_role('producer') IS DISTINCT FROM true)
    OR (actor = p_productor AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
END;
$fn$;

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

-- Un único escritor aplica la máquina de estados y registra el recibo en la misma transacción.
CREATE FUNCTION private.agro_negociacion_escribir(
  p_accion text, p_chat uuid, p_negociacion uuid, p_propuesta uuid, p_version integer,
  p_cantidad numeric, p_unidad text, p_precio numeric, p_observacion text, p_clave uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  chat public.chats_negociacion%ROWTYPE;
  producto public.productos%ROWTYPE;
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  previo private.eventos_negociacion%ROWTYPE;
  chat_id uuid := p_chat;
  producto_id uuid;
  propuesta_id uuid;
  fase_actual text;
  estado_final text := 'pendiente';
  observacion_normalizada text := nullif(btrim(p_observacion),'');
  argumentos jsonb;
  recibo jsonb;
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION 'Se requiere sesión.' USING ERRCODE = '42501';
  END IF;
  IF p_clave IS NULL THEN
    RAISE EXCEPTION 'Se requiere clave de operación.' USING ERRCODE = '22023';
  END IF;
  IF p_accion <> 'crear' THEN
    SELECT * INTO negocio FROM private.negociaciones_comerciales WHERE id_negociacion = p_negociacion;
    chat_id := negocio.id_chat;
  END IF;
  SELECT id_producto INTO producto_id FROM public.chats_negociacion WHERE id_chat = chat_id;
  -- Orden: clave por actor, producto, chat, negociación y propuesta.
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:negociacion:' || actor || ':' || p_clave, 0));
  SELECT * INTO producto FROM public.productos WHERE id_producto = producto_id FOR SHARE;
  SELECT * INTO chat FROM public.chats_negociacion WHERE id_chat = chat_id FOR SHARE;
  IF producto.id_producto IS NULL OR chat.id_producto IS DISTINCT FROM producto.id_producto
    OR (p_accion = 'crear' AND actor IS DISTINCT FROM chat.id_comprador)
    OR (p_accion <> 'crear' AND (negocio.id_producto IS DISTINCT FROM chat.id_producto
      OR negocio.id_comprador IS DISTINCT FROM chat.id_comprador
      OR negocio.id_productor IS DISTINCT FROM producto.id_productor)) THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
  PERFORM private.agro_negociacion_acceso(chat.id_chat,chat.id_comprador,producto.id_productor);

  argumentos := jsonb_build_array(p_accion,chat_id,p_negociacion,p_propuesta,p_version,
    p_cantidad,p_unidad,p_precio,observacion_normalizada);
  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  IF p_accion <> 'crear' THEN
    SELECT * INTO negocio FROM private.negociaciones_comerciales
      WHERE id_negociacion = p_negociacion FOR UPDATE;
    SELECT * INTO propuesta FROM private.propuestas_comerciales
      WHERE id_negociacion = negocio.id_negociacion AND id_propuesta = negocio.id_propuesta_actual FOR UPDATE;
    IF negocio.estado IS DISTINCT FROM 'pendiente' OR propuesta.estado IS DISTINCT FROM 'pendiente'
      OR propuesta.id_propuesta IS DISTINCT FROM p_propuesta OR propuesta.version IS DISTINCT FROM p_version THEN
      RAISE EXCEPTION 'La propuesta ya no es vigente.' USING ERRCODE = 'P0001';
    END IF;
    IF (p_accion = 'cancelar' AND actor <> propuesta.id_autor)
      OR (p_accion <> 'cancelar' AND actor = propuesta.id_autor) THEN
      RAISE EXCEPTION 'Acción no autorizada para este participante.' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF p_accion IN ('crear','contraofertar','aceptar') THEN
    SELECT lower(btrim(nombre_fase)) INTO fase_actual FROM public.fases_comercializacion
      WHERE id_fase = producto.id_fase_actual;
    IF p_accion IN ('crear','contraofertar') AND (
      p_cantidad IS NULL OR NOT (p_cantidad BETWEEN 0.01 AND 99999999.99)
      OR p_cantidad <> round(p_cantidad,2) OR p_unidad IS NULL OR p_unidad NOT IN ('kg','lb','unidad')
      OR (p_unidad = 'unidad' AND p_cantidad <> trunc(p_cantidad))
      OR p_precio IS NULL OR NOT (p_precio BETWEEN 0.0001 AND 99999999.99)
      OR p_precio <> round(p_precio,4) OR char_length(observacion_normalizada) > 500
      OR NOT (round(p_cantidad * p_precio,2) BETWEEN 0.01 AND 99999999.99)
    ) THEN
      RAISE EXCEPTION 'Condiciones comerciales fuera del contrato.' USING ERRCODE = '22023';
    END IF;
    IF p_accion = 'aceptar' THEN
      IF fase_actual IS DISTINCT FROM propuesta.fase
        OR NOT private.agro_negociacion_elegible(producto,fase_actual,propuesta.unidad,propuesta.cantidad) THEN
        RAISE EXCEPTION 'La propuesta requiere condiciones actualizadas.' USING ERRCODE = '23514';
      END IF;
    ELSIF NOT private.agro_negociacion_elegible(producto,fase_actual,p_unidad,p_cantidad) THEN
      RAISE EXCEPTION 'El producto no admite estas condiciones.' USING ERRCODE = '23514';
    END IF;
  END IF;

  IF p_accion IN ('crear','contraofertar') THEN
    propuesta_id := gen_random_uuid();
    IF p_accion = 'crear' THEN
      INSERT INTO private.negociaciones_comerciales
        (id_chat,id_producto,id_comprador,id_productor,estado,id_propuesta_actual)
      VALUES (chat.id_chat,producto.id_producto,chat.id_comprador,producto.id_productor,'pendiente',propuesta_id)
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
      actor,fase_actual,p_cantidad,p_unidad,p_precio,observacion_normalizada,'pendiente')
    RETURNING * INTO propuesta;
  ELSE
    estado_final := CASE p_accion WHEN 'aceptar' THEN 'aceptada' WHEN 'rechazar' THEN 'rechazada'
      WHEN 'cancelar' THEN 'cancelada' END;
    UPDATE private.propuestas_comerciales SET estado = estado_final,
      respondido_en = clock_timestamp(), id_responde = actor WHERE id_propuesta = propuesta.id_propuesta;
    UPDATE private.negociaciones_comerciales SET estado = estado_final WHERE id_negociacion = negocio.id_negociacion;
  END IF;

  recibo := jsonb_build_object('id_negociacion',negocio.id_negociacion,'id_propuesta',propuesta.id_propuesta,
    'version',propuesta.version,'estado',estado_final);
  INSERT INTO private.eventos_negociacion(id_actor,clave_operacion,id_negociacion,accion,argumentos,recibo)
    VALUES (actor,p_clave,negocio.id_negociacion,p_accion,argumentos,recibo);
  RETURN recibo;
END;
$fn$;

-- Los puntos de entrada exponen acciones concretas y comparten las mismas validaciones.
CREATE FUNCTION public.agro_crear_negociacion(p_chat uuid, p_cantidad numeric, p_unidad text, p_precio_unitario numeric, p_observacion text, p_clave uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir('crear', p_chat, NULL, NULL, NULL, p_cantidad, p_unidad, p_precio_unitario, p_observacion, p_clave);
$fn$;

CREATE FUNCTION public.agro_crear_contraoferta(p_negociacion uuid, p_propuesta uuid, p_version integer, p_cantidad numeric, p_unidad text, p_precio_unitario numeric, p_observacion text, p_clave uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir('contraofertar', NULL, p_negociacion, p_propuesta, p_version, p_cantidad, p_unidad, p_precio_unitario, p_observacion, p_clave);
$fn$;

CREATE FUNCTION public.agro_aceptar_propuesta(p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir('aceptar', NULL, p_negociacion, p_propuesta, p_version, NULL, NULL, NULL, NULL, p_clave);
$fn$;

CREATE FUNCTION public.agro_rechazar_propuesta(p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir('rechazar', NULL, p_negociacion, p_propuesta, p_version, NULL, NULL, NULL, NULL, p_clave);
$fn$;

CREATE FUNCTION public.agro_cancelar_negociacion(p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir('cancelar', NULL, p_negociacion, p_propuesta, p_version, NULL, NULL, NULL, NULL, p_clave);
$fn$;

-- Las lecturas separan el estado persistido de una inhabilitación comercial del producto.
CREATE FUNCTION public.agro_consultar_negociacion(p_negociacion uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  negocio private.negociaciones_comerciales%ROWTYPE;
  producto public.productos%ROWTYPE;
  fase_actual text;
  respuesta jsonb;
BEGIN
  SELECT n.* INTO negocio FROM private.negociaciones_comerciales n
    JOIN public.chats_negociacion c USING (id_chat)
    JOIN public.productos p ON p.id_producto = n.id_producto
    WHERE n.id_negociacion = p_negociacion AND c.id_producto = n.id_producto
      AND c.id_comprador = n.id_comprador AND p.id_productor = n.id_productor;
  PERFORM private.agro_negociacion_acceso(negocio.id_chat,negocio.id_comprador,negocio.id_productor);
  SELECT * INTO producto FROM public.productos WHERE id_producto = negocio.id_producto;
  SELECT lower(btrim(nombre_fase)) INTO fase_actual FROM public.fases_comercializacion
    WHERE id_fase = producto.id_fase_actual;
  SELECT to_jsonb(negocio) || jsonb_build_object('puede_evaluar_aceptacion',
      negocio.estado = 'pendiente' AND fase_actual IS NOT DISTINCT FROM vigente.fase
      AND private.agro_negociacion_elegible(producto,fase_actual,vigente.unidad,vigente.cantidad),
    'propuestas', (SELECT jsonb_agg(to_jsonb(p) - 'version_anterior' || jsonb_build_object(
      'cantidad',trim_scale(p.cantidad)::text,'precio_unitario',trim_scale(p.precio_unitario)::text,
      'total',p.total::text) ORDER BY p.version)
      FROM private.propuestas_comerciales p WHERE p.id_negociacion = negocio.id_negociacion))
    INTO respuesta
    FROM private.propuestas_comerciales vigente WHERE vigente.id_propuesta = negocio.id_propuesta_actual;
  RETURN respuesta;
END;
$fn$;

CREATE FUNCTION public.agro_listar_negociaciones_chat(
  p_chat uuid, p_limite integer DEFAULT 25, p_antes_fecha timestamptz DEFAULT NULL, p_antes_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  comprador uuid;
  productor uuid;
  producto uuid;
  respuesta jsonb;
BEGIN
  SELECT c.id_comprador, p.id_productor, p.id_producto INTO comprador, productor, producto
    FROM public.chats_negociacion c JOIN public.productos p USING (id_producto) WHERE c.id_chat = p_chat;
  PERFORM private.agro_negociacion_acceso(p_chat,comprador,productor);
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
    OR (p_antes_fecha IS NULL) <> (p_antes_id IS NULL) THEN
    RAISE EXCEPTION 'Paginación inválida.' USING ERRCODE = '22023';
  END IF;
  WITH pagina AS (
    SELECT n.*, v.version
    FROM private.negociaciones_comerciales n
      JOIN private.propuestas_comerciales v ON v.id_propuesta = n.id_propuesta_actual
    WHERE n.id_chat = p_chat AND n.id_producto = producto
      AND n.id_comprador = comprador AND n.id_productor = productor
      AND (p_antes_fecha IS NULL OR (n.creado_en,n.id_negociacion) < (p_antes_fecha,p_antes_id))
    ORDER BY n.creado_en DESC,n.id_negociacion DESC LIMIT p_limite + 1
  ), elementos AS (
    SELECT * FROM pagina ORDER BY creado_en DESC,id_negociacion DESC LIMIT p_limite
  )
  SELECT jsonb_build_object('negociaciones',coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.creado_en DESC,e.id_negociacion DESC),'[]'::jsonb),
    'cursor', CASE WHEN (SELECT count(*) FROM pagina) > p_limite THEN
      (SELECT jsonb_build_object('fecha',creado_en,'id',id_negociacion) FROM elementos
        ORDER BY creado_en,id_negociacion LIMIT 1) END)
    INTO respuesta FROM elementos e;
  RETURN respuesta;
END;
$fn$;

-- Solo se conceden las firmas nuevas; las concesiones incompatibles abortan la instalación.
DO $acl$
DECLARE
  roles_cliente constant text[] := ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'];
  firma regprocedure;
  tabla regclass;
  rol name;
  publica boolean;
  dueno oid;
BEGIN
  FOREACH firma IN ARRAY ARRAY[
      'private.agro_negociacion_acceso(uuid,uuid,uuid)'::regprocedure,
      'private.agro_negociacion_elegible(public.productos,text,text,numeric)'::regprocedure,
      'private.agro_negociacion_escribir(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid)'::regprocedure,
      'public.agro_crear_negociacion(uuid,numeric,text,numeric,text,uuid)'::regprocedure,
      'public.agro_crear_contraoferta(uuid,uuid,integer,numeric,text,numeric,text,uuid)'::regprocedure,
      'public.agro_aceptar_propuesta(uuid,uuid,integer,uuid)'::regprocedure,
      'public.agro_rechazar_propuesta(uuid,uuid,integer,uuid)'::regprocedure,
      'public.agro_cancelar_negociacion(uuid,uuid,integer,uuid)'::regprocedure,
      'public.agro_consultar_negociacion(uuid)'::regprocedure,
      'public.agro_listar_negociaciones_chat(uuid,integer,timestamptz,uuid)'::regprocedure
  ] LOOP
    SELECT n.nspname = 'public', p.proowner INTO STRICT publica, dueno
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE p.oid = firma;
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor',firma);
    IF publica THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',firma);
    END IF;
    FOREACH rol IN ARRAY roles_cliente LOOP
      IF pg_has_role(rol,dueno,'USAGE') OR pg_has_role(rol,dueno,'SET')
        OR has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (publica AND rol = 'authenticated')
        OR has_function_privilege(rol,firma,'EXECUTE WITH GRANT OPTION')
        OR EXISTS (
          SELECT 1 FROM pg_roles destino
          WHERE pg_has_role(rol,destino.oid,'SET')
            AND ((NOT publica OR rol <> 'authenticated')
              AND has_function_privilege(destino.oid,firma,'EXECUTE')
              OR has_function_privilege(destino.oid,firma,'EXECUTE WITH GRANT OPTION'))
        ) THEN
        RAISE EXCEPTION 'Permisos incompatibles para % sobre %.',rol,firma USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH tabla IN ARRAY ARRAY['private.negociaciones_comerciales'::regclass,
    'private.propuestas_comerciales'::regclass,'private.eventos_negociacion'::regclass] LOOP
    FOREACH rol IN ARRAY roles_cliente LOOP
      IF EXISTS (
        SELECT 1 FROM pg_roles destino
        WHERE (pg_has_role(rol,destino.oid,'SET') OR pg_has_role(rol,destino.oid,'USAGE'))
          AND (has_table_privilege(destino.oid,tabla,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
            OR has_any_column_privilege(destino.oid,tabla,'SELECT,INSERT,UPDATE,REFERENCES'))
      ) THEN
        RAISE EXCEPTION 'Permisos incompatibles para % sobre %.',rol,tabla USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
END;
$acl$;

COMMIT;
