BEGIN;

-- Las negociaciones previas conservan su origen. Las contraofertas solo cambian la versión.
ALTER TABLE private.negociaciones_comerciales ADD COLUMN origen text NOT NULL DEFAULT 'negociada'
  CHECK (origen IN ('negociada','precio_publicado'));
ALTER TABLE private.eventos_negociacion DROP CONSTRAINT eventos_negociacion_accion_check,
  ADD CONSTRAINT eventos_negociacion_accion_check CHECK
    (accion IN ('crear','crear_directa','contraofertar','aceptar','rechazar','cancelar'));

-- Las dos modalidades comparten bloqueo, estados, propuestas y recibos.
CREATE FUNCTION private.agro_negociacion_escribir_v2(
  p_accion text, p_chat uuid, p_negociacion uuid, p_propuesta uuid, p_version integer,
  p_cantidad numeric, p_unidad text, p_precio numeric, p_observacion text, p_clave uuid,
  p_producto_esperado uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  directa boolean := p_accion = 'crear_directa';
  creacion boolean := p_accion IN ('crear','crear_directa');
  unidad_oferta text := p_unidad;
  precio_oferta numeric := p_precio;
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
  IF p_accion IS NULL OR p_accion NOT IN ('crear','crear_directa','contraofertar','aceptar','rechazar','cancelar') THEN
    RAISE EXCEPTION 'Acción inválida.' USING ERRCODE = '22023';
  END IF;
  IF p_clave IS NULL THEN
    RAISE EXCEPTION 'Se requiere clave de operación.' USING ERRCODE = '22023';
  END IF;
  IF NOT creacion THEN
    SELECT * INTO negocio FROM private.negociaciones_comerciales WHERE id_negociacion = p_negociacion;
    chat_id := negocio.id_chat;
  END IF;
  SELECT id_producto INTO producto_id FROM public.chats_negociacion WHERE id_chat = chat_id;
  -- Orden: clave por actor, producto, chat, negociación y propuesta.
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:negociacion:' || actor || ':' || p_clave, 0));
  SELECT * INTO producto FROM public.productos WHERE id_producto = producto_id FOR SHARE;
  SELECT * INTO chat FROM public.chats_negociacion WHERE id_chat = chat_id FOR SHARE;
  IF producto.id_producto IS NULL OR chat.id_producto IS DISTINCT FROM producto.id_producto
    OR (directa AND p_producto_esperado IS DISTINCT FROM producto.id_producto)
    OR (creacion AND actor IS DISTINCT FROM chat.id_comprador)
    OR (NOT creacion AND (negocio.id_producto IS DISTINCT FROM chat.id_producto
      OR negocio.id_comprador IS DISTINCT FROM chat.id_comprador
      OR negocio.id_productor IS DISTINCT FROM producto.id_productor)) THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
  PERFORM private.agro_negociacion_acceso(chat.id_chat,chat.id_comprador,producto.id_productor);

  argumentos := jsonb_build_array(p_accion,chat_id,p_negociacion,p_propuesta,p_version,
    p_cantidad,p_unidad,p_precio,observacion_normalizada);
  IF directa THEN
    argumentos := argumentos || jsonb_build_array(p_producto_esperado);
  END IF;
  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  IF NOT creacion THEN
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

  -- La expectativa detecta cambios; el precio y la unidad oficiales salen de la fila bloqueada.
  IF directa THEN
    IF p_precio IS NULL OR p_precio NOT BETWEEN 0.0001 AND 99999999.99 OR p_precio <> round(p_precio,4) THEN
      RAISE EXCEPTION 'Precio esperado inválido.' USING ERRCODE = '22023';
    END IF;
    IF producto.precio_unitario IS DISTINCT FROM p_precio THEN
      RAISE EXCEPTION 'El precio publicado cambió. Revisa las condiciones y confirma nuevamente.'
        USING ERRCODE = 'P0001', DETAIL = 'precio_publicado_cambio';
    END IF;
    precio_oferta := producto.precio_unitario;
    unidad_oferta := producto.unidad_medida;
  END IF;

  IF creacion OR p_accion IN ('contraofertar','aceptar') THEN
    SELECT lower(btrim(nombre_fase)) INTO fase_actual FROM public.fases_comercializacion
      WHERE id_fase = producto.id_fase_actual;
    IF (creacion OR p_accion = 'contraofertar') AND (
      p_cantidad IS NULL OR NOT (p_cantidad BETWEEN 0.01 AND 99999999.99)
      OR p_cantidad <> round(p_cantidad,2) OR unidad_oferta IS NULL OR unidad_oferta NOT IN ('kg','lb','unidad')
      OR (unidad_oferta = 'unidad' AND p_cantidad <> trunc(p_cantidad))
      OR precio_oferta IS NULL OR NOT (precio_oferta BETWEEN 0.0001 AND 99999999.99)
      OR precio_oferta <> round(precio_oferta,4) OR char_length(observacion_normalizada) > 500
      OR NOT (round(p_cantidad * precio_oferta,2) BETWEEN 0.01 AND 99999999.99)
    ) THEN
      RAISE EXCEPTION 'Condiciones comerciales fuera del contrato.' USING ERRCODE = '22023';
    END IF;
    IF p_accion = 'aceptar' THEN
      IF fase_actual IS DISTINCT FROM propuesta.fase
        OR NOT private.agro_negociacion_elegible(producto,fase_actual,propuesta.unidad,propuesta.cantidad) THEN
        RAISE EXCEPTION 'La propuesta requiere condiciones actualizadas.' USING ERRCODE = '23514';
      END IF;
    ELSIF NOT private.agro_negociacion_elegible(producto,fase_actual,unidad_oferta,p_cantidad) THEN
      RAISE EXCEPTION 'El producto no admite estas condiciones.' USING ERRCODE = '23514';
    END IF;
  END IF;

  IF creacion OR p_accion = 'contraofertar' THEN
    propuesta_id := gen_random_uuid();
    IF creacion THEN
      INSERT INTO private.negociaciones_comerciales
        (id_chat,id_producto,id_comprador,id_productor,estado,id_propuesta_actual,origen)
      VALUES (chat.id_chat,producto.id_producto,chat.id_comprador,producto.id_productor,'pendiente',propuesta_id,
        CASE WHEN directa THEN 'precio_publicado' ELSE 'negociada' END)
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
      actor,fase_actual,p_cantidad,unidad_oferta,precio_oferta,observacion_normalizada,'pendiente')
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

-- Mantener la firma interna y los argumentos históricos de idempotencia.
CREATE OR REPLACE FUNCTION private.agro_negociacion_escribir(
  p_accion text, p_chat uuid, p_negociacion uuid, p_propuesta uuid, p_version integer,
  p_cantidad numeric, p_unidad text, p_precio numeric, p_observacion text, p_clave uuid
) RETURNS jsonb LANGUAGE sql VOLATILE SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir_v2(p_accion,p_chat,p_negociacion,p_propuesta,p_version,
    p_cantidad,p_unidad,p_precio,p_observacion,p_clave,NULL);
$fn$;

-- La llamada recibe un chat ya habilitado y nunca crea conversaciones.
CREATE FUNCTION public.agro_solicitar_compra_directa(
  p_producto uuid,p_chat uuid,p_cantidad numeric,p_precio_esperado numeric,p_clave uuid,
  p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_negociacion_escribir_v2('crear_directa',p_chat,NULL,NULL,NULL,
    p_cantidad,NULL,p_precio_esperado,p_observacion,p_clave,p_producto);
$fn$;

-- Comprobar que ningún rol de cliente pueda asumir al propietario ni escribir directamente.
DO $acl$
DECLARE
  dueno oid := (SELECT relowner FROM pg_class WHERE oid = 'private.negociaciones_comerciales'::regclass);
  roles constant text[] := ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'];
  firma regprocedure;
  publica boolean;
  rol name;
BEGIN
  FOREACH firma IN ARRAY ARRAY[
    'private.agro_negociacion_escribir(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid)'::regprocedure,
    'private.agro_negociacion_escribir_v2(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid,uuid)'::regprocedure,
    'public.agro_solicitar_compra_directa(uuid,uuid,numeric,numeric,uuid,text)'::regprocedure
  ] LOOP
    SELECT n.nspname = 'public' INTO STRICT publica FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE p.oid = firma AND p.proowner = dueno;
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor',firma);
    IF publica THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',firma); END IF;
    FOREACH rol IN ARRAY roles LOOP
      IF pg_has_role(rol,dueno,'USAGE') OR pg_has_role(rol,dueno,'SET')
        OR has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (publica AND rol = 'authenticated')
        OR EXISTS (SELECT 1 FROM pg_roles r WHERE pg_has_role(rol,r.oid,'SET') AND (
          ((NOT publica OR rol <> 'authenticated') AND has_function_privilege(r.oid,firma,'EXECUTE'))
          OR has_function_privilege(r.oid,firma,'EXECUTE WITH GRANT OPTION'))) THEN
        RAISE EXCEPTION 'Permisos incompatibles para % sobre %.',rol,firma USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH rol IN ARRAY roles LOOP
    IF EXISTS (SELECT 1 FROM pg_roles r CROSS JOIN unnest(ARRAY[
      'private.negociaciones_comerciales'::regclass,'private.propuestas_comerciales'::regclass,
      'private.eventos_negociacion'::regclass]) t(oid)
      WHERE (pg_has_role(rol,r.oid,'SET') OR pg_has_role(rol,r.oid,'USAGE')) AND (
        has_table_privilege(r.oid,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        OR has_any_column_privilege(r.oid,t.oid,'SELECT,INSERT,UPDATE,REFERENCES'))) THEN
      RAISE EXCEPTION 'Permisos incompatibles para % sobre la negociación.',rol USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$acl$;

COMMIT;
