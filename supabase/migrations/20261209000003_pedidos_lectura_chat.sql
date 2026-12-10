BEGIN;

-- Proyección por acuerdo. Las tablas privadas siguen fuera del alcance del cliente.
CREATE FUNCTION public.agro_consultar_pedido_acuerdo(p_negociacion uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  acuerdo private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  pedido public.pedidos%ROWTYPE;
  producto public.productos%ROWTYPE;
  detalle public.detalles_pedido%ROWTYPE;
  reserva private.reservas_pedido%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  acciones text[] := '{}';
  productor boolean;
  etapa text;
  fase text;
  stock numeric;
  comprometido numeric;
  recuperado numeric;
  entregado numeric;
  perdido numeric;
  eventos jsonb;
  conciliado boolean;
BEGIN
  SELECT * INTO acuerdo FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion AND actor IN (id_comprador,id_productor);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acuerdo no autorizado.' USING ERRCODE = '42501';
  END IF;
  productor := actor = acuerdo.id_productor;
  SELECT * INTO pedido FROM public.pedidos WHERE id_negociacion = p_negociacion
    AND actor IN (id_comprador,id_productor);
  IF NOT FOUND THEN
    SELECT * INTO STRICT propuesta FROM private.propuestas_comerciales
      WHERE id_propuesta = acuerdo.id_propuesta_actual;
    IF productor AND acuerdo.estado = 'aceptada' AND propuesta.estado = 'aceptada'
      AND private.has_role('producer') IS TRUE THEN
      SELECT * INTO producto FROM public.productos WHERE id_producto = acuerdo.id_producto;
      SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
        WHERE id_fase = producto.id_fase_actual;
      SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = producto.id_producto
        ORDER BY id_movimiento DESC LIMIT 1;
      IF producto.id_productor = actor AND fase = 'venta directa' AND propuesta.fase = fase
        AND private.agro_negociacion_elegible(producto,fase,propuesta.unidad,propuesta.cantidad)
        AND ultimo.tipo <> 'destino_organico' AND ultimo.unidad_medida = propuesta.unidad
        AND ultimo.saldo_posterior = producto.cantidad_disponible
        AND EXISTS (SELECT FROM public.movimientos_inventario WHERE id_producto = producto.id_producto AND tipo = 'apertura')
        AND EXISTS (SELECT FROM private.ped01_confirmacion_piloto WHERE id_actor = actor
          AND id_producto = producto.id_producto AND vence_en > statement_timestamp())
        AND EXISTS (SELECT FROM public.conversaciones_privadas c
          WHERE c.id_conversacion = acuerdo.id_conversacion AND c.habilitada_en IS NOT NULL
          AND c.usuario_menor = least(acuerdo.id_comprador,acuerdo.id_productor)
          AND c.usuario_mayor = greatest(acuerdo.id_comprador,acuerdo.id_productor))
        AND (acuerdo.origen = 'precio_publicado' OR EXISTS (SELECT FROM public.solicitudes_contacto s
          WHERE s.id_solicitud = acuerdo.id_solicitud AND s.estado_solicitud = 'aceptada'
            AND s.id_conversacion = acuerdo.id_conversacion AND s.id_producto = acuerdo.id_producto
            AND s.id_comprador = acuerdo.id_comprador AND s.id_destinatario = actor))
        AND propuesta.id_autor IN (acuerdo.id_comprador,actor)
        AND propuesta.id_responde IN (acuerdo.id_comprador,actor)
        AND propuesta.id_autor <> propuesta.id_responde
        AND (acuerdo.origen <> 'precio_publicado' OR
          (propuesta.version = 1 AND propuesta.id_autor = acuerdo.id_comprador AND propuesta.id_responde = actor)) THEN
        acciones := ARRAY['confirmar'];
        stock := ultimo.saldo_posterior;
      END IF;
    END IF;
    RETURN jsonb_build_object('id_propuesta',propuesta.id_propuesta,'version',propuesta.version,
      'nombre',coalesce(acuerdo.nombre_producto_publicado,producto.nombre_producto),
      'estado_acuerdo',acuerdo.estado,'acciones',acciones,'libre',stock,
      'libre_estimado',stock - propuesta.cantidad);
  END IF;

  SELECT * INTO STRICT detalle FROM public.detalles_pedido WHERE id_detalle = pedido.id_detalle_canonico;
  SELECT * INTO STRICT reserva FROM private.reservas_pedido WHERE id_pedido = pedido.id_pedido;
  SELECT coalesce(sum(cantidad) FILTER (WHERE tipo='liberacion_reserva'),0),
    coalesce(sum(cantidad) FILTER (WHERE tipo='entrega_reserva'),0),
    coalesce(sum(cantidad) FILTER (WHERE tipo='perdida_reservada'),0)
    INTO recuperado,entregado,perdido FROM public.movimientos_inventario WHERE id_reserva = reserva.id_reserva;
  comprometido := detalle.cantidad_solicitada - recuperado - entregado - perdido;
  IF comprometido > 0 THEN
    SELECT m.saldo_posterior = p.cantidad_disponible AND m.unidad_medida = detalle.unidad_pactada
      INTO conciliado
    FROM public.movimientos_inventario m JOIN public.productos p USING (id_producto)
    WHERE m.id_producto = reserva.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;
    IF pedido.estado_pedido IN ('confirmado','en_preparacion','en_entrega','con_incidencia') THEN
      acciones := array_append(acciones,'solicitar_cancelacion');
    END IF;
    IF pedido.estado_pedido IN ('confirmado','en_preparacion','en_entrega') THEN
      acciones := array_append(acciones,'reportar_incidencia');
    END IF;
    acciones := acciones || CASE
      WHEN productor AND pedido.estado_pedido='confirmado' THEN ARRAY['preparar']
      WHEN productor AND pedido.estado_pedido='en_preparacion' THEN ARRAY['despachar']
      WHEN NOT productor AND pedido.estado_pedido='en_entrega' AND comprometido=detalle.cantidad_solicitada
        AND conciliado IS TRUE
        THEN ARRAY['confirmar_recepcion']
      WHEN productor AND pedido.estado_pedido='con_incidencia' AND comprometido=detalle.cantidad_solicitada
        THEN ARRAY['reanudar']
      WHEN productor AND pedido.estado_pedido='cancelacion_solicitada'
        AND conciliado IS TRUE
        AND (pedido.despachado_en IS NULL OR pedido.cancelacion_autorizada_en IS NOT NULL)
        THEN ARRAY['conciliar_cancelacion']
      WHEN NOT productor AND pedido.estado_pedido='cancelacion_solicitada'
        AND pedido.despachado_en IS NOT NULL AND pedido.cancelacion_autorizada_en IS NULL
        THEN ARRAY['autorizar_cancelacion']
      ELSE '{}'::text[] END;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object('accion',accion,'anterior',estado_anterior,'estado',estado_nuevo,
    'fecha',ocurrido_en,'motivo',motivo,'categoria',categoria_incidencia,'propio',id_actor=actor)
    ORDER BY revision DESC),'[]'::jsonb)
    INTO eventos FROM private.eventos_pedido WHERE id_pedido = pedido.id_pedido;
  etapa := coalesce(pedido.etapa_previa_incidencia,pedido.estado_pedido);
  IF etapa IN ('cancelacion_solicitada','cancelado') THEN
    etapa := CASE WHEN pedido.despachado_en IS NOT NULL THEN 'en_entrega'
      WHEN EXISTS (SELECT FROM private.eventos_pedido WHERE id_pedido=pedido.id_pedido AND accion='preparar')
      THEN 'en_preparacion' ELSE 'confirmado' END;
  END IF;
  RETURN jsonb_build_object('id_pedido',pedido.id_pedido,'estado',pedido.estado_pedido,
    'revision',coalesce(pedido.revision_ciclo,0),'etapa',etapa,'acciones',acciones,'eventos',eventos,
    'nombre',detalle.nombre_producto_historico,'cantidad',detalle.cantidad_solicitada,'unidad',detalle.unidad_pactada,
    'precio',detalle.precio_unitario_congelado,'total',pedido.monto_total,'moneda',pedido.moneda,
    'comprometido',comprometido,'recuperado',recuperado,'entregado',entregado,'perdido',perdido);
END;
$fn$;

-- El recibo pertenece exclusivamente a quien envió la operación y al acuerdo indicado.
CREATE FUNCTION public.agro_consultar_recibo_pedido(p_negociacion uuid,p_clave uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT coalesce((
    SELECT r.recibo FROM private.recibos_pedido r JOIN public.pedidos o USING (id_pedido)
    WHERE r.id_actor = (SELECT auth.uid()) AND r.clave_operacion = p_clave
      AND o.id_negociacion = p_negociacion AND r.id_actor IN (o.id_comprador,o.id_productor)
  ), jsonb_build_object('estado_recibo','ausente'));
$fn$;

REVOKE ALL ON FUNCTION public.agro_consultar_pedido_acuerdo(uuid),public.agro_consultar_recibo_pedido(uuid,uuid)
  FROM PUBLIC,anon,authenticated,authenticator,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_consultar_pedido_acuerdo(uuid),public.agro_consultar_recibo_pedido(uuid,uuid)
  TO authenticated;

COMMIT;
