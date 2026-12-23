-- Preparación LOCAL. No aplicar sin aprobación y ensayo PostgreSQL independiente.
-- Catálogos recuperados de Agro; no modifica acuerdos históricos ni activa PED-01.
-- Estáticas: node --test test/ped01_atomic_preparation.test.cjs
-- PostgreSQL 17 desechable: node test/ped01_acceptance_postgres.cjs RUTA_PSQL PUERTO_LOCAL
-- El arnés SQL usa identidad sintética: falta validar RLS/Auth completos en un clon verificado.
-- Conserva la elegibilidad PED-01: Venta directa, inventario conciliado y operación habilitada.
-- Revisar acuerdos históricos sin reserva antes del despliegue; no se incorporan automáticamente.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
SET LOCAL search_path=public,pg_catalog;
DO $preflight$
BEGIN
  IF current_user <> 'postgres' OR EXISTS (
    SELECT FROM pg_proc p WHERE p.oid IN (
      'public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'::regprocedure,
      'public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)'::regprocedure,
      'public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'::regprocedure
    ) AND (pg_get_userbyid(p.proowner) <> 'postgres'
      OR p.proacl::text IS DISTINCT FROM '{postgres=X/postgres,authenticated=X/postgres}')
  ) THEN
    RAISE EXCEPTION 'Propietario o ACL incompatibles; revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('private.agro_contexto_pedido_valido(private.negociaciones_comerciales)') IS NULL OR
    md5(replace(pg_get_functiondef('private.agro_contexto_pedido_valido(private.negociaciones_comerciales)'::regprocedure),E'\r\n',E'\n')) <> 'a340c9e31297231e0590bfce775e9dd3' THEN
    RAISE EXCEPTION 'Definición vigente distinta: private.agro_contexto_pedido_valido. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('private.agro_motivo_confirmacion(private.negociaciones_comerciales,private.propuestas_comerciales,productos,text,movimientos_inventario)') IS NULL OR
    md5(replace(pg_get_functiondef('private.agro_motivo_confirmacion(private.negociaciones_comerciales,private.propuestas_comerciales,productos,text,movimientos_inventario)'::regprocedure),E'\r\n',E'\n')) <> '11cfe9bf92307c4e70e86fa412ce6e76' THEN
    RAISE EXCEPTION 'Definición vigente distinta: private.agro_motivo_confirmacion. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)') IS NULL OR
    md5(replace(pg_get_functiondef('public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)'::regprocedure),E'\r\n',E'\n')) <> 'bf93b3ee36674fdf4465da09abfd6010' THEN
    RAISE EXCEPTION 'Definición vigente distinta: public.agro_operar_pedido. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('private.agro_negociacion_elegible(productos,text,text,numeric)') IS NULL OR
    md5(replace(pg_get_functiondef('private.agro_negociacion_elegible(productos,text,text,numeric)'::regprocedure),E'\r\n',E'\n')) <> 'fe3c19f2fec2e8755e5153d656709f10' THEN
    RAISE EXCEPTION 'Definición vigente distinta: private.agro_negociacion_elegible. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('private.neg01_contexto(uuid)') IS NULL OR
    md5(replace(pg_get_functiondef('private.neg01_contexto(uuid)'::regprocedure),E'\r\n',E'\n')) <> '0112f034465fc6f50e95ea46a2e3134d' THEN
    RAISE EXCEPTION 'Definición vigente distinta: private.neg01_contexto. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)') IS NULL OR
    md5(replace(pg_get_functiondef('public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)'::regprocedure),E'\r\n',E'\n')) <> '17b5221d69833ddc35ca7f20573677dc' THEN
    RAISE EXCEPTION 'Definición vigente distinta: public.neg01_operar. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)') IS NULL OR
    md5(replace(pg_get_functiondef('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'::regprocedure),E'\r\n',E'\n')) <> '1a8a09b0561d62eedc27c7bbbb458e8f' THEN
    RAISE EXCEPTION 'Definición vigente distinta: public.comp01_operar. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF to_regprocedure('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)') IS NULL OR
    md5(replace(pg_get_functiondef('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'::regprocedure),E'\r\n',E'\n')) <> '4f5c8b7472fecad11c2efb009fefc1f7' THEN
    RAISE EXCEPTION 'Definición vigente distinta: public.agro_confirmar_pedido. Recuperar y revisar antes de aplicar.' USING ERRCODE='55000';
  END IF;
  IF EXISTS (SELECT FROM pg_trigger WHERE tgname='ped01_reservar_al_aceptar'
    AND tgrelid='private.negociaciones_comerciales'::regclass) THEN
    RAISE EXCEPTION 'La integración atómica ya existe.' USING ERRCODE='55000';
  END IF;
END;
$preflight$;

CREATE OR REPLACE FUNCTION private.agro_motivo_reserva_atomica(p_acuerdo private.negociaciones_comerciales, p_propuesta private.propuestas_comerciales, p_producto public.productos, p_fase text, p_ultimo public.movimientos_inventario, p_aceptacion boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  motivo text;
BEGIN
  IF actor IS NULL OR p_aceptacion IS NULL
    OR (NOT p_aceptacion AND (private.has_role('producer') IS DISTINCT FROM true
      OR actor IS DISTINCT FROM p_acuerdo.id_productor))
    OR (p_aceptacion AND (actor IS DISTINCT FROM p_propuesta.id_responde
      OR actor NOT IN (p_acuerdo.id_comprador,p_acuerdo.id_productor)
      OR (actor = p_acuerdo.id_productor AND private.has_role('producer') IS DISTINCT FROM true)
      OR (actor = p_acuerdo.id_comprador AND private.has_role('buyer') IS DISTINCT FROM true
        AND private.has_role('producer') IS DISTINCT FROM true)))
    OR p_producto.id_productor IS DISTINCT FROM p_acuerdo.id_productor THEN
    RETURN 'no_autorizado';
  END IF;
  IF p_acuerdo.id_producto IS DISTINCT FROM p_producto.id_producto
    OR NOT private.agro_contexto_pedido_valido(p_acuerdo) THEN
    RETURN 'contexto_no_autorizado';
  END IF;
  IF p_acuerdo.origen = 'negociada' THEN
    IF NOT EXISTS (
      SELECT FROM public.solicitudes_contacto s
      WHERE s.id_solicitud = p_acuerdo.id_solicitud AND s.estado_solicitud = 'aceptada'
        AND s.id_conversacion = p_acuerdo.id_conversacion AND s.id_producto = p_acuerdo.id_producto
        AND s.id_comprador = p_acuerdo.id_comprador AND s.id_destinatario = p_acuerdo.id_productor
    ) THEN
      RETURN 'contexto_no_autorizado';
    END IF;
  ELSIF p_acuerdo.origen IS DISTINCT FROM 'precio_publicado' OR p_acuerdo.id_solicitud IS NOT NULL THEN
    RETURN 'origen_no_elegible';
  END IF;
  IF p_propuesta.id_propuesta IS NULL OR p_propuesta.id_negociacion IS DISTINCT FROM p_acuerdo.id_negociacion
    OR p_propuesta.id_propuesta IS DISTINCT FROM p_acuerdo.id_propuesta_actual
    OR p_acuerdo.estado IS DISTINCT FROM 'aceptada' OR p_propuesta.estado IS DISTINCT FROM 'aceptada'
    OR p_propuesta.id_autor NOT IN (p_acuerdo.id_comprador,p_acuerdo.id_productor)
    OR p_propuesta.id_responde NOT IN (p_acuerdo.id_comprador,p_acuerdo.id_productor)
    OR p_propuesta.id_autor = p_propuesta.id_responde
    OR (p_acuerdo.origen = 'precio_publicado' AND (p_propuesta.version <> 1
      OR p_propuesta.id_autor <> p_acuerdo.id_comprador OR p_propuesta.id_responde <> p_acuerdo.id_productor)) THEN
    RETURN 'acuerdo_no_vigente';
  END IF;
  IF p_fase IS DISTINCT FROM 'venta directa' OR p_propuesta.fase IS DISTINCT FROM p_fase THEN
    RETURN 'fase_no_elegible';
  END IF;
  IF p_producto.estado_publicacion IS DISTINCT FROM true THEN RETURN 'no_publicado'; END IF;
  motivo := private.agro_motivo_inventario(p_producto,p_fase,p_ultimo);
  IF motivo IS NOT NULL THEN RETURN motivo; END IF;
  IF p_propuesta.unidad IS DISTINCT FROM p_ultimo.unidad_medida THEN RETURN 'unidad_incompatible'; END IF;
  IF NOT private.agro_negociacion_elegible(p_producto,p_fase,p_propuesta.unidad,p_propuesta.cantidad) THEN
    RETURN 'saldo_insuficiente';
  END IF;
  RETURN NULL;
END;
$function$
;
CREATE OR REPLACE FUNCTION private.agro_confirmar_pedido_interno(p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid, p_aceptacion boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  pedido public.pedidos%ROWTYPE;
  previo private.recibos_pedido%ROWTYPE;
  fase text;
  argumentos jsonb := jsonb_build_array(p_negociacion, p_propuesta, p_version);
  recibo jsonb;
  detalle uuid;
  reserva uuid;
  saldo numeric;
  motivo text;
BEGIN
  IF actor IS NULL OR p_aceptacion IS NULL
    OR (NOT p_aceptacion AND private.has_role('producer') IS DISTINCT FROM true) THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  IF num_nonnulls(p_negociacion,p_propuesta,p_version,p_clave) <> 4 OR p_version < 1 THEN
    RAISE EXCEPTION 'Identidad o versión de operación inválida.' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:ped01:' || actor || ':' || p_clave, 0));
  SELECT * INTO previo FROM private.recibos_pedido WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  -- Producto antes que negociación, igual que en la aceptación comercial.
  SELECT * INTO negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion AND
      ((NOT p_aceptacion AND id_productor = actor) OR
       (p_aceptacion AND actor IN (id_comprador,id_productor)));
  IF NOT FOUND THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto = negocio.id_producto FOR UPDATE;
  SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion FOR UPDATE;
  IF negocio.id_producto IS DISTINCT FROM producto.id_producto OR (NOT p_aceptacion AND negocio.id_productor IS DISTINCT FROM actor) THEN
    PERFORM private.agro_rechazar_operacion('contexto_no_autorizado');
  END IF;

  SELECT * INTO pedido FROM public.pedidos WHERE id_negociacion = p_negociacion;
  IF FOUND THEN
    IF NOT private.agro_contexto_pedido_valido(negocio) THEN
      PERFORM private.agro_rechazar_operacion('contexto_no_autorizado');
    END IF;
    IF pedido.id_propuesta IS DISTINCT FROM p_propuesta OR pedido.version_propuesta IS DISTINCT FROM p_version THEN
      RAISE EXCEPTION 'El acuerdo ya fue convertido con otra revisión.' USING ERRCODE = '23505';
    END IF;
    recibo := jsonb_build_object('id_pedido',pedido.id_pedido,'id_negociacion',p_negociacion,
      'resultado','existente','estado',pedido.estado_pedido);
  ELSE
    SELECT * INTO propuesta FROM private.propuestas_comerciales
      WHERE id_negociacion = p_negociacion AND id_propuesta = p_propuesta AND version = p_version;
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
      WHERE id_fase = producto.id_fase_actual FOR SHARE;
    SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = producto.id_producto
      ORDER BY id_movimiento DESC LIMIT 1;
    motivo := private.agro_motivo_reserva_atomica(negocio,propuesta,producto,fase,ultimo,p_aceptacion);
    PERFORM private.agro_rechazar_operacion(motivo,
      CASE WHEN motivo IN ('inventario_sin_apertura','inventario_no_conciliado') THEN '23514' END);
    PERFORM private.agro_exigir_operacion_habilitada('confirmar_pedidos');

    -- El detalle, la reserva, el descuento y la señal se confirman juntos.
    detalle := gen_random_uuid();
    saldo := ultimo.saldo_posterior - propuesta.cantidad;
    INSERT INTO public.pedidos (id_comprador,id_productor,monto_total,estado_pedido,id_negociacion,
      id_propuesta,version_propuesta,estado_propuesta,id_conversacion,origen,confirmado_en,moneda,id_detalle_canonico)
    VALUES (negocio.id_comprador,negocio.id_productor,propuesta.total,'confirmado',p_negociacion,p_propuesta,p_version,
      'aceptada',negocio.id_conversacion,negocio.origen,clock_timestamp(),propuesta.moneda,detalle)
    RETURNING * INTO pedido;
    INSERT INTO public.detalles_pedido (id_detalle,id_pedido,id_producto,id_negociacion,cantidad_solicitada,
      precio_unitario_congelado,subtotal,nombre_producto_historico,unidad_pactada)
    VALUES (detalle,pedido.id_pedido,producto.id_producto,p_negociacion,propuesta.cantidad,propuesta.precio_unitario,
      propuesta.total,coalesce(negocio.nombre_producto_publicado,producto.nombre_producto),propuesta.unidad);
    INSERT INTO private.reservas_pedido (id_pedido,id_detalle,id_producto)
    VALUES (pedido.id_pedido,detalle,producto.id_producto) RETURNING id_reserva INTO reserva;
    INSERT INTO public.movimientos_inventario (id_producto,tipo,unidad_medida,cantidad,saldo_anterior,
      saldo_posterior,id_responsable,motivo,clave_operacion,id_reserva)
    VALUES (producto.id_producto,'reserva',propuesta.unidad,propuesta.cantidad,ultimo.saldo_posterior,
      saldo,actor,'Reserva de pedido confirmado',gen_random_uuid(),reserva);
    UPDATE public.productos SET cantidad_disponible = saldo WHERE id_producto = producto.id_producto;
    recibo := jsonb_build_object('id_pedido',pedido.id_pedido,'id_negociacion',p_negociacion,
      'resultado','confirmado','estado',pedido.estado_pedido);
    INSERT INTO public.neg01_actualizaciones AS a (id_conversacion) VALUES (negocio.id_conversacion)
      ON CONFLICT (id_conversacion) DO UPDATE SET revision = a.revision + 1;
  END IF;
  INSERT INTO private.recibos_pedido (id_actor,clave_operacion,id_pedido,argumentos,recibo)
    VALUES (actor,p_clave,pedido.id_pedido,argumentos,recibo);
  RETURN recibo;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.agro_confirmar_pedido(p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN private.agro_confirmar_pedido_interno(p_negociacion,p_propuesta,p_version,p_clave,false);
END;
$function$;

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
    IF p_accion='aceptar' AND NOT EXISTS (
      SELECT FROM public.pedidos o WHERE o.id_negociacion=previo.id_negociacion
        AND o.id_propuesta::text=previo.recibo->>'id_propuesta'
        AND o.version_propuesta::text=previo.recibo->>'version'
    ) THEN
      RAISE EXCEPTION 'El acuerdo histórico requiere revisar su reserva antes de reintentar.' USING ERRCODE='55000';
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
      SELECT * INTO producto FROM public.productos WHERE id_producto=negocio.id_producto FOR UPDATE;
    END IF;
    SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion=p_referencia FOR UPDATE;
    IF negocio.estado <> 'pendiente' THEN
      RAISE EXCEPTION 'La solicitud de compra ya fue resuelta.' USING ERRCODE='P0001';
    END IF;
    SELECT * INTO STRICT propuesta FROM private.propuestas_comerciales
    WHERE id_propuesta=negocio.id_propuesta_actual AND id_negociacion=negocio.id_negociacion;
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
CREATE OR REPLACE FUNCTION public.neg01_operar(p_accion text, p_solicitud uuid, p_clave uuid, p_negociacion uuid DEFAULT NULL::uuid, p_propuesta uuid DEFAULT NULL::uuid, p_version integer DEFAULT NULL::integer, p_cantidad numeric DEFAULT NULL::numeric, p_unidad text DEFAULT NULL::text, p_precio numeric DEFAULT NULL::numeric, p_fase text DEFAULT NULL::text, p_observacion text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    IF p_accion='aceptar' AND NOT EXISTS (
      SELECT FROM public.pedidos o WHERE o.id_negociacion=previo.id_negociacion
        AND o.id_propuesta::text=previo.recibo->>'id_propuesta'
        AND o.version_propuesta::text=previo.recibo->>'version'
    ) THEN
      RAISE EXCEPTION 'El acuerdo histórico requiere revisar su reserva antes de reintentar.' USING ERRCODE='55000';
    END IF;
    RETURN previo.recibo;
  END IF;

  IF p_accion = 'aceptar' THEN
    SELECT * INTO producto FROM public.productos WHERE id_producto = solicitud.id_producto FOR UPDATE;
  ELSE
    SELECT * INTO producto FROM public.productos WHERE id_producto = solicitud.id_producto FOR SHARE;
  END IF;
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
$function$
;
-- Solo las RPC existentes autorizan la decisión; la reserva participa en su transacción.
CREATE FUNCTION private.ped01_reservar_aceptacion()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE propuesta private.propuestas_comerciales%ROWTYPE;
BEGIN
  IF OLD.estado IS DISTINCT FROM 'pendiente' THEN
    RAISE EXCEPTION 'Solo una propuesta pendiente puede aceptarse.' USING ERRCODE='23514';
  END IF;
  SELECT * INTO STRICT propuesta FROM private.propuestas_comerciales
    WHERE id_negociacion=NEW.id_negociacion AND id_propuesta=NEW.id_propuesta_actual;
  PERFORM private.agro_confirmar_pedido_interno(
    NEW.id_negociacion,propuesta.id_propuesta,propuesta.version,propuesta.id_propuesta,true);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION
  private.agro_motivo_reserva_atomica(private.negociaciones_comerciales,private.propuestas_comerciales,public.productos,text,public.movimientos_inventario,boolean),
  private.agro_confirmar_pedido_interno(uuid,uuid,integer,uuid,boolean),
  private.ped01_reservar_aceptacion()
FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;

CREATE TRIGGER ped01_reservar_al_aceptar
AFTER UPDATE OF estado ON private.negociaciones_comerciales
FOR EACH ROW WHEN (NEW.estado='aceptada' AND OLD.estado IS DISTINCT FROM NEW.estado)
EXECUTE FUNCTION private.ped01_reservar_aceptacion();

DO $acl$
BEGIN
  IF EXISTS (
    SELECT FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    WHERE p.oid IN (
      'private.agro_motivo_reserva_atomica(private.negociaciones_comerciales,private.propuestas_comerciales,public.productos,text,public.movimientos_inventario,boolean)'::regprocedure,
      'private.agro_confirmar_pedido_interno(uuid,uuid,integer,uuid,boolean)'::regprocedure,
      'private.ped01_reservar_aceptacion()'::regprocedure
    ) AND a.grantee <> p.proowner
  ) THEN
    RAISE EXCEPTION 'Los helpers internos no deben ser accesibles a otros roles.' USING ERRCODE='42501';
  END IF;
END;
$acl$;
COMMIT;
