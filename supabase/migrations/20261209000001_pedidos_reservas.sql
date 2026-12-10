BEGIN;

-- Definiciones canónicas y políticas de lectura legadas requeridas por el corte.
DO $base$
BEGIN
  IF to_regprocedure('private.can_access_order(uuid)') IS NULL
     OR to_regprocedure('private.neg01_contexto(uuid)') IS NULL
     OR to_regprocedure('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)') IS NULL THEN
    RAISE EXCEPTION 'Se requieren las lecturas de pedidos y NEG-01/COMP-01 canónicos.' USING ERRCODE = '55000';
  END IF;
END;
$base$;

-- Las filas históricas conservan sus valores y pueden tener varios detalles.
ALTER TABLE private.negociaciones_comerciales ADD UNIQUE
  (id_negociacion, id_conversacion, id_comprador, id_productor, origen);
ALTER TABLE public.pedidos
  ALTER COLUMN id_metodo_pago DROP NOT NULL,
  ALTER COLUMN id_ubicacion_entrega DROP NOT NULL,
  ADD COLUMN id_negociacion uuid UNIQUE,
  ADD COLUMN id_propuesta uuid,
  ADD COLUMN version_propuesta integer,
  ADD COLUMN estado_propuesta text,
  ADD COLUMN id_conversacion uuid,
  ADD COLUMN origen text,
  ADD COLUMN confirmado_en timestamptz,
  ADD COLUMN moneda text,
  ADD COLUMN id_detalle_canonico uuid,
  ADD CONSTRAINT pedidos_contexto_canonico CHECK (
    (id_negociacion IS NULL AND num_nonnulls(id_propuesta, version_propuesta,
      estado_propuesta, id_conversacion, origen, confirmado_en, moneda, id_detalle_canonico) = 0)
    OR (id_negociacion IS NOT NULL AND num_nonnulls(id_propuesta, version_propuesta,
      estado_propuesta, id_conversacion, origen, confirmado_en, moneda, id_detalle_canonico,
      id_comprador, id_productor) = 10 AND estado_propuesta = 'aceptada' AND moneda = 'USD')),
  ADD FOREIGN KEY (id_negociacion, id_conversacion, id_comprador, id_productor, origen)
    REFERENCES private.negociaciones_comerciales
      (id_negociacion, id_conversacion, id_comprador, id_productor, origen) ON DELETE RESTRICT,
  ADD FOREIGN KEY (id_negociacion, id_propuesta, version_propuesta)
    REFERENCES private.propuestas_comerciales(id_negociacion, id_propuesta, version) ON DELETE RESTRICT,
  ADD FOREIGN KEY (id_negociacion, id_propuesta, estado_propuesta)
    REFERENCES private.propuestas_comerciales(id_negociacion, id_propuesta, estado) ON DELETE RESTRICT;

ALTER TABLE public.detalles_pedido
  ALTER COLUMN precio_unitario_congelado TYPE numeric(12,4),
  ADD COLUMN id_negociacion uuid,
  ADD COLUMN nombre_producto_historico text,
  ADD COLUMN unidad_pactada text CHECK (unidad_pactada IN ('kg','lb','unidad')),
  ADD UNIQUE (id_pedido, id_detalle),
  ADD UNIQUE (id_detalle, id_producto);
CREATE UNIQUE INDEX detalles_pedido_canonico_unico ON public.detalles_pedido(id_pedido)
  WHERE id_negociacion IS NOT NULL;

CREATE FUNCTION private.ped01_validar_detalle()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  pedido public.pedidos%ROWTYPE;
BEGIN
  SELECT * INTO pedido FROM public.pedidos WHERE id_pedido = NEW.id_pedido;
  IF NEW.id_negociacion IS DISTINCT FROM pedido.id_negociacion OR
    (pedido.id_detalle_canonico IS NOT NULL AND (NEW.id_detalle IS DISTINCT FROM pedido.id_detalle_canonico
      OR NEW.id_producto IS NULL OR nullif(btrim(NEW.nombre_producto_historico),'') IS NULL
      OR NEW.unidad_pactada IS NULL OR NEW.cantidad_solicitada <= 0)) THEN
    RAISE EXCEPTION 'El pedido canónico requiere un único detalle completo.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER ped01_validar_detalle BEFORE INSERT OR UPDATE ON public.detalles_pedido
  FOR EACH ROW EXECUTE FUNCTION private.ped01_validar_detalle();

-- La reserva fija la identidad. Sus saldos se calculan desde el libro.
CREATE TABLE private.reservas_pedido (
  id_reserva uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_pedido uuid NOT NULL UNIQUE,
  id_detalle uuid NOT NULL UNIQUE,
  id_producto uuid NOT NULL,
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (id_reserva, id_producto),
  FOREIGN KEY (id_pedido, id_detalle) REFERENCES public.detalles_pedido(id_pedido, id_detalle) ON DELETE RESTRICT,
  FOREIGN KEY (id_detalle, id_producto) REFERENCES public.detalles_pedido(id_detalle, id_producto) ON DELETE RESTRICT,
  FOREIGN KEY (id_pedido) REFERENCES public.pedidos ON DELETE RESTRICT,
  FOREIGN KEY (id_producto) REFERENCES public.productos ON DELETE RESTRICT
);
CREATE TABLE private.recibos_pedido (
  id_actor uuid NOT NULL REFERENCES public.usuarios ON DELETE RESTRICT,
  clave_operacion uuid NOT NULL,
  id_pedido uuid NOT NULL REFERENCES public.pedidos ON DELETE RESTRICT,
  argumentos jsonb NOT NULL,
  recibo jsonb NOT NULL,
  PRIMARY KEY (id_actor, clave_operacion)
);

-- La comprobación diferida evita agregar una segunda relación PostgREST entre
-- pedidos y detalles, que volvería ambigua la consulta de los clientes actuales.
CREATE FUNCTION private.ped01_verificar_conversion()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF NOT EXISTS (
    SELECT FROM public.detalles_pedido d JOIN private.reservas_pedido r
      ON r.id_pedido = d.id_pedido AND r.id_detalle = d.id_detalle AND r.id_producto = d.id_producto
    JOIN private.negociaciones_comerciales n ON n.id_negociacion = d.id_negociacion
      AND n.id_producto = d.id_producto
    JOIN public.movimientos_inventario m ON m.id_reserva = r.id_reserva AND m.tipo = 'reserva'
    WHERE d.id_pedido = NEW.id_pedido AND d.id_detalle = NEW.id_detalle_canonico
      AND d.id_negociacion = NEW.id_negociacion
  ) OR (SELECT count(*) FROM public.detalles_pedido WHERE id_pedido = NEW.id_pedido) <> 1 THEN
    RAISE EXCEPTION 'Falta el detalle único y su reserva.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE CONSTRAINT TRIGGER ped01_verificar_conversion AFTER INSERT OR UPDATE ON public.pedidos
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id_negociacion IS NOT NULL)
  EXECUTE FUNCTION private.ped01_verificar_conversion();

-- Cada autorización de confirmación caduca. PED-01.3 resolverá reservas mediante
-- la relación del actor con el pedido, con independencia de este permiso.
CREATE TABLE private.ped01_confirmacion_piloto (
  id_actor uuid NOT NULL REFERENCES public.usuarios ON DELETE RESTRICT,
  id_producto uuid NOT NULL REFERENCES public.productos ON DELETE RESTRICT,
  vence_en timestamptz NOT NULL CHECK (isfinite(vence_en)),
  PRIMARY KEY (id_actor, id_producto)
);

ALTER TABLE public.movimientos_inventario
  ADD COLUMN id_reserva uuid,
  ADD FOREIGN KEY (id_reserva, id_producto)
    REFERENCES private.reservas_pedido(id_reserva, id_producto) ON DELETE RESTRICT,
  DROP CONSTRAINT movimientos_inventario_tipo_check,
  DROP CONSTRAINT movimientos_inventario_balance_check,
  ADD CONSTRAINT movimientos_inventario_tipo_check CHECK (
    (id_reserva IS NULL AND tipo IN ('apertura','entrada','ajuste_positivo','ajuste_negativo',
      'perdida','regularizacion_cosecha','destino_organico','venta_externa','correccion_venta_externa'))
    OR (id_reserva IS NOT NULL AND tipo IN ('reserva','liberacion_reserva','entrega_reserva','perdida_reservada'))),
  ADD CONSTRAINT movimientos_inventario_balance_check CHECK (
    (tipo = 'apertura' AND saldo_anterior = 0 AND saldo_posterior = cantidad)
    OR (cantidad > 0 AND tipo IN ('entrada','ajuste_positivo','regularizacion_cosecha',
      'correccion_venta_externa','liberacion_reserva') AND saldo_posterior = saldo_anterior + cantidad)
    OR (tipo = 'destino_organico' AND cantidad > 0 AND cantidad = saldo_anterior AND saldo_posterior = 0)
    OR (cantidad > 0 AND tipo IN ('ajuste_negativo','perdida','venta_externa','reserva')
      AND saldo_posterior = saldo_anterior - cantidad)
    OR (cantidad > 0 AND tipo IN ('entrega_reserva','perdida_reservada') AND saldo_posterior = saldo_anterior));
CREATE UNIQUE INDEX movimientos_reserva_inicial ON public.movimientos_inventario(id_reserva)
  WHERE tipo = 'reserva';
CREATE INDEX movimientos_reserva_producto ON public.movimientos_inventario(id_producto, id_reserva)
  WHERE id_reserva IS NOT NULL;

CREATE FUNCTION private.ped01_comprometido(p_producto uuid, p_reserva uuid DEFAULT NULL)
RETURNS numeric LANGUAGE sql STABLE SET search_path = ''
AS $fn$
  SELECT coalesce(sum(CASE WHEN tipo = 'reserva' THEN cantidad ELSE -cantidad END), 0)
  FROM public.movimientos_inventario
  WHERE id_producto = p_producto AND id_reserva IS NOT NULL
    AND (p_reserva IS NULL OR id_reserva = p_reserva);
$fn$;

-- El bloqueo común de producto serializa también las entradas y correcciones.
CREATE FUNCTION private.ped01_guardar_capacidad()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  delta numeric := 0;
  libre numeric;
  unidad text;
BEGIN
  PERFORM 1 FROM public.productos WHERE id_producto = NEW.id_producto FOR UPDATE;
  IF NEW.id_reserva IS NOT NULL THEN
    SELECT saldo_posterior, unidad_medida INTO libre, unidad FROM public.movimientos_inventario
      WHERE id_producto = NEW.id_producto ORDER BY id_movimiento DESC LIMIT 1;
    IF NEW.saldo_anterior IS DISTINCT FROM libre OR NEW.unidad_medida IS DISTINCT FROM unidad THEN
      RAISE EXCEPTION 'El asiento reservado no coincide con el libro.' USING ERRCODE = '23514';
    END IF;
    IF NEW.tipo = 'reserva' THEN
      IF NOT EXISTS (SELECT FROM private.reservas_pedido r JOIN public.detalles_pedido d USING (id_detalle)
          WHERE r.id_reserva = NEW.id_reserva AND d.cantidad_solicitada = NEW.cantidad
            AND d.unidad_pactada = NEW.unidad_medida) THEN
        RAISE EXCEPTION 'La reserva inicial debe coincidir con el detalle.' USING ERRCODE = '23514';
      END IF;
      delta := NEW.cantidad;
    ELSE
      delta := -NEW.cantidad;
      IF private.ped01_comprometido(NEW.id_producto, NEW.id_reserva) + delta < 0 THEN
        RAISE EXCEPTION 'La reserva no tiene saldo suficiente.' USING ERRCODE = '23514';
      END IF;
    END IF;
  END IF;
  IF NEW.saldo_posterior + private.ped01_comprometido(NEW.id_producto) + delta > 99999999.99 THEN
    RAISE EXCEPTION 'El saldo libre y comprometido excede la capacidad.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER ped01_guardar_capacidad BEFORE INSERT ON public.movimientos_inventario
  FOR EACH ROW EXECUTE FUNCTION private.ped01_guardar_capacidad();

CREATE FUNCTION private.ped01_proteger_producto()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF private.ped01_comprometido(OLD.id_producto) > 0 THEN
    RAISE EXCEPTION 'El producto tiene reservas abiertas.' USING ERRCODE = '23514';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$fn$;
CREATE TRIGGER ped01_proteger_producto_edicion
  BEFORE UPDATE ON public.productos FOR EACH ROW
  WHEN (OLD.id_fase_actual IS DISTINCT FROM NEW.id_fase_actual
    OR OLD.id_productor IS DISTINCT FROM NEW.id_productor
    OR OLD.unidad_medida IS DISTINCT FROM NEW.unidad_medida)
  EXECUTE FUNCTION private.ped01_proteger_producto();
CREATE TRIGGER ped01_proteger_producto_borrado BEFORE DELETE ON public.productos
  FOR EACH ROW EXECUTE FUNCTION private.ped01_proteger_producto();

-- Confirmación común para NEG-01 y COMP-01. El recibo tiene alcance por actor.
CREATE FUNCTION public.agro_confirmar_pedido(
  p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  contexto public.solicitudes_contacto%ROWTYPE;
  pedido public.pedidos%ROWTYPE;
  previo private.recibos_pedido%ROWTYPE;
  permiso private.ped01_confirmacion_piloto%ROWTYPE;
  fase text;
  argumentos jsonb := jsonb_build_array(p_negociacion, p_propuesta, p_version);
  recibo jsonb;
  detalle uuid;
  reserva uuid;
  saldo numeric;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Solo el productor titular puede confirmar.' USING ERRCODE = '42501';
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
    WHERE id_negociacion = p_negociacion AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Negociación no autorizada.' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto = negocio.id_producto FOR UPDATE;
  SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion FOR UPDATE;
  IF negocio.id_producto IS DISTINCT FROM producto.id_producto OR negocio.id_productor IS DISTINCT FROM actor
    OR NOT EXISTS (
      SELECT FROM public.conversaciones_privadas c WHERE c.id_conversacion = negocio.id_conversacion
        AND c.usuario_menor = least(negocio.id_comprador, negocio.id_productor)
        AND c.usuario_mayor = greatest(negocio.id_comprador, negocio.id_productor)
        AND c.habilitada_en IS NOT NULL) THEN
    RAISE EXCEPTION 'Contexto comercial no autorizado.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO pedido FROM public.pedidos WHERE id_negociacion = p_negociacion;
  IF FOUND THEN
    IF pedido.id_propuesta IS DISTINCT FROM p_propuesta OR pedido.version_propuesta IS DISTINCT FROM p_version THEN
      RAISE EXCEPTION 'El acuerdo ya fue convertido con otra revisión.' USING ERRCODE = '23505';
    END IF;
    recibo := jsonb_build_object('id_pedido',pedido.id_pedido,'id_negociacion',p_negociacion,
      'resultado','existente','estado',pedido.estado_pedido);
  ELSE
    SELECT * INTO permiso FROM private.ped01_confirmacion_piloto
      WHERE id_actor = actor AND id_producto = producto.id_producto FOR SHARE;
    IF NOT FOUND OR permiso.vence_en <= clock_timestamp() OR producto.id_productor IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'Confirmación de pedidos sin autorización vigente.' USING ERRCODE = '42501';
    END IF;
    IF negocio.origen = 'negociada' THEN
      contexto := private.neg01_contexto(negocio.id_solicitud);
      IF contexto.id_conversacion IS DISTINCT FROM negocio.id_conversacion
        OR contexto.id_producto IS DISTINCT FROM negocio.id_producto
        OR contexto.id_comprador IS DISTINCT FROM negocio.id_comprador
        OR contexto.id_destinatario IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'La solicitud no corresponde al acuerdo.' USING ERRCODE = '42501';
      END IF;
    ELSIF negocio.origen IS DISTINCT FROM 'precio_publicado' OR negocio.id_solicitud IS NOT NULL THEN
      RAISE EXCEPTION 'Origen comercial inválido.' USING ERRCODE = '23514';
    END IF;
    SELECT * INTO propuesta FROM private.propuestas_comerciales
      WHERE id_negociacion = p_negociacion AND id_propuesta = p_propuesta AND version = p_version;
    IF NOT FOUND OR negocio.estado <> 'aceptada' OR propuesta.estado <> 'aceptada'
      OR negocio.id_propuesta_actual <> p_propuesta
      OR propuesta.id_autor NOT IN (negocio.id_comprador, actor)
      OR propuesta.id_responde NOT IN (negocio.id_comprador, actor)
      OR propuesta.id_autor = propuesta.id_responde
      OR (negocio.origen = 'precio_publicado' AND
        (propuesta.version <> 1 OR propuesta.id_autor <> negocio.id_comprador OR propuesta.id_responde <> actor)) THEN
      RAISE EXCEPTION 'Se requiere la revisión vigente aceptada por ambos participantes.' USING ERRCODE = '23514';
    END IF;
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
      WHERE id_fase = producto.id_fase_actual FOR SHARE;
    IF fase IS DISTINCT FROM 'venta directa' OR propuesta.fase <> 'venta directa'
      OR NOT private.agro_negociacion_elegible(producto,fase,propuesta.unidad,propuesta.cantidad) THEN
      RAISE EXCEPTION 'El producto o el saldo libre no admite el pedido.' USING ERRCODE = '23514';
    END IF;
    SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = producto.id_producto
      ORDER BY id_movimiento DESC LIMIT 1;
    IF NOT FOUND OR NOT EXISTS (SELECT FROM public.movimientos_inventario
        WHERE id_producto = producto.id_producto AND tipo = 'apertura')
      OR ultimo.tipo = 'destino_organico' OR ultimo.unidad_medida <> propuesta.unidad
      OR ultimo.saldo_posterior IS DISTINCT FROM producto.cantidad_disponible THEN
      RAISE EXCEPTION 'Se requiere inventario incorporado y conciliado.' USING ERRCODE = '23514';
    END IF;

    -- El detalle, la reserva, el descuento y la señal se confirman juntos.
    detalle := gen_random_uuid();
    saldo := ultimo.saldo_posterior - propuesta.cantidad;
    INSERT INTO public.pedidos (id_comprador,id_productor,monto_total,estado_pedido,id_negociacion,
      id_propuesta,version_propuesta,estado_propuesta,id_conversacion,origen,confirmado_en,moneda,id_detalle_canonico)
    VALUES (negocio.id_comprador,actor,propuesta.total,'confirmado',p_negociacion,p_propuesta,p_version,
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
$fn$;

-- Las políticas legadas conservan su alcance en históricos. Los canónicos solo
-- son legibles por sus participantes, aun con el producto oculto.
CREATE POLICY ped01_pedido_participante ON public.pedidos FOR SELECT TO authenticated
  USING (id_negociacion IS NOT NULL AND (SELECT auth.uid()) IN (id_comprador,id_productor));
CREATE POLICY ped01_pedido_aislado ON public.pedidos AS RESTRICTIVE FOR SELECT TO PUBLIC
  USING (id_negociacion IS NULL OR (SELECT auth.uid()) IN (id_comprador,id_productor));

CREATE POLICY ped01_detalle_participante ON public.detalles_pedido FOR SELECT TO authenticated
  USING (id_negociacion IS NOT NULL AND EXISTS (
    SELECT FROM public.pedidos p WHERE p.id_pedido = detalles_pedido.id_pedido
      AND (SELECT auth.uid()) IN (p.id_comprador,p.id_productor)));
CREATE POLICY ped01_detalle_aislado ON public.detalles_pedido AS RESTRICTIVE FOR SELECT TO PUBLIC
  USING (id_negociacion IS NULL OR EXISTS (
    SELECT FROM public.pedidos p WHERE p.id_pedido = detalles_pedido.id_pedido
      AND (SELECT auth.uid()) IN (p.id_comprador,p.id_productor)));

ALTER TABLE private.reservas_pedido ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.recibos_pedido ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.ped01_confirmacion_piloto ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON FUNCTION private.ped01_validar_detalle(), private.ped01_comprometido(uuid,uuid),
  private.ped01_guardar_capacidad(), private.ped01_proteger_producto(),
  private.ped01_verificar_conversion(), public.agro_confirmar_pedido(uuid,uuid,integer,uuid)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_confirmar_pedido(uuid,uuid,integer,uuid) TO authenticated;

-- Revocar también ACL de columna y abortar si queda una vía de herencia o SET ROLE.
DO $acl$
DECLARE
  tabla regclass;
  columnas text;
  rol record;
  firma regprocedure;
  clientes constant text := 'PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor';
BEGIN
  FOREACH tabla IN ARRAY ARRAY['public.pedidos'::regclass,'public.detalles_pedido'::regclass,
    'public.movimientos_inventario'::regclass,'private.reservas_pedido'::regclass,
    'private.recibos_pedido'::regclass,'private.ped01_confirmacion_piloto'::regclass,
    'public.neg01_actualizaciones'::regclass] LOOP
    IF NOT EXISTS (SELECT FROM pg_class WHERE oid = tabla AND relrowsecurity
        AND NOT relforcerowsecurity AND relowner = current_user::regrole) THEN
      RAISE EXCEPTION 'PED-01 requiere propiedad y RLS en %.', tabla USING ERRCODE = '55000';
    END IF;
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN ON %s FROM %s',
      tabla, clientes);
    SELECT string_agg(quote_ident(attname), ', ') INTO columnas FROM pg_attribute
      WHERE attrelid = tabla AND attnum > 0 AND NOT attisdropped;
    EXECUTE format('REVOKE INSERT (%s), UPDATE (%s), REFERENCES (%s) ON %s FROM %s',
      columnas, columnas, columnas, tabla, clientes);
    IF tabla IN ('private.reservas_pedido'::regclass,'private.recibos_pedido'::regclass,
      'private.ped01_confirmacion_piloto'::regclass) THEN
      EXECUTE format('REVOKE SELECT ON %s FROM %s',tabla,clientes);
      EXECUTE format('REVOKE SELECT (%s) ON %s FROM %s',columnas,tabla,clientes);
    END IF;
    FOR rol IN SELECT DISTINCT d.oid,d.rolname FROM pg_roles c JOIN pg_roles d
      ON c.oid = d.oid OR pg_has_role(c.oid,d.oid,'SET') WHERE c.rolname IN
      ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor') LOOP
      IF has_table_privilege(rol.oid,tabla,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        OR has_any_column_privilege(rol.oid,tabla,'INSERT,UPDATE,REFERENCES')
        OR (tabla IN ('private.reservas_pedido'::regclass,'private.recibos_pedido'::regclass,
          'private.ped01_confirmacion_piloto'::regclass) AND has_any_column_privilege(rol.oid,tabla,'SELECT')) THEN
        RAISE EXCEPTION 'Privilegios efectivos incompatibles de % en %.', rol.rolname, tabla USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH firma IN ARRAY ARRAY['private.ped01_validar_detalle()'::regprocedure,
    'private.ped01_verificar_conversion()'::regprocedure, 'private.ped01_comprometido(uuid,uuid)'::regprocedure,
    'private.ped01_guardar_capacidad()'::regprocedure, 'private.ped01_proteger_producto()'::regprocedure,
    'public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'::regprocedure] LOOP
    IF EXISTS (SELECT FROM pg_roles c JOIN pg_roles d ON c.oid = d.oid
      OR pg_has_role(c.oid,d.oid,'SET') WHERE c.rolname IN
        ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
      AND (has_function_privilege(d.oid,firma,'EXECUTE WITH GRANT OPTION')
        OR (has_function_privilege(d.oid,firma,'EXECUTE') AND NOT
          (firma = 'public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'::regprocedure
            AND d.rolname = 'authenticated' AND c.rolname IN ('authenticated','authenticator'))))) THEN
      RAISE EXCEPTION 'Permisos efectivos incompatibles en %.', firma USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$acl$;

-- La firma V2 conserva la paginación y excluye el identificador privado de reserva.
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario_v2(
  p_producto uuid,p_tipos text[] DEFAULT NULL,p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,p_antes_de bigint DEFAULT NULL,p_limite integer DEFAULT 25
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  tipos constant text[] := ARRAY['apertura','entrada','ajuste_positivo','ajuste_negativo','perdida',
    'regularizacion_cosecha','destino_organico','venta_externa','correccion_venta_externa',
    'reserva','liberacion_reserva','entrega_reserva','perdida_reservada'];
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_antes_de <= 0
    OR NOT isfinite(p_desde) OR NOT isfinite(p_hasta) OR p_desde >= p_hasta
    OR (p_tipos IS NOT NULL AND (cardinality(p_tipos) NOT BETWEEN 1 AND 13 OR NOT (p_tipos <@ tipos))) THEN
    RAISE EXCEPTION 'Filtros de historial inválidos.' USING ERRCODE = '22023';
  END IF;
  WITH ventana AS MATERIALIZED (
    SELECT m.* FROM public.movimientos_inventario m
    WHERE m.id_producto = p_producto
      AND (p_antes_de IS NULL OR m.id_movimiento < p_antes_de)
      AND (p_tipos IS NULL OR m.tipo = ANY(p_tipos))
      AND (p_desde IS NULL OR m.registrado_en >= p_desde)
      AND (p_hasta IS NULL OR m.registrado_en < p_hasta)
    ORDER BY m.id_movimiento DESC LIMIT p_limite + 1
  ), pagina AS (
    SELECT * FROM ventana ORDER BY id_movimiento DESC LIMIT p_limite
  )
  SELECT jsonb_build_object('movimientos',coalesce(jsonb_agg(
    CASE WHEN v.id_movimiento IS NULL THEN
      (to_jsonb(m) - ARRAY['id_producto','id_responsable','clave_operacion','id_reserva'])
        || jsonb_build_object('id_movimiento',m.id_movimiento::text)
    ELSE private.agro_venta_externa_detalle(m,v) END ORDER BY m.id_movimiento DESC),'[]'::jsonb),
    'cursor',CASE WHEN (SELECT count(*) FROM ventana) > p_limite THEN min(m.id_movimiento)::text END)
    INTO resultado FROM pagina ids JOIN public.movimientos_inventario m USING (id_movimiento)
    LEFT JOIN private.ventas_externas v USING (id_movimiento);
  RETURN resultado;
END;
$fn$;

-- Un cliente antiguo recibe el contrato anterior o un error explícito de actualización.
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario(
  p_producto uuid,p_tipos text[] DEFAULT NULL,p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,p_antes_de bigint DEFAULT NULL,p_limite integer DEFAULT 25
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF EXISTS (SELECT 1 FROM public.movimientos_inventario WHERE id_producto = p_producto
    AND tipo IN ('venta_externa','correccion_venta_externa',
      'reserva','liberacion_reserva','entrega_reserva','perdida_reservada')) THEN
    RAISE EXCEPTION 'Actualiza el cliente para consultar el historial completo.' USING ERRCODE = '0A000';
  END IF;
  IF p_tipos IS NOT NULL AND (cardinality(p_tipos) > 7
    OR p_tipos && ARRAY['venta_externa','correccion_venta_externa',
      'reserva','liberacion_reserva','entrega_reserva','perdida_reservada']) THEN
    RAISE EXCEPTION 'Filtros de historial inválidos.' USING ERRCODE = '22023';
  END IF;
  RETURN public.agro_listar_movimientos_inventario_v2(p_producto,p_tipos,p_desde,p_hasta,p_antes_de,p_limite);
END;
$fn$;

COMMIT;
