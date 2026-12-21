BEGIN;
SET LOCAL lock_timeout='5s';
DO $compat$
BEGIN
  IF md5(replace(pg_get_functiondef('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'::regprocedure),E'\r\n',E'\n')) <> '1a8a09b0561d62eedc27c7bbbb458e8f'
    OR EXISTS (SELECT FROM pg_trigger WHERE tgrelid='private.negociaciones_comerciales'::regclass AND tgname='ped01_reservar_al_aceptar') THEN
    RAISE EXCEPTION 'COMP-01 o reserva atómica cambiaron; revisar compatibilidad antes de aplicar.' USING ERRCODE='55000';
  END IF;
END;
$compat$;
CREATE FUNCTION public.comp01_responder_versionado(
  p_accion text,p_referencia uuid,p_propuesta uuid,p_version integer,p_clave uuid,
  p_cantidad numeric DEFAULT NULL,p_precio numeric DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  n private.negociaciones_comerciales%ROWTYPE;
  p private.propuestas_comerciales%ROWTYPE;
  producto public.productos%ROWTYPE;
  previo private.eventos_negociacion%ROWTYPE;
  argumentos jsonb := jsonb_build_array('comp01_v2',p_accion,p_referencia,p_propuesta,p_version,p_cantidad,p_precio);
  fase text; recibo jsonb; nueva uuid; estado_final text;
BEGIN
  IF actor IS NULL OR (private.has_role('buyer') IS DISTINCT FROM true AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Cuenta no autorizada.' USING ERRCODE='42501';
  END IF;
  IF num_nonnulls(p_accion,p_referencia,p_propuesta,p_version,p_clave)<>5 OR p_version<1
    OR p_accion NOT IN ('aceptar','rechazar','contraofertar','cancelar') THEN
    RAISE EXCEPTION 'Contexto inválido.' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:neg01:'||actor||':'||p_clave,0));
  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor=actor AND clave_operacion=p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN RAISE EXCEPTION 'Clave incompatible.' USING ERRCODE='23505'; END IF;
    RETURN previo.recibo;
  END IF;
  SELECT * INTO n FROM private.negociaciones_comerciales WHERE id_negociacion=p_referencia
    AND origen='precio_publicado' AND actor IN (id_comprador,id_productor);
  IF NOT FOUND OR NOT private.chat03_acceso(n.id_conversacion,false)
    OR (actor=n.id_productor AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Acuerdo no autorizado.' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto=n.id_producto FOR UPDATE;
  SELECT * INTO STRICT n FROM private.negociaciones_comerciales WHERE id_negociacion=p_referencia FOR UPDATE;
  SELECT * INTO STRICT p FROM private.propuestas_comerciales WHERE id_propuesta=n.id_propuesta_actual AND id_negociacion=n.id_negociacion;
  IF n.estado<>'pendiente' OR p.estado<>'pendiente' OR p.id_propuesta<>p_propuesta OR p.version<>p_version THEN
    RAISE EXCEPTION 'La propuesta ya no es vigente.' USING ERRCODE='P0001';
  END IF;
  IF (p_accion='cancelar') IS DISTINCT FROM (p.id_autor=actor) THEN
    RAISE EXCEPTION 'Acción no autorizada.' USING ERRCODE='42501';
  END IF;
  IF p_accion IN ('contraofertar','aceptar') THEN
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion WHERE id_fase=producto.id_fase_actual FOR SHARE;
    IF fase IS DISTINCT FROM 'venta directa' OR producto.id_productor IS DISTINCT FROM n.id_productor
      OR NOT private.agro_negociacion_elegible(producto,fase,p.unidad,CASE WHEN p_accion='aceptar' THEN p.cantidad ELSE p_cantidad END) THEN
      RAISE EXCEPTION 'Disponibilidad o condiciones cambiaron.' USING ERRCODE='23514';
    END IF;
  END IF;
  IF p_accion='contraofertar' THEN
    IF p_cantidad IS NULL OR p_precio IS NULL OR NOT(p_cantidad BETWEEN .01 AND 99999999.99)
      OR p_cantidad<>round(p_cantidad,2) OR (p.unidad='unidad' AND p_cantidad<>trunc(p_cantidad))
      OR NOT(p_precio BETWEEN .0001 AND 99999999.99) OR p_precio<>round(p_precio,4)
      OR NOT(round(p_cantidad*p_precio,2) BETWEEN .01 AND 99999999.99) THEN
      RAISE EXCEPTION 'Condiciones inválidas.' USING ERRCODE='22023';
    END IF;
    nueva:=gen_random_uuid();
    UPDATE private.propuestas_comerciales SET estado='sustituida',id_responde=actor,respondido_en=clock_timestamp() WHERE id_propuesta=p.id_propuesta;
    INSERT INTO private.propuestas_comerciales(id_propuesta,id_negociacion,version,id_anterior,id_autor,fase,cantidad,unidad,precio_unitario,estado)
      VALUES(nueva,n.id_negociacion,p.version+1,p.id_propuesta,actor,fase,p_cantidad,p.unidad,p_precio,'pendiente');
    UPDATE private.negociaciones_comerciales SET id_propuesta_actual=nueva WHERE id_negociacion=n.id_negociacion;
    estado_final:='pendiente';
  ELSE
    nueva:=p.id_propuesta;
    estado_final:=CASE p_accion WHEN 'aceptar' THEN 'aceptada' WHEN 'rechazar' THEN 'rechazada' ELSE 'cancelada' END;
    IF p_accion='aceptar' THEN UPDATE public.conversaciones_privadas SET habilitada_en=coalesce(habilitada_en,now()) WHERE id_conversacion=n.id_conversacion; END IF;
    UPDATE private.propuestas_comerciales SET estado=estado_final,id_responde=actor,respondido_en=clock_timestamp() WHERE id_propuesta=p.id_propuesta;
    UPDATE private.negociaciones_comerciales SET estado=estado_final WHERE id_negociacion=n.id_negociacion;
  END IF;
  recibo:=jsonb_build_object('id_negociacion',n.id_negociacion,'id_conversacion',n.id_conversacion,'id_propuesta',nueva,'version',p.version+CASE WHEN p_accion='contraofertar' THEN 1 ELSE 0 END,'estado',estado_final);
  INSERT INTO private.eventos_negociacion(id_actor,clave_operacion,id_negociacion,accion,argumentos,recibo) VALUES(actor,p_clave,n.id_negociacion,p_accion,argumentos,recibo);
  INSERT INTO public.neg01_actualizaciones AS a(id_conversacion) VALUES(n.id_conversacion) ON CONFLICT(id_conversacion) DO UPDATE SET revision=a.revision+1;
  RETURN recibo;
END;
$fn$;
REVOKE ALL ON FUNCTION public.comp01_responder_versionado(text,uuid,uuid,integer,uuid,numeric,numeric) FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.comp01_responder_versionado(text,uuid,uuid,integer,uuid,numeric,numeric) TO authenticated;
CREATE OR REPLACE FUNCTION public.comp01_operar(p_accion text, p_referencia uuid, p_clave uuid, p_cantidad numeric DEFAULT NULL::numeric, p_unidad text DEFAULT NULL::text, p_precio_visto numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  previo private.eventos_negociacion%ROWTYPE;
  sala uuid;
  fase text;
  precio numeric;
  propuesta_id uuid;
  estado_final text := 'pendiente';
  argumentos jsonb;
  recibo jsonb;
BEGIN
  IF actor IS NULL OR (private.has_role('buyer') IS DISTINCT FROM true
    AND private.has_role('producer') IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Cuenta sin acceso a compra directa.' USING ERRCODE = '42501';
  END IF;
  IF p_clave IS NULL OR p_referencia IS NULL OR p_accion IS NULL
    OR p_accion NOT IN ('crear','aceptar','rechazar','cancelar') THEN
    RAISE EXCEPTION 'Operación inválida.' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:neg01:' || actor || ':' || p_clave, 0));
  argumentos := jsonb_build_array('comp01',p_accion,p_referencia,p_cantidad,p_unidad,p_precio_visto);
  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor=actor AND clave_operacion=p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  IF p_accion = 'crear' THEN
    SELECT * INTO producto FROM public.productos WHERE id_producto=p_referencia FOR SHARE;
    IF NOT FOUND OR producto.id_productor IS NULL OR producto.id_productor=actor THEN
      RAISE EXCEPTION 'Producto no disponible para esta cuenta.' USING ERRCODE='42501';
    END IF;
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
    WHERE id_fase=producto.id_fase_actual FOR SHARE;
    precio := producto.precio_unitario;
    IF p_cantidad IS NULL OR NOT (p_cantidad BETWEEN 0.01 AND 99999999.99)
      OR p_cantidad <> round(p_cantidad,2) OR (p_unidad='unidad' AND p_cantidad<>trunc(p_cantidad)) THEN
      RAISE EXCEPTION 'Cantidad inválida.' USING ERRCODE='22023';
    END IF;
    IF fase IS DISTINCT FROM 'venta directa'
      OR NOT private.agro_negociacion_elegible(producto,fase,p_unidad,p_cantidad)
      OR precio IS NULL OR NOT (precio BETWEEN 0.0001 AND 99999999.99)
      OR precio <> round(precio,4) OR NOT (round(precio*p_cantidad,2) BETWEEN 0.01 AND 99999999.99) THEN
      RAISE EXCEPTION 'El producto no admite esta compra.' USING ERRCODE='23514';
    END IF;
    IF precio IS DISTINCT FROM p_precio_visto THEN
      RAISE EXCEPTION 'El precio publicado cambió. Actualiza el producto.' USING ERRCODE='P0001';
    END IF;

    INSERT INTO public.conversaciones_privadas (usuario_menor,usuario_mayor)
    VALUES (least(actor,producto.id_productor),greatest(actor,producto.id_productor))
    ON CONFLICT (usuario_menor,usuario_mayor) DO NOTHING;
    SELECT id_conversacion INTO STRICT sala FROM public.conversaciones_privadas
    WHERE usuario_menor=least(actor,producto.id_productor) AND usuario_mayor=greatest(actor,producto.id_productor);

    propuesta_id := gen_random_uuid();
    INSERT INTO private.negociaciones_comerciales
      (id_conversacion,id_producto,id_comprador,id_productor,origen,nombre_producto_publicado,estado,id_propuesta_actual)
    VALUES (sala,producto.id_producto,actor,producto.id_productor,'precio_publicado',
            producto.nombre_producto,'pendiente',propuesta_id)
    RETURNING * INTO negocio;
    INSERT INTO private.propuestas_comerciales
      (id_propuesta,id_negociacion,version,id_autor,fase,cantidad,unidad,precio_unitario,estado)
    VALUES (propuesta_id,negocio.id_negociacion,1,actor,fase,p_cantidad,p_unidad,precio,'pendiente')
    RETURNING * INTO propuesta;
  ELSE
    SELECT * INTO negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion=p_referencia AND origen='precio_publicado'
      AND ((p_accion='cancelar' AND actor=id_comprador)
        OR (p_accion<>'cancelar' AND actor=id_productor AND private.has_role('producer') IS TRUE));
    IF NOT FOUND OR NOT private.chat03_acceso(negocio.id_conversacion,false) THEN
      RAISE EXCEPTION 'Solicitud de compra no autorizada.' USING ERRCODE='42501';
    END IF;
    IF p_accion='aceptar' THEN
      SELECT * INTO producto FROM public.productos WHERE id_producto=negocio.id_producto FOR SHARE;
    END IF;
    SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion=p_referencia FOR UPDATE;
    IF negocio.estado <> 'pendiente' THEN
      RAISE EXCEPTION 'La solicitud de compra ya fue resuelta.' USING ERRCODE='P0001';
    END IF;
    SELECT * INTO STRICT propuesta FROM private.propuestas_comerciales
    WHERE id_propuesta=negocio.id_propuesta_actual AND id_negociacion=negocio.id_negociacion;
    IF propuesta.version > 1 THEN
      RAISE EXCEPTION 'Actualiza AGRO+ para responder a contraofertas.' USING ERRCODE='P0001';
    END IF;
    IF p_accion='aceptar' THEN
      SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
      WHERE id_fase=producto.id_fase_actual FOR SHARE;
      IF producto.id_productor IS DISTINCT FROM negocio.id_productor
        OR fase IS DISTINCT FROM 'venta directa'
        OR NOT private.agro_negociacion_elegible(producto,fase,propuesta.unidad,propuesta.cantidad) THEN
        RAISE EXCEPTION 'La disponibilidad o las condiciones cambiaron.' USING ERRCODE='23514';
      END IF;
      -- La aceptación permite conversar, sin crear ni responder un contacto.
      UPDATE public.conversaciones_privadas SET habilitada_en=now()
      WHERE id_conversacion=negocio.id_conversacion AND habilitada_en IS NULL;
    END IF;
    estado_final := CASE p_accion WHEN 'aceptar' THEN 'aceptada'
      WHEN 'rechazar' THEN 'rechazada' ELSE 'cancelada' END;
    UPDATE private.propuestas_comerciales SET estado=estado_final,id_responde=actor,respondido_en=clock_timestamp()
    WHERE id_propuesta=propuesta.id_propuesta;
    UPDATE private.negociaciones_comerciales SET estado=estado_final WHERE id_negociacion=negocio.id_negociacion;
  END IF;

  recibo := jsonb_build_object('id_negociacion',negocio.id_negociacion,'id_conversacion',negocio.id_conversacion,
    'id_propuesta',propuesta.id_propuesta,'version',propuesta.version,'estado',estado_final);
  INSERT INTO private.eventos_negociacion(id_actor,clave_operacion,id_negociacion,accion,argumentos,recibo)
  VALUES (actor,p_clave,negocio.id_negociacion,p_accion,argumentos,recibo);
  INSERT INTO public.neg01_actualizaciones AS a (id_conversacion) VALUES (negocio.id_conversacion)
  ON CONFLICT (id_conversacion) DO UPDATE SET revision=a.revision+1;
  RETURN recibo;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.comp01_listar_versionado(p_conversacion uuid, p_limite integer DEFAULT 100, p_antes timestamp with time zone DEFAULT NULL::timestamp with time zone, p_antes_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  resultado jsonb;
BEGIN
  IF NOT EXISTS (SELECT FROM public.conversaciones_privadas c
    WHERE c.id_conversacion=p_conversacion AND auth.uid() IN (c.usuario_menor,c.usuario_mayor)) THEN
    RAISE EXCEPTION 'Conversación no autorizada.' USING ERRCODE='42501';
  END IF;
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
    OR (p_antes IS NULL) <> (p_antes_id IS NULL) THEN
    RAISE EXCEPTION 'Paginación inválida.' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(n) || jsonb_build_object('propuestas',(SELECT jsonb_agg(to_jsonb(h) - 'version_anterior' || jsonb_build_object(
      'cantidad',trim_scale(h.cantidad)::text,'precio_unitario',trim_scale(h.precio_unitario)::text,
      'total',h.total::text) ORDER BY h.version) FROM private.propuestas_comerciales h WHERE h.id_negociacion=n.id_negociacion)) ORDER BY n.creado_en DESC,n.id_negociacion DESC),'[]'::jsonb)
  INTO resultado
  FROM (
    SELECT * FROM private.negociaciones_comerciales
    WHERE id_conversacion=p_conversacion AND origen='precio_publicado'
      AND auth.uid() IN (id_comprador,id_productor)
      AND (p_antes IS NULL OR (creado_en,id_negociacion)<(p_antes,p_antes_id))
    ORDER BY creado_en DESC,id_negociacion DESC LIMIT p_limite
  ) n JOIN private.propuestas_comerciales p
    ON p.id_propuesta=n.id_propuesta_actual AND p.id_negociacion=n.id_negociacion;
  RETURN resultado;
END;
$function$
;
REVOKE ALL ON FUNCTION public.comp01_listar_versionado(uuid,integer,timestamptz,uuid) FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.comp01_listar_versionado(uuid,integer,timestamptz,uuid) TO authenticated;
COMMIT;

