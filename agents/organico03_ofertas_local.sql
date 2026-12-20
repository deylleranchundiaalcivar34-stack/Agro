-- ORG-03. Prototipo para base local desechable, fuera de migrations.
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.productos IN SHARE ROW EXCLUSIVE MODE;

-- El estado privado evita heredar los permisos generales de edición de productos.
CREATE TABLE private.org03_lotes (
  id_producto uuid PRIMARY KEY REFERENCES public.productos ON DELETE CASCADE,
  titular uuid NOT NULL, unidad text NOT NULL, registrada numeric NOT NULL,
  historico boolean NOT NULL DEFAULT false,
  confirmada numeric(10,2) CHECK (confirmada IS NULL OR (historico AND confirmada BETWEEN 0 AND registrada)),
  activa boolean NOT NULL DEFAULT false,
  revision bigint NOT NULL DEFAULT 0
);
-- Recibos independientes de la vida del producto. Nunca se sobrescribe una conciliación.
CREATE TABLE private.org03_recibos (
  actor uuid NOT NULL, clave uuid NOT NULL, producto uuid NOT NULL,
  accion text NOT NULL, argumentos jsonb NOT NULL, resultado jsonb NOT NULL,
  registrado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(actor,clave)
);
ALTER TABLE private.org03_lotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org03_recibos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.org03_lotes,private.org03_recibos FROM PUBLIC,anon,authenticated,service_role;

-- Solo el conjunto anterior al corte sin libro puede confirmar existencia física.
INSERT INTO private.org03_lotes(id_producto,titular,unidad,registrada,historico)
SELECT p.id_producto,p.id_productor,p.unidad_medida,p.cantidad_disponible,true
FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
WHERE lower(btrim(f.nombre_fase))='aprovechamiento orgánico'
  AND p.estado_publicacion IS FALSE AND p.id_productor IS NOT NULL
  AND p.unidad_medida IN ('kg','lb','unidad') AND p.cantidad_disponible>0
  AND NOT EXISTS (SELECT FROM public.movimientos_inventario m WHERE m.id_producto=p.id_producto);

-- La ausencia de fila equivale a privado. Invalidar consentimiento si cambia el lote.
CREATE FUNCTION private.org03_proteger() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NEW.estado_publicacion IS DISTINCT FROM false AND EXISTS (
    SELECT FROM public.fases_comercializacion WHERE id_fase=NEW.id_fase_actual
    AND lower(btrim(nombre_fase))='aprovechamiento orgánico') THEN
    RAISE EXCEPTION 'El lote orgánico debe permanecer fuera de ventas' USING ERRCODE='23514';
  END IF;
  IF TG_OP='UPDATE' AND (OLD.id_fase_actual,OLD.id_productor,OLD.cantidad_disponible,OLD.unidad_medida)
    IS DISTINCT FROM (NEW.id_fase_actual,NEW.id_productor,NEW.cantidad_disponible,NEW.unidad_medida) THEN
    UPDATE private.org03_lotes SET activa=false,historico=false,confirmada=NULL,revision=revision+1,
      titular=NEW.id_productor,unidad=NEW.unidad_medida,registrada=NEW.cantidad_disponible
    WHERE id_producto=OLD.id_producto;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER org03_proteger AFTER INSERT OR UPDATE ON public.productos
FOR EACH ROW EXECUTE FUNCTION private.org03_proteger();

-- Revisar cada reserva por separado y también pedidos legados sin cierre inequívoco.
CREATE FUNCTION private.org03_libre(p_id uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT NOT EXISTS (
   SELECT FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING(id_pedido)
   WHERE d.id_producto=p_id AND CASE WHEN o.id_negociacion IS NULL THEN
     lower(btrim(coalesce(o.estado_pedido,''))) NOT IN
       ('entregado','entregada','completado','completada','cancelado','cancelada')
     ELSE coalesce(o.estado_pedido,'') NOT IN ('entregado','cancelado') END)
 AND NOT EXISTS (
   SELECT FROM private.reservas_pedido r
   LEFT JOIN public.movimientos_inventario m ON m.id_producto=r.id_producto AND m.id_reserva=r.id_reserva
   LEFT JOIN public.pedidos o ON o.id_pedido=r.id_pedido
   LEFT JOIN public.detalles_pedido d ON d.id_detalle=r.id_detalle AND d.id_pedido=r.id_pedido AND d.id_producto=r.id_producto
   WHERE r.id_producto=p_id GROUP BY r.id_reserva
   HAVING count(*) FILTER(WHERE m.tipo='reserva')<>1
     OR private.ped01_comprometido(p_id,r.id_reserva)<>0
     OR bool_or(d.id_detalle IS NULL OR coalesce(o.estado_pedido,'') NOT IN ('entregado','cancelado')))
 AND NOT EXISTS (SELECT FROM public.movimientos_inventario m WHERE m.id_producto=p_id
   AND m.id_reserva IS NOT NULL AND NOT EXISTS (SELECT FROM private.reservas_pedido r
     WHERE r.id_reserva=m.id_reserva AND r.id_producto=p_id))
$$;

-- Un solo origen. El saldo comercial final debe ser cero, nunca se suma a la cantidad.
CREATE FUNCTION private.org03_saldo(p public.productos) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE l private.org03_lotes; m public.movimientos_inventario; motivo text;
  cantidad numeric; origen text;
BEGIN
  SELECT * INTO l FROM private.org03_lotes WHERE id_producto=p.id_producto;
  SELECT * INTO m FROM public.movimientos_inventario WHERE id_producto=p.id_producto
    ORDER BY id_movimiento DESC LIMIT 1;
  IF p.estado_publicacion IS DISTINCT FROM false OR NOT EXISTS (
    SELECT FROM public.fases_comercializacion WHERE id_fase=p.id_fase_actual
    AND lower(btrim(nombre_fase))='aprovechamiento orgánico') THEN motivo:='fase_invalida';
  ELSIF p.unidad_medida IS NULL OR p.unidad_medida NOT IN ('kg','lb','unidad')
    OR p.cantidad_disponible IS NULL OR p.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
    OR (p.unidad_medida='unidad' AND trunc(p.cantidad_disponible)<>p.cantidad_disponible)
    THEN motivo:='datos_invalidos';
  ELSIF NOT private.org03_libre(p.id_producto) THEN motivo:='compromisos';
  ELSIF m.id_movimiento IS NULL THEN
    IF l.historico IS NOT TRUE OR (l.titular,l.unidad,l.registrada) IS DISTINCT FROM
      (p.id_productor,p.unidad_medida,p.cantidad_disponible) THEN motivo:='sin_origen';
    ELSIF l.confirmada IS NULL THEN motivo:='requiere_conciliacion';
    ELSE origen:='conciliacion'; cantidad:=l.confirmada; END IF;
  ELSIF l.historico IS TRUE OR m.tipo<>'destino_organico' OR m.saldo_posterior<>0
    OR m.cantidad<>m.saldo_anterior OR m.cantidad<>p.cantidad_disponible
    OR EXISTS (SELECT FROM (
      SELECT a.*,lag(saldo_posterior) OVER(ORDER BY id_movimiento) previo
      FROM public.movimientos_inventario a WHERE id_producto=p.id_producto
    ) h WHERE h.unidad_medida IS DISTINCT FROM p.unidad_medida
      OR (h.previo IS NULL AND h.tipo<>'apertura')
      OR (h.previo IS NOT NULL AND (h.tipo='apertura' OR h.previo<>h.saldo_anterior))
      OR (h.tipo='destino_organico' AND h.id_movimiento<>m.id_movimiento))
    THEN motivo:='libro_inconsistente';
  ELSE origen:='destino_organico'; cantidad:=m.cantidad; END IF;
  -- Punto único para aplicar en el futuro entregas netas vinculadas al origen.
  IF cantidad=0 THEN motivo:='agotado'; END IF;
  RETURN jsonb_build_object('id_producto',p.id_producto,'unidad',p.unidad_medida,'disponible',cantidad,
    'registrada',p.cantidad_disponible,
    'origen',origen,'id_movimiento',m.id_movimiento,'motivo',motivo,'revision',coalesce(l.revision,0),
    'activa',coalesce(l.activa,false),'visible',coalesce(l.activa AND motivo IS NULL AND cantidad>0,false));
END $$;

-- Operaciones serializadas por producto y clave de solicitud. Un reintento devuelve su recibo.
CREATE FUNCTION private.org03_operar(p_id uuid,p_accion text,p_clave uuid,p_revision bigint,p_cantidad numeric)
RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $$
DECLARE actor_id uuid:=auth.uid(); prod public.productos; recibo private.org03_recibos;
  datos jsonb; args jsonb:=jsonb_build_object('revision',p_revision,'cantidad',p_cantidad);
BEGIN
  IF actor_id IS NULL OR private.has_role('producer') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere productor' USING ERRCODE='42501'; END IF;
  IF p_accion<>'consultar' THEN
    IF p_clave IS NULL OR p_revision IS NULL OR p_revision<0 THEN
      RAISE EXCEPTION 'Falta clave o revisión válida' USING ERRCODE='22023'; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor_id::text||p_clave::text,303));
    SELECT * INTO prod FROM public.productos WHERE id_producto=p_id AND id_productor=actor_id FOR UPDATE;
  ELSE
    SELECT * INTO prod FROM public.productos WHERE id_producto=p_id AND id_productor=actor_id;
  END IF;
  IF prod.id_producto IS NULL THEN RAISE EXCEPTION 'Lote no autorizado' USING ERRCODE='42501'; END IF;
  IF p_accion<>'consultar' THEN
    SELECT * INTO recibo FROM private.org03_recibos WHERE actor=actor_id AND clave=p_clave;
    IF FOUND THEN
      IF (recibo.producto,recibo.accion,recibo.argumentos) IS DISTINCT FROM (p_id,p_accion,args) THEN
        RAISE EXCEPTION 'Clave reutilizada' USING ERRCODE='22023'; END IF;
      RETURN recibo.resultado;
    END IF;
  END IF;
  datos:=private.org03_saldo(prod);
  IF datos->>'motivo'='fase_invalida' THEN RAISE EXCEPTION 'Fase no elegible' USING ERRCODE='23514'; END IF;
  IF p_accion='consultar' THEN RETURN datos; END IF;
  IF (datos->>'revision')::bigint<>p_revision THEN
    RAISE EXCEPTION 'Actualizar disponibilidad' USING ERRCODE='40001'; END IF;
  IF p_accion='conciliar' THEN
    IF datos->>'motivo' IS DISTINCT FROM 'requiere_conciliacion' OR p_cantidad IS NULL
      OR p_cantidad NOT BETWEEN 0 AND prod.cantidad_disponible OR round(p_cantidad,2)<>p_cantidad
      OR (prod.unidad_medida='unidad' AND trunc(p_cantidad)<>p_cantidad) THEN
      RAISE EXCEPTION 'Conciliación inicial inválida' USING ERRCODE='23514'; END IF;
    UPDATE private.org03_lotes SET confirmada=p_cantidad,revision=revision+1 WHERE id_producto=p_id;
  ELSE
    IF p_accion='ofrecer' AND (datos->>'motivo' IS NOT NULL OR
        coalesce((datos->>'disponible')::numeric,0)<=0) THEN
      RAISE EXCEPTION 'Disponibilidad no válida' USING ERRCODE='23514'; END IF;
    INSERT INTO private.org03_lotes(id_producto,titular,unidad,registrada,activa,revision)
      VALUES(p_id,actor_id,prod.unidad_medida,prod.cantidad_disponible,p_accion='ofrecer',1)
    ON CONFLICT(id_producto) DO UPDATE SET activa=excluded.activa,revision=private.org03_lotes.revision+1;
  END IF;
  datos:=private.org03_saldo(prod);
  INSERT INTO private.org03_recibos(actor,clave,producto,accion,argumentos,resultado)
    VALUES(actor_id,p_clave,p_id,p_accion,args,datos);
  RETURN datos;
END $$;

-- Frontera pública. Las funciones privadas solo se ejecutan desde estas RPC.
CREATE FUNCTION public.agro_consultar_mi_disponibilidad_organica(p_producto uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org03_operar(p_producto,'consultar',NULL,NULL,NULL)
$$;
CREATE FUNCTION public.agro_conciliar_organico_historico(p_producto uuid,p_clave uuid,p_revision bigint,p_cantidad numeric)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org03_operar(p_producto,'conciliar',p_clave,p_revision,p_cantidad)
$$;
CREATE FUNCTION public.agro_ofrecer_organico(p_producto uuid,p_clave uuid,p_revision bigint)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org03_operar(p_producto,'ofrecer',p_clave,p_revision,NULL)
$$;
CREATE FUNCTION public.agro_retirar_oferta_organica(p_producto uuid,p_clave uuid,p_revision bigint)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT private.org03_operar(p_producto,'retirar',p_clave,p_revision,NULL)
$$;

-- Solo campos públicos. Foto del propio producto, sin parámetros ni enlaces arbitrarios.
CREATE FUNCTION public.agro_listar_ofertas_organicas(p_despues uuid DEFAULT NULL,p_limite integer DEFAULT 20)
RETURNS TABLE(id_producto uuid,nombre text,fotografia text,cantidad numeric,unidad text,zona text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor_id uuid:=auth.uid();
BEGIN
  IF actor_id IS NULL OR (private.has_role('buyer') IS NOT TRUE AND private.has_role('producer') IS NOT TRUE)
    THEN RAISE EXCEPTION 'Cuenta no autorizada' USING ERRCODE='42501'; END IF;
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Límite inválido' USING ERRCODE='22023'; END IF;
  RETURN QUERY
  SELECT p.id_producto,p.nombre_producto::text,
    (SELECT f.url_fotografia::text FROM public.fotografias_producto f WHERE f.id_producto=p.id_producto
      AND f.url_fotografia ~ '^https://res[.]cloudinary[.]com/[a-zA-Z0-9_-]+/image/upload/v[0-9]+/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+[.](jpg|jpeg|png|webp)$'
      ORDER BY f.id_fotografia LIMIT 1),
    (s.valor->>'disponible')::numeric,p.unidad_medida::text,
    nullif(concat_ws(', ',nullif(btrim(z.canton),''),nullif(btrim(z.provincia),'')),'')
  FROM private.org03_lotes l JOIN public.productos p ON p.id_producto=l.id_producto
  LEFT JOIN public.ubicaciones_productores_publicas z ON z.id_productor=p.id_productor
  CROSS JOIN LATERAL (SELECT private.org03_saldo(p) valor OFFSET 0) s
  WHERE l.activa AND l.titular=p.id_productor AND p.id_productor<>actor_id
    AND (p_despues IS NULL OR p.id_producto>p_despues) AND (s.valor->>'visible')::boolean
  ORDER BY p.id_producto LIMIT p_limite;
END $$;
REVOKE ALL ON FUNCTION private.org03_proteger(),private.org03_libre(uuid),private.org03_saldo(public.productos),
 private.org03_operar(uuid,text,uuid,bigint,numeric) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.agro_consultar_mi_disponibilidad_organica(uuid),
 public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric),public.agro_ofrecer_organico(uuid,uuid,bigint),
 public.agro_retirar_oferta_organica(uuid,uuid,bigint),public.agro_listar_ofertas_organicas(uuid,integer)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.agro_consultar_mi_disponibilidad_organica(uuid),
 public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric),public.agro_ofrecer_organico(uuid,uuid,bigint),
 public.agro_retirar_oferta_organica(uuid,uuid,bigint),public.agro_listar_ofertas_organicas(uuid,integer)
 TO authenticated;
COMMIT;
